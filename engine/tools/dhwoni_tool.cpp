// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Host-side utility used by CI and by developers:
//   dhwoni_tool selftest  <outdir>   – end-to-end engine check, exit 0 on pass
//   dhwoni_tool tone      <path> [seconds] [hz]
//   dhwoni_tool probe     <path>
//   dhwoni_tool render    <project.json> <out.wav>
//   dhwoni_tool bench     [seconds]
#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <filesystem>
#include <string>
#include <vector>

#include "dhwoni/dhwoni.h"
#include "media/wav_io.h"
#include "render/mixer.h"
#include "timeline/project_json.h"

namespace {

int fail(const std::string& message) {
  std::fprintf(stderr, "FAIL: %s\n", message.c_str());
  return 1;
}

int cmd_tone(const std::string& path, double seconds, double hz) {
  if (!dwh::wav_write_test_tone(path, 48000, seconds, hz, 0.25, 2)) {
    return fail("could not write " + path);
  }
  std::printf("wrote %s (%.2f s, %.1f Hz)\n", path.c_str(), seconds, hz);
  return 0;
}

int cmd_probe(const std::string& path) {
  dwh::MediaInfo info;
  std::string error;
  if (dwh::probe_media(path, &info, &error) != 0) return fail(error);
  std::printf("%s: %d Hz, %d ch, %lld frames, %.3f s, %s, peak %.2f dB, rms %.2f dB\n",
              path.c_str(), info.sample_rate, info.channels,
              static_cast<long long>(info.frames), info.duration_sec,
              dwh::format_name(info.format), info.peak_db, info.rms_db);
  return 0;
}

int cmd_render(const std::string& project, const std::string& out) {
  FILE* f = std::fopen(project.c_str(), "rb");
  if (f == nullptr) return fail("cannot open " + project);
  std::string json;
  char buf[4096];
  size_t n = 0;
  while ((n = std::fread(buf, 1, sizeof(buf), f)) > 0) json.append(buf, n);
  std::fclose(f);

  dwh_engine* engine = nullptr;
  if (dwh_engine_create(48000, 512, &engine) != DWH_OK) return fail("engine_create");
  if (dwh_project_load_json(engine, json.data(), json.size()) != DWH_OK) {
    return fail(std::string("load: ") + dwh_last_error());
  }
  dwh_render_options opts{};
  opts.output_path = out.c_str();
  opts.sample_rate = 48000;
  opts.sample_format = DWH_SAMPLE_FORMAT_PCM24;
  opts.channels = 2;
  opts.include_automation = 1;
  opts.end_sample = 0;
  if (dwh_render_start(engine, &opts) != DWH_OK) {
    return fail(std::string("render_start: ") + dwh_last_error());
  }
  const int rc = dwh_render_wait(engine, 60000);
  dwh_render_progress progress{};
  dwh_render_progress_get(engine, &progress);
  std::printf("render state=%d frames=%lld/%lld fraction=%.3f rc=%d\n", progress.state,
              static_cast<long long>(progress.frames_written),
              static_cast<long long>(progress.frames_total), progress.fraction, rc);
  const std::string err = dwh_render_last_error(engine);
  dwh_engine_destroy(engine);
  if (rc != DWH_OK) return fail(err.empty() ? "render failed" : err);
  return 0;
}

int cmd_bench(double seconds) {
  dwh::Mixer mixer;
  if (!mixer.prepare(48000, 512)) return fail("mixer prepare");
  dwh::ProjectDocument doc = dwh::make_default_project("bench", 48000, 24.0);
  auto audio = std::make_shared<dwh::AudioBuffer>();
  const int64_t frames = static_cast<int64_t>(48000 * 5);
  audio->resize(2, frames);
  for (int64_t i = 0; i < frames; ++i) {
    const float v = static_cast<float>(0.2 * std::sin(2.0 * dwh::kPi * 440.0 * i / 48000.0));
    audio->channels[0][static_cast<size_t>(i)] = v;
    audio->channels[1][static_cast<size_t>(i)] = v;
  }
  dwh::AssetMap assets;
  assets["bench_asset"] = audio;
  for (size_t t = 0; t < doc.tracks.size(); ++t) {
    dwh::Clip clip;
    clip.id = "clip_" + std::to_string(t);
    clip.asset_id = "bench_asset";
    clip.duration = frames;
    clip.fade_in_frames = 480;
    clip.fade_out_frames = 480;
    doc.tracks[t].clips.push_back(clip);
  }
  dwh::apply_document(mixer, doc, assets, true);
  std::vector<float> block(512 * 2, 0.0f);
  const int blocks = static_cast<int>(48000.0 * seconds / 512.0);
  const auto start = std::chrono::steady_clock::now();
  for (int i = 0; i < blocks; ++i) {
    mixer.process(block.data(), 512, 2);
  }
  const auto end = std::chrono::steady_clock::now();
  const double elapsed = std::chrono::duration<double>(end - start).count();
  const double audio_seconds = static_cast<double>(blocks) * 512.0 / 48000.0;
  std::printf("%d blocks, %.3f s of audio in %.3f s => %.1fx realtime, %.3f ms/block\n", blocks,
              audio_seconds, elapsed, audio_seconds / elapsed, elapsed * 1000.0 / blocks);
  return 0;
}

int cmd_selftest(const std::string& outdir) {
  std::error_code ec;
  std::filesystem::create_directories(outdir, ec);
  const std::string tone = outdir + "/selftest_tone.wav";
  const std::string mix = outdir + "/selftest_mix.wav";
  if (cmd_tone(tone, 2.0, 440.0) != 0) return 1;
  if (cmd_probe(tone) != 0) return 1;

  dwh_engine* engine = nullptr;
  if (dwh_engine_create(48000, 256, &engine) != DWH_OK) return fail("engine_create");
  if (dwh_media_import(engine, tone.c_str(), "tone") != DWH_OK) {
    return fail(std::string("import: ") + dwh_last_error());
  }
  int64_t frames = 0;
  if (dwh_asset_frame_count(engine, "tone", &frames, nullptr, nullptr) != DWH_OK || frames <= 0) {
    return fail("asset_frame_count");
  }
  const std::string op =
      R"({"op":"add_clip","track_id":"trk_dx","asset_id":"tone","start":0,"duration":48000})";
  if (dwh_edit_apply(engine, op.data(), op.size()) != DWH_OK) {
    return fail(std::string("add_clip: ") + dwh_last_error());
  }
  if (dwh_transport_play(engine) != DWH_OK) return fail("play");
  std::vector<float> block(256 * 2, 0.0f);
  double peak = 0.0;
  dwh_meter_snapshot meters{};
  for (int i = 0; i < 200; ++i) {
    if (dwh_process_realtime(engine, block.data(), 256, 2) != DWH_OK) return fail("process");
    for (float v : block) peak = std::max(peak, std::fabs(static_cast<double>(v)));
    if (i == 100) dwh_meter_snapshot_get(engine, &meters);  // clip still playing
  }
  std::printf("realtime peak %.4f, master peak %.2f dB, tracks %d\n", peak, meters.master_peak_db,
              meters.track_count);

  dwh_render_options opts{};
  opts.output_path = mix.c_str();
  opts.sample_rate = 48000;
  opts.sample_format = DWH_SAMPLE_FORMAT_PCM24;
  opts.channels = 2;
  opts.include_automation = 1;
  if (dwh_render_start(engine, &opts) != DWH_OK) {
    return fail(std::string("render_start: ") + dwh_last_error());
  }
  const int rc = dwh_render_wait(engine, 60000);
  if (rc != DWH_OK) return fail(std::string("render_wait: ") + dwh_render_last_error(engine));
  dwh_render_progress progress{};
  dwh_render_progress_get(engine, &progress);
  std::printf("rendered %lld frames (state %d)\n", static_cast<long long>(progress.frames_written),
              progress.state);
  dwh_engine_destroy(engine);
  if (cmd_probe(mix) != 0) return 1;
  std::printf("SELFTEST OK\n");
  return 0;
}

void usage() {
  std::printf(
      "usage:\n"
      "  dhwoni_tool selftest <outdir>\n"
      "  dhwoni_tool tone <path> [seconds] [hz]\n"
      "  dhwoni_tool probe <path>\n"
      "  dhwoni_tool render <project.json> <out.wav>\n"
      "  dhwoni_tool bench [seconds]\n");
}

}  // namespace

int main(int argc, char** argv) {
  if (argc < 2) {
    usage();
    return 2;
  }
  const std::string cmd = argv[1];
  if (cmd == "selftest" && argc >= 3) return cmd_selftest(argv[2]);
  if (cmd == "tone" && argc >= 3) {
    const double seconds = argc >= 4 ? std::atof(argv[3]) : 2.0;
    const double hz = argc >= 5 ? std::atof(argv[4]) : 440.0;
    return cmd_tone(argv[2], seconds, hz);
  }
  if (cmd == "probe" && argc >= 3) return cmd_probe(argv[2]);
  if (cmd == "render" && argc >= 4) return cmd_render(argv[2], argv[3]);
  if (cmd == "bench") return cmd_bench(argc >= 3 ? std::atof(argv[2]) : 10.0);
  usage();
  return 2;
}
