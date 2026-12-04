// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Live input capture (R-REC-01/03/05).
//
// Threading model, which is the whole reason this class exists:
//
//   * the Android AudioRecord thread calls push() — it must never allocate,
//     lock, log or touch the filesystem, so push() only copies into a
//     preallocated lock-free ring and returns;
//   * the writer thread calls pump() from Dart while recording, which drains
//     the ring into the WAV file. All allocation and I/O happens here;
//   * meters are updated from the record thread with relaxed atomics so the UI
//     can display an input level without synchronising with the writer.
//
// The file is opened as `<name>.wav.part` and only renamed on a clean stop, so
// a crash or a kill mid-take leaves an identifiable partial file rather than a
// corrupt WAV that looks complete (R-REC-05).
#pragma once

#include <atomic>
#include <cstdint>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

#include "media/wav_io.h"

namespace dwh {

enum class CaptureState : int {
  kIdle = 0,
  kRecording = 1,
  kFinalizing = 2,
  kFailed = 3,
};

class AudioCapture {
 public:
  AudioCapture();
  ~AudioCapture();

  // ------------------------------------------------------- input monitoring
  //
  // R-REC-03: monitoring routes the live input to the output so the performer
  // hears what is being captured.
  //
  // The path is deliberately *not* "the audio thread reads the capture ring":
  // that ring is drained by the writer thread, and two consumers on one ring is
  // a race. Instead the record thread — which already holds the samples and only
  // does a memcpy — also copies them into a separate monitor ring, and the audio
  // thread reads that. One producer, one consumer, lock-free, no allocation on
  // either side.

  /// Called from the audio thread. Copies up to `frames` interleaved frames of
  /// live input into `out` (which must hold frames*2 floats). Frames with no
  /// input available are filled with silence, so a buffer always has a defined
  /// length. Returns how many frames of real input were written.
  ///
  /// Real-time safe: no allocation, no locks, no logging.
  int read_monitor(float* out, int frames);

  /// How many frames of input are waiting to be monitored.
  int monitor_fill() const;

  /// Latency compensation, in frames: the caller delays monitoring by this much
  /// so what the user hears lines up with what is on the timeline. Zero disables
  /// compensation.
  void set_monitor_offset(int frames) { monitor_offset_.store(frames, std::memory_order_relaxed); }

  /// Opens a capture file. `path` is the final destination; the writer uses
  /// `path + ".part"` until finalize(). Must not be called while recording.
  bool start(const std::string& path, int sample_rate, int channels, WavFormat format,
             std::string* error);

  /// Pushes interleaved float samples from the record thread.
  ///
  /// Real-time safe: no allocation, no locks, no I/O. If the writer has fallen
  /// behind the ring, samples are dropped and `overruns` is incremented rather
  /// than blocking the record thread — blocking here would drop *audio*, which
  /// is worse than dropping samples we can count.
  void push(const float* interleaved, int frames);

  /// Drains the ring into the file. Called from the writer/app thread.
  /// Returns the number of frames written this call.
  int64_t pump();

  /// Finalises the file and renames `.part` to the final name.
  bool stop(std::string* error);

  /// Abandons the take, leaving the `.part` file on disk for recovery.
  void abort();

  CaptureState state() const { return state_.load(std::memory_order_acquire); }
  int64_t frames_captured() const { return frames_captured_.load(std::memory_order_relaxed); }
  int64_t overruns() const { return overruns_.load(std::memory_order_relaxed); }
  float peak_db() const { return peak_db_.load(std::memory_order_relaxed); }
  int sample_rate() const { return sample_rate_; }
  int channels() const { return channels_; }
  const std::string& error() const { return error_; }
  std::string partial_path() const { return partial_path_; }

 private:
  void reset_meter();

  mutable std::mutex file_mutex_;  // guards file_, never taken by push()
  std::unique_ptr<WavWriter> writer_;
  std::string final_path_;
  std::string partial_path_;
  std::string error_;
  int sample_rate_ = 48000;
  int channels_ = 2;

  // Lock-free single-producer / single-consumer ring, in frames.
  std::vector<float> ring_;
  size_t ring_frames_ = 0;
  std::atomic<size_t> write_index_{0};  // advanced by push()
  std::atomic<size_t> read_index_{0};   // advanced by pump()

  // Monitor ring: record thread writes, audio thread reads. Interleaved stereo
  // like `ring_`, but deliberately separate so monitoring can never consume a
  // sample the writer still needs.
  std::vector<float> monitor_ring_;
  size_t monitor_frames_ = 0;
  std::atomic<size_t> monitor_write_{0};
  std::atomic<size_t> monitor_read_{0};
  std::atomic<int> monitor_offset_{0};
  std::atomic<bool> monitor_enabled_{false};

 public:
  /// Turns monitoring on or off. Called from the app thread; the audio thread
  /// picks it up on its next block.
  void set_monitor_enabled(bool on) { monitor_enabled_.store(on, std::memory_order_relaxed); }
  bool monitor_enabled() const { return monitor_enabled_.load(std::memory_order_relaxed); }

 private:
  std::atomic<CaptureState> state_{CaptureState::kIdle};
  std::atomic<int64_t> frames_captured_{0};
  std::atomic<int64_t> overruns_{0};
  std::atomic<float> peak_db_{-120.0f};
};

}  // namespace dwh
