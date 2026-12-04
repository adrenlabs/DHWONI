// Copyright (c) 2026 Adren Labs. All rights reserved.
#include "media/audio_decoder.h"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <string>

#include "dsp/resampler.h"
#include "media/wav_io.h"

// The vendored dr_libs headers are used unmodified; silence their warnings so
// the engine's own -Werror policy still applies to first-party code.
#if defined(__GNUC__) || defined(__clang__)
#  pragma GCC diagnostic push
#  pragma GCC diagnostic ignored "-Wall"
#  pragma GCC diagnostic ignored "-Wextra"
#  pragma GCC diagnostic ignored "-Wpedantic"
#  pragma GCC diagnostic ignored "-Wfloat-equal"
#  pragma GCC diagnostic ignored "-Wcast-align"
#  pragma GCC diagnostic ignored "-Wshadow"
#  pragma GCC diagnostic ignored "-Wconversion"
#endif

#if __has_include("dr_flac.h")
#  define DHWONI_HAVE_DR_FLAC 1
#  define DR_FLAC_IMPLEMENTATION
#  include "dr_flac.h"
#endif
#if __has_include("dr_mp3.h")
#  define DHWONI_HAVE_DR_MP3 1
#  define DR_MP3_IMPLEMENTATION
#  include "dr_mp3.h"
#endif

#if defined(__GNUC__) || defined(__clang__)
#  pragma GCC diagnostic pop
#endif

