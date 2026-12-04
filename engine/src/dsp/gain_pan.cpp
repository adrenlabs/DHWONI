// Copyright (c) 2026 Adren Labs. All rights reserved.
#include "dsp/gain_pan.h"

#include <cmath>

namespace dwh {
namespace {
inline float db_to_linear_f(float db) { return db <= -120.0f ? 0.0f : std::pow(10.0f, db / 20.0f); }
}  // namespace

void apply_gain_pan(float* interleaved, int frames, const GainPanState& state,
                    float* current_gain_db, float* current_pan, bool initialised) {
  const float target_gain = state.mute ? -120.0f : state.gain_db;
  const float target_pan = state.pan;
  // A fresh strip starts at unity so the first block is only ramped by the
  // amount the fader actually asks for.
  float g_db = current_gain_db ? *current_gain_db : target_gain;
  float pan = current_pan ? *current_pan : target_pan;
  if (!initialised) {
    g_db = 0.0f;
    pan = 0.0f;
  }
  const float gain_step = (target_gain - g_db) / static_cast<float>(frames > 0 ? frames : 1);
  const float pan_step = (target_pan - pan) / static_cast<float>(frames > 0 ? frames : 1);
  const float polarity = state.polarity_invert ? -1.0f : 1.0f;

  for (int i = 0; i < frames; ++i) {
    g_db += gain_step;
    pan += pan_step;
    const float gain = db_to_linear_f(g_db) * polarity;
    double l = 1.0, r = 1.0;
    pan_gains(state.law, pan, &l, &r);
    float* frame = interleaved + static_cast<size_t>(i) * 2;
    frame[0] = static_cast<float>(frame[0] * gain * l);
    frame[1] = static_cast<float>(frame[1] * gain * r);
  }
  if (current_gain_db) *current_gain_db = target_gain;
  if (current_pan) *current_pan = target_pan;
}

void apply_gain_pan_static(float* interleaved, int frames, const GainPanState& state) {
  const float gain = state.mute ? 0.0f : db_to_linear_f(state.gain_db);
  const float polarity = state.polarity_invert ? -1.0f : 1.0f;
  double l = 1.0, r = 1.0;
  pan_gains(state.law, state.pan, &l, &r);
  const float gl = static_cast<float>(gain * polarity * l);
  const float gr = static_cast<float>(gain * polarity * r);
  for (int i = 0; i < frames; ++i) {
    float* frame = interleaved + static_cast<size_t>(i) * 2;
    frame[0] *= gl;
    frame[1] *= gr;
  }
}

}  // namespace dwh
