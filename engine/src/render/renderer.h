// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Offline (faster than realtime) render worker. Renders on a private mixer
// instance so an export can never disturb live playback, and so a cancelled
// export leaves no partial file (WavWriter writes to `path.part` and renames).
#pragma once

#include <atomic>
#include <cstdint>
#include <map>
#include <memory>
#include <mutex>
#include <string>
#include <thread>

#include "media/wav_io.h"
#include "render/mixer.h"
#include "timeline/project.h"

namespace dwh {

enum class RenderState : int { kIdle = 0, kRunning = 1, kDone = 2, kCancelled = 3, kFailed = 4 };

struct RenderOptions {
  std::string output_path;
  int64_t start_sample = 0;
  int64_t end_sample = -1;  // -1 renders to the end of the timeline
  int sample_rate = 48000;
  WavFormat format = WavFormat::kPcm24;
  int channels = 2;
  bool include_automation = true;
  bool normalize_peak = false;
  bool dither = false;
};

class Renderer {
 public:
  Renderer() = default;
  ~Renderer();
  Renderer(const Renderer&) = delete;
  Renderer& operator=(const Renderer&) = delete;

  /// Start a render. Copies the document and asset table, so later edits cannot
  /// change an export that is already running.
  int start(const ProjectDocument& doc, const AssetMap& assets, const RenderOptions& options,
            int max_block);
  void cancel();
  /// Join the worker. Returns 0 if the render finished, DWH_ERR_CANCELLED style
  /// codes are mapped by the C layer.
  int wait(int timeout_ms);
  bool busy() const { return state_.load(std::memory_order_acquire) == static_cast<int>(RenderState::kRunning); }

  RenderState state() const { return static_cast<RenderState>(state_.load(std::memory_order_acquire)); }
  double fraction() const { return fraction_.load(std::memory_order_acquire); }
  int64_t frames_written() const { return frames_written_.load(std::memory_order_acquire); }
  int64_t frames_total() const { return frames_total_.load(std::memory_order_acquire); }
  std::string last_error();
  /// Peak of the rendered programme in dBFS, valid when state() == kDone.
  double rendered_peak_db() const { return peak_db_.load(std::memory_order_acquire); }

 private:
  void run();
  int render_pass(int64_t total_frames, WavWriter* writer, double* peak_out);

  std::thread worker_;
  std::atomic<int> state_{static_cast<int>(RenderState::kIdle)};
  std::atomic<bool> cancel_{false};
  std::atomic<double> fraction_{0.0};
  std::atomic<double> peak_db_{-120.0};
  std::atomic<int64_t> frames_written_{0};
  std::atomic<int64_t> frames_total_{0};
  std::mutex error_mutex_;
  std::string error_;

  ProjectDocument doc_;
  AssetMap assets_;
  RenderOptions options_;
  int max_block_ = 512;
};

}  // namespace dwh
