// Copyright (c) 2026 Adren Labs. All rights reserved.
#include "dsp/biquad.h"

#include <algorithm>

namespace dwh {

void pan_gains(PanLaw law, double pan, double* left, double* right) {
  pan = std::clamp(pan, -1.0, 1.0);
  const double angle = (pan + 1.0) * 0.25 * kPi;  // 0..pi/2
  switch (law) {
    case PanLaw::kLinear:
      *left = std::cos(angle) * 0.0 + (1.0 - (pan + 1.0) * 0.5) * 1.0;
      *right = (pan + 1.0) * 0.5;
      break;
    case PanLaw::kBalance:
      // Unity at centre, the other side attenuated to silence at hard pan.
      *left = pan > 0.0 ? 1.0 - pan : 1.0;
      *right = pan < 0.0 ? 1.0 + pan : 1.0;
      break;
    case PanLaw::kConstantPower3dB:
    default:
      *left = std::cos(angle);
      *right = std::sin(angle);
      break;
  }
}

}  // namespace dwh
