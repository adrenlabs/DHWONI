// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// C ABI surface (version 1). Nothing in this file may throw across the boundary:
// every entry point is wrapped in a try/catch that converts an exception into
// DWH_ERR_OUT_OF_MEMORY or DWH_ERR_IO and records the message for
// dwh_last_error()/dwh_render_last_error().
#include "dhwoni/dhwoni.h"

#include <cmath>
#include <cstdlib>
#include <cstring>
#include <string>

#include "core/log.h"
#include "engine.h"
#include "media/audio_decoder.h"
#include "timeline/project_json.h"

using dwh::Engine;
using dwh::RenderOptions;
using dwh::RenderState;
using dwh::WavFormat;

struct dwh_engine {
  Engine impl;
};

namespace {

thread_local std::string g_thread_error;

void set_error(const std::string& message) {
  g_thread_error = message;
  DWH_LOGW("%s", message.c_str());
}

Engine* unwrap(dwh_engine* engine) {
  if (engine == nullptr) {
    set_error("null engine handle");
    return nullptr;
  }
  return &engine->impl;
}

char* dup_string(const std::string& text) {
  char* out = static_cast<char*>(std::malloc(text.size() + 1));
  if (out == nullptr) return nullptr;
  std::memcpy(out, text.c_str(), text.size() + 1);
  return out;
}

WavFormat to_wav_format(int32_t code) {
  switch (code) {
    case DWH_SAMPLE_FORMAT_PCM16: return WavFormat::kPcm16;
    case DWH_SAMPLE_FORMAT_PCM32: return WavFormat::kPcm32;
    case DWH_SAMPLE_FORMAT_FLOAT32: return WavFormat::kFloat32;
    case DWH_SAMPLE_FORMAT_PCM24:
    default: return WavFormat::kPcm24;
  }
}

}  // namespace

// `dwh_label` (not `what`) because a macro parameter named `what` would also
// rewrite the member call `e.what()` inside the handler.
#define DWH_GUARD(dwh_label, expr)                            \
  try {                                                       \
    return (expr);                                            \
  } catch (const std::bad_alloc&) {                           \
    set_error(std::string(dwh_label) + ": out of memory");     \
    return DWH_ERR_OUT_OF_MEMORY;                             \
  } catch (const std::exception& e) {                         \
    set_error(std::string(dwh_label) + ": " + e.what());      \
    return DWH_ERR_IO;                                        \
  }

#define DWH_GUARD_VOID(dwh_label, ...)                        \
  try {                                                       \
    __VA_ARGS__;                                              \
    return;                                                   \
  } catch (const std::bad_alloc&) {                           \
    set_error(std::string(dwh_label) + ": out of memory");     \
    return;                                                   \
  } catch (const std::exception& e) {                         \
    set_error(std::string(dwh_label) + ": " + e.what());      \
    return;                                                   \
  }

extern "C" {

// ------------------------------------------------------------------- global
const char* dwh_version_string(void) {
  static const char kVersion[] = "1.0.0";
  return kVersion;
}

int32_t dwh_abi_version(void) { return DWH_ABI_VERSION; }

uint32_t dwh_capabilities(void) {
  // AAC is not advertised: v1.0.0 cannot decode it natively.
  return DWH_CAP_WAV | DWH_CAP_AIFF | DWH_CAP_FLAC | DWH_CAP_MP3 | DWH_CAP_REALTIME |
         DWH_CAP_RENDER | DWH_CAP_AUTOMATION | DWH_CAP_PEAKS;
}

const char* dwh_last_error(void) { return g_thread_error.c_str(); }

void dwh_string_free(char* s) { std::free(s); }

void dwh_set_log_level(int32_t level) {
  // Map the ABI's 0..3 scale onto the engine's internal levels.
  int mapped = static_cast<int>(dwh::LogLevel::kWarn);
  switch (level) {
    case 0: mapped = static_cast<int>(dwh::LogLevel::kError); break;
    case 1: mapped = static_cast<int>(dwh::LogLevel::kWarn); break;
    case 2: mapped = static_cast<int>(dwh::LogLevel::kInfo); break;
    case 3: mapped = static_cast<int>(dwh::LogLevel::kDebug); break;
    default: mapped = static_cast<int>(dwh::LogLevel::kWarn); break;
  }
  dwh::set_log_level(mapped);
}

// ------------------------------------------------------------------- engine
DWH_API int32_t dwh_engine_create(int32_t sample_rate, int32_t max_block_frames, dwh_engine** out_engine) {
  DWH_GUARD("engine_create", [&]() -> int32_t {
    if (out_engine == nullptr) {
      set_error("engine_create requires an output handle");
      return DWH_ERR_INVALID_ARGUMENT;
    }
    *out_engine = nullptr;
    auto* engine = new dwh_engine();
    const int rc = engine->impl.create(sample_rate, max_block_frames);
    if (rc != 0) {
      set_error("engine_create: unsupported sample rate or block size");
      delete engine;
      return rc;
    }
    *out_engine = engine;
    return DWH_OK;
  }());
}

void dwh_engine_destroy(dwh_engine* engine) {
  if (engine == nullptr) return;
  DWH_GUARD_VOID("engine_destroy", engine->impl.destroy(); delete engine);
}

int32_t dwh_engine_reset(dwh_engine* engine) {
  DWH_GUARD("engine_reset", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    return impl ? impl->reset() : DWH_ERR_INVALID_ARGUMENT;
  }());
}

