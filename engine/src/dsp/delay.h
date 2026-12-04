// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Stereo delay with damping in the feedback path and optional ping-pong
// cross-feed. Delay lines are preallocated in prepare().
#pragma once

#include <vector>

#include "dsp/biquad.h"

namespace dwh {

class StereoDelay {
 public:
  void prepare(double sample_rate, int max_block);
  void reset();
  void set_params(double time_ms, double feedback, double damping, double pingpong, double mix);
  void process(float* interleaved, int frames);

 private:
  std::vector<float> line_l_;
  std::vector<float> line_r_;
  int length_ = 1;
  int pos_ = 0;
  int tap_ = 1;
  double feedback_ = 0.35;
  double pingpong_ = 0.0;
  double mix_ = 0.25;
  double damp_coeff_ = 0.5;
  float lp_l_ = 0.0f;
  float lp_r_ = 0.0f;
  double sample_rate_ = 48000.0;
};

}  // namespace dwh
