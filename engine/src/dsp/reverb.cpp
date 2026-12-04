// Copyright (c) 2026 Adren Labs. All rights reserved.
#include "dsp/reverb.h"

#include <algorithm>
#include <cmath>

namespace dwh {
namespace {
// Freeverb's tuned comb/all-pass lengths at 44.1 kHz, scaled to the real rate.
constexpr int kCombTuning[4] = {1116, 1188, 1277, 1356};
constexpr int kAllPassTuning[2] = {556, 441};
constexpr int kStereoSpread = 23;
}  // namespace

void RoomReverb::prepare(double sample_rate, int max_block) {
  sample_rate_ = sample_rate;
  const double scale = sample_rate / 44100.0;
  for (int c = 0; c < 2; ++c) {
    Channel& ch = c == 0 ? left_ : right_;
    const int spread = c == 0 ? 0 : kStereoSpread;
    for (int i = 0; i < kCombs; ++i) {
      int len = static_cast<int>((kCombTuning[i] + spread) * scale);
      if (len < 8) len = 8;
      ch.comb[i].assign(static_cast<size_t>(len), 0.0f);
      ch.comb_len[i] = len;
      ch.comb_pos[i] = 0;
      ch.comb_lp[i] = 0.0f;
    }
    for (int i = 0; i < kAllPasses; ++i) {
      int len = static_cast<int>((kAllPassTuning[i] + spread) * scale);
      if (len < 4) len = 4;
      ch.ap[i].assign(static_cast<size_t>(len), 0.0f);
      ch.ap_len[i] = len;
      ch.ap_pos[i] = 0;
    }
  }
  const int predelay_cap = static_cast<int>(sample_rate * 0.25) + std::max(max_block, 1) + 4;
  predelay_l_.assign(static_cast<size_t>(predelay_cap), 0.0f);
  predelay_r_.assign(static_cast<size_t>(predelay_cap), 0.0f);
  predelay_len_ = predelay_cap;
  set_params(55.0, 45.0, 100.0, 12.0, 120.0, 28.0);
  reset();
}

void RoomReverb::reset() {
  for (int c = 0; c < 2; ++c) {
    Channel& ch = c == 0 ? left_ : right_;
    for (int i = 0; i < kCombs; ++i) {
      std::fill(ch.comb[i].begin(), ch.comb[i].end(), 0.0f);
      ch.comb_lp[i] = 0.0f;
    }
    for (int i = 0; i < kAllPasses; ++i) std::fill(ch.ap[i].begin(), ch.ap[i].end(), 0.0f);
  }
  std::fill(predelay_l_.begin(), predelay_l_.end(), 0.0f);
  std::fill(predelay_r_.begin(), predelay_r_.end(), 0.0f);
  predelay_pos_ = 0;
  lowcut_l_.reset();
  lowcut_r_.reset();
}

void RoomReverb::set_params(double room, double damping, double width, double predelay_ms,
                            double lowcut_hz, double mix) {
  // room 0..100 % maps to comb feedback 0.70..0.94, which is the stable range.
  feedback_ = 0.70 + std::clamp(room, 0.0, 100.0) / 100.0 * 0.24;
  damping_ = std::clamp(damping, 0.0, 100.0) / 100.0;
  width_ = std::clamp(width, 0.0, 100.0) / 100.0;
  mix_ = std::clamp(mix, 0.0, 100.0) / 100.0;
  int predelay = static_cast<int>(sample_rate_ * predelay_ms / 1000.0);
  if (predelay < 0) predelay = 0;
  if (predelay > predelay_len_ - 1) predelay = predelay_len_ - 1;
  predelay_pos_ = predelay;
  lowcut_l_.design(BiquadKind::kHighPass, sample_rate_, std::max(20.0, lowcut_hz), 0.707, 0.0);
  lowcut_r_ = lowcut_l_;
}

void RoomReverb::process(float* interleaved, int frames) {
  if (left_.comb[0].empty()) return;
  const float damp1 = static_cast<float>(damping_ * 0.4);
  const float damp2 = 1.0f - damp1;
  for (int i = 0; i < frames; ++i) {
    float* frame = interleaved + static_cast<size_t>(i) * 2;
    const float in_l = frame[0];
    const float in_r = frame[1];

    // Pre-delay on the wet input.
    const int read = (predelay_pos_ - 1 + predelay_len_) % predelay_len_;
    const float pd_l = predelay_l_[static_cast<size_t>(read)];
    const float pd_r = predelay_r_[static_cast<size_t>(read)];
    predelay_l_[static_cast<size_t>(read)] = in_l;
    predelay_r_[static_cast<size_t>(read)] = in_r;

    float wet_l = 0.0f;
    float wet_r = 0.0f;
    for (int c = 0; c < 2; ++c) {
      Channel& ch = c == 0 ? left_ : right_;
      const float input = c == 0 ? (pd_l + pd_r) * 0.5f : (pd_l - pd_r) * 0.5f;
      float sum = 0.0f;
      for (int k = 0; k < kCombs; ++k) {
        const size_t idx = static_cast<size_t>(ch.comb_pos[k]);
        const float out = ch.comb[k][idx];
        ch.comb_lp[k] = out * damp2 + ch.comb_lp[k] * damp1;
        ch.comb[k][idx] = input * 0.25f + ch.comb_lp[k] * static_cast<float>(feedback_);
        ch.comb_pos[k] = (ch.comb_pos[k] + 1) % ch.comb_len[k];
        sum += out;
      }
      sum *= 0.25f;
      for (int a = 0; a < kAllPasses; ++a) {
        const size_t idx = static_cast<size_t>(ch.ap_pos[a]);
        const float buf = ch.ap[a][idx];
        const float out = -sum + buf;
        ch.ap[a][idx] = sum + buf * 0.5f;
        ch.ap_pos[a] = (ch.ap_pos[a] + 1) % ch.ap_len[a];
        sum = out;
      }
      if (c == 0) wet_l = sum; else wet_r = sum;
    }

    wet_l = static_cast<float>(lowcut_l_.process(wet_l));
    wet_r = static_cast<float>(lowcut_r_.process(wet_r));
    // Stereo width on the wet signal.
    const float mid = (wet_l + wet_r) * 0.5f;
    const float side = (wet_l - wet_r) * 0.5f * static_cast<float>(width_);
    wet_l = mid + side;
    wet_r = mid - side;

    frame[0] = static_cast<float>(in_l * (1.0 - mix_) + wet_l * mix_);
    frame[1] = static_cast<float>(in_r * (1.0 - mix_) + wet_r * mix_);
  }
}

}  // namespace dwh
