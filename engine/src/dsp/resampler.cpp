// Copyright (c) 2026 Adren Labs. All rights reserved.
#include "dsp/resampler.h"

#include <algorithm>
#include <cmath>

namespace dwh {
namespace {
constexpr double kPiD = 3.14159265358979323846;

double blackman(double x, int n) {
  // x in [0, n-1]
  const double t = static_cast<double>(x) / static_cast<double>(n - 1);
  return 0.42 - 0.5 * std::cos(2.0 * kPiD * t) + 0.08 * std::cos(4.0 * kPiD * t);
}

double sinc(double x) {
  if (std::fabs(x) < 1e-9) return 1.0;
  const double px = kPiD * x;
  return std::sin(px) / px;
}
}  // namespace

bool Resampler::prepare(int in_rate, int out_rate, int channels) {
  if (in_rate < 1000 || out_rate < 1000 || channels < 1) return false;
  in_rate_ = in_rate;
  out_rate_ = out_rate;
  channels_ = channels;
  ratio_ = static_cast<double>(out_rate) / static_cast<double>(in_rate);
  cutoff_ = ratio_ < 1.0 ? ratio_ : 1.0;  // anti-alias when downsampling
  const int taps = ratio_ < 1.0 ? 48 : 32;
  taps_ = taps;
  half_taps_ = taps / 2;
  history_.assign(static_cast<size_t>(half_taps_) * 2 * static_cast<size_t>(channels), 0.0f);
  reset();
  return true;
}

void Resampler::reset() { std::fill(history_.begin(), history_.end(), 0.0f); }

int64_t Resampler::output_frames(int64_t in_frames) const {
  if (in_rate_ == out_rate_) return in_frames;
  return static_cast<int64_t>(std::llround(static_cast<double>(in_frames) * ratio_));
}

float Resampler::sinc_tap(double x) const {
  const double scaled = x * cutoff_;
  return static_cast<float>(sinc(scaled) * cutoff_ * blackman(x + half_taps_, taps_));
}

int64_t Resampler::process(const float* in, int64_t in_frames, float* out, int64_t out_capacity) {
  if (in == nullptr || out == nullptr || in_frames <= 0) return 0;
  if (bypassed()) {
    const int64_t n = std::min(in_frames, out_capacity);
    std::copy(in, in + n * channels_, out);
    return n;
  }

  const int64_t out_frames = std::min(output_frames(in_frames), out_capacity);
  int64_t produced = 0;
  for (int64_t o = 0; o < out_frames; ++o) {
    // Source position for this output sample, as a fraction of an input sample.
    const double src = static_cast<double>(o) / ratio_;
    const int64_t base = static_cast<int64_t>(std::floor(src));
    const double frac = src - static_cast<double>(base);
    for (int ch = 0; ch < channels_; ++ch) {
      double acc = 0.0f;
      double norm = 0.0;
      for (int t = 0; t < taps_; ++t) {
        const int64_t idx = base - half_taps_ + 1 + t;
        if (idx < 0 || idx >= in_frames) continue;
        const double x = static_cast<double>(t) - static_cast<double>(half_taps_ - 1) - frac;
        const float w = sinc_tap(x);
        acc += static_cast<double>(in[idx * channels_ + ch]) * w;
        norm += w;
      }
      out[o * channels_ + ch] =
          static_cast<float>(std::fabs(norm) > 1e-9 ? acc / norm : acc);
    }
    ++produced;
  }
  return produced;
}

std::vector<float> Resampler::resample_interleaved(const std::vector<float>& in, int64_t in_frames,
                                                   int channels, int in_rate, int out_rate) {
  Resampler r;
  if (!r.prepare(in_rate, out_rate, channels)) return in;
  const int64_t out_count = r.output_frames(in_frames);
  std::vector<float> out(static_cast<size_t>(out_count) * static_cast<size_t>(channels), 0.0f);
  const int64_t written = r.process(in.data(), in_frames, out.data(), out_count);
  out.resize(static_cast<size_t>(written) * static_cast<size_t>(channels));
  return out;
}

}  // namespace dwh
