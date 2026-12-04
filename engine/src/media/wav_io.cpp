// Copyright (c) 2026 Adren Labs. All rights reserved.
#include "media/wav_io.h"

#include <algorithm>
#include <cmath>
#include <cstring>

#ifndef M_PI
#  define M_PI 3.14159265358979323846
#endif

namespace dwh {
namespace {

void put_u16(std::vector<uint8_t>* b, uint16_t v) {
  b->push_back(static_cast<uint8_t>(v & 0xFF));
  b->push_back(static_cast<uint8_t>((v >> 8) & 0xFF));
}
void put_u32(std::vector<uint8_t>* b, uint32_t v) {
  for (int i = 0; i < 4; ++i) b->push_back(static_cast<uint8_t>((v >> (8 * i)) & 0xFF));
}
void put_tag(std::vector<uint8_t>* b, const char* tag) {
  for (int i = 0; i < 4; ++i) b->push_back(static_cast<uint8_t>(tag[i]));
}
uint16_t get_u16(const uint8_t* p) {
  return static_cast<uint16_t>(p[0] | (static_cast<uint16_t>(p[1]) << 8));
}
uint32_t get_u32(const uint8_t* p) {
  return static_cast<uint32_t>(p[0]) | (static_cast<uint32_t>(p[1]) << 8) |
         (static_cast<uint32_t>(p[2]) << 16) | (static_cast<uint32_t>(p[3]) << 24);
}

/// Packs one float sample into the target format.
void pack_sample(float value, WavFormat format, uint8_t* out) {
  switch (format) {
    case WavFormat::kPcm16: {
      const double clamped = std::clamp(static_cast<double>(value), -1.0, 1.0);
      const int32_t v = static_cast<int32_t>(std::lround(clamped * 32767.0));
      out[0] = static_cast<uint8_t>(v & 0xFF);
      out[1] = static_cast<uint8_t>((v >> 8) & 0xFF);
      break;
    }
    case WavFormat::kPcm24: {
      const double clamped = std::clamp(static_cast<double>(value), -1.0, 1.0);
      const int32_t v = static_cast<int32_t>(std::lround(clamped * 8388607.0));
      out[0] = static_cast<uint8_t>(v & 0xFF);
      out[1] = static_cast<uint8_t>((v >> 8) & 0xFF);
      out[2] = static_cast<uint8_t>((v >> 16) & 0xFF);
      break;
    }
    case WavFormat::kPcm32: {
      const double clamped = std::clamp(static_cast<double>(value), -1.0, 1.0);
      const int32_t v = static_cast<int32_t>(std::llround(clamped * 2147483647.0));
      for (int i = 0; i < 4; ++i) out[i] = static_cast<uint8_t>((v >> (8 * i)) & 0xFF);
      break;
    }
    case WavFormat::kFloat32:
    default: {
      std::memcpy(out, &value, sizeof(float));
      break;
    }
  }
}

}  // namespace

WavWriter::WavWriter() = default;

WavWriter::~WavWriter() {
  if (file_ != nullptr) abort();
}

bool WavWriter::open(const std::string& path, int sample_rate, int channels, WavFormat format,
                     const std::string& description) {
  if (file_ != nullptr) {
    error_ = "writer already open";
    return false;
  }
  if (sample_rate < 8000 || sample_rate > 192000 || channels < 1 || channels > 8) {
    error_ = "unsupported sample rate or channel count";
    return false;
  }
  path_ = path;
  temp_path_ = path + ".part";
  sample_rate_ = sample_rate;
  channels_ = channels;
  format_ = format;
  bits_ = format == WavFormat::kPcm16   ? 16
          : format == WavFormat::kPcm24 ? 24
          : format == WavFormat::kPcm32 ? 32
                                        : 32;
  frames_written_ = 0;
  data_bytes_ = 0;
  finalized_ = false;
  bext_description_ = description;
  has_bext_ = !description.empty();
  error_.clear();

  // "w+b" (not "wb"): finalize() re-reads the header to patch the chunk sizes,
  // and a write-only stream fails every fread with EACCES-style stream errors.
  file_ = std::fopen(temp_path_.c_str(), "w+b");
  if (file_ == nullptr) {
    error_ = "cannot open " + temp_path_ + " for writing";
    return false;
  }
  if (!write_header()) {
    abort();
    return false;
  }
  return true;
}

bool WavWriter::write_header() {
  std::vector<uint8_t> h;
  h.reserve(1024);

  const bool extensible = channels_ > 2 || format_ == WavFormat::kFloat32;
  const uint32_t data_size = 0xFFFFFFFFu;   // patched on close
  const uint32_t riff_size = 0xFFFFFFFFu;

  put_tag(&h, "RIFF");
  put_u32(&h, riff_size);
  put_tag(&h, "WAVE");

  if (has_bext_) {
    // Broadcast Wave extension: fixed 602-byte payload. The description is
    // trimmed into the first field; the rest is zero-filled as the spec allows.
    std::vector<uint8_t> bext(602, 0);
    const std::string& desc = bext_description_;
    const size_t copy = desc.size() < 255 ? desc.size() : 255;
    std::memcpy(bext.data(), desc.data(), copy);
    put_tag(&h, "bext");
    put_u32(&h, static_cast<uint32_t>(bext.size()));
    h.insert(h.end(), bext.begin(), bext.end());
  }

  put_tag(&h, "fmt ");
  if (extensible) {
    put_u32(&h, 40);
    put_u16(&h, 0xFFFE);  // WAVE_FORMAT_EXTENSIBLE
    put_u16(&h, static_cast<uint16_t>(channels_));
    put_u32(&h, static_cast<uint32_t>(sample_rate_));
    const uint32_t block_align = static_cast<uint32_t>(channels_ * bits_ / 8);
    put_u32(&h, static_cast<uint32_t>(sample_rate_ * static_cast<int>(block_align)));
    put_u16(&h, static_cast<uint16_t>(block_align));
    put_u16(&h, static_cast<uint16_t>(bits_));
    put_u16(&h, 22);  // cbSize
    put_u16(&h, static_cast<uint16_t>(bits_));
    put_u32(&h, (format_ == WavFormat::kFloat32) ? 0x00000003u : 0x00000001u);
    // PCM/float sub-format GUID tail.
    static const uint8_t kGuidTail[14] = {0x00, 0x00, 0x00, 0x00, 0x10, 0x00, 0x80,
                                          0x00, 0x00, 0xAA, 0x00, 0x38, 0x9B, 0x71};
    h.insert(h.end(), kGuidTail, kGuidTail + 14);
  } else {
    put_u32(&h, 16);
    put_u16(&h, 1);  // WAVE_FORMAT_PCM
    put_u16(&h, static_cast<uint16_t>(channels_));
    put_u32(&h, static_cast<uint32_t>(sample_rate_));
    const uint32_t block_align = static_cast<uint32_t>(channels_ * bits_ / 8);
    put_u32(&h, static_cast<uint32_t>(sample_rate_ * static_cast<int>(block_align)));
    put_u16(&h, static_cast<uint16_t>(block_align));
    put_u16(&h, static_cast<uint16_t>(bits_));
  }

  put_tag(&h, "data");
  put_u32(&h, data_size);

  if (std::fwrite(h.data(), 1, h.size(), file_) != h.size()) {
    error_ = "short write of WAV header";
    return false;
  }
  return true;
}

bool WavWriter::write(const float* interleaved, int64_t frames) {
  if (file_ == nullptr) {
    error_ = "writer is not open";
    return false;
  }
  if (frames <= 0) return true;
  const int bytes_per_sample = bits_ / 8;
  const size_t total = static_cast<size_t>(frames) * static_cast<size_t>(channels_) *
                       static_cast<size_t>(bytes_per_sample);
  scratch_.resize(total);
  size_t offset = 0;
  const int64_t samples = frames * channels_;
  for (int64_t i = 0; i < samples; ++i) {
    pack_sample(interleaved[i], format_, scratch_.data() + offset);
    offset += static_cast<size_t>(bytes_per_sample);
  }
  if (std::fwrite(scratch_.data(), 1, total, file_) != total) {
    error_ = "short write of audio data (storage full?)";
    return false;
  }
  frames_written_ += frames;
  data_bytes_ += static_cast<int64_t>(total);
  return true;
}

bool WavWriter::finalize() {
  if (file_ == nullptr) return false;
  const long end = std::ftell(file_);
  // Locate the data chunk size field by scanning the header we wrote.
  long data_field = -1;
  std::fseek(file_, 12, SEEK_SET);
  uint8_t hdr[8];
  while (true) {
    if (std::fread(hdr, 1, 8, file_) != 8) break;
    const uint32_t chunk_size = get_u32(hdr + 4);
    const long payload = std::ftell(file_);
    if (std::memcmp(hdr, "data", 4) == 0) {
      data_field = payload - 4;
      break;
    }
    std::fseek(file_, chunk_size, SEEK_CUR);
  }
  if (data_field < 0) {
    error_ = "could not locate data chunk";
    abort();
    return false;
  }
  uint8_t buf[4];
  const uint32_t size = static_cast<uint32_t>(data_bytes_);
  for (int i = 0; i < 4; ++i) buf[i] = static_cast<uint8_t>((size >> (8 * i)) & 0xFF);
  std::fseek(file_, data_field, SEEK_SET);
  const bool ok_size = std::fwrite(buf, 1, 4, file_) == 4;
  std::fseek(file_, 0, SEEK_END);
  const uint32_t riff_size = static_cast<uint32_t>(end - 8);
  for (int i = 0; i < 4; ++i) buf[i] = static_cast<uint8_t>((riff_size >> (8 * i)) & 0xFF);
  std::fseek(file_, 4, SEEK_SET);
  const bool ok_riff = std::fwrite(buf, 1, 4, file_) == 4;
  const bool flushed = std::fflush(file_) == 0;
  const bool closed = std::fclose(file_) == 0;
  file_ = nullptr;
  if (!ok_size || !ok_riff || !flushed || !closed) {
    error_ = "failed to finalize WAV header";
    std::remove(temp_path_.c_str());
    return false;
  }
  if (std::rename(temp_path_.c_str(), path_.c_str()) != 0) {
    error_ = "failed to rename " + temp_path_;
    std::remove(temp_path_.c_str());
    return false;
  }
  finalized_ = true;
  return true;
}

bool WavWriter::salvage() {
  if (file_ == nullptr) return false;
  // Reuse finalize()'s header patch but skip the rename: patch sizes, close,
  // and keep the .part name so the file is clearly an interrupted take.
  const long end = std::ftell(file_);
  long data_field = -1;
  std::fseek(file_, 12, SEEK_SET);
  uint8_t hdr[8];
  while (true) {
    if (std::fread(hdr, 1, 8, file_) != 8) break;
    const uint32_t chunk_size = get_u32(hdr + 4);
    const long payload = std::ftell(file_);
    if (std::memcmp(hdr, "data", 4) == 0) {
      data_field = payload - 4;
      break;
    }
    std::fseek(file_, chunk_size, SEEK_CUR);
  }
  if (data_field < 0) {
    std::fclose(file_);
    file_ = nullptr;
    return false;
  }
  uint8_t buf[4];
  const uint32_t size = static_cast<uint32_t>(data_bytes_);
  for (int i = 0; i < 4; ++i) buf[i] = static_cast<uint8_t>((size >> (8 * i)) & 0xFF);
  std::fseek(file_, data_field, SEEK_SET);
  const bool patched = std::fwrite(buf, 1, 4, file_) == 4;
  // RIFF size field: everything after the first 8 bytes.
  const uint32_t riff_size = static_cast<uint32_t>(end - 8);
  for (int i = 0; i < 4; ++i) buf[i] = static_cast<uint8_t>((riff_size >> (8 * i)) & 0xFF);
  std::fseek(file_, 4, SEEK_SET);
  std::fwrite(buf, 1, 4, file_);
  std::fclose(file_);
  file_ = nullptr;
  return patched;
}

void WavWriter::abort() {
  if (file_ != nullptr) {
    std::fclose(file_);
    file_ = nullptr;
  }
  if (!temp_path_.empty()) std::remove(temp_path_.c_str());
}

bool wav_probe_header(const std::string& path, int* sample_rate, int* channels,
                      int* bit_depth, int64_t* frames, std::string* error) {
  std::FILE* f = std::fopen(path.c_str(), "rb");
  if (f == nullptr) {
    if (error) *error = "cannot open " + path;
    return false;
  }
  std::vector<uint8_t> header(12);
  if (std::fread(header.data(), 1, 12, f) != 12 ||
      std::memcmp(header.data(), "RIFF", 4) != 0 ||
      std::memcmp(header.data() + 8, "WAVE", 4) != 0) {
    std::fclose(f);
    if (error) *error = "not a RIFF/WAVE file";
    return false;
  }
  int ch = 0;
  int sr = 0;
  int bits = 0;
  uint8_t chunk[8];
  while (std::fread(chunk, 1, 8, f) == 8) {
    const uint32_t size = get_u32(chunk + 4);
    if (std::memcmp(chunk, "fmt ", 4) == 0) {
      std::vector<uint8_t> fmt(size);
      if (std::fread(fmt.data(), 1, size, f) != size) break;
      ch = get_u16(fmt.data() + 2);
      sr = static_cast<int>(get_u32(fmt.data() + 4));
      bits = get_u16(fmt.data() + 14);
      if (size % 2) std::fseek(f, 1, SEEK_CUR);
      continue;
    }
    if (std::memcmp(chunk, "data", 4) == 0) {
      const int bytes = bits / 8;
      // The frame count is taken from the header's declared size, *not* from
      // what is on disk: an admitted file must be judged on what it claims, or
      // a truncated header-sized file would slip past the limit.
      const int64_t declared =
          (bytes > 0 && ch > 0) ? static_cast<int64_t>(size) / (bytes * ch) : 0;
      if (sample_rate) *sample_rate = sr;
      if (channels) *channels = ch;
      if (bit_depth) *bit_depth = bits;
      if (frames) *frames = declared;
      std::fclose(f);
      return ch > 0 && sr > 0 && bytes > 0;
    }
    std::fseek(f, static_cast<long>(size + (size % 2)), SEEK_CUR);
  }
  std::fclose(f);
  if (error) *error = "no data chunk";
  return false;
}

int wav_read(const std::string& path, std::vector<float>* out_interleaved, int* out_sample_rate,
             int* out_channels, int* out_bit_depth, int64_t* out_frames, std::string* error) {
  std::FILE* f = std::fopen(path.c_str(), "rb");
  if (f == nullptr) {
    if (error) *error = "cannot open " + path;
    return -1;
  }
  std::vector<uint8_t> header(12);
  if (std::fread(header.data(), 1, 12, f) != 12 || std::memcmp(header.data(), "RIFF", 4) != 0 ||
      std::memcmp(header.data() + 8, "WAVE", 4) != 0) {
    std::fclose(f);
    if (error) *error = "not a RIFF/WAVE file";
    return -2;
  }
  int channels = 0;
  int sample_rate = 0;
  int bits = 0;
  bool is_float = false;
  uint8_t chunk[8];
  while (std::fread(chunk, 1, 8, f) == 8) {
    const uint32_t size = get_u32(chunk + 4);
    if (std::memcmp(chunk, "fmt ", 4) == 0) {
      std::vector<uint8_t> fmt(size);
      if (std::fread(fmt.data(), 1, size, f) != size) break;
      is_float = get_u16(fmt.data()) == 3;
      channels = get_u16(fmt.data() + 2);
      sample_rate = static_cast<int>(get_u32(fmt.data() + 4));
      bits = get_u16(fmt.data() + 14);
      if (size % 2) std::fseek(f, 1, SEEK_CUR);
      continue;
    }
    if (std::memcmp(chunk, "data", 4) == 0) {
      const int bytes = bits / 8;
      if (channels <= 0 || sample_rate <= 0 || bytes <= 0) break;
      const int64_t frames = static_cast<int64_t>(size) / (bytes * channels);
      std::vector<uint8_t> raw(size);
      const size_t got = std::fread(raw.data(), 1, size, f);
      const int64_t frames_got = static_cast<int64_t>(got) / (bytes * channels);
      out_interleaved->assign(static_cast<size_t>(frames) * static_cast<size_t>(channels), 0.0f);
      for (int64_t i = 0; i < frames_got * channels; ++i) {
        const uint8_t* p = raw.data() + i * bytes;
        if (is_float && bytes == 4) {
          float v = 0.0f;
          std::memcpy(&v, p, 4);
          (*out_interleaved)[static_cast<size_t>(i)] = v;
        } else if (bytes == 2) {
          const int16_t v = static_cast<int16_t>(get_u16(p));
          (*out_interleaved)[static_cast<size_t>(i)] = static_cast<float>(v) / 32768.0f;
        } else if (bytes == 3) {
          int32_t v = static_cast<int32_t>(p[0]) | (static_cast<int32_t>(p[1]) << 8) |
                      (static_cast<int32_t>(p[2]) << 16);
          if (v & 0x800000) v |= ~0xFFFFFF;
          (*out_interleaved)[static_cast<size_t>(i)] = static_cast<float>(v) / 8388608.0f;
        } else if (bytes == 4) {
          const int32_t v = static_cast<int32_t>(get_u32(p));
          (*out_interleaved)[static_cast<size_t>(i)] =
              static_cast<float>(static_cast<double>(v) / 2147483648.0);
        }
      }
      if (out_sample_rate) *out_sample_rate = sample_rate;
      if (out_channels) *out_channels = channels;
      if (out_bit_depth) *out_bit_depth = bits;
      if (out_frames) *out_frames = frames_got;
      std::fclose(f);
      return 0;
    }
    std::fseek(f, static_cast<long>(size + (size % 2)), SEEK_CUR);
  }
  std::fclose(f);
  if (error) *error = "no data chunk found";
  return -3;
}

bool wav_write_test_tone(const std::string& path, int sample_rate, double seconds,
                         double frequency, double amplitude, int channels) {
  WavWriter writer;
  if (!writer.open(path, sample_rate, channels, WavFormat::kPcm24)) return false;
  const int64_t frames = static_cast<int64_t>(seconds * sample_rate);
  std::vector<float> block(static_cast<size_t>(frames) * static_cast<size_t>(channels));
  for (int64_t i = 0; i < frames; ++i) {
    const double t = static_cast<double>(i) / sample_rate;
    const float v = static_cast<float>(amplitude * std::sin(2.0 * M_PI * frequency * t));
    for (int c = 0; c < channels; ++c) block[static_cast<size_t>(i * channels + c)] = v;
  }
  const bool ok = writer.write(block.data(), frames) && writer.finalize();
  return ok;
}

}  // namespace dwh
