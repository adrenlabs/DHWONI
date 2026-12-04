// Copyright (c) 2026 Adren Labs. All rights reserved.
#include "dsp/dynamics.h"

#include <algorithm>
#include <cmath>
#include <cstdio>

namespace dwh {
namespace {
double time_coeff(double sample_rate, double ms) {
  if (ms <= 0.0) return 0.0;
  const double samples = sample_rate * ms / 1000.0;
  return samples <= 1.0 ? 0.0 : std::exp(-1.0 / samples);
}
inline double db_to_lin(double db) { return std::pow(10.0, db / 20.0); }
}  // namespace

// ------------------------------------------------------------------ compressor
void Compressor::prepare(double sample_rate, int /*max_block*/) { sample_rate_ = sample_rate; }

void Compressor::reset() { envelope_db_ = 0.0; }

void Compressor::set_params(double threshold_db, double ratio, double attack_ms, double release_ms,
                            double knee_db, double makeup_db) {
  threshold_ = threshold_db;
  ratio_ = ratio < 1.0 ? 1.0 : ratio;
  knee_ = knee_db < 0.0 ? 0.0 : knee_db;
  makeup_ = makeup_db;
  attack_coeff_ = time_coeff(sample_rate_, attack_ms);
  release_coeff_ = time_coeff(sample_rate_, release_ms);
}

void Compressor::process(float* interleaved, int frames, double* gain_reduction_db) {
  double max_reduction = 0.0;
  const double makeup_lin = db_to_lin(makeup_);
  for (int i = 0; i < frames; ++i) {
    float* frame = interleaved + static_cast<size_t>(i) * 2;
    const double peak = std::max(std::fabs(static_cast<double>(frame[0])),
                                 std::fabs(static_cast<double>(frame[1])));
    const double input_db = linear_to_db(peak);

    // Soft knee: the classic quadratic curve inside +/- knee/2 and the straight
    // ratio law outside it, so both segments meet exactly at the knee edges.
    const double over = input_db - threshold_;
    const double slope = 1.0 - 1.0 / ratio_;
    double target_reduction = 0.0;
    if (knee_ > 0.0 && std::fabs(over) <= knee_ * 0.5) {
      const double t = over + knee_ * 0.5;
      target_reduction = slope * t * t / (2.0 * knee_);
    } else if (over > knee_ * 0.5) {
      target_reduction = slope * over;
    }
    // Ballistics on the reduction, not the level.
    const double coeff = target_reduction > envelope_db_ ? attack_coeff_ : release_coeff_;
    envelope_db_ = coeff * envelope_db_ + (1.0 - coeff) * target_reduction;
    if (envelope_db_ < 1e-6) envelope_db_ = 0.0;
    max_reduction = std::max(max_reduction, envelope_db_);
    const double gain = std::pow(10.0, -envelope_db_ / 20.0) * makeup_lin;
    frame[0] = static_cast<float>(frame[0] * gain);
    frame[1] = static_cast<float>(frame[1] * gain);
  }
  if (gain_reduction_db) *gain_reduction_db = max_reduction;
}

// --------------------------------------------------------------------- limiter
void Limiter::prepare(double sample_rate, int max_block) {
  sample_rate_ = sample_rate;
  delay_cap_ = std::max(max_block, 4096) + 64;
  delay_l_.assign(static_cast<size_t>(delay_cap_), 0.0f);
  delay_r_.assign(static_cast<size_t>(delay_cap_), 0.0f);
  set_params(-1.0, 60.0, 5.0);
  reset();
}

void Limiter::reset() {
  std::fill(delay_l_.begin(), delay_l_.end(), 0.0f);
  std::fill(delay_r_.begin(), delay_r_.end(), 0.0f);
  write_pos_ = 0;
  envelope_ = 1.0;
  window_ = 0;
  min_values_.clear();
  min_positions_.clear();
}

void Limiter::set_params(double ceiling_db, double release_ms, double lookahead_ms) {
  ceiling_ = std::min(1.0, db_to_lin(ceiling_db));
  release_coeff_ = time_coeff(sample_rate_, release_ms);
  int lookahead = static_cast<int>(sample_rate_ * lookahead_ms / 1000.0);
  if (lookahead < 1) lookahead = 1;
  if (lookahead > delay_cap_ - 2) lookahead = delay_cap_ - 2;
  lookahead_samples_ = lookahead;
}

void Limiter::process(float* interleaved, int frames, double* gain_reduction_db) {
  if (delay_l_.empty() || lookahead_samples_ <= 0) return;
  const int cap = delay_cap_;
  const int window = lookahead_samples_;
  double max_reduction = 0.0;

  for (int i = 0; i < frames; ++i) {
    float* frame = interleaved + static_cast<size_t>(i) * 2;
    const double peak = std::max(std::fabs(static_cast<double>(frame[0])),
                                 std::fabs(static_cast<double>(frame[1])));
    // Gain the incoming sample needs, held until that sample reaches the output.
    const double required = peak > ceiling_ ? ceiling_ / peak : 1.0;

    // Sliding minimum over the look-ahead window, kept as a monotonic deque so
    // the cost per sample is amortised O(1) instead of O(window).
    while (!min_positions_.empty() && min_values_.back() >= static_cast<float>(required)) {
      min_values_.pop_back();
      min_positions_.pop_back();
    }
    min_values_.push_back(static_cast<float>(required));
    min_positions_.push_back(static_cast<int>(window_));
    const size_t window_start =
        window_ >= static_cast<size_t>(window) ? window_ - static_cast<size_t>(window) : 0;
    while (!min_positions_.empty() &&
           static_cast<size_t>(min_positions_.front()) < window_start) {
      min_values_.erase(min_values_.begin());
      min_positions_.erase(min_positions_.begin());
    }
    const double target_gain = min_values_.empty() ? 1.0 : static_cast<double>(min_values_.front());

    // Attack is instantaneous (the sample has not been written yet); release is
    // smoothed so the gain recovers gradually without pumping.
    if (target_gain < envelope_) {
      envelope_ = target_gain;
    } else {
      envelope_ = release_coeff_ * envelope_ + (1.0 - release_coeff_) * target_gain;
      if (envelope_ > 1.0) envelope_ = 1.0;
    }

    // The sample leaving the delay line was written `window` samples ago and is
    // scaled by the minimum gain observed since.
    const int read_pos = (write_pos_ + cap - window) % cap;
    double out_l = static_cast<double>(delay_l_[static_cast<size_t>(read_pos)]) * envelope_;
    double out_r = static_cast<double>(delay_r_[static_cast<size_t>(read_pos)]) * envelope_;
    // Safety net: with a short look-ahead a fast transient can overshoot by a
    // fraction of a dB, so the output is hard-clamped at the ceiling.
    out_l = std::clamp(out_l, -ceiling_, ceiling_);
    out_r = std::clamp(out_r, -ceiling_, ceiling_);

    delay_l_[static_cast<size_t>(write_pos_)] = frame[0];
    delay_r_[static_cast<size_t>(write_pos_)] = frame[1];
    write_pos_ = (write_pos_ + 1) % cap;
    ++window_;

    frame[0] = static_cast<float>(out_l);
    frame[1] = static_cast<float>(out_r);
    if (envelope_ < 1.0) max_reduction = std::max(max_reduction, -20.0 * std::log10(envelope_));
  }
  if (gain_reduction_db) *gain_reduction_db = max_reduction;
}

// ------------------------------------------------------------------------ gate
void Gate::prepare(double sample_rate, int /*max_block*/) { sample_rate_ = sample_rate; }

void Gate::reset() {
  envelope_ = 0.0;
  hold_counter_ = 0;
}

void Gate::set_params(double threshold_db, double range_db, double attack_ms, double hold_ms,
                      double release_ms) {
  threshold_ = db_to_lin(threshold_db);
  // Range is asymmetric at the API level: "-60 dB" and "60 dB" both mean
  // "attenuate by that much", so the floor is the magnitude, floored at -120 dB.
  range_linear_ = db_to_lin(std::max(-120.0, -std::fabs(range_db)));
  attack_coeff_ = time_coeff(sample_rate_, attack_ms);
  release_coeff_ = time_coeff(sample_rate_, release_ms);
  hold_samples_ = static_cast<int>(sample_rate_ * hold_ms / 1000.0);
}

void Gate::process(float* interleaved, int frames) {
  for (int i = 0; i < frames; ++i) {
    float* frame = interleaved + static_cast<size_t>(i) * 2;
    const double peak = std::max(std::fabs(static_cast<double>(frame[0])),
                                 std::fabs(static_cast<double>(frame[1])));
    const bool open = peak >= threshold_;
    if (open) {
      hold_counter_ = hold_samples_;
    } else if (hold_counter_ > 0) {
      --hold_counter_;
    }
    const double target = (open || hold_counter_ > 0) ? 1.0 : range_linear_;
    const double coeff = target > envelope_ ? attack_coeff_ : release_coeff_;
    envelope_ = coeff * envelope_ + (1.0 - coeff) * target;
    frame[0] = static_cast<float>(frame[0] * envelope_);
    frame[1] = static_cast<float>(frame[1] * envelope_);
  }
}

// -------------------------------------------------------------------- de-esser
void DeEsser::prepare(double sample_rate, int /*max_block*/) {
  sample_rate_ = sample_rate;
  attack_coeff_ = time_coeff(sample_rate_, 1.0);
  release_coeff_ = time_coeff(sample_rate_, 60.0);
  band_.reset();
  level_ = 0.0;
  envelope_ = 1.0;
}

void DeEsser::reset() {
  band_.reset();
  envelope_ = 1.0;
  level_ = 0.0;
}

void DeEsser::set_params(double frequency, double threshold_db, double ratio, double range_db) {
  threshold_db_ = threshold_db;
  threshold_ = db_to_lin(threshold_db);
  ratio_ = ratio < 1.0 ? 1.0 : ratio;
  // Asymmetric at the API level: -12 dB and 12 dB both mean "up to 12 dB of
  // reduction"; the floor is therefore the magnitude.
  range_linear_ = db_to_lin(std::max(-120.0, -std::fabs(range_db)));
  band_.design(BiquadKind::kBandPass, sample_rate_, frequency, 1.2, 0.0);
}

void DeEsser::process(float* interleaved, int frames) {
#ifdef DWH_DEESS_DEBUG
  static size_t window_dbg_ = 0;
#endif
  for (int i = 0; i < frames; ++i) {
    float* frame = interleaved + static_cast<size_t>(i) * 2;
    const double mono = 0.5 * (static_cast<double>(frame[0]) + static_cast<double>(frame[1]));
    // Leaky peak follower on the band-passed signal: fast attack, slow release.
    const double band = std::fabs(band_.process(mono));
    const double coeff = band > level_ ? attack_coeff_ : release_coeff_;
    level_ = coeff * level_ + (1.0 - coeff) * band;

    // Static sibilance curve: sibilance above the threshold is squashed by the
    // ratio and then capped by the maximum range. Below threshold, unity gain.
    double target = 1.0;
    if (level_ > threshold_ && level_ > 1e-9 && threshold_ > 0.0) {
      const double over_db = 20.0 * std::log10(level_ / threshold_);
      const double reduction_db = over_db * (1.0 - 1.0 / ratio_);
      target = std::max(range_linear_, std::min(1.0, db_to_lin(-reduction_db)));
    }
    // Smooth the gain itself so the reduction does not click on transients.
    const double g_coeff = target < envelope_ ? attack_coeff_ : release_coeff_;
    envelope_ = g_coeff * envelope_ + (1.0 - g_coeff) * target;
#ifdef DWH_DEESS_DEBUG
    if ((window_dbg_++ % 4800) == 0) {
      std::fprintf(stderr, "in=%g out=%g env=%g\n", static_cast<double>(frame[0]),
                   static_cast<double>(frame[0] * envelope_), envelope_);
    }
#endif
    frame[0] = static_cast<float>(frame[0] * envelope_);
    frame[1] = static_cast<float>(frame[1] * envelope_);
  }
}

// ------------------------------------------------------------------- loudness
void LoudnessMeter::prepare(double sample_rate) {
  sample_rate_ = sample_rate;
  // BS.1770 K-weighting: high shelf (+4 dB above ~1.5 kHz) then a high-pass.
  shelf_l_.design(BiquadKind::kHighShelf, sample_rate, 1500.0, 0.707, 4.0);
  shelf_r_ = shelf_l_;
  hp_l_.design(BiquadKind::kHighPass, sample_rate, 38.0, 0.5, 0.0);
  hp_r_ = hp_l_;
  block_frames_ = static_cast<int>(sample_rate * 0.1);  // 100 ms blocks
  if (block_frames_ < 1) block_frames_ = 1;
  block_energy_.assign(30, 0.0);  // 30 blocks = 3 s short-term window
  reset();
}

void LoudnessMeter::reset() {
  shelf_l_.reset();
  shelf_r_.reset();
  hp_l_.reset();
  hp_r_.reset();
  std::fill(block_energy_.begin(), block_energy_.end(), 0.0);
  block_write_ = 0;
  block_fill_ = 0;
  block_sum_ = 0.0;
  lufs_ = -70.0f;
}

void LoudnessMeter::process(const float* interleaved, int frames, int channels) {
  const int ch = channels < 1 ? 1 : channels;
  for (int i = 0; i < frames; ++i) {
    const float* frame = interleaved + static_cast<size_t>(i) * static_cast<size_t>(ch);
    const double l = shelf_l_.process(frame[0]);
    const double r = ch > 1 ? shelf_r_.process(frame[1]) : l;
    const double kl = hp_l_.process(l);
    const double kr = hp_r_.process(r);
    block_sum_ += kl * kl + kr * kr;
    if (++block_fill_ >= block_frames_) {
      block_energy_[block_write_] = block_sum_ / static_cast<double>(block_frames_);
      block_write_ = (block_write_ + 1) % block_energy_.size();
      block_fill_ = 0;
      block_sum_ = 0.0;
      double total = 0.0;
      for (const double e : block_energy_) total += e;
      total /= static_cast<double>(block_energy_.size());
      // -0.691 dB offset for the K-weighting gain with stereo channels.
      lufs_ = total > 1e-12
                  ? static_cast<float>(-0.691 + 10.0 * std::log10(total))
                  : -70.0f;
    }
  }
}

}  // namespace dwh
