// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Channel gain, pan, polarity and mute applied to an interleaved stereo block,
// with per-sample ramps so a live fader move cannot click.
#pragma once

#include "dsp/biquad.h"

namespace dwh {

struct GainPanState {
  PanLaw law = PanLaw::kBalance;
  float gain_db = 0.0f;
  float pan = 0.0f;
  bool mute = false;
  bool polarity_invert = false;
};

/// Apply gain/pan to an interleaved stereo block. `current_gain_db` and
/// `current_pan` are ramped towards the targets so automation and fader moves
/// stay click-free; pass the same values back in on the next call.
///
/// The first call after initialisation must pass `initialised = false`: the ramp
/// then starts from the block's (unity) value instead of from 0 dB, which would
/// attenuate the first block by the full fader amount. Every later call passes
/// `true` and ramps from wherever the previous block ended.
void apply_gain_pan(float* interleaved, int frames, const GainPanState& state, float* current_gain_db,
                    float* current_pan, bool initialised = true);

/// Offline block application without ramping (exporter fast path).
void apply_gain_pan_static(float* interleaved, int frames, const GainPanState& state);

}  // namespace dwh
