// Copyright (c) 2026 Adren Labs. All rights reserved.
#include "test_harness.h"

#include <algorithm>
#include <cmath>
#include <vector>

#include "core/rings.h"
#include "dsp/biquad.h"
#include "dsp/delay.h"
#include "dsp/dynamics.h"
#include "dsp/fft.h"
#include "dsp/gain_pan.h"
#include "dsp/resampler.h"
#include "dsp/reverb.h"

using namespace dwh;

namespace {
constexpr double kSr = 48000.0;

std::vector<float> sine(double hz, double seconds, double amp = 0.5) {
  const int64_t n = static_cast<int64_t>(kSr * seconds);
  std::vector<float> out(static_cast<size_t>(n) * 2);
  for (int64_t i = 0; i < n; ++i) {
    const float v = static_cast<float>(amp * std::sin(2.0 * kPi * hz * i / kSr));
    out[static_cast<size_t>(i) * 2] = v;
    out[static_cast<size_t>(i) * 2 + 1] = v;
  }
  return out;
}

double peak(const std::vector<float>& v) {
  double p = 0.0;
  for (float s : v) p = std::max(p, std::fabs(static_cast<double>(s)));
  return p;
}
}  // namespace

TEST(fft_roundtrip_is_lossless) {
  const size_t n = 1024;
  const Fft fft(n);
  CHECK_EQ(fft.size(), n);
  std::vector<std::complex<float>> data(n);
  for (size_t i = 0; i < n; ++i) {
    data[i] = std::complex<float>(static_cast<float>(std::sin(0.01 * i) + 0.25 * i / n), 0.0f);
  }
  const std::vector<std::complex<float>> original = data;
  fft.forward(data.data());
  fft.inverse(data.data());
  double worst = 0.0;
  for (size_t i = 0; i < n; ++i) {
    worst = std::max(worst, std::fabs(static_cast<double>(std::abs(data[i] - original[i]))));
  }
  CHECK(worst < 1e-3);
}

TEST(fft_magnitude_spectrum_finds_a_bin_tone) {
  const size_t n = 1024;
  const Fft fft(n);
  std::vector<float> input(n);
  const size_t target = 64;  // bin 64 => 64 * 48000/1024 = 3000 Hz
  for (size_t i = 0; i < n; ++i) {
    input[i] = static_cast<float>(std::sin(2.0 * kPi * static_cast<double>(target) * i / n));
  }
  std::vector<float> mag(n / 2 + 1, 0.0f);
  fft.magnitude_spectrum(input.data(), mag.data());
  size_t best = 0;
  for (size_t i = 1; i < mag.size(); ++i) {
    if (mag[i] > mag[best]) best = i;
  }
  CHECK_EQ(best, target);
}

TEST(biquad_highpass_attenuates_low_frequency) {
  Biquad biquad;
  biquad.design(BiquadKind::kHighPass, kSr, 1000.0, 0.707, 0.0);
  CHECK(biquad.magnitude_db(kSr, 50.0) < -25.0);
  CHECK(std::fabs(biquad.magnitude_db(kSr, 8000.0)) < 1.0);
}

TEST(biquad_peak_boost_matches_design) {
  Biquad biquad;
  biquad.design(BiquadKind::kPeak, kSr, 2000.0, 1.0, 6.0);
  CHECK_NEAR(biquad.magnitude_db(kSr, 2000.0), 6.0, 0.2);
}

TEST(biquad_is_stable_under_line_signal) {
  Biquad biquad;
  biquad.design(BiquadKind::kLowPass, kSr, 400.0, 0.9, 0.0);
  auto sig = sine(1000.0, 0.5);
  for (float& s : sig) s = static_cast<float>(biquad.process(s));
  CHECK(peak(sig) < 2.0);
}

TEST(pan_law_balance_is_unity_at_centre) {
  double l = 0.0, r = 0.0;
  pan_gains(PanLaw::kBalance, 0.0, &l, &r);
  CHECK_NEAR(l, 1.0, 1e-9);
  CHECK_NEAR(r, 1.0, 1e-9);
}

TEST(pan_law_constant_power_averages_minus_three_db) {
  double l = 0.0, r = 0.0;
  pan_gains(PanLaw::kConstantPower3dB, 0.0, &l, &r);
  CHECK_NEAR(linear_to_db(l), -3.0103, 0.01);
  CHECK_NEAR(linear_to_db(r), -3.0103, 0.01);
}

TEST(pan_hard_left_silences_right) {
  double l = 0.0, r = 0.0;
  pan_gains(PanLaw::kBalance, -1.0, &l, &r);
  CHECK_NEAR(r, 0.0, 1e-6);
  CHECK_NEAR(l, 1.0, 1e-6);
}

