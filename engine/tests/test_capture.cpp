// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-REC-01/03/05: live input capture.
//
// These tests push real samples through the capture ring exactly as the Android
// record thread would, then read the resulting WAV back and check its contents.
// Nothing here inspects internal counters to decide whether capture worked: the
// file on disk is the evidence.
#include "test_harness.h"

#include <cmath>
#include <cstdio>
#include <filesystem>
#include <string>
#include <vector>

#include "audio/audio_capture.h"
#include "media/audio_decoder.h"

namespace {

std::string temp_path(const char* name) {
  return (std::filesystem::temp_directory_path() / name).string();
}

/// A block of interleaved stereo sine at `amplitude`.
std::vector<float> block(int frames, double hz, float amplitude, int64_t start_frame) {
  std::vector<float> out(static_cast<size_t>(frames) * 2, 0.0f);
  for (int i = 0; i < frames; ++i) {
    const auto v = static_cast<float>(
        amplitude * std::sin(2.0 * 3.14159265358979 * hz *
                             static_cast<double>(start_frame + i) / 48000.0));
    out[static_cast<size_t>(i) * 2] = v;
    out[static_cast<size_t>(i) * 2 + 1] = v;
  }
  return out;
}

}  // namespace

TEST(capture_writes_a_readable_wav_from_pushed_samples) {
  dwh::AudioCapture cap;
  const std::string path = temp_path("dhwoni_capture_basic.wav");
  std::filesystem::remove(path);
  std::filesystem::remove(path + ".part");

  std::string error;
  CHECK(cap.start(path, 48000, 2, dwh::WavFormat::kPcm24, &error));
  CHECK(cap.state() == dwh::CaptureState::kRecording);

  // Ten blocks of 512 frames, exactly as a record thread would deliver them.
  const int block_frames = 512;
  for (int i = 0; i < 10; ++i) {
    const auto b = block(block_frames, 440.0, 0.5f, static_cast<int64_t>(i) * block_frames);
    cap.push(b.data(), block_frames);
    cap.pump();
  }

  CHECK(cap.frames_captured() == 10 * block_frames);
  CHECK(cap.overruns() == 0);
  CHECK(cap.peak_db() > -9.0f);  // 0.5 amplitude is about -6 dBFS

  CHECK(cap.stop(&error));
  CHECK(error.empty());
  CHECK(cap.state() == dwh::CaptureState::kIdle);

  // Re-open the file and prove the audio is really there.
  dwh::AudioBuffer decoded;
  dwh::MediaInfo info;
  std::string decode_error;
  CHECK(dwh::decode_media(path, 48000, &decoded, &info, &decode_error) == 0);
  CHECK(decoded.sample_rate == 48000);
  CHECK(decoded.num_channels() == 2);
  CHECK_EQ(decoded.frames(), static_cast<int64_t>(10 * block_frames));

  // The tone must not be silent.
  float peak = 0.0f;
  for (const auto& channel : decoded.channels) {
    for (float v : channel) {
      const float a = std::fabs(v);
      if (a > peak) peak = a;
    }
  }
  CHECK(peak > 0.4f);
  CHECK(peak < 0.6f);

  // A clean stop leaves no .part file behind.
  CHECK(!std::filesystem::exists(path + ".part"));
  std::filesystem::remove(path);
}

TEST(capture_keeps_a_partial_file_when_aborted) {
  dwh::AudioCapture cap;
  const std::string path = temp_path("dhwoni_capture_abort.wav");
  std::filesystem::remove(path);
  std::filesystem::remove(path + ".part");

  std::string error;
  CHECK(cap.start(path, 48000, 2, dwh::WavFormat::kPcm24, &error));
  const auto b = block(2048, 220.0, 0.3f, 0);
  cap.push(b.data(), 2048);
  cap.pump();

  // Simulate a kill: abort, do not finalise.
  cap.abort();
  CHECK(cap.state() == dwh::CaptureState::kIdle);

  // R-REC-05: the take must be identifiable, not silently lost and not
  // masquerading as a complete file.
  CHECK(std::filesystem::exists(path + ".part"));
  CHECK(!std::filesystem::exists(path));
  std::filesystem::remove(path + ".part");
}

TEST(capture_rejects_start_while_recording) {
  dwh::AudioCapture cap;
  const std::string path = temp_path("dhwoni_capture_dup.wav");
  std::string error;
  CHECK(cap.start(path, 48000, 2, dwh::WavFormat::kPcm24, &error));
  CHECK(!cap.start(path, 48000, 2, dwh::WavFormat::kPcm24, &error));
  CHECK(error.find("already recording") != std::string::npos);
  cap.abort();
  std::filesystem::remove(path + ".part");
}

