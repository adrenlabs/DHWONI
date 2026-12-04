// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Media decoding facade. Always decodes to planar float32 at the engine rate.
//
// Backends (see docs/DEPENDENCY_INVENTORY.md):
//   WAV / RF64 / AIFF / AIFC : in-house reader plus the WAV path above
//   FLAC                     : dr_flac  (public domain / MIT-0)
//   MP3                      : dr_mp3   (public domain / MIT-0)
//   AAC / M4A                : not decoded natively in v1.0.0; the platform
//                              adapter transcodes via the OS codec and the UI
//                              reports the limitation honestly.
#pragma once

#include <cstdint>
#include <atomic>
#include <string>
#include <vector>

namespace dwh {

enum class SampleFormat : int {
  kUnknown = 0,
  kWav = 1,
  kAiff = 2,
  kFlac = 3,
  kMp3 = 4,
  kM4a = 5,
};

struct MediaInfo {
  int sample_rate = 0;
  int channels = 0;
  int64_t frames = 0;
  int bit_depth = 0;
  SampleFormat format = SampleFormat::kUnknown;
  double duration_sec = 0.0;
  float peak_db = -120.0f;
  float rms_db = -120.0f;
  bool peak_valid = false;
  std::string codec_name;
};

/// Planar float buffer holding an entire decoded asset.
struct AudioBuffer {
  std::vector<std::vector<float>> channels;
  int sample_rate = 0;

  int64_t frames() const {
    return channels.empty() ? 0 : static_cast<int64_t>(channels[0].size());
  }
  int num_channels() const { return static_cast<int>(channels.size()); }
  void clear() {
    channels.clear();
    sample_rate = 0;
  }
  void resize(int ch, int64_t frames) {
    channels.assign(static_cast<size_t>(ch), std::vector<float>(static_cast<size_t>(frames), 0.0f));
  }
};

/// Detect the container by extension plus magic bytes; never trust the
/// extension alone.
SampleFormat detect_format(const std::string& path);

/// Probe without decoding all samples.
int probe_media(const std::string& path, MediaInfo* out, std::string* error);

/// Hard admission limits for media the engine will decode (R-MED-06).
///
/// These are stated here, next to the decoder, because they are properties of
/// what the engine can actually hold: 8 channels * 5 minutes * 96 kHz is
/// already ~1.1 GB of planar float, and a longer or wider stream would exhaust
/// memory on a phone before the user saw an error.
struct ImportLimits {
  static constexpr int kMaxChannels = 8;
  static constexpr int kMinSampleRate = 8000;
  static constexpr int kMaxSampleRate = 192000;
  /// 5 hours. Generous for music, and bounded so memory is predictable.
  static constexpr int64_t kMaxDurationSeconds = 5 * 60 * 60;
  /// Ceiling on decoded planar float bytes (~1.1 GiB at the widest settings).
  static constexpr int64_t kMaxDecodedBytes = 1200LL * 1024 * 1024;
};

/// Cooperative cancellation for import (A-07).
///
/// The importer runs on the UI isolate, so a cancel has to be observable from a
/// thread that is not the one doing the work: the flag is atomic and the decode
/// polls it between phases. Cancelling is *checked, not deferred*: a cancelled
/// import frees everything it had allocated and registers no asset, so the
/// document never sees a half-imported file.
struct DecodeCancel {
  std::atomic<bool> requested{false};
  void cancel() { requested.store(true, std::memory_order_release); }
  bool cancelled() const { return requested.load(std::memory_order_acquire); }
  /// Clearing is explicit: atomics are not assignable, and a copy would either
  /// be deleted or (worse, if it compiled) race with a live import.
  void reset() { requested.store(false, std::memory_order_release); }
};

/// Progress of a decode, in frames out of the expected total. Written by the
/// decode, read by the UI. `total` is 0 when the container did not declare one,
/// in which case the reader falls back to an indeterminate state.
struct DecodeProgress {
  std::atomic<int64_t> frames_done{0};
  std::atomic<int64_t> frames_total{0};
  std::atomic<int> phase{0};  // 0 reading, 1 resampling, 2 measuring
  void reset() {
    frames_done.store(0, std::memory_order_release);
    frames_total.store(0, std::memory_order_release);
    phase.store(0, std::memory_order_release);
  }
};

/// Returned by decode_media when a cancel was honoured before completion.
// Matches DWH_ERR_CANCELLED so the C ABI needs no translation.
constexpr int kDecodeCancelled = -10;

/// Decode an entire file to planar float, optionally resampled to target_rate.
/// `cancel` and `progress` are optional; pass them to make the decode
/// interruptible and observable.
int decode_media(const std::string& path, int target_sample_rate, AudioBuffer* out,
                 MediaInfo* info_out, std::string* error, int64_t max_frames = 0,
                 DecodeCancel* cancel = nullptr, DecodeProgress* progress = nullptr);

const char* format_name(SampleFormat f);
bool format_is_decodable(SampleFormat f);

/// Measure peak and RMS across all channels (used for metadata and validation).
void measure_levels(const AudioBuffer& buffer, float* peak_db, float* rms_db);

}  // namespace dwh
