// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Rational sample-rate conversion (L/M with a windowed-sinc low-pass) used when
// imported media or the hardware output rate differs from the project rate.
// Offline quality: 32-tap Blackman-windowed sinc per phase, evaluated on demand.
#pragma once

#include <cstdint>
#include <vector>

namespace dwh {

class Resampler {
 public:
  /// Prepare for `in_rate` -> `out_rate`. Returns false for invalid rates.
  bool prepare(int in_rate, int out_rate, int channels);
  void reset();
  /// Number of output frames produced for `in_frames` input frames.
  int64_t output_frames(int64_t in_frames) const;
  /// Resample interleaved input; returns output frames written.
  int64_t process(const float* in, int64_t in_frames, float* out, int64_t out_capacity);

  bool bypassed() const { return in_rate_ == out_rate_; }
  double ratio() const { return ratio_; }

  /// One-shot helper used by the decoder and the exporter.
  static std::vector<float> resample_interleaved(const std::vector<float>& in, int64_t in_frames,
                                                 int channels, int in_rate, int out_rate);

 private:
  float sinc_tap(double x) const;

  int in_rate_ = 48000;
  int out_rate_ = 48000;
  int channels_ = 1;
  double ratio_ = 1.0;
  int taps_ = 32;
  int half_taps_ = 16;
  double cutoff_ = 1.0;
  std::vector<float> history_;
};

}  // namespace dwh