TEST(capture_rejects_impossible_formats) {
  dwh::AudioCapture cap;
  std::string error;
  CHECK(!cap.start(temp_path("x.wav"), 0, 2, dwh::WavFormat::kPcm24, &error));
  CHECK(!cap.start(temp_path("x.wav"), 48000, 0, dwh::WavFormat::kPcm24, &error));
  CHECK(!cap.start(temp_path("x.wav"), 48000, 9, dwh::WavFormat::kPcm24, &error));
  CHECK(!error.empty());
}

TEST(capture_ignores_pushes_when_idle) {
  dwh::AudioCapture cap;
  const auto b = block(256, 440.0, 0.5f, 0);
  // Must be a harmless no-op, not a crash or a stray file.
  cap.push(b.data(), 256);
  CHECK(cap.frames_captured() == 0);
  CHECK(cap.state() == dwh::CaptureState::kIdle);
}

TEST(capture_ring_overflow_is_counted_not_hidden) {
  dwh::AudioCapture cap;
  const std::string path = temp_path("dhwoni_capture_overrun.wav");
  std::filesystem::remove(path);
  std::filesystem::remove(path + ".part");
  std::string error;
  CHECK(cap.start(path, 48000, 2, dwh::WavFormat::kPcm24, &error));

  // Never pump: push far more than the two-second ring can hold.
  const int block_frames = 512;
  const auto b = block(block_frames, 440.0, 0.2f, 0);
  const int pushes = (48000 * 2 / block_frames) * 3;
  for (int i = 0; i < pushes; ++i) cap.push(b.data(), block_frames);

  // Dropping samples is acceptable; losing count of them is not.
  CHECK(cap.overruns() > 0);
  CHECK(cap.frames_captured() < static_cast<int64_t>(pushes) * block_frames);

  cap.abort();
  std::filesystem::remove(path + ".part");
}

TEST(capture_drains_completely_before_finalising) {
  dwh::AudioCapture cap;
  const std::string path = temp_path("dhwoni_capture_drain.wav");
  std::filesystem::remove(path);
  std::filesystem::remove(path + ".part");
  std::string error;
  CHECK(cap.start(path, 48000, 2, dwh::WavFormat::kPcm24, &error));

  const auto b = block(4096, 440.0, 0.4f, 0);
  cap.push(b.data(), 4096);
  // Do NOT pump: stop() must flush whatever is still in the ring, or the tail
  // of every take would be silently truncated.
  CHECK(cap.stop(&error));

  dwh::AudioBuffer decoded;
  dwh::MediaInfo info;
  std::string decode_error;
  CHECK(dwh::decode_media(path, 48000, &decoded, &info, &decode_error) == 0);
  CHECK_EQ(decoded.frames(), static_cast<int64_t>(4096));
  std::filesystem::remove(path);
}

TEST(probe_of_a_zero_frame_file_does_not_recurse) {
  // Regression: probe_media measured levels by calling decode_media, which
  // called probe_media again, recursing until the stack overflowed. Any
  // zero-frame or very short WAV — including an interrupted take — crashed the
  // host process. The probe of such a file must simply report zero frames.
  dwh::AudioCapture cap;
  const std::string path = temp_path("dhwoni_zero_frame.wav");
  std::filesystem::remove(path);
  std::filesystem::remove(path + ".part");
  std::string error;
  CHECK(cap.start(path, 48000, 2, dwh::WavFormat::kPcm24, &error));
  CHECK(cap.stop(&error));

  dwh::MediaInfo info;
  std::string probe_error;
  const int rc = dwh::probe_media(path, &info, &probe_error);
  CHECK_EQ(rc, 0);
  CHECK_EQ(info.frames, static_cast<int64_t>(0));
  CHECK_EQ(info.sample_rate, 48000);
  CHECK_EQ(info.channels, 2);
  std::filesystem::remove(path);
}

TEST(probe_of_a_tiny_file_measures_levels_without_recursing) {
  // A one-block file exercises the level-measuring path that used to recurse.
  dwh::AudioCapture cap;
  const std::string path = temp_path("dhwoni_tiny.wav");
  std::filesystem::remove(path);
  std::filesystem::remove(path + ".part");
  std::string error;
  CHECK(cap.start(path, 48000, 2, dwh::WavFormat::kPcm24, &error));
  const std::vector<float> block(2 * 64, 0.25f);
  cap.push(block.data(), 64);
  cap.pump();
  CHECK(cap.stop(&error));

  dwh::MediaInfo info;
  std::string probe_error;
  CHECK_EQ(dwh::probe_media(path, &info, &probe_error), 0);
  CHECK_EQ(info.frames, static_cast<int64_t>(64));
  CHECK(info.peak_valid);
  CHECK(info.peak_db > -20.0f);
  std::filesystem::remove(path);
}
