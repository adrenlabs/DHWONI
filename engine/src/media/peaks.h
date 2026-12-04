// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Multiresolution waveform peak pyramid. One bin stores a (min,max) pair per
// channel; level 0 is 1 frame/bin, then 64, 512 and 4096. The UI picks the
// finest level whose bins still land on at least one pixel, so fine transient
// detail is preserved instead of averaged away.
#pragma once

#include <cstdint>
#include <vector>

#include "media/audio_decoder.h"

namespace dwh {

class PeakPyramid {
 public:
  static constexpr int kLevels = 4;
  static constexpr int64_t kLevelScales[kLevels] = {1, 64, 512, 4096};

  void build(const AudioBuffer& buffer);
  void build_from_planar(const std::vector<std::vector<float>>& channels);

  int64_t frames() const { return frames_; }
  int channels() const { return channels_; }
  int level_count() const { return frames_ > 0 ? kLevels : 0; }
  int64_t bin_count(int level) const;
  int frames_per_bin(int level) const;

  /// Copy `bins` bins of (min,max) pairs per channel into `out`.
  int read(int level, int64_t first_bin, int bins, float* out) const;

  size_t memory_bytes() const;
  void clear();

 private:
  std::vector<std::vector<float>> levels_;
  int64_t frames_ = 0;
  int channels_ = 0;
};

}  // namespace dwh
