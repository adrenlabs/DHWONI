// Copyright (c) 2026 Adren Labs. All rights reserved.
#include "render/renderer.h"

#include <algorithm>
#include <chrono>
#include <cmath>
#include <vector>

#include "core/log.h"
#include "dsp/dynamics.h"
#include "render/mixer.h"

namespace dwh {
namespace {

/// TPDF dither at one LSB of the target format (adds before quantisation).
class TpdfDither {
 public:
  explicit TpdfDither(int bits) {
    lsb_ = bits > 0 ? 1.0f / static_cast<float>(1 << (bits - 1)) : 0.0f;
  }
  float next() {
    state_ ^= state_ << 13;
    state_ ^= state_ >> 17;
    state_ ^= state_ << 5;
    const float a = static_cast<float>(state_ & 0xFFFFFFu) / 16777215.0f;
    state_ ^= state_ << 13;
    state_ ^= state_ >> 17;
    state_ ^= state_ << 5;
    const float b = static_cast<float>(state_ & 0xFFFFFFu) / 16777215.0f;
    return (a - b) * lsb_;
  }

 private:
  float lsb_ = 0.0f;
  uint32_t state_ = 0x9E3779B9u;
};

int bits_for(WavFormat f) {
  switch (f) {
    case WavFormat::kPcm16: return 16;
    case WavFormat::kPcm24: return 24;
    case WavFormat::kPcm32: return 32;
    case WavFormat::kFloat32: return 32;
  }
  return 24;
}

}  // namespace

Renderer::~Renderer() {
  cancel_.store(true, std::memory_order_release);
  if (worker_.joinable()) worker_.join();
}

int Renderer::start(const ProjectDocument& doc, const AssetMap& assets,
                    const RenderOptions& options, int max_block) {
  if (busy()) return -9;  // DWH_ERR_BUSY
  if (worker_.joinable()) worker_.join();
  if (options.output_path.empty()) {
    std::lock_guard<std::mutex> lock(error_mutex_);
    error_ = "render requires an output path";
    state_.store(static_cast<int>(RenderState::kFailed));
    return -1;
  }
  doc_ = doc;
  assets_ = assets;
  options_ = options;
  max_block_ = max_block > 0 ? max_block : 512;
  cancel_.store(false, std::memory_order_release);
  fraction_.store(0.0, std::memory_order_release);
  frames_written_.store(0, std::memory_order_release);
  frames_total_.store(0, std::memory_order_release);
  peak_db_.store(-120.0, std::memory_order_release);
  {
    std::lock_guard<std::mutex> lock(error_mutex_);
    error_.clear();
  }
  state_.store(static_cast<int>(RenderState::kRunning), std::memory_order_release);
  worker_ = std::thread([this]() { run(); });
  return 0;
}

void Renderer::cancel() { cancel_.store(true, std::memory_order_release); }

int Renderer::wait(int timeout_ms) {
  if (!worker_.joinable()) {
    return state() == RenderState::kDone ? 0 : (state() == RenderState::kCancelled ? -10 : -1);
  }
  if (timeout_ms <= 0) {
    worker_.join();
  } else {
    const auto deadline = std::chrono::steady_clock::now() + std::chrono::milliseconds(timeout_ms);
    while (std::chrono::steady_clock::now() < deadline) {
      if (!busy()) break;
      std::this_thread::sleep_for(std::chrono::milliseconds(2));
    }
    if (busy()) return -9;  // still running: caller keeps the job alive
    worker_.join();
  }
  switch (state()) {
    case RenderState::kDone: return 0;
    case RenderState::kCancelled: return -10;
    case RenderState::kFailed: return -1;
    default: return -1;
  }
}

std::string Renderer::last_error() {
  std::lock_guard<std::mutex> lock(error_mutex_);
  return error_;
}

void Renderer::run() {
  // Resolve the frame range once so both passes agree.
  int64_t length = 0;
  for (const auto& t : doc_.tracks) {
    for (const auto& c : t.clips) length = std::max(length, c.start + c.duration);
  }
  int64_t start = std::max<int64_t>(0, options_.start_sample);
  int64_t end = options_.end_sample >= 0 ? options_.end_sample : length;
  end = std::min(end, length);
  if (end <= start) {
    std::lock_guard<std::mutex> lock(error_mutex_);
    error_ = "nothing to render: the timeline is empty in the requested range";
    state_.store(static_cast<int>(RenderState::kFailed), std::memory_order_release);
    return;
  }
  const int64_t total = end - start;
  frames_total_.store(total, std::memory_order_release);

  if (options_.normalize_peak) {
    // Pass 1: measure. Pass 2: write with the gain applied.
    double peak = 0.0;
    {
      int rc = render_pass(total, nullptr, &peak);
      if (rc != 0) {
        state_.store(static_cast<int>(cancel_.load() ? static_cast<int>(RenderState::kCancelled)
                                                     : static_cast<int>(RenderState::kFailed)),
                     std::memory_order_release);
        return;
      }
    }
    const float gain = (peak > 1e-6) ? static_cast<float>(1.0 / peak) : 1.0f;
    WavWriter writer;
    if (!writer.open(options_.output_path, options_.sample_rate, options_.channels, options_.format,
                     "Dhwoni export")) {
      std::lock_guard<std::mutex> lock(error_mutex_);
      error_ = writer.error();
      state_.store(static_cast<int>(RenderState::kFailed), std::memory_order_release);
      return;
    }
    // Second pass re-renders with the gain folded in through a temporary
    // mixer-level gain strip: simplest correct approach is to scale the block.
    Mixer mixer;
    if (!mixer.prepare(doc_.settings.sample_rate, max_block_)) {
      std::lock_guard<std::mutex> lock(error_mutex_);
      error_ = "could not prepare the render mixer";
      state_.store(static_cast<int>(RenderState::kFailed), std::memory_order_release);
      return;
    }
    apply_document(mixer, doc_, assets_, options_.include_automation);
    mixer.master_strip()->gain_db.store(linear_to_db(gain), std::memory_order_relaxed);

    std::vector<float> buffer(static_cast<size_t>(max_block_ * 2), 0.0f);
    TpdfDither dither(options_.dither ? bits_for(options_.format) : 0);
    int64_t done = 0;
    while (done < total) {
      if (cancel_.load(std::memory_order_acquire)) {
        writer.abort();
        state_.store(static_cast<int>(RenderState::kCancelled), std::memory_order_release);
        return;
      }
      const int frames = static_cast<int>(std::min<int64_t>(max_block_, total - done));
      mixer.render_block(buffer.data(), frames, 2, start + done);
      if (options_.dither && options_.format != WavFormat::kFloat32) {
        for (int i = 0; i < frames * 2; ++i) {
          float v = buffer[static_cast<size_t>(i)] + dither.next();
          buffer[static_cast<size_t>(i)] = v > 1.0f ? 1.0f : (v < -1.0f ? -1.0f : v);
        }
      }
      if (!writer.write(buffer.data(), frames)) {
        std::lock_guard<std::mutex> lock(error_mutex_);
        error_ = writer.error();
        writer.abort();
        state_.store(static_cast<int>(RenderState::kFailed), std::memory_order_release);
        return;
      }
      done += frames;
      frames_written_.store(done, std::memory_order_release);
      fraction_.store(0.5 + 0.5 * (static_cast<double>(done) / static_cast<double>(total)),
                      std::memory_order_release);
    }
    if (!writer.finalize()) {
      std::lock_guard<std::mutex> lock(error_mutex_);
      error_ = writer.error();
      state_.store(static_cast<int>(RenderState::kFailed), std::memory_order_release);
      return;
    }
    peak_db_.store(linear_to_db(1.0), std::memory_order_release);
    fraction_.store(1.0, std::memory_order_release);
    state_.store(static_cast<int>(RenderState::kDone), std::memory_order_release);
    return;
  }

  WavWriter writer;
  if (!writer.open(options_.output_path, options_.sample_rate, options_.channels, options_.format,
                   "Dhwoni export")) {
    std::lock_guard<std::mutex> lock(error_mutex_);
    error_ = writer.error();
    state_.store(static_cast<int>(RenderState::kFailed), std::memory_order_release);
    return;
  }
  double peak = 0.0;
  const int rc = render_pass(total, &writer, &peak);
  peak_db_.store(linear_to_db(peak), std::memory_order_release);
  if (rc != 0) {
    writer.abort();
    std::lock_guard<std::mutex> lock(error_mutex_);
    if (error_.empty()) error_ = "render failed";
    state_.store(static_cast<int>(cancel_.load() ? static_cast<int>(RenderState::kCancelled)
                                                 : static_cast<int>(RenderState::kFailed)),
                 std::memory_order_release);
    return;
  }
  if (!writer.finalize()) {
    std::lock_guard<std::mutex> lock(error_mutex_);
    error_ = writer.error();
    state_.store(static_cast<int>(RenderState::kFailed), std::memory_order_release);
    return;
  }
  fraction_.store(1.0, std::memory_order_release);
  state_.store(static_cast<int>(RenderState::kDone), std::memory_order_release);
}

int Renderer::render_pass(int64_t total, WavWriter* writer, double* peak_out) {
  Mixer mixer;
  if (!mixer.prepare(doc_.settings.sample_rate, max_block_)) {
    std::lock_guard<std::mutex> lock(error_mutex_);
    error_ = "could not prepare the render mixer";
    return -1;
  }
  apply_document(mixer, doc_, assets_, options_.include_automation);
  std::vector<float> buffer(static_cast<size_t>(max_block_ * 2), 0.0f);
  TpdfDither dither(options_.dither ? bits_for(options_.format) : 0);
  const bool use_dither = options_.dither && writer != nullptr && options_.format != WavFormat::kFloat32;
  double peak = 0.0;
  int64_t done = 0;
  while (done < total) {
    if (cancel_.load(std::memory_order_acquire)) return -10;
    const int frames = static_cast<int>(std::min<int64_t>(max_block_, total - done));
    mixer.render_block(buffer.data(), frames, 2, options_.start_sample + done);
    for (int i = 0; i < frames * 2; ++i) {
      const double v = std::fabs(static_cast<double>(buffer[static_cast<size_t>(i)]));
      if (v > peak) peak = v;
    }
    if (use_dither) {
      for (int i = 0; i < frames * 2; ++i) {
        const float v = buffer[static_cast<size_t>(i)] + dither.next();
        buffer[static_cast<size_t>(i)] = v > 1.0f ? 1.0f : (v < -1.0f ? -1.0f : v);
      }
    }
    if (writer != nullptr && !writer->write(buffer.data(), frames)) {
      std::lock_guard<std::mutex> lock(error_mutex_);
      error_ = writer->error();
      return -1;
    }
    done += frames;
    frames_written_.store(done, std::memory_order_release);
    // A measuring pass reports the first half of the progress bar.
    const double inner = static_cast<double>(done) / static_cast<double>(total);
    fraction_.store(writer == nullptr ? 0.5 * inner : inner, std::memory_order_release);
  }
  if (peak_out) *peak_out = peak;
  return 0;
}

}  // namespace dwh