// ------------------------------------------------------------------ project
int32_t dwh_project_load_json(dwh_engine* engine, const char* json, size_t len) {
  DWH_GUARD("project_load_json", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    if (impl == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    if (json == nullptr) {
      set_error("project_load_json requires JSON text");
      return DWH_ERR_INVALID_ARGUMENT;
    }
    std::string error;
    const int rc = impl->load_document(std::string(json, len), &error);
    if (rc != 0) set_error(error.empty() ? "project load failed" : error);
    return rc;
  }());
}

int32_t dwh_project_save_json(dwh_engine* engine, char** out_json) {
  DWH_GUARD("project_save_json", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    if (impl == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    if (out_json == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    *out_json = nullptr;
    std::string json;
    const int rc = impl->save_document(false, &json);
    if (rc != 0) return rc;
    *out_json = dup_string(json);
    return *out_json ? DWH_OK : DWH_ERR_OUT_OF_MEMORY;
  }());
}

int32_t dwh_project_save_json_pretty(dwh_engine* engine, char** out_json) {
  DWH_GUARD("project_save_json_pretty", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    if (impl == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    if (out_json == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    *out_json = nullptr;
    std::string json;
    const int rc = impl->save_document(true, &json);
    if (rc != 0) return rc;
    *out_json = dup_string(json);
    return *out_json ? DWH_OK : DWH_ERR_OUT_OF_MEMORY;
  }());
}

int32_t dwh_project_format_version(void) { return dwh::kProjectFormatVersion; }

// -------------------------------------------------------------------- media
int32_t dwh_media_probe(const char* path, dwh_media_info* out_info) {
  DWH_GUARD("media_probe", [&]() -> int32_t {
    if (path == nullptr || out_info == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    dwh::MediaInfo info;
    std::string error;
    const int rc = dwh::probe_media(path, &info, &error);
    if (rc != 0) {
      set_error(error.empty() ? "probe failed" : error);
      return rc;
    }
    std::memset(out_info, 0, sizeof(*out_info));
    out_info->sample_rate = info.sample_rate;
    out_info->channels = info.channels;
    out_info->frames = info.frames;
    out_info->bit_depth = info.bit_depth;
    out_info->format = static_cast<int32_t>(info.format);
    out_info->duration_sec = info.duration_sec;
    out_info->peak_level_ok = info.peak_valid ? 1 : 0;
    out_info->peak_db = info.peak_db;
    out_info->rms_db = info.rms_db;
    return DWH_OK;
  }());
}

int32_t dwh_media_import(dwh_engine* engine, const char* path, const char* asset_id) {
  DWH_GUARD("media_import", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    if (impl == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    if (path == nullptr || asset_id == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    std::string error;
    const int rc = impl->import_asset(path, asset_id, &error);
    if (rc != 0) set_error(error.empty() ? "import failed" : error);
    return rc;
  }());
}

int32_t dwh_media_cancel_import(dwh_engine* engine) {
  DWH_GUARD("media_cancel_import", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    if (impl == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    impl->cancel_import();
    return DWH_OK;
  }());
}

int32_t dwh_media_import_progress(dwh_engine* engine, int64_t* done, int64_t* total,
                                  int32_t* phase) {
  DWH_GUARD("media_import_progress", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    if (impl == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    int ph = 0;
    impl->import_progress(done, total, &ph);
    if (phase != nullptr) *phase = ph;
    return DWH_OK;
  }());
}

int32_t dwh_media_release(dwh_engine* engine, const char* asset_id) {
  DWH_GUARD("media_release", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    if (impl == nullptr || asset_id == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    return impl->release_asset(asset_id);
  }());
}

int32_t dwh_media_has_asset(dwh_engine* engine, const char* asset_id) {
  DWH_GUARD("media_has_asset", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    if (impl == nullptr || asset_id == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    return impl->has_asset(asset_id) ? 1 : 0;
  }());
}

// ---------------------------------------------------------------- transport
int32_t dwh_transport_play(dwh_engine* engine) {
  DWH_GUARD("transport_play", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    return impl ? impl->play() : DWH_ERR_INVALID_ARGUMENT;
  }());
}

int32_t dwh_transport_pause(dwh_engine* engine) {
  DWH_GUARD("transport_pause", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    return impl ? impl->pause() : DWH_ERR_INVALID_ARGUMENT;
  }());
}

int32_t dwh_transport_seek(dwh_engine* engine, int64_t position_samples) {
  DWH_GUARD("transport_seek", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    return impl ? impl->seek(position_samples) : DWH_ERR_INVALID_ARGUMENT;
  }());
}

int32_t dwh_transport_seek_seconds(dwh_engine* engine, double seconds) {
  DWH_GUARD("transport_seek_seconds", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    if (impl == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    if (!std::isfinite(seconds) || seconds < 0.0) return DWH_ERR_RANGE;
    return impl->seek(static_cast<int64_t>(std::llround(seconds * impl->sample_rate())));
  }());
}

int32_t dwh_transport_set_loop(dwh_engine* engine, int32_t enabled, int64_t start_samples,
                              int64_t end_samples) {
  DWH_GUARD("transport_set_loop", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    if (impl == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    return impl->set_loop(enabled != 0, start_samples, end_samples);
  }());
}

int32_t dwh_transport_get_state(dwh_engine* engine) {
  DWH_GUARD("transport_get_state", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    return impl ? impl->transport_state() : DWH_ERR_INVALID_ARGUMENT;
  }());
}

