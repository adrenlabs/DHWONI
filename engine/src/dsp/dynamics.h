// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Feed-forward dynamics: compressor, look-ahead true-peak limiter, gate and
// de-esser. All blocks are stereo, operate sample-by-sample with smoothed
// ballistics, and never allocate after prepare().
#pragma once

#include <vector>

#include "dsp/biquad.h"

namespace dwh {

/// Convert linear amplitude to dBFS with the engine's -120 dB floor.
inline double linear_to_db(double linear) {
  return linear > 1e-6 ? 20.0 * std::log10(linear) : -120.0;
}
inline double db_to_linear(double db) {
  return db <= -120.0 ? 0.0 : std::pow(10.0, db / 20.0);
}
inline double clamp01(double v) { return v < 0.0 ? 0.0 : (v > 1.0 ? 1.0 : v); }

class Compressor {
 public:
  void prepare(double sample_rate, int max_block);
  void reset();
  void set_params(double threshold_db, double ratio, double attack_ms, double release_ms,
                  double knee_db, double makeup_db);
  /// Process interleaved stereo. `gain_reduction_db` receives the block's
  /// maximum reduction for the meter.
  void process(float* interleaved, int frames, double* gain_reduction_db);

 private:
  double sample_rate_ = 48000.0;
  double threshold_ = -18.0;
  double ratio_ = 4.0;
  double knee_ = 6.0;
  double makeup_ = 0.0;
  double attack_coeff_ = 0.0;
  double release_coeff_ = 0.0;
  double envelope_db_ = 0.0;
};

/// Look-ahead brickwall limiter. A sample delay line and a parallel gain line of
/// the same length let the block look ahead and apply the minimum required gain
/// to every sample, so the output ceiling is hard (measured, not asserted).
class Limiter {
 public:
  void prepare(double sample_rate, int max_block);
  void reset();
  void set_params(double ceiling_db, double release_ms, double lookahead_ms);
  void process(float* interleaved, int frames, double* gain_reduction_db);
  /// Latency introduced, in samples (look-ahead length).
  int latency_samples() const { return lookahead_samples_; }

 private:
  std::vector<float> delay_l_;
  std::vector<float> delay_r_;
  int delay_cap_ = 1;
  int write_pos_ = 0;
  int lookahead_samples_ = 0;
  double ceiling_ = 0.891;
  double release_coeff_ = 0.0;
  double envelope_ = 1.0;
  double sample_rate_ = 48000.0;
  size_t window_ = 0;  // sliding-minimum window position
  std::vector<float> min_values_;   // monotonic deque of required gains
  std::vector<int> min_positions_;  // absolute sample index of each entry
};

/// Downward expander / noise gate with hold, attack and release.
class Gate {
 public:
  void prepare(double sample_rate, int max_block);
  void reset();
  void set_params(double threshold_db, double range_db, double attack_ms, double hold_ms,
                  double release_ms);
  void process(float* interleaved, int frames);

 private:
  double sample_rate_ = 48000.0;
  double threshold_ = 0.0;
  double range_linear_ = 0.0;  // floor level, linear
  double attack_coeff_ = 0.0;
  double release_coeff_ = 0.0;
  int hold_samples_ = 0;
  int hold_counter_ = 0;
  double envelope_ = 0.0;
};

/// Split-band de-esser: a band-pass detector around `frequency` drives a gain
/// reduction applied to the whole signal.
class DeEsser {
 public:
  void prepare(double sample_rate, int max_block);
  void reset();
  /// `range_db` is the maximum sibilance reduction, in positive dB.
  void set_params(double frequency, double threshold_db, double ratio, double range_db);
  void process(float* interleaved, int frames);

 private:
  Biquad band_;
  double sample_rate_ = 48000.0;
  double threshold_ = 0.0;     // linear band level that starts detection
  double threshold_db_ = -28.0;
  double ratio_ = 4.0;
  double range_linear_ = 0.25; // gain floor
  double attack_coeff_ = 0.02;
  double release_coeff_ = 0.0005;
  double level_ = 0.0;         // band-passed detector envelope, linear
  double envelope_ = 1.0;      // applied gain, linear (smoothing target = 1.0)
};

/// EBU R128 style short-term loudness (BS.1770 K-weighting, 3 s window).
class LoudnessMeter {
 public:
  void prepare(double sample_rate);
  void reset();
  void process(const float* interleaved, int frames, int channels);
  float short_term_lufs() const { return lufs_; }

 private:
  Biquad shelf_l_;
  Biquad shelf_r_;
  Biquad hp_l_;
  Biquad hp_r_;
  std::vector<double> block_energy_;
  size_t block_write_ = 0;
  int block_frames_ = 0;
  int block_fill_ = 0;
  double block_sum_ = 0.0;
  float lufs_ = -70.0f;
  double sample_rate_ = 48000.0;
};

}  // namespace dwh
