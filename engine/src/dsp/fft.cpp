// Copyright (c) 2026 Adren Labs. All rights reserved.
#include "dsp/fft.h"

#include <cmath>

namespace dwh {
namespace {
constexpr float kPi = 3.14159265358979323846f;

void transform(std::complex<float>* data, size_t n, const std::vector<std::complex<float>>& tw,
               const std::vector<size_t>& rev, bool inverse, size_t levels) {
  for (size_t i = 0; i < n; ++i) {
    const size_t j = rev[i];
    if (i < j) std::swap(data[i], data[j]);
  }
  for (size_t level = 1; level <= levels; ++level) {
    const size_t span = size_t{1} << level;
    const size_t half = span >> 1;
    const size_t step = n / span;
    for (size_t start = 0; start < n; start += span) {
      for (size_t k = 0; k < half; ++k) {
        const std::complex<float> w = tw[k * step];
        const std::complex<float> t = (inverse ? std::conj(w) : w) * data[start + k + half];
        const std::complex<float> u = data[start + k];
        data[start + k] = u + t;
        data[start + k + half] = u - t;
      }
    }
  }
}
}  // namespace

Fft::Fft(size_t n) : n_(n) {
  if (n_ < 2) n_ = 2;
  // Round down to a power of two if the caller passed something else.
  size_t p = 1;
  while (p * 2 <= n_) p *= 2;
  n_ = p;
  levels_ = 0;
  while ((size_t{1} << levels_) < n_) ++levels_;

  twiddle_.resize(n_ / 2);
  for (size_t k = 0; k < n_ / 2; ++k) {
    const float angle = -2.0f * kPi * static_cast<float>(k) / static_cast<float>(n_);
    twiddle_[k] = std::complex<float>(std::cos(angle), std::sin(angle));
  }
  bit_reverse_.resize(n_);
  for (size_t i = 0; i < n_; ++i) {
    size_t x = i;
    size_t r = 0;
    for (size_t b = 0; b < levels_; ++b) {
      r = (r << 1) | (x & 1);
      x >>= 1;
    }
    bit_reverse_[i] = r;
  }
}

void Fft::forward(std::complex<float>* data) const {
  transform(data, n_, twiddle_, bit_reverse_, false, levels_);
}

void Fft::inverse(std::complex<float>* data) const {
  transform(data, n_, twiddle_, bit_reverse_, true, levels_);
  const float scale = 1.0f / static_cast<float>(n_);
  for (size_t i = 0; i < n_; ++i) data[i] *= scale;
}

void Fft::magnitude_spectrum(const float* input, float* magnitude_out) const {
  std::vector<std::complex<float>> buf(n_);
  for (size_t i = 0; i < n_; ++i) buf[i] = std::complex<float>(input[i], 0.0f);
  forward(buf.data());
  const size_t bins = n_ / 2 + 1;
  for (size_t i = 0; i < bins; ++i) magnitude_out[i] = std::abs(buf[i]);
}

void SpectrumAnalyzer::prepare(size_t fft_size, float sample_rate) {
  size_t n = 2;
  while (n < fft_size) n *= 2;
  fft_ = std::make_unique<Fft>(n);
  window_.resize(n);
  for (size_t i = 0; i < n; ++i) {
    window_[i] = 0.5f * (1.0f - std::cos(2.0f * kPi * static_cast<float>(i) /
                                        static_cast<float>(n - 1)));
  }
  history_.assign(n, 0.0f);
  scratch_.assign(n, std::complex<float>(0.0f, 0.0f));
  sample_rate_ = sample_rate > 0 ? sample_rate : 48000.0f;
  write_pos_ = 0;
  filled_ = false;
}

void SpectrumAnalyzer::reset() {
  std::fill(history_.begin(), history_.end(), 0.0f);
  write_pos_ = 0;
  filled_ = false;
}

void SpectrumAnalyzer::push(const float* mono, size_t frames) {
  if (!fft_ || mono == nullptr) return;
  const size_t n = fft_->size();
  for (size_t i = 0; i < frames; ++i) {
    history_[write_pos_] = mono[i];
    write_pos_ = (write_pos_ + 1) % n;
    if (write_pos_ == 0) filled_ = true;
  }
}

void SpectrumAnalyzer::compute_db(std::vector<float>* out_db) const {
  if (!fft_ || out_db == nullptr) return;
  const size_t n = fft_->size();
  const size_t bins = n / 2 + 1;
  out_db->assign(bins, -120.0f);
  std::vector<std::complex<float>> buf(n);
  // Oldest sample first so the window is time ordered.
  const size_t start = filled_ ? write_pos_ : 0;
  for (size_t i = 0; i < n; ++i) {
    const size_t idx = (start + i) % n;
    buf[i] = std::complex<float>(history_[idx] * window_[i], 0.0f);
  }
  fft_->forward(buf.data());
  const float norm = 2.0f / static_cast<float>(n);
  for (size_t b = 0; b < bins; ++b) {
    const float mag = std::abs(buf[b]) * norm;
    (*out_db)[b] = mag > 1e-7f ? 20.0f * std::log10(mag) : -120.0f;
  }
}

float SpectrumAnalyzer::bin_frequency(size_t bin) const {
  if (!fft_) return 0.0f;
  return static_cast<float>(bin) * sample_rate_ / static_cast<float>(fft_->size());
}

}  // namespace dwh