int32_t dwh_transport_snapshot_get(dwh_engine* engine, dwh_transport_snapshot* out) {
  DWH_GUARD("transport_snapshot_get", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    if (impl == nullptr || out == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    const dwh::Mixer& mixer = impl->mixer();
    const int64_t pos = mixer.position.load(std::memory_order_relaxed);
    std::memset(out, 0, sizeof(*out));
    out->position_samples = pos;
    out->position_seconds = static_cast<double>(pos) / impl->sample_rate();
    out->state = impl->transport_state();
    out->loop_enabled = mixer.loop_enabled.load(std::memory_order_relaxed);
    out->loop_start = mixer.loop_start.load(std::memory_order_relaxed);
    out->loop_end = mixer.loop_end.load(std::memory_order_relaxed);
    out->sample_rate = impl->sample_rate();
    out->frames_since_start = mixer.frames_processed.load(std::memory_order_relaxed);
    const int callbacks = mixer.callback_count.load(std::memory_order_relaxed);
    out->underruns = mixer.underruns.load(std::memory_order_relaxed);
    out->cpu_load = callbacks > 0 ? static_cast<double>(out->underruns) / callbacks : 0.0;
    return DWH_OK;
  }());
}

int32_t dwh_session_interruption(dwh_engine* engine, int32_t began) {
  DWH_GUARD("session_interruption", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    if (impl == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    impl->session_interruption(began != 0);
    return DWH_OK;
  }());
}

int32_t dwh_session_route_changed(dwh_engine* engine) {
  DWH_GUARD("session_route_changed", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    if (impl == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    impl->route_changed();
    return DWH_OK;
  }());
}

