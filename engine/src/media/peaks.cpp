// Copyright (c) 2026 Adren Labs. All rights reserved.
#include "media/peaks.h"

#include <algorithm>
#include <cmath>

namespace dwh {

void PeakPyramid::clear() {
  levels_.clear();
  frames_ = 0;
  channels_ = 0;
}

void PeakPyramid::build(const AudioBuffer& buffer) { build_from_planar(buffer.channels); }

void PeakPyramid::build_from_planar(const std::vector<std::vector<float>>& channels) {
  clear();
  channels_ = static_cast<int>(channels.size());
  if (channels_ == 0 || channels[0].empty()) return;
  frames_ = static_cast<int64_t>(channels[0].size());
  levels_.resize(kLevels);

  // Level 0: one (min,max) pair per frame per channel.
  std::vector<float>& l0 = levels_[0];
  l0.resize(static_cast<size_t>(frames_) * static_cast<size_t>(channels_) * 2);
  for (int c = 0; c < channels_; ++c) {
    const std::vector<float>& src = channels[static_cast<size_t>(c)];
    for (int64_t i = 0; i < frames_; ++i) {
      const float v = src[static_cast<size_t>(i)];
      const size_t base =
          (static_cast<size_t>(i) * static_cast<size_t>(channels_) + static_cast<size_t>(c)) * 2;
      l0[base] = v;
      l0[base + 1] = v;
    }
  }

  // Higher levels aggregate the previous level (cheap and exact for min/max).
  for (int level = 1; level < kLevels; ++level) {
    const int64_t prev_scale = kLevelScales[level - 1];
    const int64_t factor = kLevelScales[level] / prev_scale;
    const int64_t prev_bins = bin_count(level - 1);
    const int64_t bins = bin_count(level);
    std::vector<float>& dst = levels_[static_cast<size_t>(level)];
    dst.resize(static_cast<size_t>(bins) * static_cast<size_t>(channels_) * 2, 0.0f);
    const std::vector<float>& src = levels_[static_cast<size_t>(level - 1)];
    for (int64_t b = 0; b < bins; ++b) {
      for (int c = 0; c < channels_; ++c) {
        float lo = 1.0f;
        float hi = -1.0f;
        for (int64_t k = 0; k < factor; ++k) {
          const int64_t pb = b * factor + k;
          if (pb >= prev_bins) break;
          const size_t base =
              (static_cast<size_t>(pb) * static_cast<size_t>(channels_) + static_cast<size_t>(c)) * 2;
          lo = std::min(lo, src[base]);
          hi = std::max(hi, src[base + 1]);
        }
        if (lo > hi) {
          lo = 0.0f;
          hi = 0.0f;
        }
        const size_t out =
            (static_cast<size_t>(b) * static_cast<size_t>(channels_) + static_cast<size_t>(c)) * 2;
        dst[out] = lo;
        dst[out + 1] = hi;
      }
    }
  }
}

int64_t PeakPyramid::bin_count(int level) const {
  if (level < 0 || level >= kLevels || frames_ <= 0) return 0;
  const int64_t scale = kLevelScales[level];
  return (frames_ + scale - 1) / scale;
}

int PeakPyramid::frames_per_bin(int level) const {
  if (level < 0 || level >= kLevels) return 1;
  return static_cast<int>(kLevelScales[level]);
}

int PeakPyramid::read(int level, int64_t first_bin, int bins, float* out) const {
  if (level < 0 || level >= kLevels || out == nullptr || bins <= 0) return 0;
  const int64_t total = bin_count(level);
  if (total <= 0 || first_bin >= total) return 0;
  if (first_bin < 0) first_bin = 0;
  const int64_t available = total - first_bin;
  const int n = static_cast<int>(std::min<int64_t>(bins, available));
  if (n <= 0) return 0;
  const std::vector<float>& src = levels_[static_cast<size_t>(level)];
  const size_t stride = static_cast<size_t>(channels_) * 2;
  const size_t offset = static_cast<size_t>(first_bin) * stride;
  const size_t count = static_cast<size_t>(n) * stride;
  if (offset + count > src.size()) return 0;
  std::copy(src.begin() + static_cast<long>(offset),
            src.begin() + static_cast<long>(offset + count), out);
  return n;
}

size_t PeakPyramid::memory_bytes() const {
  size_t total = 0;
  for (const auto& level : levels_) total += level.size() * sizeof(float);
  return total;
}

}  // namespace dwh
