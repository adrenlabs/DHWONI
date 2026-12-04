// Copyright (c) 2026 Adren Labs. All rights reserved.
#include "audio/audio_capture.h"

#include <algorithm>
#include <cmath>
#include <utility>

namespace dwh {
namespace {

// Two seconds of stereo at 48 kHz. Large enough that a writer draining every
// ~60 ms cannot fall behind a healthy record thread, small enough to stay
// comfortably inside a phone's memory budget.
constexpr size_t kRingSeconds = 2;

}  // namespace

AudioCapture::AudioCapture() = default;

AudioCapture::~AudioCapture() {
  if (writer_ && writer_->is_open()) writer_->abort();
}

bool AudioCapture::start(const std::string& path, int sample_rate, int channels,
                         WavFormat format, std::string* error) {
  if (state_.load(std::memory_order_acquire) == CaptureState::kRecording) {
    if (error) *error = "already recording";
    return false;
  }
  if (sample_rate <= 0 || channels <= 0 || channels > 8) {
    if (error) *error = "invalid capture format";
    return false;
  }

  std::lock_guard<std::mutex> lock(file_mutex_);
  final_path_ = path;
  sample_rate_ = sample_rate;
  channels_ = channels;

  ring_frames_ = static_cast<size_t>(sample_rate) * kRingSeconds;
  ring_.assign(ring_frames_ * static_cast<size_t>(channels), 0.0f);
  write_index_.store(0, std::memory_order_relaxed);
  read_index_.store(0, std::memory_order_relaxed);

  // R-REC-03: the monitor ring is much shorter than the writer ring — it only
  // needs to cover the audio block plus latency compensation, and a long one
  // would add monitoring delay. A quarter second is ample for both and keeps the
  // memory trivial.
  monitor_frames_ = std::max<size_t>(1024, static_cast<size_t>(sample_rate) / 4);
  monitor_ring_.assign(monitor_frames_ * static_cast<size_t>(channels), 0.0f);
  monitor_write_.store(0, std::memory_order_relaxed);
  monitor_read_.store(0, std::memory_order_relaxed);
  frames_captured_.store(0, std::memory_order_relaxed);
  overruns_.store(0, std::memory_order_relaxed);
  reset_meter();
  error_.clear();

  writer_ = std::make_unique<WavWriter>();
  // BWF-ish description so a recovered take can be identified later.
  if (!writer_->open(path, sample_rate, channels, format, "DHWONI capture")) {
    error_ = writer_->error().empty() ? "cannot open capture file" : writer_->error();
    if (error) *error = error_;
    writer_.reset();
    state_.store(CaptureState::kFailed, std::memory_order_release);
    return false;
  }
  partial_path_ = writer_->frames_written() == 0 ? path : path;
  // WavWriter writes to path.part internally; remember that name for recovery.
  partial_path_ = path + ".part";

  state_.store(CaptureState::kRecording, std::memory_order_release);
  return true;
}

void AudioCapture::push(const float* interleaved, int frames) {
  if (state_.load(std::memory_order_acquire) != CaptureState::kRecording) return;
  if (interleaved == nullptr || frames <= 0 || ring_frames_ == 0) return;

  const size_t ch = static_cast<size_t>(channels_);
  size_t w = write_index_.load(std::memory_order_relaxed);
  const size_t r = read_index_.load(std::memory_order_acquire);
  const size_t capacity = ring_frames_ * ch;

  // Free space computed from the normalised difference. The bookkeeping keeps
  // one slot free, so `used` can never equal `capacity` — that is what makes
  // "full" distinguishable from "empty".
  const size_t used = (w + capacity - r) % capacity;
  const size_t free_slots = capacity - 1 - used;
  const size_t free_frames = free_slots / ch;

  size_t written = 0;
  float peak = peak_db_.load(std::memory_order_relaxed);
  const size_t to_write =
      frames < static_cast<int>(free_frames) ? static_cast<size_t>(frames) : free_frames;

  for (size_t i = 0; i < to_write; ++i) {
    for (size_t c = 0; c < ch; ++c) {
      const float v = interleaved[i * ch + c];
      ring_[(w + c) % capacity] = v;
      const float a = std::fabs(v);
      if (a > 0.0000001f) {
        const float db = 20.0f * std::log10(a);
        if (db > peak) peak = db;
      }
    }
    w = (w + ch) % capacity;
    ++written;
  }
  if (written < static_cast<size_t>(frames)) {
    // Ring full: count the loss and drop, never block the record thread.
    overruns_.fetch_add(static_cast<int64_t>(frames - written),
                        std::memory_order_relaxed);
  }
  write_index_.store(w, std::memory_order_release);
  peak_db_.store(peak, std::memory_order_relaxed);
  frames_captured_.fetch_add(static_cast<int64_t>(written), std::memory_order_relaxed);

  // R-REC-03: feed the monitor ring from the same samples, while they are still
  // in cache and this thread already owns them. Separate ring, single consumer
  // (the audio thread), so this cannot race the writer's reads of `ring_`.
  //
  // Monitoring is fed only while it is enabled, so when it is off there is no
  // cost beyond one relaxed load — and it cannot accumulate a backlog of minutes
  // of input that would then all play at once when it was switched on.
  if (!monitor_enabled_.load(std::memory_order_relaxed) || monitor_frames_ == 0) return;
  const size_t mcap = monitor_frames_ * ch;
  size_t mw = monitor_write_.load(std::memory_order_relaxed);
  const size_t mr = monitor_read_.load(std::memory_order_acquire);
  const size_t mused = (mw + mcap - mr) % mcap;
  const size_t mfree_frames = (mcap - 1 - mused) / ch;
  const size_t mwrite =
      to_write < mfree_frames ? to_write : mfree_frames;
  for (size_t i = 0; i < mwrite; ++i) {
    for (size_t c = 0; c < ch; ++c) {
      monitor_ring_[(mw + c) % mcap] = interleaved[i * ch + c];
    }
    mw = (mw + ch) % mcap;
  }
  monitor_write_.store(mw, std::memory_order_release);
}

int AudioCapture::read_monitor(float* out, int frames) {
  if (out == nullptr || frames <= 0) return 0;
  constexpr int kOutCh = 2;
  for (int i = 0; i < frames * kOutCh; ++i) out[i] = 0.0f;
  if (monitor_frames_ == 0) return 0;
  if (!monitor_enabled_.load(std::memory_order_relaxed)) return 0;

  const size_t ch = static_cast<size_t>(channels_);
  const size_t mcap = monitor_frames_ * ch;
  size_t r = monitor_read_.load(std::memory_order_relaxed);
  const size_t w = monitor_write_.load(std::memory_order_acquire);
  if (r == w) return 0;  // nothing captured yet

  size_t available = (w + mcap - r) % mcap;
  size_t avail_frames = available / ch;

  // Latency compensation: hold back `offset` frames so monitoring lines up with
  // the timeline.
  //
  // The offset is maintained as a *backlog*, not as a skip: reading starts at the
  // oldest sample and consumes only what is beyond the offset, so the offset
  // frames stay in the ring and the delay is constant. Advancing the read pointer
  // past them instead would delete those frames from the monitor — the performer
  // would never hear the start of the take, which is the opposite of what
  // latency compensation is for.
  const int offset = monitor_offset_.load(std::memory_order_relaxed);
  const size_t hold = offset > 0 ? static_cast<size_t>(offset) : 0;
  if (avail_frames <= hold) return 0;

  const size_t n = std::min(static_cast<size_t>(frames), avail_frames - hold);

  for (size_t i = 0; i < n; ++i) {
    const float l = monitor_ring_[(r + 0) % mcap];
    const float rr = ch >= 2 ? monitor_ring_[(r + 1) % mcap] : l;
    out[i * kOutCh + 0] = l;
    out[i * kOutCh + 1] = rr;
    r = (r + ch) % mcap;
  }
  monitor_read_.store(r, std::memory_order_release);
  return static_cast<int>(n);
}

int AudioCapture::monitor_fill() const {
  if (monitor_frames_ == 0) return 0;
  const size_t ch = static_cast<size_t>(channels_);
  const size_t mcap = monitor_frames_ * ch;
  const size_t w = monitor_write_.load(std::memory_order_acquire);
  const size_t r = monitor_read_.load(std::memory_order_acquire);
  return static_cast<int>(((w + mcap - r) % mcap) / ch);
}

int64_t AudioCapture::pump() {
  if (writer_ == nullptr || ring_frames_ == 0) return 0;
  const size_t ch = static_cast<size_t>(channels_);
  const size_t capacity = ring_frames_ * ch;

  std::vector<float> chunk;
  size_t r = read_index_.load(std::memory_order_relaxed);
  const size_t w = write_index_.load(std::memory_order_acquire);
  if (r == w) return 0;

  const size_t available = (w + capacity - r) % capacity;
  if (available == 0) return 0;
  chunk.reserve(available);
  while (r != w) {
    chunk.push_back(ring_[r]);
    r = (r + 1) % capacity;
  }
  read_index_.store(r, std::memory_order_release);
  if (chunk.empty()) return 0;

  std::lock_guard<std::mutex> lock(file_mutex_);
  if (writer_ == nullptr) return 0;
  const int64_t frames = static_cast<int64_t>(chunk.size() / ch);
  if (!writer_->write(chunk.data(), frames)) {
    error_ = writer_->error();
    state_.store(CaptureState::kFailed, std::memory_order_release);
    return 0;
  }
  return frames;
}

bool AudioCapture::stop(std::string* error) {
  const CaptureState previous = state_.exchange(CaptureState::kFinalizing,
                                                std::memory_order_acq_rel);
  if (previous != CaptureState::kRecording && previous != CaptureState::kFailed) {
    if (error) *error = "not recording";
    state_.store(previous, std::memory_order_release);
    return false;
  }
  // Flush whatever the record thread already handed us.
  pump();

  std::lock_guard<std::mutex> lock(file_mutex_);
  if (writer_ == nullptr) {
    if (error) *error = "no capture in progress";
    state_.store(CaptureState::kIdle, std::memory_order_release);
    return false;
  }
  const bool ok = writer_->finalize();
  if (!ok) {
    error_ = writer_->error().empty() ? "cannot finalise capture" : writer_->error();
    if (error) *error = error_;
    state_.store(CaptureState::kFailed, std::memory_order_release);
    writer_.reset();
    return false;
  }
  writer_.reset();
  state_.store(CaptureState::kIdle, std::memory_order_release);
  return true;
}

void AudioCapture::abort() {
  const CaptureState previous = state_.exchange(CaptureState::kIdle,
                                                std::memory_order_acq_rel);
  if (previous == CaptureState::kIdle) return;
  std::lock_guard<std::mutex> lock(file_mutex_);
  if (writer_) {
    // Drain whatever the record thread handed us first, so an interrupted take
    // is as complete as it can be.
    // Leaves `<path>.part` behind on purpose: a recovered take is worth more
    // than a clean directory. salvage() patches the header so the partial file
    // plays back at its true length.
    writer_->salvage();
    writer_.reset();
  }
}

void AudioCapture::reset_meter() {
  peak_db_.store(-120.0f, std::memory_order_relaxed);
}

}  // namespace dwh
