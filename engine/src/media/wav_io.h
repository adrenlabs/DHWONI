// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// WAV / BWF writer and reader. The writer emits a single in-memory header
// (fmt EXTENSIBLE for >2 channels or float, optional bext chunk, data chunk with
// placeholder sizes patched on close), which is what the ASan build caught the
// old fixed-size stack copy doing wrong.
#pragma once

#include <cstdint>
#include <cstdio>
#include <string>
#include <vector>

namespace dwh {

enum class WavFormat : int { kPcm16 = 0, kPcm24 = 1, kPcm32 = 2, kFloat32 = 3 };

class WavWriter {
 public:
  WavWriter();
  ~WavWriter();

  /// Open `path` and write the header. Atomic: writes to `path.part` and renames
  /// on finalize().
  bool open(const std::string& path, int sample_rate, int channels, WavFormat format,
            const std::string& description = std::string());
  /// Interleaved float input in [-1, 1]; converted to the target format.
  bool write(const float* interleaved, int64_t frames);
  bool finalize();
  void abort();
  /// Keeps the partial file for recovery instead of deleting it.
  ///
  /// Closes the handle and **patches the header with the bytes actually
  /// written**, then leaves the file under `path + ".part"`. This is what makes
  /// a killed recording recoverable: without the patch the played-back length
  /// would be whatever the placeholder header claimed.
  bool salvage();
  bool is_open() const { return file_ != nullptr; }
  int64_t frames_written() const { return frames_written_; }
  const std::string& error() const { return error_; }

 private:
  bool write_header();

  std::FILE* file_ = nullptr;
  std::string path_;
  std::string temp_path_;
  int sample_rate_ = 48000;
  int channels_ = 2;
  WavFormat format_ = WavFormat::kPcm24;
  int bits_ = 24;
  int64_t frames_written_ = 0;
  int64_t data_bytes_ = 0;
  bool finalized_ = false;
  bool has_bext_ = false;
  std::string bext_description_;
  std::string error_;
  std::vector<uint8_t> scratch_;
};

/// Read interleaved float from a WAV file into `out` (deinterleaved by caller if
/// needed). Returns 0 on success.
int wav_read(const std::string& path, std::vector<float>* out_interleaved, int* out_sample_rate,
             int* out_channels, int* out_bit_depth, int64_t* out_frames, std::string* error);

/// Write a short diagnostic tone; used by the tool and the integration tests.
bool wav_write_test_tone(const std::string& path, int sample_rate, double seconds,
                         double frequency, double amplitude, int channels = 2);

/// Read only the WAV header: rates, channels, bit depth and the frame count the
/// header *claims*, without touching the sample data.
///
/// The decoder needs this to apply admission limits before it allocates
/// anything (R-MED-06). Reading the whole file first and checking afterwards is
/// not admission control — it is a crash with extra steps.
bool wav_probe_header(const std::string& path, int* sample_rate, int* channels,
                      int* bit_depth, int64_t* frames, std::string* error);

}  // namespace dwh
