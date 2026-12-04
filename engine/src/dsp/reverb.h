// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Room reverb: four parallel comb filters into two series all-passes per channel
// (Schroeder / Freeverb topology), with a pre-delay, damping and a low cut on
// the wet path. Chosen over a convolution engine because the licence-approved
// set contains no impulse-response dataset and a synthetic room keeps the
// binary small and the cost predictable on mobile CPUs.
#pragma once

#include <vector>

#include "dsp/biquad.h"

namespace dwh {

class RoomReverb {
 public:
  void prepare(double sample_rate, int max_block);
  void reset();
  void set_params(double room, double damping, double width, double predelay_ms, double lowcut_hz,
                  double mix);
  void process(float* interleaved, int frames);

  /// Wet path only, for the sound-design audition bus.
  static constexpr int kCombs = 4;
  static constexpr int kAllPasses = 2;

 private:
  struct Channel {
    std::vector<float> comb[kCombs];
    int comb_pos[kCombs] = {0, 0, 0, 0};
    int comb_len[kCombs] = {1, 1, 1, 1};
    float comb_lp[kCombs] = {0.0f, 0.0f, 0.0f, 0.0f};
    std::vector<float> ap[kAllPasses];
    int ap_pos[kAllPasses] = {0, 0};
    int ap_len[kAllPasses] = {1, 1};
  };

  Channel left_;
  Channel right_;
  std::vector<float> predelay_l_;
  std::vector<float> predelay_r_;
  int predelay_len_ = 1;
  int predelay_pos_ = 0;
  Biquad lowcut_l_;
  Biquad lowcut_r_;
  double sample_rate_ = 48000.0;
  double feedback_ = 0.55;
  double damping_ = 0.45;
  double width_ = 1.0;
  double mix_ = 0.28;
};

}  // namespace dwh
