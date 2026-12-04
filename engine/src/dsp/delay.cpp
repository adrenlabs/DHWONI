// Copyright (c) 2026 Adren Labs. All rights reserved.
#include "dsp/delay.h"

#include <algorithm>
#include <cmath>

namespace dwh {

void StereoDelay::prepare(double sample_rate, int max_block) {
  sample_rate_ = sample_rate;
  // 2 s maximum delay plus one block of slack.
  const int cap = static_cast<int>(sample_rate * 2.0) + std::max(max_block, 1) + 4;
  line_l_.assign(static_cast<size_t>(cap), 0.0f);
  line_r_.assign(static_cast<size_t>(cap), 0.0f);
  length_ = cap;
  set_params(250.0, 0.35, 30.0, 0.0, 0.25);
  reset();
}

void StereoDelay::reset() {
  std::fill(line_l_.begin(), line_l_.end(), 0.0f);
  std::fill(line_r_.begin(), line_r_.end(), 0.0f);
  pos_ = 0;
  lp_l_ = 0.0f;
  lp_r_ = 0.0f;
}

void StereoDelay::set_params(double time_ms, double feedback, double damping, double pingpong,
                             double mix) {
  int tap = static_cast<int>(sample_rate_ * time_ms / 1000.0);
  if (tap < 1) tap = 1;
  if (tap > length_ - 1) tap = length_ - 1;
  tap_ = tap;
  feedback_ = std::clamp(feedback, 0.0, 0.95);
  pingpong_ = std::clamp(pingpong, 0.0, 1.0);
  mix_ = std::clamp(mix, 0.0, 1.0);
  // Damping is a one-pole low-pass in the feedback path: 0 % = dark, 100 % = open.
  const double cutoff = 800.0 + (1.0 - std::clamp(damping, 0.0, 1.0)) * 14000.0;
  damp_coeff_ = std::exp(-2.0 * kPi * cutoff / sample_rate_);
}

void StereoDelay::process(float* interleaved, int frames) {
  if (line_l_.empty()) return;
  for (int i = 0; i < frames; ++i) {
    float* frame = interleaved + static_cast<size_t>(i) * 2;
    const int read = (pos_ - tap_ + length_) % length_;
    const float dl = line_l_[static_cast<size_t>(read)];
    const float dr = line_r_[static_cast<size_t>(read)];

    lp_l_ = static_cast<float>(damp_coeff_ * lp_l_ + (1.0 - damp_coeff_) * dl);
    lp_r_ = static_cast<float>(damp_coeff_ * lp_r_ + (1.0 - damp_coeff_) * dr);

    // Ping-pong: feedback crosses channels by the pingpong amount.
    const double fb_l = lp_l_ * (1.0 - pingpong_) + lp_r_ * pingpong_;
    const double fb_r = lp_r_ * (1.0 - pingpong_) + lp_l_ * pingpong_;

    const double in_l = static_cast<double>(frame[0]);
    const double in_r = static_cast<double>(frame[1]);
    line_l_[static_cast<size_t>(pos_)] = static_cast<float>(in_l + fb_l * feedback_);
    line_r_[static_cast<size_t>(pos_)] = static_cast<float>(in_r + fb_r * feedback_);

    frame[0] = static_cast<float>(in_l * (1.0 - mix_) + dl * mix_);
    frame[1] = static_cast<float>(in_r * (1.0 - mix_) + dr * mix_);
    pos_ = (pos_ + 1) % length_;
  }
}

}  // namespace dwh