int32_t dwh_set_hardware_sample_rate(dwh_engine* engine, int32_t hardware_rate) {
  DWH_GUARD("set_hardware_sample_rate", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    if (impl == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    if (hardware_rate < 8000 || hardware_rate > 192000) return DWH_ERR_RANGE;
    impl->set_hardware_sample_rate(hardware_rate);
    return DWH_OK;
  }());
}

int32_t dwh_process_realtime(dwh_engine* engine, float* interleaved_output, int32_t frames,
                            int32_t channels) {
  // Deliberately no guard: this is the audio callback path and must not touch
  // exceptions, allocations or locks. All validation is a pointer/range check.
  if (engine == nullptr) return DWH_ERR_INVALID_ARGUMENT;
  return engine->impl.process_realtime(interleaved_output, frames, channels);
}

int32_t dwh_capture_start(dwh_engine* engine, const char* path, int32_t sample_rate,
                          int32_t channels, int32_t sample_format) {
  DWH_GUARD("capture_start", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    if (impl == nullptr || path == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    if (sample_rate <= 0 || channels <= 0 || channels > 8) return DWH_ERR_INVALID_ARGUMENT;
    const auto format = static_cast<dwh::WavFormat>(
        sample_format < 0 || sample_format > 3 ? 1 : sample_format);
    std::string error;
    if (!impl->capture().start(path, sample_rate, channels, format, &error)) {
      set_error(error);
      return DWH_ERR_IO;
    }
    return DWH_OK;
  }());
}

int32_t dwh_capture_push(dwh_engine* engine, const float* interleaved, int32_t frames) {
  // Deliberately not DWH_GUARD'd: this runs on the record thread and must not
  // take a lock, format a string or touch thread-local error state.
  Engine* impl = unwrap(engine);
  if (impl == nullptr || interleaved == nullptr || frames <= 0) return DWH_ERR_INVALID_ARGUMENT;
  impl->capture().push(interleaved, frames);
  return DWH_OK;
}

int32_t dwh_capture_pump(dwh_engine* engine) {
  DWH_GUARD("capture_pump", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    if (impl == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    return static_cast<int32_t>(impl->capture().pump());
  }());
}

int32_t dwh_capture_stop(dwh_engine* engine) {
  DWH_GUARD("capture_stop", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    if (impl == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    std::string error;
    if (!impl->capture().stop(&error)) {
      set_error(error);
      return DWH_ERR_IO;
    }
    return DWH_OK;
  }());
}

int32_t dwh_monitor_set(dwh_engine* engine, int32_t enabled) {
  DWH_GUARD("monitor_set", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    if (impl == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    impl->capture().set_monitor_enabled(enabled != 0);
    return DWH_OK;
  }());
}

int32_t dwh_monitor_set_offset(dwh_engine* engine, int32_t frames) {
  DWH_GUARD("monitor_set_offset", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    if (impl == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    // Clamp rather than refuse: a wrong compensation is audible, a refused one
    // leaves the caller with no way to express its intent.
    int clamped = frames < 0 ? 0 : (frames > 48000 ? 48000 : frames);
    impl->capture().set_monitor_offset(clamped);
    return DWH_OK;
  }());
}

int32_t dwh_monitor_fill(dwh_engine* engine) {
  DWH_GUARD("monitor_fill", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    if (impl == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    return impl->capture().monitor_fill();
  }());
}

int32_t dwh_capture_abort(dwh_engine* engine) {
  DWH_GUARD("capture_abort", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    if (impl == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    impl->capture().abort();
    return DWH_OK;
  }());
}

int32_t dwh_capture_state_get(dwh_engine* engine, dwh_capture_state* out) {
  DWH_GUARD("capture_state_get", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    if (impl == nullptr || out == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    const dwh::AudioCapture& cap = impl->capture();
    out->state = static_cast<int32_t>(cap.state());
    out->sample_rate = cap.sample_rate();
    out->channels = cap.channels();
    out->frames_captured = cap.frames_captured();
    out->overruns = cap.overruns();
    out->peak_db = cap.peak_db();
    return DWH_OK;
  }());
}

int32_t dwh_meter_reset(dwh_engine* engine) {
  DWH_GUARD("meter_reset", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    if (impl == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    impl->mixer_mutable().reset_meters();
    return DWH_OK;
  }());
}