TEST(gain_pan_static_applies_gain_and_polarity) {
  auto sig = sine(440.0, 0.05, 0.5);
  GainPanState state;
  state.gain_db = -6.0f;
  state.law = PanLaw::kBalance;
  state.polarity_invert = true;
  apply_gain_pan_static(sig.data(), static_cast<int>(sig.size() / 2), state);
  CHECK(sig[0] <= 0.0f);  // polarity flipped
  CHECK_NEAR(peak(sig), 0.5 * db_to_linear(-6.0), 0.01);
}

TEST(gain_pan_ramp_reaches_target) {
  std::vector<float> block(static_cast<size_t>(256) * 2, 1.0f);
  GainPanState state;
  state.gain_db = -12.0f;
  state.law = PanLaw::kBalance;
  float current_gain = 0.0f;
  float current_pan = 0.0f;
  apply_gain_pan(block.data(), 256, state, &current_gain, &current_pan, false);
  // The ramp starts at unity and lands exactly on the target within one block.
  CHECK(linear_to_db(block[0]) > -0.2);
  CHECK_NEAR(linear_to_db(block.back()), -12.0, 0.2);
  CHECK_NEAR(current_gain, -12.0f, 0.2);
}

TEST(gain_pan_ramp_is_clickless_across_blocks) {
  // Second and later blocks start where the previous one ended, so a fader move
  // cannot produce a step discontinuity.
  std::vector<float> first(static_cast<size_t>(256) * 2, 1.0f);
  GainPanState state;
  state.gain_db = -12.0f;
  state.law = PanLaw::kBalance;
  float current_gain = 0.0f;
  float current_pan = 0.0f;
  apply_gain_pan(first.data(), 256, state, &current_gain, &current_pan, false);
  const float tail = first.back();
  std::vector<float> second(static_cast<size_t>(256) * 2, 1.0f);
  apply_gain_pan(second.data(), 256, state, &current_gain, &current_pan, true);
  CHECK_NEAR(second[0], tail, 0.01);
  CHECK_NEAR(second.back(), tail, 1e-4);
}

TEST(compressor_reduces_loud_signal) {
  Compressor comp;
  comp.prepare(kSr, 512);
  comp.set_params(-20.0, 4.0, 5.0, 100.0, 0.0, 0.0);
  auto sig = sine(440.0, 1.0, 0.8);
  const int64_t frames = static_cast<int64_t>(sig.size() / 2);
  const int64_t processed = (frames / 512) * 512;
  double gr = 0.0;
  for (int64_t i = 0; i + 512 <= frames; i += 512) {
    comp.process(sig.data() + i * 2, 512, &gr);
  }
  CHECK(gr > 3.0);
  // The tail (past the attack time) is compressed; 0.8 in is ~-2 dBFS, -20 dB
  // threshold with 4:1 lands well under unity. Only the samples inside blocks
  // that were actually processed are measured.
  double tail = 0.0;
  for (int64_t i = (processed - 2048) * 2; i < processed * 2; ++i) {
    tail = std::max(tail, std::fabs(static_cast<double>(sig[static_cast<size_t>(i)])));
  }
  CHECK(tail < 0.8 * 0.75);
}

TEST(compressor_leaves_quiet_signal_alone) {
  Compressor comp;
  comp.prepare(kSr, 512);
  comp.set_params(-6.0, 4.0, 5.0, 100.0, 0.0, 0.0);
  auto sig = sine(440.0, 0.5, 0.01);
  double gr = 0.0;
  for (int64_t i = 0; i + 512 <= static_cast<int64_t>(sig.size() / 2); i += 512) {
    comp.process(sig.data() + i * 2, 512, &gr);
  }
  CHECK(gr < 0.5);
  CHECK_NEAR(peak(sig), 0.01, 0.001);
}

TEST(limiter_respects_ceiling) {
  Limiter limiter;
  limiter.prepare(kSr, 512);
  limiter.set_params(-6.0, 80.0, 2.0);
  auto sig = sine(220.0, 1.0, 1.0);
  const int64_t frames = static_cast<int64_t>(sig.size() / 2);
  const int64_t processed = (frames / 512) * 512;
  double gr = 0.0;
  for (int64_t i = 0; i + 512 <= frames; i += 512) {
    limiter.process(sig.data() + i * 2, 512, &gr);
  }
  // The ceiling is hard for everything that went through the limiter.
  double worst = 0.0;
  for (int64_t i = 0; i < processed * 2; ++i) {
    worst = std::max(worst, std::fabs(static_cast<double>(sig[static_cast<size_t>(i)])));
  }
  CHECK(gr > 5.0);
  CHECK(linear_to_db(worst) <= -6.0 + 0.02);
  CHECK(limiter.latency_samples() > 0);
}

TEST(gate_closes_during_silence) {
  Gate gate;
  gate.prepare(kSr, 512);
  gate.set_params(-40.0, 60.0, 1.0, 5.0, 50.0);
  // -80 dBFS: 40 dB below the threshold, so the range (-60 dB) closes it.
  std::vector<float> quiet(static_cast<size_t>(512) * 2, 0.0001f);
  for (int i = 0; i < 60; ++i) gate.process(quiet.data(), 512);
  CHECK(linear_to_db(peak(quiet)) < -70.0);
}

