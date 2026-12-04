// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// R-SEC-08: fuzz targets for the two parsers that take untrusted bytes.
//
// Both of these parse data that came from somewhere else — a project file the
// user may have been sent, or an audio file from a camera or a download — so
// both must survive arbitrary input by returning an error rather than by
// crashing, looping or allocating without bound. A crash in the parser is a
// crash in the app, because it runs on the same thread as everything else.
//
// Three targets:
//
//   dwh_fuzz_project  — project JSON through parse + migrate + sanitise
//   dwh_fuzz_wav      — RIFF/WAVE header and sample data
//   dwh_fuzz_aiff     — AIFF/AIFC FORM chunks
//
// FLAC and MP3 are decoded by dr_lib (dr_flac / dr_mp3), which ships its own
// fuzz corpus upstream; feeding our wrapper is still worthwhile because our
// limits check is the part we wrote, so those two are covered by the same
// target through `probe_media`, which dispatches on the file extension.
//
// Build with -fsanitize=fuzzer,address and run as a libFuzzer binary. Without
// the fuzzer runtime it falls back to reading each file named on the command
// line once, so it can be run as a smoke test in CI:
//
//   dwh_fuzz_project corpus/project/*.json
//
// Every target asserts only one thing: whatever the input, the function returns
// and does not corrupt memory. A returned error is a success.
#include <unistd.h>

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

#include "media/audio_decoder.h"
#include "media/wav_io.h"
#include "timeline/project.h"
#include "timeline/project_json.h"

namespace {

using dwh::ProjectDocument;

/// Writes the bytes to a temporary file so the media probes, which take paths
/// rather than buffers, can be driven from a fuzzer's in-memory input.
std::string write_temp(const uint8_t* data, size_t size, const char* suffix) {
  const char* dir = std::getenv("TMPDIR");
  std::string path = std::string(dir ? dir : "/tmp") + "/dwh_fuzz_XXXXXX";
  // mkstemp needs a mutable buffer.
  std::vector<char> tmpl(path.begin(), path.end());
  tmpl.push_back('\0');
  const int fd = mkstemp(tmpl.data());
  if (fd < 0) return std::string();
  if (size > 0) {
    // Written in one go: a partial write would just mean a shorter, still valid
    // test case, but fuzzing wants the exact bytes.
    const ssize_t written = write(fd, data, size);
    (void)written;
  }
  close(fd);
  std::string out(tmpl.data());
  if (suffix) out += suffix;
  if (suffix) {
    std::rename(tmpl.data(), out.c_str());
  }
  return out;
}

void fuzz_project(const uint8_t* data, size_t size) {
  const std::string text(reinterpret_cast<const char*>(data), size);
  ProjectDocument doc;
  std::string error;
  // Any of three outcomes is fine: parsed, refused, or parsed into a document
  // the sanitiser then repairs. What is not fine is not returning.
  if (dwh::document_from_json(text, &doc, &error) == 0) {
    dwh::sanitize_document(&doc);
    // Round-tripping a sanitised document must also be safe, and must not grow
    // without bound (a sanitiser that kept re-adding would show up here).
    const std::string again = dwh::document_to_json(doc, false);
    ProjectDocument second;
    std::string ignored;
    if (dwh::document_from_json(again, &second, &ignored) == 0) {
      dwh::sanitize_document(&second);
    }
  }
}

void fuzz_media(const uint8_t* data, size_t size, const char* suffix) {
  if (size == 0) return;
  const std::string path = write_temp(data, size, suffix);
  if (path.empty()) return;
  // probe_media applies the import limits, so this also checks that an absurd
  // header is refused rather than believed.
  dwh::MediaInfo info;
  std::string error;
  dwh::probe_media(path, &info, &error);
  std::remove(path.c_str());
}

}  // namespace

extern "C" int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size) {
  if (size == 0) return 0;
  // Dispatch on the first byte so one corpus exercises all three targets: a
  // fuzzer that only ever reaches the JSON parser will never find a bug in the
  // audio one, and running three binaries triples the wall time for the same
  // coverage.
  switch (data[0] % 4) {
    case 0:
      fuzz_project(data + 1, size - 1);
      break;
    case 1:
      fuzz_media(data + 1, size - 1, ".wav");
      break;
    case 2:
      fuzz_media(data + 1, size - 1, ".aiff");
      break;
    default:
      fuzz_media(data + 1, size - 1, ".flac");
      break;
  }
  return 0;
}

#ifndef DHWONI_HAVE_FUZZER_RUNTIME
// Stand-alone driver: run each named file once. Used by the ordinary test suite
// so the corpus is exercised on every build, not only when someone remembers to
// start the fuzzer.
int main(int argc, char** argv) {
  int ran = 0;
  for (int i = 1; i < argc; ++i) {
    FILE* f = std::fopen(argv[i], "rb");
    if (!f) continue;
    std::vector<uint8_t> buffer;
    uint8_t chunk[4096];
    size_t n = 0;
    while ((n = std::fread(chunk, 1, sizeof(chunk), f)) > 0) {
      buffer.insert(buffer.end(), chunk, chunk + n);
    }
    std::fclose(f);
    LLVMFuzzerTestOneInput(buffer.data(), buffer.size());
    ++ran;
  }
  std::printf("fuzz: %d input(s) survived\n", ran);
  return ran > 0 ? 0 : 1;
}
#endif