int32_t dwh_meter_snapshot_get(dwh_engine* engine, dwh_meter_snapshot* out) {
  DWH_GUARD("meter_snapshot_get", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    if (impl == nullptr || out == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    const dwh::Mixer& mixer = impl->mixer();
    std::memset(out, 0, sizeof(*out));
    out->master_peak_db = mixer.master_meter.peak_db.load(std::memory_order_relaxed);
    out->master_rms_db = mixer.master_meter.rms_db.load(std::memory_order_relaxed);
    out->master_clipping = mixer.master_meter.clipping.load(std::memory_order_relaxed);
    out->master_lufs_short = mixer.loudness()->short_term_lufs();
    out->master_peak_hold_db =
        mixer.master_meter.peak_hold_db.load(std::memory_order_relaxed);
    const int tracks = mixer.active_tracks.load(std::memory_order_relaxed);
    out->track_count = tracks;
    for (int i = 0; i < tracks && i < DWH_MAX_CHANNELS; ++i) {
      const dwh::StripMeter* meter = mixer.track_meter(i);
      if (meter == nullptr) continue;
      out->tracks[i].peak_db = meter->peak_db.load(std::memory_order_relaxed);
      out->tracks[i].rms_db = meter->rms_db.load(std::memory_order_relaxed);
      out->tracks[i].clipping = meter->clipping.load(std::memory_order_relaxed);
      out->tracks[i].peak_hold_db =
          meter->peak_hold_db.load(std::memory_order_relaxed);
    }
    return DWH_OK;
  }());
}

// -------------------------------------------------------------------- peaks
int32_t dwh_peaks_level_count(dwh_engine* engine, const char* asset_id) {
  DWH_GUARD("peaks_level_count", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    if (impl == nullptr || asset_id == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    return impl->peaks_level_count(asset_id);
  }());
}

int32_t dwh_peaks_read(dwh_engine* engine, const char* asset_id, int32_t level, int64_t first_bin,
                       int32_t bins, float* out) {
  DWH_GUARD("peaks_read", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    if (impl == nullptr || asset_id == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    return impl->peaks_read(asset_id, level, first_bin, bins, out);
  }());
}

int32_t dwh_asset_frame_count(dwh_engine* engine, const char* asset_id, int64_t* out_frames,
                             int32_t* out_channels, int32_t* out_sample_rate) {
  DWH_GUARD("asset_frame_count", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    if (impl == nullptr || asset_id == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    int64_t frames = 0;
    int channels = 0;
    int rate = 0;
    const int rc = impl->asset_frames(asset_id, &frames, &channels, &rate);
    if (rc != 0) return rc;
    if (out_frames) *out_frames = frames;
    if (out_channels) *out_channels = channels;
    if (out_sample_rate) *out_sample_rate = rate;
    return DWH_OK;
  }());
}

// --------------------------------------------------------------------- undo
int32_t dwh_edit_apply(dwh_engine* engine, const char* json, size_t len) {
  DWH_GUARD("edit_apply", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    if (impl == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    if (json == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    std::string error;
    const int rc = impl->apply_edit(std::string(json, len), &error);
    if (rc != 0 && !error.empty()) set_error(error);
    return rc;
  }());
}

int32_t dwh_undo(dwh_engine* engine) {
  DWH_GUARD("undo", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    return impl ? impl->undo() : DWH_ERR_INVALID_ARGUMENT;
  }());
}

int32_t dwh_redo(dwh_engine* engine) {
  DWH_GUARD("redo", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    return impl ? impl->redo() : DWH_ERR_INVALID_ARGUMENT;
  }());
}

int32_t dwh_can_undo(dwh_engine* engine) {
  DWH_GUARD("can_undo", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    return impl && impl->can_undo() ? 1 : 0;
  }());
}

int32_t dwh_can_redo(dwh_engine* engine) {
  DWH_GUARD("can_redo", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    return impl && impl->can_redo() ? 1 : 0;
  }());
}

int32_t dwh_undo_begin_group(dwh_engine* engine, const char* label) {
  DWH_GUARD("undo_begin_group", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    if (impl == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    impl->undo_begin_group(label != nullptr ? label : "group");
    return DWH_OK;
  }());
}

