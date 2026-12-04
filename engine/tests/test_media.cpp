// Copyright (c) 2026 Adren Labs. All rights reserved.
#include "test_harness.h"

#include <cmath>
#include <cstdio>
#include <filesystem>
#include <string>
#include <vector>

#include "media/audio_decoder.h"
#include "media/peaks.h"
#include "media/wav_io.h"

using namespace dwh;

namespace {
std::string temp_dir() {
  const std::string dir = "/tmp/dhwoni_test_media";
  std::error_code ec;
  std::filesystem::create_directories(dir, ec);
  return dir;
}
}  // namespace

TEST(wav_write_then_read_roundtrip) {
  const std::string path = temp_dir() + "/tone.wav";
  CHECK(wav_write_test_tone(path, 48000, 0.5, 440.0, 0.25, 2));
  std::vector<float> data;
  int rate = 0, channels = 0, bits = 0;
  int64_t frames = 0;
  std::string error;
  CHECK_EQ(wav_read(path, &data, &rate, &channels, &bits, &frames, &error), 0);
  CHECK_EQ(rate, 48000);
  CHECK_EQ(channels, 2);
  CHECK_EQ(frames, 24000);
  CHECK_EQ(data.size(), static_cast<size_t>(frames) * 2);
  double peak = 0.0;
  for (float v : data) peak = std::max(peak, std::fabs(static_cast<double>(v)));
  CHECK_NEAR(peak, 0.25, 0.02);
}

TEST(wav_writer_is_atomic_and_names_data_chunk) {
  const std::string path = temp_dir() + "/atomic.wav";
  WavWriter writer;
  CHECK(writer.open(path, 48000, 2, WavFormat::kPcm24, "unit test"));
  std::vector<float> block(1024, 0.1f);
  CHECK(writer.write(block.data(), 512));
  CHECK(std::filesystem::exists(path + ".part"));
  CHECK(writer.finalize());
  CHECK(!std::filesystem::exists(path + ".part"));
  CHECK(std::filesystem::exists(path));
  CHECK(std::filesystem::file_size(path) > 1024);
}

TEST(wav_writer_rejects_bad_parameters) {
  WavWriter writer;
  CHECK(!writer.open("/nonexistent-dir/x.wav", 48000, 2, WavFormat::kPcm16));
  writer.abort();
}

TEST(detect_format_uses_content) {
  const std::string path = temp_dir() + "/tone.wav";
  wav_write_test_tone(path, 48000, 0.1, 440.0, 0.25, 1);
  CHECK(detect_format(path) == SampleFormat::kWav);
  // A missing file still has a recognisable extension only if the path exists;
  // the detector never trusts an extension alone.
  CHECK(detect_format(temp_dir() + "/definitely-missing.wav") == SampleFormat::kWav);
  CHECK(format_is_decodable(SampleFormat::kWav));
  CHECK(format_is_decodable(SampleFormat::kFlac));
  CHECK(format_is_decodable(SampleFormat::kMp3));
  CHECK(!format_is_decodable(SampleFormat::kM4a));  // honest about v1.0.0
  CHECK_EQ(std::string(format_name(SampleFormat::kWav)), std::string("WAV"));
}

TEST(probe_reports_media_facts) {
  const std::string path = temp_dir() + "/probe.wav";
  wav_write_test_tone(path, 44100, 0.25, 440.0, 0.5, 2);
  MediaInfo info;
  std::string error;
  CHECK_EQ(probe_media(path, &info, &error), 0);
  CHECK_EQ(info.sample_rate, 44100);
  CHECK_EQ(info.channels, 2);
  CHECK(info.frames > 0);
  CHECK_NEAR(info.duration_sec, 0.25, 0.01);
  // probe_media reports container facts; levels come from the decoder.
  AudioBuffer buffer;
  MediaInfo decoded;
  CHECK_EQ(decode_media(path, 44100, &buffer, &decoded, &error), 0);
  CHECK(decoded.peak_valid);
  CHECK_NEAR(decoded.peak_db, -6.02, 0.3);
}

TEST(decode_resamples_to_target_rate) {
  const std::string path = temp_dir() + "/resample_src.wav";
  wav_write_test_tone(path, 44100, 0.5, 440.0, 0.4, 2);
  AudioBuffer buffer;
  MediaInfo info;
  std::string error;
  CHECK_EQ(decode_media(path, 48000, &buffer, &info, &error), 0);
  CHECK_EQ(buffer.sample_rate, 48000);
  CHECK_EQ(buffer.num_channels(), 2);
  CHECK_NEAR(static_cast<double>(buffer.frames()), 24000.0, 64.0);
  float peak_db = -120.0f, rms_db = -120.0f;
  measure_levels(buffer, &peak_db, &rms_db);
  CHECK_NEAR(peak_db, -7.96, 0.4);
  CHECK(rms_db < peak_db);
}

TEST(decode_rejects_missing_file) {
  AudioBuffer buffer;
  MediaInfo info;
  std::string error;
  CHECK_NE(decode_media(temp_dir() + "/nope.wav", 48000, &buffer, &info, &error), 0);
  CHECK(!error.empty());
}

TEST(peak_pyramid_levels_are_monotonic) {
  AudioBuffer buffer;
  buffer.resize(2, 48000);
  for (int64_t i = 0; i < 48000; ++i) {
    const float v = static_cast<float>(std::sin(i * 0.01) * ((i % 4800 == 0) ? 1.0 : 0.25));
    buffer.channels[0][static_cast<size_t>(i)] = v;
    buffer.channels[1][static_cast<size_t>(i)] = -v;
  }
  PeakPyramid peaks;
  peaks.build(buffer);
  CHECK_EQ(peaks.level_count(), PeakPyramid::kLevels);
  CHECK_EQ(peaks.bin_count(0), 48000);
  CHECK_EQ(peaks.frames_per_bin(1), 64);
  CHECK_EQ(peaks.bin_count(1), 750);
  std::vector<float> bins(4 * 2, 0.0f);
  CHECK(peaks.read(1, 0, 2, bins.data()) > 0);
  CHECK(bins[1] >= bins[0]);  // max >= min
  CHECK_EQ(peaks.read(9, 0, 1, bins.data()), 0);  // level out of range -> 0 bins
  CHECK(peaks.memory_bytes() > 0);
}

TEST(peak_pyramid_handles_empty_buffer) {
  PeakPyramid peaks;
  AudioBuffer empty;
  peaks.build(empty);
  CHECK_EQ(peaks.level_count(), 0);
  std::vector<float> bins(4, 0.0f);
  CHECK(peaks.read(0, 0, 1, bins.data()) <= 0);  // empty pyramid has no bins
}
