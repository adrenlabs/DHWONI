// Copyright (c) 2026 Adren Labs. All rights reserved.
#include "engine.h"

#include <algorithm>
#include <cmath>
#include <cstring>
#include <filesystem>
#include <system_error>

#include "core/log.h"
#include "media/idgen.h"
#include "timeline/edits.h"
#include "timeline/project_json.h"

namespace dwh {
Engine::~Engine() { destroy(); }

int Engine::create(int sample_rate, int max_block_frames) {
  std::lock_guard<std::mutex> lock(mutex_);
  if (created_) return 0;
  if (sample_rate < 8000 || sample_rate > 192000) return -8;   // DWH_ERR_RANGE
  if (max_block_frames < 16 || max_block_frames > 4096) return -8;
  sample_rate_ = sample_rate;
  max_block_ = max_block_frames;
  doc_ = make_default_project("Untitled Session", sample_rate, 24.0);
  if (!mixer_.prepare(sample_rate_, max_block_)) return -2;
  hardware_rate_.store(sample_rate_);
  created_ = true;
  rebuild_audio_state_locked();
  DWH_LOGI("engine created: %d Hz, %d frame blocks", sample_rate_, max_block_);
  return 0;
}

void Engine::destroy() {
  std::lock_guard<std::mutex> lock(mutex_);
  if (!created_) return;
  renderer_.cancel();
  renderer_.wait(2000);
  mixer_.transport_state.store(0);
  assets_.clear();
  asset_entries_.clear();
  published_timeline_.reset();
  retired_timeline_.reset();
  published_automation_.reset();
  retired_automation_.reset();
  undo_.clear();
  redo_.clear();
  created_ = false;
}

int Engine::reset() {
  std::lock_guard<std::mutex> lock(mutex_);
  if (!created_) return -7;
  renderer_.cancel();
  renderer_.wait(1000);
  doc_ = make_default_project("Untitled Session", sample_rate_, 24.0);
  assets_.clear();
  asset_entries_.clear();
  undo_.clear();
  redo_.clear();
  mixer_.transport_state.store(0, std::memory_order_release);
  mixer_.seek_target.store(0, std::memory_order_release);
  mixer_.loop_enabled.store(0, std::memory_order_release);
  mixer_.loop_start.store(0, std::memory_order_release);
  mixer_.loop_end.store(0, std::memory_order_release);
  rebuild_audio_state_locked();
  return 0;
}

// ---------------------------------------------------------------- document
int Engine::load_document(const std::string& json, std::string* error) {
  std::lock_guard<std::mutex> lock(mutex_);
  ProjectDocument parsed;
  const int rc = document_from_json(json, &parsed, error);
  if (rc != 0) return rc;
  if (parsed.settings.sample_rate != sample_rate_) {
    // The engine runs at a fixed rate chosen by the platform; adopt it rather
    // than silently resampling every decoding operation.
    parsed.settings.sample_rate = sample_rate_;
    for (auto& asset : parsed.assets) asset.sample_rate = sample_rate_;
  }
  doc_ = std::move(parsed);
  // Drop assets that no longer exist in the document, then decode what is
  // missing at the engine rate.
  reindex_assets();
  for (const auto& asset : doc_.assets) {
    if (assets_.find(asset.id) != assets_.end()) continue;
    if (asset.path.empty()) continue;
    std::error_code ec;
    if (!std::filesystem::exists(asset.path, ec)) continue;
    std::string decode_error;
    if (import_asset_locked(asset.path, asset.id, &decode_error) != 0) {
      DWH_LOGW("asset %s could not be decoded: %s", asset.id.c_str(), decode_error.c_str());
    }
  }
  undo_.clear();
  redo_.clear();
  rebuild_audio_state_locked();
  return 0;
}

int Engine::import_asset_locked(const std::string& path, const std::string& asset_id,
                               std::string* error) {
  auto audio = std::make_shared<AudioBuffer>();
  MediaInfo info;
  // Progress is per-import, so it starts clean. The cancel latch deliberately is
  // NOT cleared here: clearing it at the start would erase a cancel that arrived
  // before the queue got to this file, which is the one case the user most
  // expects to be honoured. It is cleared when the import finishes instead, so it
  // can never leak into the next file.
  import_progress_.reset();
  const int rc = decode_media(path, sample_rate_, audio.get(), &info, error, 0,
                              &import_cancel_, &import_progress_);
  if (rc == kDecodeCancelled) {
    if (error) *error = "import cancelled";
    return rc;
  }
  if (rc != 0) return rc;
  if (import_cancel_.cancelled()) {
    // The decode finished in the same breath as the cancel request. Refusing here
    // keeps the promise that a cancelled import leaves no asset behind, which is
    // cheaper than letting a stray asset appear after the user said stop.
    if (error) *error = "import cancelled";
    return kDecodeCancelled;
  }
  if (audio->frames() == 0) {
    if (error) *error = "decoded media contains no frames";
    return -5;
  }
  auto peaks = std::make_shared<PeakPyramid>();
  peaks->build(*audio);
  AssetEntry entry;
  entry.info = info;
  entry.audio = audio;
  entry.peaks = peaks;
  assets_[asset_id] = audio;
  asset_entries_[asset_id] = std::move(entry);
  return 0;
}

int Engine::import_asset(const std::string& path, const std::string& asset_id, std::string* error) {
  // Cleared on every exit path, success or failure, so a cancel is consumed by
  // exactly one import.
  struct CancelScope {
    DecodeCancel* flag;
    ~CancelScope() { flag->reset(); }
  } cancel_scope{&import_cancel_};

  std::lock_guard<std::mutex> lock(mutex_);
  if (path.empty() || asset_id.empty()) {
    if (error) *error = "import requires a path and an asset id";
    return -1;
  }
  const int rc = import_asset_locked(path, asset_id, error);
  if (rc != 0) return rc;
  // Importing also registers the media in the document, so an importer only has
  // to issue add_clip next. Re-importing an existing id refreshes its metadata.
  MediaAsset* existing = doc_.find_asset(asset_id);
  const MediaInfo& info = asset_entries_[asset_id].info;
  auto fill = [&](MediaAsset* asset) {
    asset->name = asset->name.empty() ? std::filesystem::path(path).filename().string()
                                      : asset->name;
    asset->path = path;
    asset->frames = info.frames;
    asset->sample_rate = info.sample_rate;
    asset->channels = info.channels;
    asset->bit_depth = info.bit_depth;
    asset->duration_sec = info.duration_sec;
    asset->codec = format_name(info.format);
    asset->peak_db = info.peak_db;
    asset->rms_db = info.rms_db;
    asset->missing = false;
    if (asset->checksum.empty()) asset->checksum = short_hash(path);
  };
  if (existing != nullptr) {
    fill(existing);
  } else {
    MediaAsset asset;
    asset.id = asset_id;
    fill(&asset);
    doc_.assets.push_back(std::move(asset));
  }
  rebuild_audio_state_locked();
  return rc;
}

int Engine::release_asset(const std::string& asset_id) {
  std::lock_guard<std::mutex> lock(mutex_);
  if (assets_.erase(asset_id) == 0) return -6;  // DWH_ERR_NOT_FOUND
  asset_entries_.erase(asset_id);
  rebuild_audio_state_locked();
  return 0;
}

bool Engine::has_asset(const std::string& asset_id) const {
  std::lock_guard<std::mutex> lock(mutex_);
  return assets_.find(asset_id) != assets_.end();
}

int Engine::asset_frames(const std::string& asset_id, int64_t* out_frames, int* out_channels,
                         int* out_sample_rate) const {
  std::lock_guard<std::mutex> lock(mutex_);
  auto it = asset_entries_.find(asset_id);
  if (it == asset_entries_.end()) return -6;
  if (out_frames) *out_frames = it->second.audio ? it->second.audio->frames() : 0;
  if (out_channels) *out_channels = it->second.audio ? it->second.audio->num_channels() : 0;
  if (out_sample_rate) *out_sample_rate = it->second.audio ? it->second.audio->sample_rate : 0;
  return 0;
}

int Engine::peaks_level_count(const std::string& asset_id) const {
  std::lock_guard<std::mutex> lock(mutex_);
  auto it = asset_entries_.find(asset_id);
  if (it == asset_entries_.end() || !it->second.peaks) return 0;
  return it->second.peaks->level_count();
}

int Engine::peaks_read(const std::string& asset_id, int level, int64_t first_bin, int bins,
                       float* out) const {
  std::lock_guard<std::mutex> lock(mutex_);
  auto it = asset_entries_.find(asset_id);
  if (it == asset_entries_.end() || !it->second.peaks) return -6;
  if (out == nullptr || bins <= 0 || first_bin < 0) return -1;
  return it->second.peaks->read(level, first_bin, bins, out);
}

void Engine::reindex_assets() {
  for (auto it = assets_.begin(); it != assets_.end();) {
    if (doc_.find_asset(it->first) == nullptr) {
      asset_entries_.erase(it->first);
      it = assets_.erase(it);
    } else {
      ++it;
    }
  }
}

int Engine::save_document(bool pretty, std::string* out) {
  std::lock_guard<std::mutex> lock(mutex_);
  if (out == nullptr) return -1;
  *out = document_to_json(doc_, pretty);
  return 0;
}

ProjectDocument Engine::document_copy() {
  std::lock_guard<std::mutex> lock(mutex_);
  return doc_;
}

// --------------------------------------------------------------- transport
int Engine::play() {
  std::lock_guard<std::mutex> lock(mutex_);
  if (!created_) return -7;
  mixer_.transport_state.store(1, std::memory_order_release);
  return 0;
}

int Engine::pause() {
  std::lock_guard<std::mutex> lock(mutex_);
  if (!created_) return -7;
  mixer_.transport_state.store(2, std::memory_order_release);
  return 0;
}

int Engine::seek(int64_t position) {
  std::lock_guard<std::mutex> lock(mutex_);
  if (!created_) return -7;
  const int64_t target = std::max<int64_t>(0, position);
  // Publish the position immediately *and* queue it for the render thread.
  //
  // The target alone is not enough: the transport snapshot reads
  // `mixer.position`, which only advanced inside the audio callback. A seek
  // while stopped therefore reported the old position — and if nothing was
  // playing, no block ever came to apply it. Anything that positions itself
  // against the playhead (zoom anchor, follow-scroll) then used a stale value.
  mixer_.position.store(target, std::memory_order_release);
  mixer_.seek_target.store(target, std::memory_order_release);
  return 0;
}

int Engine::set_loop(bool enabled, int64_t start, int64_t end) {
  std::lock_guard<std::mutex> lock(mutex_);
  if (enabled && end <= start) return -8;
  mixer_.loop_enabled.store(enabled ? 1 : 0, std::memory_order_release);
  mixer_.loop_start.store(start, std::memory_order_release);
  mixer_.loop_end.store(end, std::memory_order_release);
  doc_.settings.loop_enabled = enabled;
  doc_.settings.loop_start = start;
  doc_.settings.loop_end = end;
  return 0;
}

int Engine::transport_state() const {
  return mixer_.transport_state.load(std::memory_order_acquire);
}

int Engine::process_realtime(float* interleaved, int frames, int channels) {
  if (!created_) return -7;
  if (interleaved == nullptr || frames <= 0 || channels <= 0) return -1;
  if (interrupted_.load(std::memory_order_acquire) != 0) {
    std::memset(interleaved, 0,
                static_cast<size_t>(frames) * static_cast<size_t>(channels) * sizeof(float));
    return 0;
  }
  const int hw = hardware_rate_.load(std::memory_order_relaxed);
  mixer_.process(interleaved, frames, channels);

  // R-REC-03: input monitoring. The live input is mixed into the output here,
  // after the mixer and before the rate check, so what the performer hears is
  // the mix plus their own signal.
  //
  // Monitoring only applies while capture is actually running, and it is added
  // *after* the master meter, so it never inflates the mix level the user is
  // watching — a monitor that moved the master meter would make the meter lie
  // about the recording.
  if (capture_.monitor_enabled() && channels > 0) {
    constexpr int kScratchFrames = 2048;
    float scratch[kScratchFrames * 2];
    int done = 0;
    while (done < frames) {
      const int n = std::min(frames - done, kScratchFrames);
      capture_.read_monitor(scratch, n);
      for (int f = 0; f < n; ++f) {
        const float l = scratch[f * 2];
        const float r = scratch[f * 2 + 1];
        for (int c = 0; c < channels; ++c) {
          interleaved[static_cast<size_t>(done + f) * static_cast<size_t>(channels) +
                      static_cast<size_t>(c)] += (c & 1) ? r : l;
        }
      }
      done += n;
    }
  }
  if (hw != sample_rate_) {
    // A rate mismatch is a route change we cannot fix on the audio thread;
    // report it once and keep producing silence rather than pitching audio.
    static std::atomic<bool> warned{false};
    if (!warned.exchange(true)) {
      DWH_LOGW("hardware rate %d differs from project rate %d", hw, sample_rate_);
    }
    std::memset(interleaved, 0,
                static_cast<size_t>(frames) * static_cast<size_t>(channels) * sizeof(float));
  }
  return 0;
}

void Engine::session_interruption(bool began) {
  interrupted_.store(began ? 1 : 0, std::memory_order_release);
  if (began) {
    mixer_.transport_state.store(2, std::memory_order_release);  // pause on interruption
  }
}

void Engine::route_changed() {
  // Route changes invalidate prepared effect tails; reset state so no stale
  // reverb or delay content survives a device switch.
  std::lock_guard<std::mutex> lock(mutex_);
  mixer_.reset();
}

void Engine::set_hardware_sample_rate(int rate) {
  if (rate < 8000 || rate > 192000) return;
  hardware_rate_.store(rate, std::memory_order_release);
}

// ------------------------------------------------------------- edit + undo
void Engine::push_history_locked(const std::string& label) {
  if (group_open_) return;
  HistoryEntry entry;
  entry.state = doc_;
  entry.label = label;
  undo_.push_back(std::move(entry));
  if (undo_.size() > undo_limit_) undo_.pop_front();
  redo_.clear();
}

int Engine::apply_edit(const std::string& op_json, std::string* error) {
  std::lock_guard<std::mutex> lock(mutex_);
  if (!created_) return -7;
  // Snapshot first, then validate on a scratch copy: a rejected operation must
  // not leave an undo entry behind.
  ProjectDocument scratch = doc_;
  const int rc = dwh::apply_edit(&scratch, op_json, error);
  if (rc != 0) return rc;
  push_history_locked("edit");
  doc_ = std::move(scratch);
  if (doc_.settings.sample_rate != sample_rate_) doc_.settings.sample_rate = sample_rate_;
  rebuild_audio_state_locked();
  return 0;
}

int Engine::undo() {
  std::lock_guard<std::mutex> lock(mutex_);
  if (undo_.empty()) return -7;
  HistoryEntry entry = std::move(undo_.back());
  undo_.pop_back();
  HistoryEntry current;
  current.state = doc_;
  current.label = entry.label;
  redo_.push_back(std::move(current));
  doc_ = std::move(entry.state);
  rebuild_audio_state_locked();
  return 0;
}

int Engine::redo() {
  std::lock_guard<std::mutex> lock(mutex_);
  if (redo_.empty()) return -7;
  HistoryEntry entry = std::move(redo_.back());
  redo_.pop_back();
  HistoryEntry current;
  current.state = doc_;
  current.label = entry.label;
  undo_.push_back(std::move(current));
  doc_ = std::move(entry.state);
  rebuild_audio_state_locked();
  return 0;
}

bool Engine::can_undo() const {
  std::lock_guard<std::mutex> lock(mutex_);
  return !undo_.empty();
}

bool Engine::can_redo() const {
  std::lock_guard<std::mutex> lock(mutex_);
  return !redo_.empty();
}

void Engine::undo_begin_group(const std::string& label) {
  std::lock_guard<std::mutex> lock(mutex_);
  if (group_open_) return;
  push_history_locked(label);
  group_open_ = true;
  group_label_ = label;
}

void Engine::undo_end_group() {
  std::lock_guard<std::mutex> lock(mutex_);
  group_open_ = false;
  group_label_.clear();
}

void Engine::undo_clear() {
  std::lock_guard<std::mutex> lock(mutex_);
  undo_.clear();
  redo_.clear();
}

size_t Engine::undo_depth() const {
  std::lock_guard<std::mutex> lock(mutex_);
  return undo_.size();
}

// ------------------------------------------------------------------ render
int Engine::render_start(const RenderOptions& options) {
  std::lock_guard<std::mutex> lock(mutex_);
  if (!created_) return -7;
  return renderer_.start(doc_, assets_, options, max_block_);
}

int Engine::render_cancel() {
  renderer_.cancel();
  return 0;
}

int Engine::render_wait(int timeout_ms) { return renderer_.wait(timeout_ms); }

void Engine::rebuild_audio_state_locked() {
  // Publish the new schedule, then keep the previous object alive in `retired_`
  // so the audio thread can never be holding the last reference when it swaps.
  auto timeline = std::make_shared<const Timeline>(build_timeline(doc_, assets_));
  retired_timeline_ = published_timeline_;
  published_timeline_ = timeline;
  mixer_.publish_timeline(published_timeline_);

  auto automation = std::make_shared<const AutomationSet>(build_automation(doc_));
  retired_automation_ = published_automation_;
  published_automation_ = automation;
  mixer_.publish_automation(published_automation_);

  const int ntracks = std::min(static_cast<int>(doc_.tracks.size()), kMaxStrips);
  mixer_.set_active_tracks(ntracks);
  for (int t = 0; t < ntracks; ++t) {
    const Track& track = doc_.tracks[static_cast<size_t>(t)];
    Strip* strip = mixer_.track_strip(t);
    if (!strip) continue;
    strip->gain_db.store(track.gain_pan.gain_db, std::memory_order_relaxed);
    strip->pan.store(track.gain_pan.pan, std::memory_order_relaxed);
    strip->mute.store(track.gain_pan.mute ? 1 : 0, std::memory_order_relaxed);
    strip->solo.store(track.solo ? 1 : 0, std::memory_order_relaxed);
    strip->law.store(static_cast<int>(track.gain_pan.law), std::memory_order_relaxed);
    strip->polarity.store(track.gain_pan.polarity_invert ? 1 : 0, std::memory_order_relaxed);
    strip->configure(build_effect_specs(track.effects));
  }

  std::vector<const Bus*> aux;
  const Bus* master_doc = nullptr;
  for (const auto& bus : doc_.buses) {
    if (bus.is_master) {
      master_doc = &bus;
    } else {
      aux.push_back(&bus);
    }
  }
  const int nbuses = std::min(static_cast<int>(aux.size()), kMaxBuses);
  mixer_.set_active_buses(nbuses);
  for (int b = 0; b < nbuses; ++b) {
    const Bus& bus = *aux[static_cast<size_t>(b)];
    Strip* strip = mixer_.bus_strip(b);
    if (!strip) continue;
    strip->gain_db.store(bus.gain_pan.gain_db, std::memory_order_relaxed);
    strip->pan.store(bus.gain_pan.pan, std::memory_order_relaxed);
    strip->mute.store(bus.gain_pan.mute ? 1 : 0, std::memory_order_relaxed);
    strip->law.store(static_cast<int>(bus.gain_pan.law), std::memory_order_relaxed);
    strip->configure(build_effect_specs(bus.effects));
  }
  Strip* master = mixer_.master_strip();
  if (master_doc) {
    master->gain_db.store(master_doc->gain_pan.gain_db, std::memory_order_relaxed);
    master->pan.store(master_doc->gain_pan.pan, std::memory_order_relaxed);
    master->mute.store(master_doc->gain_pan.mute ? 1 : 0, std::memory_order_relaxed);
    master->configure(build_effect_specs(master_doc->effects));
  } else {
    master->configure({});
  }
}

// ------------------------------------------------------------------ errors
std::string Engine::last_error() const {
  std::lock_guard<std::mutex> lock(error_mutex_);
  return last_error_;
}

void Engine::set_last_error(const std::string& message) {
  std::lock_guard<std::mutex> lock(error_mutex_);
  last_error_ = message;
}

}  // namespace dwh