TEST(de_esser_reduces_high_band) {
  DeEsser de;
  de.prepare(kSr, 512);
  de.set_params(6500.0, -30.0, 4.0, 12.0);
  auto sig = sine(7000.0, 0.5, 0.7);
  const double before = peak(sig);
  const int64_t frames = static_cast<int64_t>(sig.size() / 2);
  const int64_t processed = (frames / 512) * 512;
  for (int64_t i = 0; i + 512 <= frames; i += 512) {
    de.process(sig.data() + i * 2, 512);
  }
  // The detector needs a moment to clamp, so the settled tail must be
  // measurably quieter than the whole unprocessed signal.
  double late = 0.0;
  for (int64_t i = (processed - 4800) * 2; i < processed * 2; ++i) {
    late = std::max(late, std::fabs(static_cast<double>(sig[static_cast<size_t>(i)])));
  }
  CHECK(late < before * 0.5);
  CHECK(peak(sig) <= before + 1e-6);
}

TEST(reverb_produces_tail_after_input_stops) {
  RoomReverb reverb;
  reverb.prepare(kSr, 512);
  reverb.set_params(80.0, 30.0, 100.0, 0.0, 100.0, 100.0);
  auto sig = sine(300.0, 0.25, 0.5);
  for (size_t i = 0; i + 1024 <= sig.size(); i += 1024) reverb.process(sig.data() + i, 512);
  std::vector<float> silence(static_cast<size_t>(512) * 2, 0.0f);
  reverb.process(silence.data(), 512);
  CHECK(peak(silence) > 1e-4);
}

TEST(delay_repeats_after_delay_time) {
  StereoDelay delay;
  delay.prepare(kSr, 512);
  delay.set_params(10.0, 50.0, 0.0, 0.0, 100.0);
  std::vector<float> buf(static_cast<size_t>(48000) * 2, 0.0f);
  buf[0] = 1.0f;
  buf[1] = 1.0f;
  for (size_t i = 0; i + 1024 <= buf.size(); i += 1024) delay.process(buf.data() + i, 512);
  // 10 ms at 48 kHz = 480 samples.
  double at_tap = std::fabs(static_cast<double>(buf[static_cast<size_t>(480) * 2]));
  CHECK(at_tap > 0.05);
}

TEST(resampler_doubles_length) {
  Resampler rs;
  CHECK(rs.prepare(24000, 48000, 1));
  const int64_t in_frames = 2400;
  std::vector<float> in(static_cast<size_t>(in_frames), 0.25f);
  std::vector<float> out(static_cast<size_t>(in_frames) * 2 + 64, 0.0f);
  const int64_t written = rs.process(in.data(), in_frames, out.data(),
                                     static_cast<int64_t>(out.size()));
  CHECK(written >= in_frames * 2 - 64);
  CHECK(written <= in_frames * 2 + 8);
}

TEST(resampler_bypass_is_identity) {
  Resampler rs;
  CHECK(rs.prepare(48000, 48000, 2));
  CHECK(rs.bypassed());
  std::vector<float> in(200, 0.5f);
  std::vector<float> out(200, 0.0f);
  const int64_t written = rs.process(in.data(), 100, out.data(), 100);
  CHECK_EQ(written, 100);
  CHECK_NEAR(out[0], 0.5, 1e-6);
}

TEST(spc_ring_preserves_order) {
  SpscRing<int> ring(16);
  const int data[8] = {1, 2, 3, 4, 5, 6, 7, 8};
  CHECK_EQ(ring.write(data, 8), 8u);
  int out[8] = {0};
  CHECK_EQ(ring.read(out, 8), 8u);
  for (int i = 0; i < 8; ++i) CHECK_EQ(out[i], i + 1);
  CHECK(ring.empty());
}

TEST(spc_ring_never_overfills) {
  SpscRing<float> ring(8);
  std::vector<float> in(32, 1.0f);
  const size_t wrote = ring.write(in.data(), in.size());
  CHECK(wrote <= ring.capacity());
  CHECK(ring.full());
  CHECK_EQ(ring.write(in.data(), in.size()), 0u);
}

TEST(loudness_meter_tracks_level) {
  LoudnessMeter meter;
  meter.prepare(kSr);
  auto sig = sine(1000.0, 4.0, 0.5);
  for (size_t i = 0; i + 1024 <= sig.size(); i += 1024) meter.process(sig.data() + i, 512, 2);
  // 0.5 amplitude sine at 1 kHz is roughly -9 LUFS.
  CHECK(meter.short_term_lufs() < -4.0f);
  CHECK(meter.short_term_lufs() > -20.0f);
}
