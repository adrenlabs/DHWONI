// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Engine: the message-thread facade that owns the document, the asset cache,
// the undo history, the live mixer and the renderer. Every public method is
// safe to call from the platform thread; the audio callback only ever touches
// the Mixer through dwh_process_realtime().
//
// Threading contract:
//   * One producer (the UI/platform thread) calls Engine methods.
//   * The audio thread calls process_realtime()/render_block() only.
//   * The render thread owns a private Mixer; it only reads a copy of the
//     document and immutable asset buffers.
#pragma once

#include <atomic>
#include <cstdint>
#include <deque>
#include <map>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

#include "media/audio_decoder.h"
#include "media/peaks.h"
#include "audio/audio_capture.h"
#include "render/mixer.h"
#include "render/renderer.h"
#include "timeline/project.h"

namespace dwh {

/// A decoded asset plus its waveform pyramid.
struct AssetEntry {
  std::shared_ptr<const AudioBuffer> audio;
  std::shared_ptr<const PeakPyramid> peaks;
  MediaInfo info;
};

class Engine {
 public:
  Engine() = default;
  ~Engine();
  Engine(const Engine&) = delete;
  Engine& operator=(const Engine&) = delete;

  int create(int sample_rate, int max_block_frames);
  void destroy();
  /// Reset the session to a fresh default project. Asset cache is kept (media
  /// decoding is expensive and the UI re-imports only what it needs).
  int reset();

  // ---- document -----------------------------------------------------------
  int load_document(const std::string& json, std::string* error);
  int save_document(bool pretty, std::string* out);
  const ProjectDocument& document() const { return doc_; }
  ProjectDocument document_copy();

  // ---- media --------------------------------------------------------------
  int import_asset(const std::string& path, const std::string& asset_id, std::string* error);
  /// Request cancellation of an in-flight import. Safe to call from another
  /// thread while import_asset is running, and deliberately does *not* take
  /// mutex_: an import holds that mutex for its whole duration, so a cancel that
  /// waited for it would only ever arrive after the work it meant to stop.
  void cancel_import() { import_cancel_.cancel(); }
  /// Frames read so far / expected, plus the decode phase (0 read, 1 resample,
  /// 2 measure). Reads atomics only, so it is safe during an import.
  void import_progress(int64_t* done, int64_t* total, int* phase) const {
    if (done != nullptr) *done = import_progress_.frames_done.load(std::memory_order_acquire);
    if (total != nullptr) *total = import_progress_.frames_total.load(std::memory_order_acquire);
    if (phase != nullptr) *phase = import_progress_.phase.load(std::memory_order_acquire);
  }
  int release_asset(const std::string& asset_id);
  bool has_asset(const std::string& asset_id) const;
  int asset_frames(const std::string& asset_id, int64_t* out_frames, int* out_channels,
                   int* out_sample_rate) const;
  int peaks_level_count(const std::string& asset_id) const;
  int peaks_read(const std::string& asset_id, int level, int64_t first_bin, int bins, float* out) const;

  // ---- transport ----------------------------------------------------------
  int play();
  int pause();
  int seek(int64_t position);
  int set_loop(bool enabled, int64_t start, int64_t end);
  int transport_state() const;
  int process_realtime(float* interleaved, int frames, int channels);
  /// Direct read access for the C ABI layer (snapshots, meters, stats).
  const Mixer& mixer() const { return mixer_; }
  Mixer& mixer_mutable() { return mixer_; }
  void session_interruption(bool began);
  void route_changed();
  void set_hardware_sample_rate(int rate);

  // ---- editing + undo -----------------------------------------------------
  int apply_edit(const std::string& op_json, std::string* error);
  int undo();
  int redo();
  bool can_undo() const;
  bool can_redo() const;
  void undo_begin_group(const std::string& label);
  void undo_end_group();
  void undo_clear();
  size_t undo_depth() const;

  // ---- capture ------------------------------------------------------------
  AudioCapture& capture() { return capture_; }
  const AudioCapture& capture() const { return capture_; }

  // ---- rendering ----------------------------------------------------------
  int render_start(const RenderOptions& options);
  int render_cancel();
  int render_wait(int timeout_ms);
  RenderState render_state() const { return renderer_.state(); }
  double render_fraction() const { return renderer_.fraction(); }
  int64_t render_frames_written() const { return renderer_.frames_written(); }
  int64_t render_frames_total() const { return renderer_.frames_total(); }
  std::string render_last_error() { return renderer_.last_error(); }

  int sample_rate() const { return sample_rate_; }
  int max_block() const { return max_block_; }
  const AssetMap& asset_map() const { return assets_; }

  std::string last_error() const;
  void set_last_error(const std::string& message);

 private:
  struct HistoryEntry {
    ProjectDocument state;
    std::string label;
  };

  int import_asset_locked(const std::string& path, const std::string& asset_id, std::string* error);
  void rebuild_audio_state_locked();
  /// Record the current document for undo. Caller must hold mutex_.
  void push_history_locked(const std::string& label);
  void reindex_assets();
  int asset_index(const std::string& asset_id) const;

  int sample_rate_ = 48000;
  int max_block_ = 512;
  bool created_ = false;

  mutable std::mutex mutex_;  // guards doc_, assets_, history_
  ProjectDocument doc_;
  AssetMap assets_;
  std::map<std::string, AssetEntry> asset_entries_;

  // Import cancellation state lives outside mutex_ on purpose (see cancel_import).
  DecodeCancel import_cancel_;
  mutable DecodeProgress import_progress_;

  // Publish slots: the previous object stays alive here so the audio thread can
  // never drop the last reference.
  std::shared_ptr<const Timeline> published_timeline_;
  std::shared_ptr<const Timeline> retired_timeline_;
  std::shared_ptr<const AutomationSet> published_automation_;
  std::shared_ptr<const AutomationSet> retired_automation_;

  std::deque<HistoryEntry> undo_;
  std::deque<HistoryEntry> redo_;
  bool group_open_ = false;
  std::string group_label_;
  size_t undo_limit_ = 128;

  Mixer mixer_;
  AudioCapture capture_;
  Renderer renderer_;
  std::string last_error_;
  mutable std::mutex error_mutex_;
  std::atomic<int> hardware_rate_{48000};
  std::atomic<int> interrupted_{0};
};

}  // namespace dwh