int32_t dwh_undo_end_group(dwh_engine* engine) {
  DWH_GUARD("undo_end_group", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    if (impl == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    impl->undo_end_group();
    return DWH_OK;
  }());
}

int32_t dwh_undo_clear(dwh_engine* engine) {
  DWH_GUARD("undo_clear", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    if (impl == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    impl->undo_clear();
    return DWH_OK;
  }());
}

// ------------------------------------------------------------------- render
int32_t dwh_render_start(dwh_engine* engine, const dwh_render_options* opts) {
  DWH_GUARD("render_start", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    if (impl == nullptr || opts == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    if (opts->output_path == nullptr) {
      set_error("render_start requires an output path");
      return DWH_ERR_INVALID_ARGUMENT;
    }
    RenderOptions options;
    options.output_path = opts->output_path;
    options.start_sample = opts->start_sample > 0 ? opts->start_sample : 0;
    // The ABI carries the range as int32 samples with 0 meaning "unset"; map a
    // negative or zero end onto "to the end of the timeline".
    options.end_sample = opts->end_sample > opts->start_sample ? opts->end_sample : -1;
    options.sample_rate = opts->sample_rate > 0 ? opts->sample_rate : impl->sample_rate();
    options.format = to_wav_format(opts->sample_format);
    options.channels = opts->channels > 0 ? opts->channels : 2;
    options.include_automation = opts->include_automation != 0;
    options.normalize_peak = opts->normalize_to_peak != 0;
    options.dither = opts->dither != 0;
    const int rc = impl->render_start(options);
    if (rc != 0) set_error(impl->render_last_error().empty() ? "render_start failed"
                                                            : impl->render_last_error());
    return rc;
  }());
}

int32_t dwh_render_progress_get(dwh_engine* engine, dwh_render_progress* out) {
  DWH_GUARD("render_progress_get", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    if (impl == nullptr || out == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    std::memset(out, 0, sizeof(*out));
    switch (impl->render_state()) {
      case RenderState::kIdle: out->state = DWH_RENDER_IDLE; break;
      case RenderState::kRunning: out->state = DWH_RENDER_RUNNING; break;
      case RenderState::kDone: out->state = DWH_RENDER_DONE; break;
      case RenderState::kCancelled: out->state = DWH_RENDER_CANCELLED; break;
      case RenderState::kFailed: out->state = DWH_RENDER_FAILED; break;
    }
    out->fraction = impl->render_fraction();
    out->frames_written = impl->render_frames_written();
    out->frames_total = impl->render_frames_total();
    return DWH_OK;
  }());
}

int32_t dwh_render_cancel(dwh_engine* engine) {
  DWH_GUARD("render_cancel", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    if (impl == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    return impl->render_cancel();
  }());
}

int32_t dwh_render_wait(dwh_engine* engine, int32_t timeout_ms) {
  DWH_GUARD("render_wait", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    if (impl == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    return impl->render_wait(timeout_ms);
  }());
}

const char* dwh_render_last_error(dwh_engine* engine) {
  if (engine == nullptr) return "";
  static thread_local std::string message;
  try {
    message = engine->impl.render_last_error();
  } catch (...) {
    message = "render error unavailable";
  }
  return message.c_str();
}

// -------------------------------------------------------------------- stats
int32_t dwh_stats_get(dwh_engine* engine, dwh_engine_stats* out) {
  DWH_GUARD("stats_get", [&]() -> int32_t {
    Engine* impl = unwrap(engine);
    if (impl == nullptr || out == nullptr) return DWH_ERR_INVALID_ARGUMENT;
    const dwh::Mixer& mixer = impl->mixer();
    std::memset(out, 0, sizeof(*out));
    out->frames_processed = mixer.frames_processed.load(std::memory_order_relaxed);
    out->callback_count = mixer.callback_count.load(std::memory_order_relaxed);
    out->underrun_count = mixer.underruns.load(std::memory_order_relaxed);
    out->peak_block_frames = impl->max_block();
    const int callbacks = out->callback_count;
    out->cpu_load = callbacks > 0
                        ? static_cast<double>(out->underrun_count) / static_cast<double>(callbacks)
                        : 0.0;
    out->render_rate = 0.0;
    out->worker_threads = 1;
    out->memory_bytes = 0;
    return DWH_OK;
  }());
}

}  // extern "C"
