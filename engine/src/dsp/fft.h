// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// In-house radix-2 FFT plus a windowed real-input analyser.
//
// Why in-house: the approved dependency policy allows only MIT/Apache-2.0, which
// rules out kissfft (BSD-3) and FFTW (GPL). Dhwoni only needs forward transforms
// of <= 8192-point windows (spectrum display, de-esser detection), so a compact
// iterative implementation is sufficient and fully testable.
#pragma once

#include <complex>
#include <cstddef>
#include <memory>
#include <vector>

namespace dwh {

class Fft {
 public:
  /// n must be a power of two >= 2.
  explicit Fft(size_t n);

  size_t size() const { return n_; }

  void forward(std::complex<float>* data) const;
  void inverse(std::complex<float>* data) const;

  /// Real input -> magnitude spectrum (n/2 + 1 bins).
  void magnitude_spectrum(const float* input, float* magnitude_out) const;

 private:
  size_t n_;
  size_t levels_;
  std::vector<std::complex<float>> twiddle_;
  std::vector<size_t> bit_reverse_;
};

/// Streaming analyser with a Hann window and dB conversion, used by the plugin
/// editor's spectrum display.
class SpectrumAnalyzer {
 public:
  void prepare(size_t fft_size, float sample_rate);
  void push(const float* mono, size_t frames);
  void compute_db(std::vector<float>* out_db) const;
  size_t bin_count() const { return fft_ ? fft_->size() / 2 + 1 : 0; }
  float bin_frequency(size_t bin) const;
  void reset();

 private:
  std::unique_ptr<Fft> fft_;
  std::vector<float> window_;
  std::vector<float> history_;
  mutable std::vector<std::complex<float>> scratch_;
  float sample_rate_ = 48000.0f;
  size_t write_pos_ = 0;
  bool filled_ = false;
};

}  // namespace dwh
