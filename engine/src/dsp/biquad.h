// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Biquad filter section with RBJ cookbook coefficients plus the gate/expander
// envelope and a smoothed parameter holder shared by every DSP block.
#pragma once

#include <cmath>
#include <cstdint>

namespace dwh {

constexpr double kPi = 3.14159265358979323846;

/// One-pole parameter smoother (linear ramp per sample, 5 ms default).
class SmoothedParam {
 public:
  void prepare(double sample_rate, double seconds = 0.005) {
    const double samples = sample_rate * seconds;
    coeff_ = samples <= 1.0 ? 1.0 : 1.0 - std::exp(-1.0 / samples);
  }
  void reset(double value) {
    current_ = value;
    target_ = value;
  }
  void set_target(double value) { target_ = value; }
  void snap(double value) {
    current_ = value;
    target_ = value;
  }
  double next() {
    current_ += (target_ - current_) * coeff_;
    if (std::fabs(target_ - current_) < 1e-9) current_ = target_;
    return current_;
  }
  double value() const { return current_; }
  bool settled() const { return std::fabs(current_ - target_) < 1e-9; }

 private:
  double current_ = 0.0;
  double target_ = 0.0;
  double coeff_ = 0.1;
};

enum class BiquadKind { kLowPass, kHighPass, kBandPass, kPeak, kLowShelf, kHighShelf, kNotch };

class Biquad {
 public:
  void reset() {
    z1_ = z2_ = 0.0;
  }

  /// RBJ audio-EQ-cookbook design. frequency in Hz, gain_db only for peak and
  /// shelf kinds, q is the quality factor.
  void design(BiquadKind kind, double sample_rate, double frequency, double q, double gain_db) {
    kind_ = kind;
    const double nyquist = sample_rate * 0.5;
    if (frequency < 5.0) frequency = 5.0;
    if (frequency > nyquist * 0.98) frequency = nyquist * 0.98;
    if (q < 0.05) q = 0.05;
    const double w0 = 2.0 * kPi * frequency / sample_rate;
    const double cos_w0 = std::cos(w0);
    const double sin_w0 = std::sin(w0);
    const double alpha = sin_w0 / (2.0 * q);
    const double a = std::pow(10.0, gain_db / 40.0);
    double b0 = 1.0, b1 = 0.0, b2 = 0.0, a0 = 1.0, a1 = 0.0, a2 = 0.0;

    switch (kind) {
      case BiquadKind::kLowPass:
        b0 = (1.0 - cos_w0) * 0.5;
        b1 = 1.0 - cos_w0;
        b2 = b0;
        a0 = 1.0 + alpha;
        a1 = -2.0 * cos_w0;
        a2 = 1.0 - alpha;
        break;
      case BiquadKind::kHighPass:
        b0 = (1.0 + cos_w0) * 0.5;
        b1 = -(1.0 + cos_w0);
        b2 = b0;
        a0 = 1.0 + alpha;
        a1 = -2.0 * cos_w0;
        a2 = 1.0 - alpha;
        break;
      case BiquadKind::kBandPass:
        b0 = alpha;
        b1 = 0.0;
        b2 = -alpha;
        a0 = 1.0 + alpha;
        a1 = -2.0 * cos_w0;
        a2 = 1.0 - alpha;
        break;
      case BiquadKind::kNotch:
        b0 = 1.0;
        b1 = -2.0 * cos_w0;
        b2 = 1.0;
        a0 = 1.0 + alpha;
        a1 = -2.0 * cos_w0;
        a2 = 1.0 - alpha;
        break;
      case BiquadKind::kPeak:
        b0 = 1.0 + alpha * a;
        b1 = -2.0 * cos_w0;
        b2 = 1.0 - alpha * a;
        a0 = 1.0 + alpha / a;
        a1 = -2.0 * cos_w0;
        a2 = 1.0 - alpha / a;
        break;
      case BiquadKind::kLowShelf: {
        const double sqrt_a2a = 2.0 * std::sqrt(a) * alpha;
        b0 = a * ((a + 1.0) - (a - 1.0) * cos_w0 + sqrt_a2a);
        b1 = 2.0 * a * ((a - 1.0) - (a + 1.0) * cos_w0);
        b2 = a * ((a + 1.0) - (a - 1.0) * cos_w0 - sqrt_a2a);
        a0 = (a + 1.0) + (a - 1.0) * cos_w0 + sqrt_a2a;
        a1 = -2.0 * ((a - 1.0) + (a + 1.0) * cos_w0);
        a2 = (a + 1.0) + (a - 1.0) * cos_w0 - sqrt_a2a;
        break;
      }
      case BiquadKind::kHighShelf: {
        const double sqrt_a2a = 2.0 * std::sqrt(a) * alpha;
        b0 = a * ((a + 1.0) + (a - 1.0) * cos_w0 + sqrt_a2a);
        b1 = -2.0 * a * ((a - 1.0) + (a + 1.0) * cos_w0);
        b2 = a * ((a + 1.0) + (a - 1.0) * cos_w0 - sqrt_a2a);
        a0 = (a + 1.0) - (a - 1.0) * cos_w0 + sqrt_a2a;
        a1 = 2.0 * ((a - 1.0) - (a + 1.0) * cos_w0);
        a2 = (a + 1.0) - (a - 1.0) * cos_w0 - sqrt_a2a;
        break;
      }
    }
    if (std::fabs(a0) < 1e-12) a0 = 1.0;
    b0_ = b0 / a0;
    b1_ = b1 / a0;
    b2_ = b2 / a0;
    a1_ = a1 / a0;
    a2_ = a2 / a0;
  }

  /// Magnitude response in dB at `frequency` (for EQ curve drawing and tests).
  double magnitude_db(double sample_rate, double frequency) const {
    const double w = 2.0 * kPi * frequency / sample_rate;
    const double cw = std::cos(w);
    const double sw = std::sin(w);
    const double c2 = std::cos(2.0 * w);
    const double s2 = std::sin(2.0 * w);
    const double num_re = b0_ + b1_ * cw + b2_ * c2;
    const double num_im = -(b1_ * sw + b2_ * s2);
    const double den_re = 1.0 + a1_ * cw + a2_ * c2;
    const double den_im = -(a1_ * sw + a2_ * s2);
    const double num = std::sqrt(num_re * num_re + num_im * num_im);
    const double den = std::sqrt(den_re * den_re + den_im * den_im);
    if (den < 1e-12) return 0.0;
    const double mag = num / den;
    return mag > 1e-9 ? 20.0 * std::log10(mag) : -120.0;
  }

  BiquadKind kind() const { return kind_; }

  inline double process(double x) {
    // Transposed direct form II: one state per coefficient pair, stable under
    // coefficient changes between blocks.
    const double y = b0_ * x + z1_;
    z1_ = b1_ * x - a1_ * y + z2_;
    z2_ = b2_ * x - a2_ * y;
    return y;
  }

 private:
  BiquadKind kind_ = BiquadKind::kLowPass;
  double b0_ = 1.0, b1_ = 0.0, b2_ = 0.0, a1_ = 0.0, a2_ = 0.0;
  double z1_ = 0.0, z2_ = 0.0;
};

/// Constant-power pan with a selectable law. Balance is unity at centre, which
/// is the default for post-production tracks; constant power is -3 dB at centre.
enum class PanLaw : int { kConstantPower3dB = 0, kLinear = 1, kBalance = 2 };

void pan_gains(PanLaw law, double pan, double* left, double* right);

}  // namespace dwh