namespace dwh {
namespace {

bool has_magic(const std::string& path, const char* magic, size_t len, size_t offset = 0) {
  std::FILE* f = std::fopen(path.c_str(), "rb");
  if (!f) return false;
  bool ok = false;
  if (std::fseek(f, static_cast<long>(offset), SEEK_SET) == 0) {
    char buf[16] = {0};
    if (std::fread(buf, 1, len, f) == len) ok = std::memcmp(buf, magic, len) == 0;
  }
  std::fclose(f);
  return ok;
}

std::string lower_extension(const std::string& path) {
  const size_t dot = path.find_last_of('.');
  if (dot == std::string::npos) return std::string();
  std::string ext = path.substr(dot + 1);
  for (auto& c : ext) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
  return ext;
}

/// 24-bit big-endian AIFF sample reader is handled by wav_read for WAV; AIFF
/// needs its own container walk.
int read_aiff(const std::string& path, std::vector<float>* out, int* sample_rate, int* channels,
              int* bits, int64_t* frames, std::string* error);

}  // namespace

const char* format_name(SampleFormat f) {
  switch (f) {
    case SampleFormat::kWav: return "WAV";
    case SampleFormat::kAiff: return "AIFF";
    case SampleFormat::kFlac: return "FLAC";
    case SampleFormat::kMp3: return "MP3";
    case SampleFormat::kM4a: return "AAC";
    default: return "UNKNOWN";
  }
}

bool format_is_decodable(SampleFormat f) {
  switch (f) {
    case SampleFormat::kWav:
    case SampleFormat::kAiff:
      return true;
    case SampleFormat::kFlac:
#ifdef DHWONI_HAVE_DR_FLAC
      return true;
#else
      return false;
#endif
    case SampleFormat::kMp3:
#ifdef DHWONI_HAVE_DR_MP3
      return true;
#else
      return false;
#endif
    default:
      return false;
  }
}

SampleFormat detect_format(const std::string& path) {
  // Magic bytes win over the extension: a renamed MP3 must not reach the WAV
  // reader, and a headerless file must not be guessed from its name.
  if (has_magic(path, "RIFF", 4) && has_magic(path, "WAVE", 4, 8)) return SampleFormat::kWav;
  if (has_magic(path, "FORM", 4) && has_magic(path, "AIFF", 4, 8)) return SampleFormat::kAiff;
  if (has_magic(path, "AIFC", 4, 8)) return SampleFormat::kAiff;
  if (has_magic(path, "fLaC", 4)) return SampleFormat::kFlac;
  if (has_magic(path, "ID3", 3)) return SampleFormat::kMp3;
  if (has_magic(path, "ftyp", 4, 4)) return SampleFormat::kM4a;
  // MP3 frame sync (0xFF 0xEx/0xFx)
  if (has_magic(path, "\xFF\xFB", 2) || has_magic(path, "\xFF\xF3", 2) ||
      has_magic(path, "\xFF\xF2", 2)) {
    return SampleFormat::kMp3;
  }
  const std::string ext = lower_extension(path);
  if (ext == "wav" || ext == "rf64") return SampleFormat::kWav;
  if (ext == "aif" || ext == "aiff" || ext == "aifc") return SampleFormat::kAiff;
  if (ext == "flac") return SampleFormat::kFlac;
  if (ext == "mp3") return SampleFormat::kMp3;
  if (ext == "m4a" || ext == "aac" || ext == "mp4") return SampleFormat::kM4a;
  return SampleFormat::kUnknown;
}

void measure_levels(const AudioBuffer& buffer, float* peak_db, float* rms_db) {
  double peak = 0.0;
  double sum_sq = 0.0;
  int64_t count = 0;
  for (const auto& ch : buffer.channels) {
    for (const float v : ch) {
      const double a = std::fabs(static_cast<double>(v));
      if (a > peak) peak = a;
      sum_sq += static_cast<double>(v) * static_cast<double>(v);
      ++count;
    }
  }
  if (peak_db) *peak_db = peak > 1e-6 ? static_cast<float>(20.0 * std::log10(peak)) : -120.0f;
  if (rms_db) {
    *rms_db = (count > 0 && sum_sq > 0.0)
                  ? static_cast<float>(10.0 * std::log10(sum_sq / static_cast<double>(count)))
                  : -120.0f;
  }
}

namespace {

int read_aiff(const std::string& path, std::vector<float>* out, int* sample_rate, int* channels,
              int* bits, int64_t* frames, std::string* error) {
  std::FILE* f = std::fopen(path.c_str(), "rb");
  if (!f) {
    if (error) *error = "cannot open " + path;
    return -1;
  }
  uint8_t hdr[12];
  if (std::fread(hdr, 1, 12, f) != 12 || std::memcmp(hdr, "FORM", 4) != 0) {
    std::fclose(f);
    if (error) *error = "not an AIFF file";
    return -2;
  }
  const bool is_aifc = std::memcmp(hdr + 8, "AIFC", 4) == 0;
  uint8_t chunk[8];
  int ch = 0;
  int rate = 0;
  int depth = 0;
  while (std::fread(chunk, 1, 8, f) == 8) {
    const uint32_t size = (static_cast<uint32_t>(chunk[4]) << 24) |
                          (static_cast<uint32_t>(chunk[5]) << 16) |
                          (static_cast<uint32_t>(chunk[6]) << 8) | chunk[7];
    if (std::memcmp(chunk, "COMM", 4) == 0) {
      std::vector<uint8_t> comm(size);
      if (std::fread(comm.data(), 1, size, f) != size) break;
      ch = static_cast<int>((comm[0] << 8) | comm[1]);
      depth = static_cast<int>((comm[6] << 8) | comm[7]);
      // 80-bit extended float sample rate: reconstruct via exponent+mantissa.
      const uint16_t exp = static_cast<uint16_t>((comm[8] << 8) | comm[9]);
      uint64_t mant = 0;
      for (int i = 0; i < 8; ++i) mant = (mant << 8) | comm[10 + i];
      const double value = std::ldexp(static_cast<double>(mant), exp - 16383 - 63);
      rate = static_cast<int>(std::lround(value));
      if (is_aifc && depth == 0) depth = 16;
      std::fseek(f, static_cast<long>(size % 2), SEEK_CUR);
      continue;
    }
    if (std::memcmp(chunk, "SSND", 4) == 0) {
      std::vector<uint8_t> ssnd(size);
      if (std::fread(ssnd.data(), 1, size, f) != size) break;
      if (ch <= 0 || rate <= 0 || depth <= 0) break;
      const uint32_t offset = (static_cast<uint32_t>(ssnd[0]) << 24) |
                              (static_cast<uint32_t>(ssnd[1]) << 16) |
                              (static_cast<uint32_t>(ssnd[2]) << 8) | ssnd[3];
      const size_t bytes_per = static_cast<size_t>(depth / 8);
      const size_t start = 8 + offset;
      if (start >= ssnd.size()) break;
      const int64_t total = static_cast<int64_t>((ssnd.size() - start) / (bytes_per * ch));
      out->assign(static_cast<size_t>(total) * static_cast<size_t>(ch), 0.0f);
      for (int64_t i = 0; i < total * ch; ++i) {
        const uint8_t* p = ssnd.data() + start + static_cast<size_t>(i) * bytes_per;
        if (bytes_per == 2) {
          const int16_t v = static_cast<int16_t>((p[0] << 8) | p[1]);
          (*out)[static_cast<size_t>(i)] = static_cast<float>(v) / 32768.0f;
        } else if (bytes_per == 3) {
          int32_t v = (static_cast<int32_t>(p[0]) << 16) | (static_cast<int32_t>(p[1]) << 8) | p[2];
          if (v & 0x800000) v |= ~0xFFFFFF;
          (*out)[static_cast<size_t>(i)] = static_cast<float>(v) / 8388608.0f;
        } else if (bytes_per == 4) {
          const int32_t v = (static_cast<int32_t>(p[0]) << 24) | (static_cast<int32_t>(p[1]) << 16) |
                            (static_cast<int32_t>(p[2]) << 8) | p[3];
          (*out)[static_cast<size_t>(i)] =
              static_cast<float>(static_cast<double>(v) / 2147483648.0);
        }
      }
      if (sample_rate) *sample_rate = rate;
      if (channels) *channels = ch;
      if (bits) *bits = depth;
      if (frames) *frames = total;
      std::fclose(f);
      return 0;
    }
    std::fseek(f, static_cast<long>(size + (size % 2)), SEEK_CUR);
  }
  std::fclose(f);
  if (error) *error = "AIFF has no usable SSND chunk";
  return -3;
}

}  // namespace

namespace {

/// Shared body of probe_media.
///
/// `measure_prefix` exists to break a recursion bug: probe_media used to measure
/// levels for compressed formats by calling decode_media, which calls
/// probe_media again. Every file whose levels were not already known recursed
/// until the stack overflowed — a hard crash on any zero-frame or very short
/// WAV. The nested probe now runs with measure_prefix = false.
int probe_media_impl(const std::string& path, MediaInfo* out, std::string* error,
                     bool measure_prefix);

}  // namespace

int probe_media(const std::string& path, MediaInfo* out, std::string* error) {
  return probe_media_impl(path, out, error, true);
}

namespace {

/// Returns a refusal message if the stream is outside the import limits, or
/// null if it may be admitted (R-MED-06). One function so the WAV path, the
/// compressed paths and `decode_media` cannot drift apart.
const char* check_import_limits(int channels, int sample_rate, int64_t frames) {
  if (channels < 1 || channels > ImportLimits::kMaxChannels) {
    return "media has more channels than the import limit allows";
  }
  if (sample_rate < ImportLimits::kMinSampleRate) {
    return "media sample rate is below the 8 kHz import floor";
  }
  if (sample_rate > ImportLimits::kMaxSampleRate) {
    return "media sample rate is above the 192 kHz import ceiling";
  }
  if (frames > 0 &&
      frames / sample_rate > ImportLimits::kMaxDurationSeconds) {
    return "media is longer than the 5 hour import limit";
  }
  if (frames > 0 &&
      frames * static_cast<int64_t>(channels) *
              static_cast<int64_t>(sizeof(float)) >
          ImportLimits::kMaxDecodedBytes) {
    return "media is too large to decode";
  }
  return nullptr;
}

int probe_media_impl(const std::string& path, MediaInfo* out, std::string* error,
                     bool measure_prefix) {
  if (!out) return -1;
  MediaInfo info;
  info.format = detect_format(path);
  if (info.format == SampleFormat::kUnknown) {
    if (error) *error = "unrecognised container: " + path;
    return -4;
  }
  info.codec_name = format_name(info.format);

  if (info.format == SampleFormat::kWav) {
    // Admit from the header alone, before a single sample is read (R-MED-06).
    // `wav_read` sizes its buffer from the data-chunk length in the header, so
    // checking after it returns is checking after the allocation — a file that
    // claims two hours at eight channels would take the process down first.
    int hdr_sr = 0;
    int hdr_ch = 0;
    int hdr_bits = 0;
    int64_t hdr_frames = 0;
    std::string hdr_error;
    if (wav_probe_header(path, &hdr_sr, &hdr_ch, &hdr_bits, &hdr_frames, &hdr_error)) {
      if (const char* refusal = check_import_limits(hdr_ch, hdr_sr, hdr_frames)) {
        if (error) *error = refusal;
        return -5;
      }
    }
    std::vector<float> raw;
    int sr = 0;
    int ch = 0;
    int bits = 0;
    int64_t frames = 0;
    const int rc = wav_read(path, &raw, &sr, &ch, &bits, &frames, error);
    if (rc != 0) return rc;
    info.sample_rate = sr;
    info.channels = ch;
    info.bit_depth = bits;
    info.frames = frames;
    info.duration_sec = sr > 0 ? static_cast<double>(frames) / sr : 0.0;
    if (ch > 0 && frames > 0) {
      AudioBuffer view;
      view.sample_rate = sr;
      view.resize(ch, frames);
      for (int64_t f = 0; f < frames; ++f) {
        for (int c = 0; c < ch; ++c) {
          view.channels[static_cast<size_t>(c)][static_cast<size_t>(f)] =
              raw[static_cast<size_t>(f * ch + c)];
        }
      }
      measure_levels(view, &info.peak_db, &info.rms_db);
      info.peak_valid = true;
    }
  } else if (info.format == SampleFormat::kAiff) {
    std::vector<float> raw;
    int sr = 0;
    int ch = 0;
    int bits = 0;
    int64_t frames = 0;
    const int rc = read_aiff(path, &raw, &sr, &ch, &bits, &frames, error);
    if (rc != 0) return rc;
    info.sample_rate = sr;
    info.channels = ch;
    info.bit_depth = bits;
    info.frames = frames;
    info.duration_sec = sr > 0 ? static_cast<double>(frames) / sr : 0.0;
    if (ch > 0 && frames > 0) {
      AudioBuffer view;
      view.sample_rate = sr;
      view.resize(ch, frames);
      for (int64_t f = 0; f < frames; ++f) {
        for (int c = 0; c < ch; ++c) {
          view.channels[static_cast<size_t>(c)][static_cast<size_t>(f)] =
              raw[static_cast<size_t>(f * ch + c)];
        }
      }
      measure_levels(view, &info.peak_db, &info.rms_db);
      info.peak_valid = true;
    }
  } else if (info.format == SampleFormat::kFlac) {
#if defined(DHWONI_HAVE_DR_FLAC)
    drflac* flac = drflac_open_file(path.c_str(), nullptr);
    if (!flac) {
      if (error) *error = "dr_flac could not open " + path;
      return -5;
    }
    info.sample_rate = static_cast<int>(flac->sampleRate);
    info.channels = static_cast<int>(flac->channels);
    info.bit_depth = static_cast<int>(flac->bitsPerSample);
    info.frames = static_cast<int64_t>(flac->totalPCMFrameCount);
    info.duration_sec = info.sample_rate > 0
                            ? static_cast<double>(info.frames) / info.sample_rate
                            : 0.0;
    drflac_close(flac);
#else
    if (error) *error = "FLAC support not compiled in";
    return -4;
#endif
  } else if (info.format == SampleFormat::kMp3) {
#if defined(DHWONI_HAVE_DR_MP3)
    drmp3 mp3;
    if (!drmp3_init_file(&mp3, path.c_str(), nullptr)) {
      if (error) *error = "dr_mp3 could not open " + path;
      return -5;
    }
    info.sample_rate = static_cast<int>(mp3.sampleRate);
    info.channels = static_cast<int>(mp3.channels);
    info.bit_depth = 32;
    info.frames = static_cast<int64_t>(drmp3_get_pcm_frame_count(&mp3));
    info.duration_sec = info.sample_rate > 0
                            ? static_cast<double>(info.frames) / info.sample_rate
                            : 0.0;
    drmp3_uninit(&mp3);
#else
    if (error) *error = "MP3 support not compiled in";
    return -4;
#endif
  } else {
    if (error) *error = "AAC/M4A decoding is not available in v1.0.0";
    return -4;
  }

  if (info.channels < 1 || info.channels > ImportLimits::kMaxChannels ||
      info.sample_rate < ImportLimits::kMinSampleRate ||
      info.sample_rate > ImportLimits::kMaxSampleRate) {
    if (error) *error = "implausible stream header (channels or rate out of range)";
    return -5;
  }
  // Duration is bounded before anything is allocated (R-MED-06). A 30-hour
  // stream is not a user error worth tolerating — it cannot be held in memory,
  // and failing here means the failure is reported rather than an OOM crash.
  if (info.frames > 0 && info.sample_rate > 0 &&
      info.frames / info.sample_rate > ImportLimits::kMaxDurationSeconds) {
    if (error) *error = "media is longer than the 5 hour import limit";
    return -6;
  }
  // Compressed formats skip the up-front decode above; measure a bounded prefix
  // (30 s) instead so the level readout stays honest without a full decode.
  if (measure_prefix && !info.peak_valid && format_is_decodable(info.format)) {
    AudioBuffer prefix;
    MediaInfo decoded;
    std::string ignored;
    const int64_t limit = static_cast<int64_t>(info.sample_rate) * 30;
    if (decode_media(path, info.sample_rate, &prefix, &decoded, &ignored, limit) == 0 &&
        prefix.frames() > 0) {
      measure_levels(prefix, &info.peak_db, &info.rms_db);
      info.peak_valid = true;
    }
  }
  *out = info;
  return 0;
}

}  // namespace

int decode_media(const std::string& path, int target_sample_rate, AudioBuffer* out,
                 MediaInfo* info_out, std::string* error, int64_t max_frames,
                 DecodeCancel* cancel, DecodeProgress* progress) {
  // A cancel that arrived before the first byte is read is still a cancel: the
  // caller may have hit CANCEL while the file dialog was closing.
  auto cancelled = [cancel]() { return cancel != nullptr && cancel->cancelled(); };
  if (cancelled()) return kDecodeCancelled;
  if (!out) return -1;
  MediaInfo info;
  // Never re-enter the level-measuring path from here: that is what recursed.
  const int probe = probe_media_impl(path, &info, error, false);
  if (probe != 0) return probe;

  // Admission before allocation (R-MED-06): refuse anything whose planar float
  // form would not fit, rather than attempting it and dying on an OOM.
  {
    const int channels = info.channels > 0 ? info.channels : 1;
    int64_t frames = info.frames;
    if (frames <= 0 && info.duration_sec > 0 && info.sample_rate > 0) {
      frames = static_cast<int64_t>(info.duration_sec * info.sample_rate);
    }
    const int64_t decoded_bytes =
        frames * static_cast<int64_t>(channels) * static_cast<int64_t>(sizeof(float));
    if (progress != nullptr) progress->frames_total.store(frames, std::memory_order_release);
    if (decoded_bytes > ImportLimits::kMaxDecodedBytes) {
      if (error) {
        *error = "media is too large to decode (over " +
                 std::to_string(ImportLimits::kMaxDecodedBytes / (1024 * 1024)) +
                 " MiB of decoded audio)";
      }
      return -6;
    }
  }

  std::vector<float> interleaved;
  if (info.format == SampleFormat::kWav) {
    int sr = 0;
    int ch = 0;
    int bits = 0;
    int64_t frames = 0;
    const int rc = wav_read(path, &interleaved, &sr, &ch, &bits, &frames, error);
    if (rc != 0) return rc;
  } else if (info.format == SampleFormat::kAiff) {
    int sr = 0;
    int ch = 0;
    int bits = 0;
    int64_t frames = 0;
    const int rc = read_aiff(path, &interleaved, &sr, &ch, &bits, &frames, error);
    if (rc != 0) return rc;
  } else if (info.format == SampleFormat::kFlac) {
#if defined(DHWONI_HAVE_DR_FLAC)
    drflac* flac = drflac_open_file(path.c_str(), nullptr);
    if (!flac) {
      if (error) *error = "dr_flac open failed";
      return -5;
    }
    const int64_t total = static_cast<int64_t>(flac->totalPCMFrameCount);
    const int ch = static_cast<int>(flac->channels);
    const int64_t limit = max_frames > 0 ? std::min(total, max_frames) : total;
    interleaved.assign(static_cast<size_t>(limit) * static_cast<size_t>(ch), 0.0f);
    const drflac_uint64 read =
        drflac_read_pcm_frames_f32(flac, static_cast<drflac_uint64>(limit), interleaved.data());
    interleaved.resize(static_cast<size_t>(read) * static_cast<size_t>(ch));
    drflac_close(flac);
#else
    if (error) *error = "FLAC support not compiled in";
    return -4;
#endif
  } else if (info.format == SampleFormat::kMp3) {
#if defined(DHWONI_HAVE_DR_MP3)
    drmp3 mp3;
    if (!drmp3_init_file(&mp3, path.c_str(), nullptr)) {
      if (error) *error = "dr_mp3 open failed";
      return -5;
    }
    const int ch = static_cast<int>(mp3.channels);
    const drmp3_uint64 total = drmp3_get_pcm_frame_count(&mp3);
    const int64_t limit = max_frames > 0 ? std::min<int64_t>(static_cast<int64_t>(total), max_frames)
                                         : static_cast<int64_t>(total);
    interleaved.assign(static_cast<size_t>(limit) * static_cast<size_t>(ch), 0.0f);
    const drmp3_uint64 read =
        drmp3_read_pcm_frames_f32(&mp3, static_cast<drmp3_uint64>(limit), interleaved.data());
    interleaved.resize(static_cast<size_t>(read) * static_cast<size_t>(ch));
    drmp3_uninit(&mp3);
#else
    if (error) *error = "MP3 support not compiled in";
    return -4;
#endif
  } else {
    if (error) *error = "unsupported format for decode";
    return -4;
  }

  if (interleaved.empty()) {
    if (error) *error = "decoded zero samples";
    return -5;
  }

  int64_t frames = static_cast<int64_t>(interleaved.size() / static_cast<size_t>(info.channels));
  if (progress != nullptr) {
    progress->frames_done.store(frames, std::memory_order_release);
    progress->phase.store(1, std::memory_order_release);
  }
  // Reading the file is the part a user actually waits on. Once it is done the
  // remaining work is a linear resample and a level measurement, both of which
  // finish in bounded time for the sizes ImportLimits admits, so this is the
  // point where a cancel is most worth honouring.
  if (cancelled()) return kDecodeCancelled;

  int out_rate = info.sample_rate;
  if (target_sample_rate > 0 && target_sample_rate != info.sample_rate) {
    interleaved = Resampler::resample_interleaved(interleaved, frames, info.channels,
                                                  info.sample_rate, target_sample_rate);
    frames = static_cast<int64_t>(interleaved.size() / static_cast<size_t>(info.channels));
    out_rate = target_sample_rate;
  }

  if (progress != nullptr) progress->phase.store(2, std::memory_order_release);
  if (cancelled()) return kDecodeCancelled;

  out->resize(info.channels, frames);
  for (int64_t i = 0; i < frames; ++i) {
    for (int c = 0; c < info.channels; ++c) {
      out->channels[static_cast<size_t>(c)][static_cast<size_t>(i)] =
          interleaved[static_cast<size_t>(i * info.channels + c)];
    }
  }
  out->sample_rate = out_rate;

  info.frames = frames;
  info.sample_rate = out_rate;
  info.duration_sec = out_rate > 0 ? static_cast<double>(frames) / out_rate : 0.0;
  measure_levels(*out, &info.peak_db, &info.rms_db);
  info.peak_valid = true;
  if (info_out) *info_out = info;
  return 0;
}

}  // namespace dwh
