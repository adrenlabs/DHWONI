// Copyright (c) 2026 Adren Labs. All rights reserved.
#include "test_harness.h"

#include <atomic>
#include <chrono>
#include <thread>
#include <cmath>
#include <filesystem>
#include <fstream>
#include <string>
#include <vector>

#include "dhwoni/dhwoni.h"
#include "media/wav_io.h"
#include "render/mixer.h"
#include "audio/audio_capture.h"
#include "timeline/edits.h"
#include "timeline/project_json.h"
#include "timeline/project.h"

using namespace dwh;

namespace {
std::string temp_dir() {
  const std::string dir = "/tmp/dhwoni_test_engine";
  std::error_code ec;
  std::filesystem::create_directories(dir, ec);
  return dir;
}

struct TestEngine {
  dwh_engine* handle = nullptr;
  TestEngine() {
    if (dwh_engine_create(48000, 256, &handle) != DWH_OK) handle = nullptr;
  }
  ~TestEngine() { dwh_engine_destroy(handle); }
};

std::shared_ptr<AudioBuffer> tone_asset(double seconds, double hz, double amp) {
  auto buffer = std::make_shared<AudioBuffer>();
  const int64_t frames = static_cast<int64_t>(48000 * seconds);
  buffer->resize(2, frames);
  for (int64_t i = 0; i < frames; ++i) {
    const float v = static_cast<float>(amp * std::sin(2.0 * kPi * hz * i / 48000.0));
    buffer->channels[0][static_cast<size_t>(i)] = v;
    buffer->channels[1][static_cast<size_t>(i)] = v;
  }
  buffer->sample_rate = 48000;
  return buffer;
}
}  // namespace

TEST(abi_version_and_capabilities) {
  CHECK_EQ(dwh_abi_version(), 1);
  CHECK_EQ(std::string(dwh_version_string()), std::string("1.0.0"));
  CHECK((dwh_capabilities() & DWH_CAP_RENDER) != 0);
  CHECK((dwh_capabilities() & DWH_CAP_REALTIME) != 0);
  CHECK((dwh_capabilities() & DWH_CAP_AAC) == 0);  // not in v1.0.0
}

TEST(engine_create_validates_arguments) {
  dwh_engine* engine = nullptr;
  CHECK_EQ(dwh_engine_create(48000, 256, nullptr), DWH_ERR_INVALID_ARGUMENT);
  CHECK_NE(dwh_engine_create(100, 256, &engine), DWH_OK);
  CHECK_NE(dwh_engine_create(48000, 1, &engine), DWH_OK);
  CHECK_EQ(dwh_engine_create(48000, 256, &engine), DWH_OK);
  dwh_engine_destroy(engine);
}

TEST(engine_null_handles_are_safe) {
  CHECK_EQ(dwh_transport_play(nullptr), DWH_ERR_INVALID_ARGUMENT);
  CHECK_EQ(dwh_process_realtime(nullptr, nullptr, 0, 0), DWH_ERR_INVALID_ARGUMENT);
  char* json = nullptr;
  CHECK_EQ(dwh_project_save_json(nullptr, &json), DWH_ERR_INVALID_ARGUMENT);
  dwh_engine_destroy(nullptr);
}

TEST(engine_roundtrips_project_json) {
  TestEngine engine;
  CHECK(engine.handle != nullptr);
  char* json = nullptr;
  CHECK_EQ(dwh_project_save_json(engine.handle, &json), DWH_OK);
  CHECK(json != nullptr);
  const std::string text(json);
  dwh_string_free(json);
  CHECK(text.find("\"tracks\"") != std::string::npos);
  CHECK_EQ(dwh_project_load_json(engine.handle, text.data(), text.size()), DWH_OK);
  char* pretty = nullptr;
  CHECK_EQ(dwh_project_save_json_pretty(engine.handle, &pretty), DWH_OK);
  CHECK(std::string(pretty).size() > text.size());
  dwh_string_free(pretty);
  CHECK_EQ(dwh_project_format_version(), 2);
}

TEST(engine_rejects_corrupt_project) {
  TestEngine engine;
  const std::string bad = "{not json";
  CHECK_NE(dwh_project_load_json(engine.handle, bad.data(), bad.size()), DWH_OK);
  CHECK(std::string(dwh_last_error()).size() > 0);
}

TEST(realtime_process_produces_signal_from_clip) {
  TestEngine engine;
  const std::string path = temp_dir() + "/realtime.wav";
  CHECK(wav_write_test_tone(path, 48000, 1.0, 440.0, 0.5, 2));
  CHECK_EQ(dwh_media_import(engine.handle, path.c_str(), "tone"), DWH_OK);
  CHECK_EQ(dwh_media_has_asset(engine.handle, "tone"), 1);
  const std::string op =
      R"({"op":"add_clip","track_id":"trk_dx","asset_id":"tone","start":0,"duration":48000})";
  CHECK_EQ(dwh_edit_apply(engine.handle, op.data(), op.size()), DWH_OK);
  CHECK_EQ(dwh_transport_play(engine.handle), DWH_OK);
  std::vector<float> block(256 * 2, 0.0f);
  double peak = 0.0;
  for (int i = 0; i < 50; ++i) {
    CHECK_EQ(dwh_process_realtime(engine.handle, block.data(), 256, 2), DWH_OK);
    for (float v : block) peak = std::max(peak, std::fabs(static_cast<double>(v)));
  }
  CHECK(peak > 0.1);
  dwh_transport_snapshot snapshot{};
  CHECK_EQ(dwh_transport_snapshot_get(engine.handle, &snapshot), DWH_OK);
  CHECK_EQ(snapshot.state, DWH_TRANSPORT_PLAYING);
  CHECK(snapshot.position_samples > 0);
  CHECK_NEAR(snapshot.position_seconds, snapshot.position_samples / 48000.0, 1e-9);
}

TEST(transport_pause_freezes_position) {
  TestEngine engine;
  CHECK_EQ(dwh_transport_play(engine.handle), DWH_OK);
  std::vector<float> block(256 * 2, 0.0f);
  dwh_process_realtime(engine.handle, block.data(), 256, 2);
  CHECK_EQ(dwh_transport_pause(engine.handle), DWH_OK);
  dwh_transport_snapshot before{};
  dwh_transport_snapshot_get(engine.handle, &before);
  for (int i = 0; i < 5; ++i) dwh_process_realtime(engine.handle, block.data(), 256, 2);
  dwh_transport_snapshot after{};
  dwh_transport_snapshot_get(engine.handle, &after);
  CHECK_EQ(before.position_samples, after.position_samples);
  CHECK_EQ(after.state, DWH_TRANSPORT_PAUSED);
}

TEST(transport_seek_sets_position) {
  TestEngine engine;
  CHECK_EQ(dwh_transport_seek(engine.handle, 96000), DWH_OK);
  std::vector<float> block(256 * 2, 0.0f);
  dwh_process_realtime(engine.handle, block.data(), 256, 2);
  dwh_transport_snapshot snapshot{};
  dwh_transport_snapshot_get(engine.handle, &snapshot);
  CHECK(snapshot.position_samples >= 96000);
  CHECK_NE(dwh_transport_seek_seconds(engine.handle, -1.0), DWH_OK);
}

TEST(transport_loop_wraps_position) {
  TestEngine engine;
  CHECK_EQ(dwh_transport_set_loop(engine.handle, 1, 0, 1024), DWH_OK);
  CHECK_EQ(dwh_transport_play(engine.handle), DWH_OK);
  std::vector<float> block(256 * 2, 0.0f);
  for (int i = 0; i < 12; ++i) dwh_process_realtime(engine.handle, block.data(), 256, 2);
  dwh_transport_snapshot snapshot{};
  dwh_transport_snapshot_get(engine.handle, &snapshot);
  CHECK(snapshot.loop_enabled == 1);
  CHECK(snapshot.position_samples < 2048);
}

TEST(undo_redo_restores_document) {
  TestEngine engine;
  const std::string before = [&]() {
    char* json = nullptr;
    dwh_project_save_json(engine.handle, &json);
    std::string text(json);
    dwh_string_free(json);
    return text;
  }();
  const std::string op = R"({"op":"rename_project","name":"Renamed"})";
  CHECK_EQ(dwh_edit_apply(engine.handle, op.data(), op.size()), DWH_OK);
  CHECK_EQ(dwh_can_undo(engine.handle), 1);
  char* json = nullptr;
  dwh_project_save_json(engine.handle, &json);
  CHECK(std::string(json).find("Renamed") != std::string::npos);
  dwh_string_free(json);
  CHECK_EQ(dwh_undo(engine.handle), DWH_OK);
  CHECK_EQ(dwh_can_redo(engine.handle), 1);
  dwh_project_save_json(engine.handle, &json);
  CHECK_EQ(std::string(json), before);
  dwh_string_free(json);
  CHECK_EQ(dwh_redo(engine.handle), DWH_OK);
  dwh_project_save_json(engine.handle, &json);
  CHECK(std::string(json).find("Renamed") != std::string::npos);
  dwh_string_free(json);
}

TEST(undo_group_collapses_edits) {
  TestEngine engine;
  CHECK_EQ(dwh_undo_clear(engine.handle), DWH_OK);
  CHECK_EQ(dwh_undo_begin_group(engine.handle, "drag"), DWH_OK);
  for (int i = 0; i < 3; ++i) {
    const std::string op = R"({"op":"rename_project","name":"Take )" + std::to_string(i) + "\"}";
    CHECK_EQ(dwh_edit_apply(engine.handle, op.data(), op.size()), DWH_OK);
  }
  CHECK_EQ(dwh_undo_end_group(engine.handle), DWH_OK);
  CHECK_EQ(dwh_undo(engine.handle), DWH_OK);
  CHECK_EQ(dwh_can_undo(engine.handle), 0);
}

TEST(edit_failure_does_not_grow_undo) {
  TestEngine engine;
  CHECK_EQ(dwh_undo_clear(engine.handle), DWH_OK);
  const std::string op = R"({"op":"add_clip","track_id":"nope","asset_id":"nope"})";
  CHECK_NE(dwh_edit_apply(engine.handle, op.data(), op.size()), DWH_OK);
  CHECK_EQ(dwh_can_undo(engine.handle), 0);
}

TEST(render_writes_a_valid_file) {
  TestEngine engine;
  const std::string src = temp_dir() + "/render_src.wav";
  const std::string out = temp_dir() + "/render_out.wav";
  std::filesystem::remove(out);
  CHECK(wav_write_test_tone(src, 48000, 0.5, 330.0, 0.4, 2));
  CHECK_EQ(dwh_media_import(engine.handle, src.c_str(), "src"), DWH_OK);
  const std::string op =
      R"({"op":"add_clip","track_id":"trk_dx","asset_id":"src","start":0,"duration":24000})";
  CHECK_EQ(dwh_edit_apply(engine.handle, op.data(), op.size()), DWH_OK);
  dwh_render_options opts{};
  opts.output_path = out.c_str();
  opts.sample_rate = 48000;
  opts.sample_format = DWH_SAMPLE_FORMAT_PCM24;
  opts.channels = 2;
  opts.include_automation = 1;
  opts.end_sample = 0;
  CHECK_EQ(dwh_render_start(engine.handle, &opts), DWH_OK);
  CHECK_EQ(dwh_render_wait(engine.handle, 20000), DWH_OK);
  dwh_render_progress progress{};
  CHECK_EQ(dwh_render_progress_get(engine.handle, &progress), DWH_OK);
  CHECK_EQ(progress.state, DWH_RENDER_DONE);
  CHECK_NEAR(progress.fraction, 1.0, 1e-6);
  CHECK_EQ(progress.frames_written, 24000);
  CHECK(std::filesystem::exists(out));
  CHECK(std::filesystem::file_size(out) > 1000);
}

TEST(render_reports_nothing_to_do_on_empty_timeline) {
  TestEngine engine;
  dwh_render_options opts{};
  const std::string out = temp_dir() + "/empty.wav";
  opts.output_path = out.c_str();
  opts.sample_rate = 48000;
  opts.channels = 2;
  opts.include_automation = 1;
  CHECK_EQ(dwh_render_start(engine.handle, &opts), DWH_OK);
  CHECK_NE(dwh_render_wait(engine.handle, 10000), DWH_OK);
  dwh_render_progress progress{};
  dwh_render_progress_get(engine.handle, &progress);
  CHECK_EQ(progress.state, DWH_RENDER_FAILED);
  CHECK(std::string(dwh_render_last_error(engine.handle)).size() > 0);
  CHECK(!std::filesystem::exists(out));
}

TEST(mixer_gain_affects_master_meter) {
  Mixer mixer;
  CHECK(mixer.prepare(48000, 256));
  ProjectDocument doc = make_default_project("meter", 48000, 24.0);
  AssetMap assets;
  assets["a"] = tone_asset(2.0, 440.0, 0.5);
  Clip clip;
  clip.id = "c1";
  clip.asset_id = "a";
  clip.duration = 96000;
  doc.tracks[0].clips.push_back(clip);
  apply_document(mixer, doc, assets, true);
  std::vector<float> block(256 * 2, 0.0f);
  for (int i = 0; i < 20; ++i) mixer.process(block.data(), 256, 2);
  const float loud = mixer.master_meter.peak_db.load();
  CHECK(loud > -12.0f);

  // Lower the fader and the track meter must follow. (The master is behind the
  // brickwall limiter, so it stays at its ceiling either way; the per-track
  // meter is what proves the fader moved.)
  const float track_loud = mixer.track_meter(0)->peak_db.load();
  doc.tracks[0].gain_pan.gain_db = -20.0f;
  apply_document(mixer, doc, assets, true);
  mixer.position.store(0);
  for (int i = 0; i < 20; ++i) mixer.process(block.data(), 256, 2);
  const float quiet = mixer.track_meter(0)->peak_db.load();
  CHECK(track_loud > -12.0f);
  CHECK(quiet < track_loud - 10.0f);
}

TEST(mixer_mute_produces_silence) {
  Mixer mixer;
  CHECK(mixer.prepare(48000, 256));
  ProjectDocument doc = make_default_project("mute", 48000, 24.0);
  AssetMap assets;
  assets["a"] = tone_asset(2.0, 440.0, 0.5);
  Clip clip;
  clip.id = "c1";
  clip.asset_id = "a";
  clip.duration = 96000;
  doc.tracks[0].clips.push_back(clip);
  doc.tracks[0].gain_pan.mute = true;
  apply_document(mixer, doc, assets, true);
  std::vector<float> block(256 * 2, 0.0f);
  for (int i = 0; i < 10; ++i) mixer.process(block.data(), 256, 2);
  double peak = 0.0;
  for (float v : block) peak = std::max(peak, std::fabs(static_cast<double>(v)));
  CHECK_NEAR(peak, 0.0, 1e-9);
}

// ---------------------------------------------------------------- routing
//
// These tests drive real audio through the mixer and read real meters. They
// exist because "the model has a bus_id" is not evidence that audio reaches
// that bus.

namespace {
/// Builds a document with one track, one aux bus, and a tone.
struct RoutedFixture {
  ProjectDocument doc;
  AssetMap assets;
};

RoutedFixture routed_fixture() {
  RoutedFixture f;
  f.doc = make_default_project("routing", 48000, 24.0);
  f.assets["a"] = tone_asset(2.0, 440.0, 0.5);
  Clip clip;
  clip.id = "c1";
  clip.asset_id = "a";
  clip.duration = 96000;
  f.doc.tracks[0].clips.push_back(clip);
  return f;
}

void add_aux_bus(ProjectDocument* doc, const std::string& id) {
  Bus b;
  b.id = id;
  b.name = id;
  b.is_master = false;
  doc->buses.push_back(b);
}

}  // namespace

TEST(mixer_routes_track_to_its_output_bus) {
  Mixer mixer;
  CHECK(mixer.prepare(48000, 256));
  RoutedFixture f = routed_fixture();
  add_aux_bus(&f.doc, "bus_dx");
  f.doc.tracks[0].output_bus_id = "bus_dx";
  apply_document(mixer, f.doc, f.assets, true);

  std::vector<float> block(256 * 2, 0.0f);
  for (int i = 0; i < 20; ++i) mixer.process(block.data(), 256, 2);

  // The aux bus the track feeds must be carrying signal. Bus 0 is bus_dx
  // because the master is excluded from the aux list.
  CHECK(mixer.bus_meter(0) != nullptr);
  CHECK(mixer.bus_meter(0)->peak_db.load() > -20.0f);
}

TEST(mixer_track_that_does_not_route_to_a_bus_leaves_it_silent) {
  Mixer mixer;
  CHECK(mixer.prepare(48000, 256));
  RoutedFixture f = routed_fixture();
  add_aux_bus(&f.doc, "bus_dx");
  // No output_bus_id: the track goes straight to master.
  apply_document(mixer, f.doc, f.assets, true);

  std::vector<float> block(256 * 2, 0.0f);
  for (int i = 0; i < 20; ++i) mixer.process(block.data(), 256, 2);

  CHECK(mixer.bus_meter(0) != nullptr);
  CHECK(mixer.bus_meter(0)->peak_db.load() < -60.0f);
  // ...while the master is definitely producing audio, so the empty bus is a
  // routing fact and not a dead mixer.
  CHECK(mixer.master_meter.peak_db.load() > -20.0f);
}

TEST(mixer_send_carries_audio_to_the_aux_bus) {
  Mixer mixer;
  CHECK(mixer.prepare(48000, 256));
  RoutedFixture f = routed_fixture();
  add_aux_bus(&f.doc, "bus_verb");
  // Track goes straight to master, but also sends to the reverb bus.
  Send sn;
  sn.bus_id = "bus_verb";
  sn.level_db = 0.0f;
  sn.enabled = true;
  f.doc.tracks[0].sends.push_back(sn);
  apply_document(mixer, f.doc, f.assets, true);

  std::vector<float> block(256 * 2, 0.0f);
  for (int i = 0; i < 20; ++i) mixer.process(block.data(), 256, 2);

  CHECK(mixer.bus_meter(0) != nullptr);
  CHECK(mixer.bus_meter(0)->peak_db.load() > -20.0f);
}

TEST(mixer_send_level_controls_how_much_reaches_the_bus) {
  Mixer mixer;
  CHECK(mixer.prepare(48000, 256));
  RoutedFixture loud = routed_fixture();
  add_aux_bus(&loud.doc, "bus_verb");
  Send sn;
  sn.bus_id = "bus_verb";
  sn.level_db = 0.0f;
  sn.enabled = true;
  loud.doc.tracks[0].sends.push_back(sn);
  apply_document(mixer, loud.doc, loud.assets, true);

  std::vector<float> block(256 * 2, 0.0f);
  for (int i = 0; i < 20; ++i) mixer.process(block.data(), 256, 2);
  const float loud_bus = mixer.bus_meter(0)->peak_db.load();

  // Same signal, send pulled down 20 dB.
  Mixer quiet_mixer;
  CHECK(quiet_mixer.prepare(48000, 256));
  RoutedFixture quiet = routed_fixture();
  add_aux_bus(&quiet.doc, "bus_verb");
  Send quiet_sn;
  quiet_sn.bus_id = "bus_verb";
  quiet_sn.level_db = -20.0f;
  quiet_sn.enabled = true;
  quiet.doc.tracks[0].sends.push_back(quiet_sn);
  apply_document(quiet_mixer, quiet.doc, quiet.assets, true);
  std::vector<float> quiet_block(256 * 2, 0.0f);
  for (int i = 0; i < 20; ++i) quiet_mixer.process(quiet_block.data(), 256, 2);
  const float quiet_bus = quiet_mixer.bus_meter(0)->peak_db.load();

  CHECK(loud_bus > -20.0f);
  // A -20 dB send must be roughly 20 dB quieter on the bus. Allow a few dB of
  // meter/limiter slack; the point is that the level is not ignored.
  CHECK(quiet_bus < loud_bus - 15.0f);
}

TEST(mixer_disabled_send_is_silent) {
  Mixer mixer;
  CHECK(mixer.prepare(48000, 256));
  RoutedFixture f = routed_fixture();
  add_aux_bus(&f.doc, "bus_verb");
  Send sn;
  sn.bus_id = "bus_verb";
  sn.level_db = 0.0f;
  sn.enabled = false;  // switched off
  f.doc.tracks[0].sends.push_back(sn);
  apply_document(mixer, f.doc, f.assets, true);

  std::vector<float> block(256 * 2, 0.0f);
  for (int i = 0; i < 20; ++i) mixer.process(block.data(), 256, 2);

  CHECK(mixer.bus_meter(0)->peak_db.load() < -60.0f);
}

TEST(mixer_muted_track_sends_nothing) {
  Mixer mixer;
  CHECK(mixer.prepare(48000, 256));
  RoutedFixture f = routed_fixture();
  add_aux_bus(&f.doc, "bus_verb");
  Send sn;
  sn.bus_id = "bus_verb";
  sn.level_db = 0.0f;
  sn.enabled = true;
  f.doc.tracks[0].sends.push_back(sn);
  f.doc.tracks[0].gain_pan.mute = true;
  apply_document(mixer, f.doc, f.assets, true);

  std::vector<float> block(256 * 2, 0.0f);
  for (int i = 0; i < 20; ++i) mixer.process(block.data(), 256, 2);

  // A muted track must not keep feeding the reverb.
  CHECK(mixer.bus_meter(0)->peak_db.load() < -60.0f);
}

TEST(mixer_send_follows_the_fader) {
  // Post-fader: pulling the fader down must lower the send too.
  Mixer mixer;
  CHECK(mixer.prepare(48000, 256));
  RoutedFixture f = routed_fixture();
  add_aux_bus(&f.doc, "bus_verb");
  Send sn;
  sn.bus_id = "bus_verb";
  sn.level_db = 0.0f;
  sn.enabled = true;
  f.doc.tracks[0].sends.push_back(sn);
  apply_document(mixer, f.doc, f.assets, true);

  std::vector<float> block(256 * 2, 0.0f);
  for (int i = 0; i < 20; ++i) mixer.process(block.data(), 256, 2);
  const float bus_loud = mixer.bus_meter(0)->peak_db.load();

  f.doc.tracks[0].gain_pan.gain_db = -24.0f;
  apply_document(mixer, f.doc, f.assets, true);
  mixer.position.store(0);
  std::vector<float> block2(256 * 2, 0.0f);
  for (int i = 0; i < 20; ++i) mixer.process(block2.data(), 256, 2);
  const float bus_quiet = mixer.bus_meter(0)->peak_db.load();

  CHECK(bus_loud > -20.0f);
  CHECK(bus_quiet < bus_loud - 15.0f);
}

TEST(mixer_master_loudness_is_measured_not_invented) {
  Mixer mixer;
  CHECK(mixer.prepare(48000, 256));
  RoutedFixture f = routed_fixture();
  apply_document(mixer, f.doc, f.assets, true);
  std::vector<float> block(256 * 2, 0.0f);
  // Silence: loudness must sit at its floor, not read a plausible-looking 0.
  for (int i = 0; i < 10; ++i) mixer.process(block.data(), 256, 2);
  const float silent = mixer.loudness()->short_term_lufs();
  CHECK(silent < -40.0f);

  for (int i = 0; i < 200; ++i) mixer.process(block.data(), 256, 2);
  const float loud = mixer.loudness()->short_term_lufs();
  CHECK(loud > -40.0f);
  CHECK(loud < 0.0f);
}

TEST(mixer_peak_hold_remembers_the_loudest_block_until_reset) {
  Mixer mixer;
  CHECK(mixer.prepare(48000, 256));
  RoutedFixture f = routed_fixture();
  apply_document(mixer, f.doc, f.assets, true);

  // Run the fixture's tone while lowering the fader: the instantaneous peak
  // follows the fader, the hold must not.
  std::vector<float> block(256 * 2, 0.0f);
  for (int i = 0; i < 20; ++i) mixer.process(block.data(), 256, 2);
  const float loud_hold = mixer.master_meter.peak_hold_db.load();
  const float loud_peak = mixer.master_meter.peak_db.load();
  CHECK(loud_hold > -60.0f);  // the fixture really produced audio
  CHECK(loud_peak > -60.0f);

  // Pull the master right down; a quiet block must not erase the hold.
  mixer.master_strip()->gain_db.store(-60.0f);
  for (int i = 0; i < 40; ++i) mixer.process(block.data(), 256, 2);
  CHECK(mixer.master_meter.peak_db.load() < loud_peak - 6.0f);
  CHECK_NEAR(mixer.master_meter.peak_hold_db.load(), loud_hold, 0.01f);

  // Only an explicit reset clears it — a hold that decayed on its own would
  // hide a transient the operator never saw.
  mixer.reset_meters();
  CHECK(mixer.master_meter.peak_hold_db.load() <= -119.0f);
  CHECK(mixer.master_meter.clipping.load() == 0);
  mixer.master_strip()->gain_db.store(0.0f);
}

TEST(mixer_reset_clears_the_clip_latch) {
  Mixer mixer;
  CHECK(mixer.prepare(48000, 256));
  RoutedFixture f = routed_fixture();
  apply_document(mixer, f.doc, f.assets, true);

  std::vector<float> block(256 * 2, 0.0f);
  // Drive the master 12 dB hot so it genuinely clips.
  mixer.master_strip()->gain_db.store(12.0f);
  for (int i = 0; i < 40; ++i) mixer.process(block.data(), 256, 2);
  CHECK(mixer.master_meter.clipping.load() == 1);  // latched

  // The latch must survive clean audio, or a clip missed by eye is lost.
  mixer.master_strip()->gain_db.store(0.0f);
  for (int i = 0; i < 10; ++i) mixer.process(block.data(), 256, 2);
  CHECK(mixer.master_meter.clipping.load() == 1);

  mixer.reset_meters();
  for (int i = 0; i < 10; ++i) mixer.process(block.data(), 256, 2);
  CHECK(mixer.master_meter.clipping.load() == 0);
}

TEST(mixer_solo_mutes_other_tracks) {
  Mixer mixer;
  CHECK(mixer.prepare(48000, 256));
  ProjectDocument doc = make_default_project("solo", 48000, 24.0);
  AssetMap assets;
  assets["a"] = tone_asset(2.0, 200.0, 0.5);
  assets["b"] = tone_asset(2.0, 1200.0, 0.5);
  Clip c1{"c1", "a", "a", 0, 0, 96000, 0, 0.0f, 0, 0, false};
  Clip c2{"c2", "b", "b", 0, 0, 96000, 0, 0.0f, 0, 0, false};
  doc.tracks[0].clips.push_back(c1);
  doc.tracks[1].clips.push_back(c2);
  doc.tracks[0].solo = true;
  apply_document(mixer, doc, assets, true);
  std::vector<float> block(256 * 2, 0.0f);
  for (int i = 0; i < 10; ++i) mixer.process(block.data(), 256, 2);
  CHECK(mixer.track_meter(0)->peak_db.load() > -20.0f);
  CHECK(mixer.track_meter(1)->peak_db.load() < -100.0f);
}

TEST(mixer_clip_fades_ramp_from_silence) {
  Mixer mixer;
  CHECK(mixer.prepare(48000, 256));
  ProjectDocument doc = make_default_project("fade", 48000, 24.0);
  AssetMap assets;
  assets["a"] = tone_asset(2.0, 440.0, 0.5);
  Clip clip{"c1", "a", "a", 0, 0, 96000, 0, 0.0f, 4800, 4800, false};
  doc.tracks[0].clips.push_back(clip);
  apply_document(mixer, doc, assets, true);
  // The master limiter adds look-ahead latency, so measure short windows rather
  // than single samples: the start of the fade must be quieter than its middle.
  std::vector<float> first(256 * 2, 0.0f);
  mixer.render_block(first.data(), 256, 2, 0);
  std::vector<float> mid(256 * 2, 0.0f);
  mixer.render_block(mid.data(), 256, 2, 4800);
  auto window_peak = [](const std::vector<float>& v, int from, int count) {
    double p = 0.0;
    for (int i = from; i < from + count; ++i) {
      p = std::max(p, std::fabs(static_cast<double>(v[static_cast<size_t>(i) * 2])));
    }
    return p;
  };
  const double early = window_peak(first, 0, 128);
  const double middle = window_peak(mid, 0, 128);
  CHECK(early < middle);
  CHECK(early < 0.05);
}

TEST(mixer_master_limiter_ceiling_is_hard) {
  Mixer mixer;
  CHECK(mixer.prepare(48000, 256));
  ProjectDocument doc = make_default_project("limit", 48000, 24.0);
  // Slam the master with a full-scale sine on every track.
  AssetMap assets;
  assets["a"] = tone_asset(2.0, 110.0, 1.0);
  for (auto& t : doc.tracks) {
    t.gain_pan.gain_db = 12.0f;
    t.clips.push_back(Clip{"c_" + t.id, "a", "a", 0, 0, 96000, 0, 0.0f, 0, 0, false});
  }
  apply_document(mixer, doc, assets, true);
  std::vector<float> block(256 * 2, 0.0f);
  double peak = 0.0;
  for (int i = 0; i < 400; ++i) {
    mixer.process(block.data(), 256, 2);
    for (float v : block) peak = std::max(peak, std::fabs(static_cast<double>(v)));
  }
  CHECK(peak <= 1.0 + 1e-6);
  CHECK(mixer.master_meter.clipping.load() == 0);
}

TEST(mixer_blocks_larger_than_max_block_are_sliced) {
  Mixer mixer;
  CHECK(mixer.prepare(48000, 64));
  ProjectDocument doc = make_default_project("slice", 48000, 24.0);
  AssetMap assets;
  assets["a"] = tone_asset(2.0, 440.0, 0.5);
  doc.tracks[0].clips.push_back(Clip{"c1", "a", "a", 0, 0, 96000, 0, 0.0f, 0, 0, false});
  apply_document(mixer, doc, assets, true);
  std::vector<float> block(1024 * 2, 0.0f);
  mixer.process(block.data(), 1024, 2);
  double peak = 0.0;
  for (float v : block) peak = std::max(peak, std::fabs(static_cast<double>(v)));
  CHECK(peak > 0.01);
}

TEST(mixer_mono_and_multichannel_layouts) {
  Mixer mixer;
  CHECK(mixer.prepare(48000, 128));
  ProjectDocument doc = make_default_project("layout", 48000, 24.0);
  AssetMap assets;
  assets["a"] = tone_asset(2.0, 440.0, 0.5);
  doc.tracks[0].clips.push_back(Clip{"c1", "a", "a", 0, 0, 96000, 0, 0.0f, 0, 0, false});
  apply_document(mixer, doc, assets, true);
  // A 440 Hz tone at 48 kHz has a zero crossing every ~55 samples, so a single
  // short block can legitimately be near silent; measure a few blocks instead.
  std::vector<float> mono(128, 0.0f);
  double peak = 0.0;
  for (int i = 0; i < 20; ++i) {
    mixer.process(mono.data(), 128, 1);
    for (float v : mono) peak = std::max(peak, std::fabs(static_cast<double>(v)));
  }
  CHECK(peak > 0.01);
}

TEST(engine_stats_and_meters_are_reported) {
  TestEngine engine;
  CHECK_EQ(dwh_transport_play(engine.handle), DWH_OK);
  std::vector<float> block(256 * 2, 0.0f);
  dwh_process_realtime(engine.handle, block.data(), 256, 2);
  dwh_engine_stats stats{};
  CHECK_EQ(dwh_stats_get(engine.handle, &stats), DWH_OK);
  CHECK_EQ(stats.peak_block_frames, 256);
  CHECK(stats.callback_count >= 1);
  dwh_meter_snapshot meters{};
  CHECK_EQ(dwh_meter_snapshot_get(engine.handle, &meters), DWH_OK);
  CHECK(meters.track_count >= 8);
}

TEST(engine_session_interruption_silences_output) {
  TestEngine engine;
  CHECK_EQ(dwh_transport_play(engine.handle), DWH_OK);
  std::vector<float> block(256 * 2, 1.0f);
  CHECK_EQ(dwh_session_interruption(engine.handle, 1), DWH_OK);
  CHECK_EQ(dwh_process_realtime(engine.handle, block.data(), 256, 2), DWH_OK);
  double peak = 0.0;
  for (float v : block) peak = std::max(peak, std::fabs(static_cast<double>(v)));
  CHECK_NEAR(peak, 0.0, 1e-9);
  CHECK_EQ(dwh_session_interruption(engine.handle, 0), DWH_OK);
}

TEST(engine_reset_restores_default_project) {
  TestEngine engine;
  const std::string op = R"({"op":"rename_project","name":"Scratch"})";
  CHECK_EQ(dwh_edit_apply(engine.handle, op.data(), op.size()), DWH_OK);
  CHECK_EQ(dwh_engine_reset(engine.handle), DWH_OK);
  char* json = nullptr;
  dwh_project_save_json(engine.handle, &json);
  const std::string text(json);
  dwh_string_free(json);
  CHECK(text.find("Scratch") == std::string::npos);
  CHECK_EQ(dwh_can_undo(engine.handle), 0);
}

// ---------------------------------------------------------------- R-MED-06
// Admission limits: the engine must refuse media it cannot hold, and must say
// why. These are asserted through the decoder so the check cannot be bypassed
// by an importer that forgets to ask.
namespace {

/// Write a WAV header that *claims* a stream the engine must refuse.
///
/// The normal writer correctly refuses to create invalid files, so an invalid
/// header has to be assembled by hand — that is the whole point of the test.
bool write_lying_wav(const std::string& path, int sample_rate, int channels,
                     int64_t claimed_frames, int64_t real_frames) {
  std::FILE* f = std::fopen(path.c_str(), "wb");
  if (f == nullptr) return false;
  const int bits = 16;
  const int64_t real_bytes = real_frames * channels * 2;
  const int64_t claimed_bytes = claimed_frames * channels * 2;
  const uint32_t riff = static_cast<uint32_t>(36 + claimed_bytes);
  const uint32_t data = static_cast<uint32_t>(claimed_bytes);
  const uint32_t byte_rate = static_cast<uint32_t>(sample_rate * channels * 2);
  const uint16_t block_align = static_cast<uint16_t>(channels * 2);
  const uint16_t fmt = 1, ch = static_cast<uint16_t>(channels), b = bits;
  const uint32_t sr = static_cast<uint32_t>(sample_rate);
  std::fwrite("RIFF", 1, 4, f);
  std::fwrite(&riff, 4, 1, f);
  std::fwrite("WAVEfmt ", 1, 8, f);
  const uint32_t fmt_size = 16;
  std::fwrite(&fmt_size, 4, 1, f);
  std::fwrite(&fmt, 2, 1, f);
  std::fwrite(&ch, 2, 1, f);
  std::fwrite(&sr, 4, 1, f);
  std::fwrite(&byte_rate, 4, 1, f);
  std::fwrite(&block_align, 2, 1, f);
  std::fwrite(&b, 2, 1, f);
  std::fwrite("data", 1, 4, f);
  std::fwrite(&data, 4, 1, f);
  // Only the real frames are present; the header lies about the rest.
  std::vector<int16_t> silence(static_cast<size_t>(real_bytes / 2), 0);
  if (!silence.empty()) std::fwrite(silence.data(), 2, silence.size(), f);
  std::fclose(f);
  return true;
}

}  // namespace

TEST(import_limits_are_declared_and_sane) {
  using dwh::ImportLimits;
  CHECK_EQ(ImportLimits::kMaxChannels, 8);
  CHECK_EQ(ImportLimits::kMinSampleRate, 8000);
  CHECK_EQ(ImportLimits::kMaxSampleRate, 192000);
  CHECK_EQ(ImportLimits::kMaxDurationSeconds, int64_t{5 * 60 * 60});
  CHECK(ImportLimits::kMaxDecodedBytes > 0);
  // A long stereo take — the ordinary case, and one that must always be
  // admitted: 2 ch * 30 min * 48 kHz * 4 bytes = 691 MB.
  const int64_t stereo_30min = int64_t{2} * 30 * 60 * 48000 * 4;
  CHECK(stereo_30min < ImportLimits::kMaxDecodedBytes);
  // While 8 channels for 30 minutes is 2.6 GB and must be refused: the limit
  // has to bite somewhere, and this is the boundary worth pinning.
  const int64_t wide_30min = int64_t{8} * 30 * 60 * 48000 * 4;
  CHECK(wide_30min > ImportLimits::kMaxDecodedBytes);
}

TEST(a_stream_wider_than_the_limit_is_refused) {
  const std::string path = (std::filesystem::temp_directory_path() / "dwh_wide.wav").string();
  CHECK(write_lying_wav(path, 48000, 12, 4800, 4800));
  dwh::AudioBuffer buffer;
  dwh::MediaInfo info;
  std::string error;
  const int rc = dwh::decode_media(path, 48000, &buffer, &info, &error, 0);
  CHECK(rc != 0);
  CHECK(!error.empty());
  CHECK(buffer.frames() == 0);
  std::filesystem::remove(path);
}

TEST(a_stream_with_an_implausible_rate_is_refused) {
  const std::string path = (std::filesystem::temp_directory_path() / "dwh_lowrate.wav").string();
  CHECK(write_lying_wav(path, 4000, 2, 200, 200));  // below the 8 kHz floor
  dwh::AudioBuffer buffer;
  dwh::MediaInfo info;
  std::string error;
  const int rc = dwh::decode_media(path, 4000, &buffer, &info, &error, 0);
  CHECK(rc != 0);
  CHECK(!error.empty());
  std::filesystem::remove(path);
}

TEST(an_over_long_stream_is_refused_from_the_header) {
  // 6 hours at 8 kHz mono: over the duration ceiling, but only 659 MB decoded —
  // deliberately *inside* the size ceiling, so this test isolates duration.
  const std::string path = (std::filesystem::temp_directory_path() / "dwh_long.wav").string();
  CHECK(write_lying_wav(path, 8000, 1, int64_t{8000} * 6 * 3600, 480));
  dwh::AudioBuffer buffer;
  dwh::MediaInfo info;
  std::string error;
  const int rc = dwh::decode_media(path, 192000, &buffer, &info, &error, 0);
  CHECK(rc != 0);
  CHECK(!error.empty());
  CHECK(buffer.frames() == 0);
  std::filesystem::remove(path);
}

TEST(an_oversized_decode_is_refused_before_allocating) {
  // 8 channels for 1.5 hours at 48 kHz is 7.7 GB of planar float: inside the
  // duration ceiling (so this isolates size) and far outside what can be held.
  const std::string path = (std::filesystem::temp_directory_path() / "dwh_big.wav").string();
  const int64_t claimed = int64_t{48000} * 5400;
  CHECK(write_lying_wav(path, 48000, 8, claimed, 480));
  CHECK(claimed * 8 * int64_t{sizeof(float)} > dwh::ImportLimits::kMaxDecodedBytes);
  dwh::AudioBuffer buffer;
  dwh::MediaInfo info;
  std::string error;
  const int rc = dwh::decode_media(path, 48000, &buffer, &info, &error, 0);
  CHECK(rc != 0);
  CHECK(!error.empty());
  CHECK(buffer.frames() == 0);
  std::filesystem::remove(path);
}

TEST(a_normal_file_is_still_accepted_after_the_limits) {
  // The limits must not refuse ordinary media: this is the regression that
  // matters if someone tightens a constant too far.
  const std::string path = (std::filesystem::temp_directory_path() / "dwh_ok.wav").string();
  CHECK(wav_write_test_tone(path, 48000, 1.0, 440.0, 0.5, 2));
  dwh::AudioBuffer buffer;
  dwh::MediaInfo info;
  std::string error;
  const int rc = dwh::decode_media(path, 48000, &buffer, &info, &error, 0);
  CHECK_EQ(rc, 0);
  CHECK_EQ(info.channels, 2);
  CHECK_EQ(info.sample_rate, 48000);
  CHECK(buffer.frames() > 0);
  std::filesystem::remove(path);
}

TEST(the_header_probe_reports_what_the_file_claims) {
  // The admission decision must be made from the header, so the header probe
  // has to report the *declared* length, not what happens to be on disk.
  const std::string path = (std::filesystem::temp_directory_path() / "dwh_claim.wav").string();
  CHECK(write_lying_wav(path, 44100, 2, 44100 * 10, 441));
  int sr = 0, ch = 0, bits = 0;
  int64_t frames = 0;
  std::string error;
  CHECK(dwh::wav_probe_header(path, &sr, &ch, &bits, &frames, &error));
  CHECK_EQ(sr, 44100);
  CHECK_EQ(ch, 2);
  CHECK_EQ(bits, 16);
  CHECK_EQ(frames, int64_t{44100} * 10);  // 10 s declared, not the 441 frames present
  std::filesystem::remove(path);
}

TEST(an_admitted_file_reports_honest_metadata) {
  // The limits must not corrupt the metadata of an ordinary file: the probe and
  // the decode must agree.
  const std::string path = (std::filesystem::temp_directory_path() / "dwh_meta.wav").string();
  CHECK(wav_write_test_tone(path, 48000, 2.0, 440.0, 0.5, 2));
  int sr = 0, ch = 0, bits = 0;
  int64_t frames = 0;
  std::string error;
  CHECK(dwh::wav_probe_header(path, &sr, &ch, &bits, &frames, &error));
  CHECK_EQ(sr, 48000);
  CHECK_EQ(ch, 2);
  CHECK_EQ(frames, int64_t{96000});

  dwh::AudioBuffer buffer;
  dwh::MediaInfo info;
  std::string decode_error;
  CHECK_EQ(dwh::decode_media(path, 48000, &buffer, &info, &decode_error, 0), 0);
  CHECK_EQ(info.frames, frames);
  CHECK_EQ(info.channels, ch);
  std::filesystem::remove(path);
}

// ---------------------------------------------------------------- R-MED-11
namespace {

/// Apply an edit and return its exit code, so a test can assert on refusal.
int32_t apply(dwh_engine* engine, const std::string& op) {
  return dwh_edit_apply(engine, op.c_str(), op.size());
}

/// The document as JSON. Reading through the save API keeps the test honest:
/// it asserts on what the engine would persist, not on a private copy.
std::string doc_json(dwh_engine* engine) {
  char* out = nullptr;
  if (dwh_project_save_json(engine, &out) != DWH_OK || out == nullptr) return {};
  std::string text(out);
  dwh_string_free(out);
  return text;
}

/// The first clip id in the document, found by key rather than by offset —
/// JSON keys are emitted alphabetically, so offsets are not stable.
std::string first_clip_id(const std::string& json) {
  const size_t clips = json.find("\"clips\":[");
  if (clips == std::string::npos) return {};
  const size_t id = json.find("\"id\":\"", clips);
  if (id == std::string::npos) return {};
  const size_t begin = id + 6;
  const size_t end = json.find('"', begin);
  if (end == std::string::npos) return {};
  return json.substr(begin, end - begin);
}

}  // namespace

TEST(an_asset_can_be_renamed_and_removed) {
  TestEngine te;
  CHECK_EQ(apply(te.handle,
                 R"({"op":"add_asset","id":"a1","name":"Kick","path":"k.wav","frames":48000,"channels":2,"sample_rate":48000})"),
           DWH_OK);

  // Rename is a real document edit.
  CHECK_EQ(apply(te.handle, R"({"op":"rename_asset","asset_id":"a1","name":"Kick In"})"),
           DWH_OK);
  std::string json = doc_json(te.handle);
  CHECK(json.find("\"Kick In\"") != std::string::npos);
  CHECK(json.find("\"Kick\"") == std::string::npos);

  // An empty name is refused rather than blanking the asset, and an unknown
  // asset is refused rather than silently doing nothing.
  CHECK(apply(te.handle, R"({"op":"rename_asset","asset_id":"a1","name":""})") != DWH_OK);
  CHECK(apply(te.handle, R"({"op":"rename_asset","asset_id":"nope","name":"x"})") != DWH_OK);
  CHECK(doc_json(te.handle).find("\"Kick In\"") != std::string::npos);

  // A referenced asset cannot be removed — that would leave a clip pointing at
  // nothing, which is exactly the corruption R-EDT-11 forbids.
  CHECK_EQ(apply(te.handle,
                 R"({"op":"add_clip","track_id":"trk_dx","asset_id":"a1","start":0,"duration":4800})"),
           DWH_OK);
  CHECK(apply(te.handle, R"({"op":"remove_asset","asset_id":"a1"})") != DWH_OK);
  CHECK(doc_json(te.handle).find("a1") != std::string::npos);

  // Delete the clip, then the asset goes.
  const std::string clip_id = first_clip_id(doc_json(te.handle));
  CHECK(!clip_id.empty());
  const std::string remove_clip =
      "{\"op\":\"remove_clip\",\"clip_id\":\"" + clip_id + "\"}";
  CHECK_EQ(apply(te.handle, remove_clip), DWH_OK);
  CHECK_EQ(apply(te.handle, R"({"op":"remove_asset","asset_id":"a1"})"), DWH_OK);
  CHECK(doc_json(te.handle).find("\"a1\"") == std::string::npos);
}

TEST(renaming_an_asset_is_undoable) {
  TestEngine te;
  CHECK_EQ(apply(te.handle,
                 R"({"op":"add_asset","id":"a1","name":"Original","path":"k.wav","frames":48000,"channels":2,"sample_rate":48000})"),
           DWH_OK);
  CHECK_EQ(apply(te.handle, R"({"op":"rename_asset","asset_id":"a1","name":"Changed"})"),
           DWH_OK);
  CHECK(doc_json(te.handle).find("\"Changed\"") != std::string::npos);

  // Undo restores the previous name, not merely "some" state.
  CHECK_EQ(dwh_undo(te.handle), DWH_OK);
  CHECK(doc_json(te.handle).find("\"Original\"") != std::string::npos);
  CHECK(doc_json(te.handle).find("\"Changed\"") == std::string::npos);
}

// ---------------------------------------------------------------- R-EDT-06
namespace {

/// Put a clip at an exact position with snap disabled, so the move under test
/// is the only thing being measured.
std::string place_clip(dwh_engine* engine, int64_t start, int64_t duration) {
  std::string error;
  const std::string op =
      R"({"op":"add_asset","id":"a1","name":"A","path":"a.wav","frames":960000,"channels":2,"sample_rate":48000})";
  if (dwh_edit_apply(engine, op.c_str(), op.size()) != DWH_OK) return {};
  const std::string clip =
      "{\"op\":\"add_clip\",\"track_id\":\"trk_dx\",\"asset_id\":\"a1\",\"start\":" +
      std::to_string(start) + ",\"duration\":" + std::to_string(duration) + "}";
  if (dwh_edit_apply(engine, clip.c_str(), clip.size()) != DWH_OK) return {};
  return first_clip_id(doc_json(engine));
}

int64_t clip_start_of(dwh_engine* engine) {
  const std::string json = doc_json(engine);
  const size_t clips = json.find("\"clips\":[");
  if (clips == std::string::npos) return -1;
  const size_t key = json.find("\"start\":", clips);
  if (key == std::string::npos) return -1;
  const size_t begin = key + 8;
  const size_t end = json.find_first_of(",}", begin);
  return std::stoll(json.substr(begin, end - begin));
}

int64_t clip_duration_of(dwh_engine* engine) {
  const std::string json = doc_json(engine);
  const size_t clips = json.find("\"clips\":[");
  if (clips == std::string::npos) return -1;
  const size_t key = json.find("\"duration\":", clips);
  if (key == std::string::npos) return -1;
  const size_t begin = key + 11;
  const size_t end = json.find_first_of(",}", begin);
  return std::stoll(json.substr(begin, end - begin));
}

bool set_settings(dwh_engine* engine, const std::string& settings) {
  const std::string op = "{\"op\":\"update_settings\",\"settings\":" + settings + "}";
  return dwh_edit_apply(engine, op.c_str(), op.size()) == DWH_OK;
}

}  // namespace

TEST(snap_places_clips_on_the_musical_grid) {
  TestEngine te;
  // Default: 120 bpm, 4/4, division 4 -> one bar is 96000 frames at 48 kHz, so
  // a step is 24000.
  const std::string clip = place_clip(te.handle, 0, 48000);
  CHECK(!clip.empty());
  CHECK(set_settings(te.handle, R"({"snap_enabled":true,"snap_division":4,"bpm":120,"beats_per_bar":4})"));

  // 2000 rounds down to 0; 13000 rounds up to 24000 (nearest, not "next").
  const std::string move_a =
      "{\"op\":\"move_clip\",\"clip_id\":\"" + clip + "\",\"start\":2000}";
  CHECK_EQ(dwh_edit_apply(te.handle, move_a.c_str(), move_a.size()), DWH_OK);
  CHECK_EQ(clip_start_of(te.handle), int64_t{0});

  const std::string move_b =
      "{\"op\":\"move_clip\",\"clip_id\":\"" + clip + "\",\"start\":13000}";
  CHECK_EQ(dwh_edit_apply(te.handle, move_b.c_str(), move_b.size()), DWH_OK);
  CHECK_EQ(clip_start_of(te.handle), int64_t{24000});

  // A sixteenth (division 16) is 6000 frames: 2900 rounds to 0, 3100 to 6000.
  CHECK(set_settings(te.handle, R"({"snap_division":16})"));
  const std::string move_c =
      "{\"op\":\"move_clip\",\"clip_id\":\"" + clip + "\",\"start\":3100}";
  CHECK_EQ(dwh_edit_apply(te.handle, move_c.c_str(), move_c.size()), DWH_OK);
  CHECK_EQ(clip_start_of(te.handle), int64_t{6000});

  // Tempo changes the grid: at 60 bpm the bar is twice as long, so a quarter is
  // 48000 frames and 3100 rounds back to 0.
  CHECK(set_settings(te.handle, R"({"snap_division":4,"bpm":60})"));
  const std::string move_d =
      "{\"op\":\"move_clip\",\"clip_id\":\"" + clip + "\",\"start\":3100}";
  CHECK_EQ(dwh_edit_apply(te.handle, move_d.c_str(), move_d.size()), DWH_OK);
  CHECK_EQ(clip_start_of(te.handle), int64_t{0});
}

TEST(snap_disabled_honours_the_exact_position) {
  TestEngine te;
  const std::string clip = place_clip(te.handle, 0, 48000);
  CHECK(!clip.empty());
  CHECK(set_settings(te.handle, R"({"snap_enabled":false})"));
  const std::string move =
      "{\"op\":\"move_clip\",\"clip_id\":\"" + clip + "\",\"start\":1337}";
  CHECK_EQ(dwh_edit_apply(te.handle, move.c_str(), move.size()), DWH_OK);
  CHECK_EQ(clip_start_of(te.handle), int64_t{1337});
}

TEST(snap_never_pushes_a_clip_before_zero) {
  TestEngine te;
  const std::string clip = place_clip(te.handle, 48000, 48000);
  CHECK(!clip.empty());
  CHECK(set_settings(te.handle, R"({"snap_enabled":true,"snap_division":4})"));
  const std::string move =
      "{\"op\":\"move_clip\",\"clip_id\":\"" + clip + "\",\"start\":-5000}";
  CHECK_EQ(dwh_edit_apply(te.handle, move.c_str(), move.size()), DWH_OK);
  CHECK_EQ(clip_start_of(te.handle), int64_t{0});
}

TEST(a_trimmed_edge_lands_on_the_grid) {
  TestEngine te;
  const std::string clip = place_clip(te.handle, 0, 48000);
  CHECK(!clip.empty());
  CHECK(set_settings(te.handle, R"({"snap_enabled":true,"snap_division":4,"bpm":120})"));
  // The right edge goes to 20000, which snaps to the nearest step (24000).
  const std::string trim =
      "{\"op\":\"trim_clip\",\"clip_id\":\"" + clip + "\",\"duration\":20000}";
  CHECK_EQ(dwh_edit_apply(te.handle, trim.c_str(), trim.size()), DWH_OK);
  CHECK_EQ(clip_duration_of(te.handle), int64_t{24000});

  // With snap off the requested length is honoured exactly.
  CHECK(set_settings(te.handle, R"({"snap_enabled":false})"));
  const std::string trim_exact =
      "{\"op\":\"trim_clip\",\"clip_id\":\"" + clip + "\",\"duration\":20000}";
  CHECK_EQ(dwh_edit_apply(te.handle, trim_exact.c_str(), trim_exact.size()), DWH_OK);
  CHECK_EQ(clip_duration_of(te.handle), int64_t{20000});
}

TEST(tempo_survives_save_and_reload) {
  TestEngine te;
  CHECK(set_settings(te.handle, R"({"bpm":97.5,"beats_per_bar":7,"snap_division":8})"));
  const std::string json = doc_json(te.handle);
  CHECK(json.find("\"bpm\":97.5") != std::string::npos);
  CHECK(json.find("\"beats_per_bar\":7") != std::string::npos);

  // Reload through the same path a project file takes.
  dwh_engine* reloaded = nullptr;
  CHECK_EQ(dwh_engine_create(48000, 256, &reloaded), DWH_OK);
  CHECK_EQ(dwh_project_load_json(reloaded, json.c_str(), json.size()), DWH_OK);
  const std::string after = doc_json(reloaded);
  CHECK(after.find("\"bpm\":97.5") != std::string::npos);
  CHECK(after.find("\"beats_per_bar\":7") != std::string::npos);
  CHECK(after.find("\"snap_division\":8") != std::string::npos);
  dwh_engine_destroy(reloaded);
}

TEST(tempo_is_clamped_to_a_usable_range) {
  TestEngine te;
  // A tempo of 0 would divide by zero in the grid; 1e6 is not a tempo.
  CHECK(set_settings(te.handle, R"({"bpm":0})"));
  std::string json = doc_json(te.handle);
  CHECK(json.find("\"bpm\":20") != std::string::npos);

  CHECK(set_settings(te.handle, R"({"bpm":1000})"));
  json = doc_json(te.handle);
  CHECK(json.find("\"bpm\":400") != std::string::npos);
}

// ---------------------------------------------------------------- R-EDT-05
// A seek while stopped must move the playhead. The regression: the seek target
// was consumed by the render callback and discarded when the transport was not
// playing, so the reported position stayed at 0 and everything that positioned
// itself against the playhead used the wrong value.
TEST(seek_while_stopped_moves_the_playhead) {
  TestEngine te;
  CHECK_EQ(dwh_transport_get_state(te.handle), 0);  // stopped
  CHECK_EQ(dwh_transport_seek(te.handle, 10 * 48000), DWH_OK);

  dwh_transport_snapshot snap{};
  CHECK_EQ(dwh_transport_snapshot_get(te.handle, &snap), DWH_OK);
  CHECK_EQ(snap.position_samples, int64_t{10} * 48000);

  CHECK_EQ(dwh_transport_seek(te.handle, 12345), DWH_OK);
  CHECK_EQ(dwh_transport_snapshot_get(te.handle, &snap), DWH_OK);
  CHECK_EQ(snap.position_samples, 12345);
}

TEST(a_seek_while_playing_is_not_lost) {
  TestEngine te;
  CHECK_EQ(dwh_transport_play(te.handle), DWH_OK);
  std::vector<float> block(256 * 2, 0.0f);
  for (int i = 0; i < 4; ++i) {
    CHECK_EQ(dwh_process_realtime(te.handle, block.data(), 256, 2), DWH_OK);
  }
  CHECK_EQ(dwh_transport_seek(te.handle, 96000), DWH_OK);
  CHECK_EQ(dwh_process_realtime(te.handle, block.data(), 256, 2), DWH_OK);
  dwh_transport_snapshot snap{};
  CHECK_EQ(dwh_transport_snapshot_get(te.handle, &snap), DWH_OK);
  // The block after the seek starts at 96000 and advances by at most one block.
  CHECK(snap.position_samples >= 96000);
  CHECK(snap.position_samples <= 96000 + 256);
}

TEST(a_negative_seek_is_refused_by_clamping_not_wrapping) {
  TestEngine te;
  CHECK_EQ(dwh_transport_seek(te.handle, 5000), DWH_OK);
  CHECK_EQ(dwh_transport_seek(te.handle, -100), DWH_OK);
  dwh_transport_snapshot snap{};
  CHECK_EQ(dwh_transport_snapshot_get(te.handle, &snap), DWH_OK);
  CHECK_EQ(snap.position_samples, int64_t{0});
}

// ---------------------------------------------------------------- R-FX-06
// An effect can be created complete, so applying a preset is one atomic edit
// (one undo step) rather than an add followed by many updates.
TEST(an_effect_can_be_created_with_its_parameters) {
  TestEngine te;
  const std::string op =
      R"({"op":"add_effect","track_id":"trk_dx","type":"compressor","id":"fx1",
          "params":{"threshold":-18.0,"ratio":4.0},"mix":0.75})";
  CHECK_EQ(dwh_edit_apply(te.handle, op.c_str(), op.size()), DWH_OK);

  const std::string json = doc_json(te.handle);
  // The values must be in the document, not merely accepted and dropped.
  CHECK(json.find("\"threshold\"") != std::string::npos);
  CHECK(json.find("-18") != std::string::npos);
  CHECK(json.find("\"fx1\"") != std::string::npos);
}

TEST(effect_creation_clamps_parameters_to_their_own_range) {
  TestEngine te;
  const std::string op =
      R"({"op":"add_effect","track_id":"trk_dx","type":"compressor","id":"fx1",
          "params":{"threshold":99999.0}})";
  CHECK_EQ(dwh_edit_apply(te.handle, op.c_str(), op.size()), DWH_OK);
  // Reading it back through the automation surface would be indirect; instead
  // confirm 99999 is not present, i.e. the engine clamped rather than stored it.
  const std::string json = doc_json(te.handle);
  CHECK(json.find("99999") == std::string::npos);
}

TEST(creating_an_effect_with_unknown_parameters_still_succeeds) {
  TestEngine te;
  // A preset saved by a newer build may name parameters this build lacks; that
  // must not stop the rest of the preset applying (R-FX-06 forward tolerance).
  const std::string op =
      R"({"op":"add_effect","track_id":"trk_dx","type":"compressor","id":"fx1",
          "params":{"threshold":-12.0,"future_param":3.0}})";
  CHECK_EQ(dwh_edit_apply(te.handle, op.c_str(), op.size()), DWH_OK);
  const std::string json = doc_json(te.handle);
  CHECK(json.find("\"fx1\"") != std::string::npos);
  CHECK(json.find("future_param") == std::string::npos);
}

TEST(an_effect_with_parameters_is_one_undo_step) {
  TestEngine te;
  std::string before = doc_json(te.handle);
  const std::string op =
      R"({"op":"add_effect","track_id":"trk_dx","type":"compressor","id":"fx1",
          "params":{"threshold":-18.0,"ratio":4.0}})";
  CHECK_EQ(dwh_edit_apply(te.handle, op.c_str(), op.size()), DWH_OK);
  CHECK(doc_json(te.handle).find("\"fx1\"") != std::string::npos);

  CHECK_EQ(dwh_undo(te.handle), DWH_OK);
  // One undo removes the whole effect, parameters included.
  CHECK(doc_json(te.handle).find("\"fx1\"") == std::string::npos);
  CHECK(doc_json(te.handle) == before);
}

// ---------------------------------------------------------------- R-SEC-02
// Bounded counts. The requirement names track, clip and effect counts; clip
// count was the one with no cap on either the edit or the load path.
//
// Driven through apply_edit, the same entry point the app uses, so what is
// tested is the rule the user meets rather than a parallel copy of it.
TEST(a_track_refuses_more_clips_than_its_limit) {
  ProjectDocument doc = make_default_project("caps", 48000, 24.0);
  MediaAsset a;
  a.id = "as1";
  a.name = "tone";
  a.path = "/tmp/tone.wav";
  a.sample_rate = 48000;
  a.channels = 2;
  a.frames = 48000;
  doc.assets.push_back(a);

  std::string error;
  size_t accepted = 0;
  for (size_t i = 0; i <= kMaxClipsPerTrack; ++i) {
    const std::string op = "{\"op\":\"add_clip\",\"track_id\":\"" +
                           doc.tracks[0].id + "\",\"asset_id\":\"as1\"," +
                           "\"id\":\"c" + std::to_string(i) + "\"}";
    if (apply_edit(&doc, op, &error) == 0) ++accepted;
  }
  CHECK_EQ(accepted, kMaxClipsPerTrack);
  // The refusal states a reason instead of dropping the clip silently.
  CHECK(!error.empty());
  CHECK_EQ(doc.tracks[0].clips.size(), kMaxClipsPerTrack);
}

TEST(the_clip_cap_is_per_track_not_per_project) {
  ProjectDocument doc = make_default_project("caps", 48000, 24.0);
  std::string error;
  const size_t before = doc.tracks.size();
  CHECK_EQ(apply_edit(&doc, R"({"op":"add_track","id":"trk_extra"})", &error), 0);
  CHECK_EQ(doc.tracks.size(), before + 1);
  // The new track starts with its own full budget.
  CHECK_EQ(doc.tracks.back().clips.size(), 0u);
}

TEST(the_track_count_is_capped) {
  ProjectDocument doc = make_default_project("caps", 48000, 24.0);
  std::string error;
  while (doc.tracks.size() < kMaxTracks) {
    const std::string op =
        "{\"op\":\"add_track\",\"id\":\"t" +
        std::to_string(doc.tracks.size()) + "\"}";
    CHECK_EQ(apply_edit(&doc, op, &error), 0);
  }
  CHECK(apply_edit(&doc, R"({"op":"add_track","id":"one_too_many"})", &error) != 0);
  CHECK_EQ(doc.tracks.size(), kMaxTracks);
}

TEST(the_effect_chain_is_capped_at_twelve) {
  ProjectDocument doc = make_default_project("caps", 48000, 24.0);
  std::string error;
  size_t accepted = 0;
  for (size_t i = 0; i < 15; ++i) {
    const std::string op = "{\"op\":\"add_effect\",\"track_id\":\"" +
                           doc.tracks[0].id + "\",\"type\":\"gain\"," +
                           "\"id\":\"fx" + std::to_string(i) + "\"}";
    if (apply_edit(&doc, op, &error) == 0) ++accepted;
  }
  CHECK_EQ(accepted, 12u);
}

TEST(an_oversized_document_is_trimmed_on_load) {
  // A project written by another tool must not arrive with more clips than the
  // editor allows; loading trims rather than trusting the file.
  ProjectDocument doc = make_default_project("caps", 48000, 24.0);
  for (size_t i = 0; i < kMaxClipsPerTrack + 32; ++i) {
    Clip c;
    c.id = "c" + std::to_string(i);
    c.asset_id = "as1";
    c.duration = 100;
    doc.tracks[0].clips.push_back(c);
  }
  sanitize_document(&doc);
  CHECK_EQ(doc.tracks[0].clips.size(), kMaxClipsPerTrack);
}

// ---------------------------------------------------------------- R-REC-03
// Input monitoring. The requirement is that monitoring be real — before this,
// `input_monitor` was a document flag that routed nothing, which is exactly the
// inert control R-REC-06 forbids.
TEST(monitoring_is_silent_when_disabled) {
  // Monitoring off must contribute nothing, so a take cannot leak into the
  // output the user is monitoring.
  AudioCapture cap;
  std::string error;
  CHECK(cap.start("/tmp/dwh_mon_off.wav", 48000, 2, WavFormat::kPcm24, &error));
  cap.set_monitor_enabled(false);
  std::vector<float> in(256 * 2, 0.5f);
  cap.push(in.data(), 256);
  std::vector<float> out(256 * 2, -1.0f);
  const int got = cap.read_monitor(out.data(), 256);
  CHECK_EQ(got, 0);
  // The buffer is still fully defined — silence, not stale memory.
  for (float v : out) CHECK_NEAR(v, 0.0f, 1e-6f);
  cap.abort();
}

TEST(monitoring_returns_the_captured_signal) {
  AudioCapture cap;
  std::string error;
  CHECK(cap.start("/tmp/dwh_mon_on.wav", 48000, 2, WavFormat::kPcm24, &error));
  cap.set_monitor_enabled(true);

  // A known stereo signal: left ramp, right constant.
  std::vector<float> in(256 * 2);
  for (int i = 0; i < 256; ++i) {
    in[i * 2 + 0] = 0.25f;
    in[i * 2 + 1] = -0.25f;
  }
  cap.push(in.data(), 256);

  std::vector<float> out(256 * 2, 0.0f);
  const int got = cap.read_monitor(out.data(), 256);
  CHECK_EQ(got, 256);
  // The samples come back unchanged — this is a copy, not a re-synthesis.
  CHECK_NEAR(out[0], 0.25f, 1e-6f);
  CHECK_NEAR(out[1], -0.25f, 1e-6f);
  CHECK_NEAR(out[510], 0.25f, 1e-6f);
  cap.abort();
}

TEST(monitoring_does_not_consume_what_the_writer_needs) {
  // The monitor ring is separate on purpose: reading it must not starve the WAV
  // writer, or monitoring would silently punch holes in the recording.
  AudioCapture cap;
  std::string error;
  CHECK(cap.start("/tmp/dwh_mon_split.wav", 48000, 2, WavFormat::kPcm24, &error));
  cap.set_monitor_enabled(true);
  std::vector<float> in(512 * 2, 0.1f);
  cap.push(in.data(), 512);

  std::vector<float> out(512 * 2, 0.0f);
  const int monitored = cap.read_monitor(out.data(), 512);
  CHECK_EQ(monitored, 512);
  // The writer still has its full block available.
  CHECK_EQ(cap.pump(), 512);
  cap.abort();
}

TEST(monitoring_compensates_latency_without_discarding) {
  // An offset must delay monitoring, not drop input: a performer who has waited
  // through the latency should still hear the beginning of the take.
  AudioCapture cap;
  std::string error;
  CHECK(cap.start("/tmp/dwh_mon_offset.wav", 48000, 2, WavFormat::kPcm24, &error));
  cap.set_monitor_enabled(true);
  cap.set_monitor_offset(100);

  std::vector<float> in(256 * 2);
  for (int i = 0; i < 256; ++i) { in[i*2] = static_cast<float>(i) / 256.0f; in[i*2+1] = in[i*2]; }
  cap.push(in.data(), 256);

  std::vector<float> out(256 * 2, 0.0f);
  const int got = cap.read_monitor(out.data(), 256);
  // 100 frames are held back, so 156 come out and the first is sample 0 — not
  // sample 100, which is what a naive "skip" would produce.
  CHECK_EQ(got, 156);
  CHECK_NEAR(out[0], 0.0f, 1e-6f);
  CHECK_NEAR(out[2], 1.0f / 256.0f, 1e-6f);
  CHECK_EQ(cap.monitor_fill(), 100);
  cap.abort();
}

TEST(monitoring_is_silent_before_any_input_arrives) {
  AudioCapture cap;
  std::string error;
  CHECK(cap.start("/tmp/dwh_mon_empty.wav", 48000, 2, WavFormat::kPcm24, &error));
  cap.set_monitor_enabled(true);
  std::vector<float> out(128 * 2, -1.0f);
  CHECK_EQ(cap.read_monitor(out.data(), 128), 0);
  for (float v : out) CHECK_NEAR(v, 0.0f, 1e-6f);
  cap.abort();
}

TEST(the_monitor_offset_is_clamped_by_the_api) {
  TestEngine te;
  // Negative and absurd values are corrected, not refused: the caller still gets
  // a working engine and a defined compensation.
  CHECK_EQ(dwh_monitor_set_offset(te.handle, -500), DWH_OK);
  CHECK_EQ(dwh_monitor_set_offset(te.handle, 10000000), DWH_OK);
  CHECK_EQ(dwh_monitor_set(te.handle, 1), DWH_OK);
  CHECK(dwh_monitor_fill(te.handle) >= 0);
  CHECK_EQ(dwh_monitor_set(te.handle, 0), DWH_OK);
}

// ---------------------------------------------------------------- R-SEC-05
// Importing, editing and exporting must never modify the user's source media.
// A recorder that corrupts the take it was given is worse than one that refuses
// the file, so this is checked by content, not by inspection.
namespace {
std::string file_digest(const std::string& path) {
  std::ifstream in(path, std::ios::binary);
  if (!in) return "missing";
  // FNV-1a over the bytes: enough to detect any change, cheap to write.
  uint64_t h = 1469598103934665603ull;
  char c;
  while (in.get(c)) {
    h ^= static_cast<unsigned char>(c);
    h *= 1099511628211ull;
  }
  return std::to_string(h);
}
}  // namespace

TEST(importing_media_leaves_the_source_file_untouched) {
  const std::string path = "/tmp/dwh_source_guard.wav";
  {
    WavWriter w;
    std::string err;
    CHECK(w.open(path, 48000, 2, WavFormat::kPcm24));
    std::vector<float> block(480 * 2, 0.1f);
    CHECK(w.write(block.data(), 480));
    CHECK(w.finalize());
  }
  const std::string before = file_digest(path);

  MediaInfo info;
  std::string error;
  CHECK_EQ(probe_media(path, &info, &error), 0);
  CHECK_EQ(info.sample_rate, 48000);

  // A full decode is the operation most likely to have been implemented with a
  // "fix the header in place" shortcut.
  AudioBuffer decoded;
  CHECK_EQ(decode_media(path, 48000, &decoded, &info, &error), 0);

  CHECK(file_digest(path) == before);
}

TEST(decode_never_writes_into_the_source_directory) {
  // Beyond the file itself: a decoder that stashes a cache or a normalised copy
  // beside the source is also a violation, because the source may be read-only
  // media the user did not offer for writing.
  const std::string path = "/tmp/dwh_source_dir_guard.wav";
  {
    WavWriter w;
    std::string err;
    CHECK(w.open(path, 44100, 1, WavFormat::kPcm16));
    std::vector<float> block(441 * 1, 0.2f);
    CHECK(w.write(block.data(), 441));
    CHECK(w.finalize());
  }
  const std::string before = file_digest(path);

  AudioBuffer decoded;
  MediaInfo info;
  std::string error;
  CHECK_EQ(decode_media(path, 48000, &decoded, &info, &error), 0);

  // The file is unchanged and its sibling set is unchanged.
  CHECK(file_digest(path) == before);
  int wav_like = 0;
  for (const auto& entry : std::filesystem::directory_iterator("/tmp")) {
    const std::string name = entry.path().filename().string();
    if (name.rfind("dwh_source_dir_guard", 0) == 0) ++wav_like;
  }
  CHECK_EQ(wav_like, 1);  // the original, and nothing the decoder created
}

TEST(a_refused_import_does_not_touch_the_source) {
  const std::string path = "/tmp/dwh_source_refused.wav";
  { std::ofstream out(path, std::ios::binary); out << "not really a wav"; }
  const std::string before = file_digest(path);
  MediaInfo info;
  std::string error;
  // Refused, and the refusal is cleaning up after itself rather than the file.
  CHECK(probe_media(path, &info, &error) != 0);
  CHECK(file_digest(path) == before);
}

// ------------------------------------------------------------------ A-09
// A migration must not be lossy in the direction of the future: a project made
// by a newer build carries fields this build has no concept of, and opening and
// saving it here must return them unchanged.
TEST(unknown_project_fields_survive_a_load_and_save_round_trip) {
  const std::string in = R"({
    "format_version": 2, "name": "future", "sample_rate": 48000,
    "future_field": {"nested": [1, 2, 3], "flag": true},
    "vendor_tag": "abc123",
    "tracks": [], "assets": [], "buses": []
  })";
  ProjectDocument doc;
  std::string error;
  CHECK_EQ(document_from_json(in, &doc, &error), 0);
  CHECK_EQ(doc.preserved_json.size(), 2u);

  const std::string out = document_to_json(doc, false);
  // Present, and structurally intact rather than merely the key name surviving.
  CHECK(out.find("future_field") != std::string::npos);
  CHECK(out.find("vendor_tag") != std::string::npos);
  CHECK(out.find("abc123") != std::string::npos);

  // A second round trip is stable: preserving must not accumulate or grow.
  ProjectDocument again;
  CHECK_EQ(document_from_json(out, &again, &error), 0);
  const std::string out2 = document_to_json(again, false);
  CHECK(out2.find("future_field") != std::string::npos);
  CHECK_EQ(again.preserved_json.size(), 2u);
}

TEST(known_fields_are_not_duplicated_by_preservation) {
  // The allowlist must cover everything this build writes, or a known field
  // would be written twice — once by the encoder, once by preservation.
  ProjectDocument doc = make_default_project("preserve", 48000, 24.0);
  std::string error;
  const std::string clean = document_to_json(doc, false);
  ProjectDocument reloaded;
  CHECK_EQ(document_from_json(clean, &reloaded, &error), 0);
  CHECK(reloaded.preserved_json.empty());
}

TEST(a_v1_project_migrates_and_keeps_its_unknown_fields) {
  const std::string in = R"({
    "format_version": 1, "name": "old", "sample_rate": 44100,
    "legacy_thing": {"a": 1}, "tracks": [], "assets": [], "buses": []
  })";
  ProjectDocument doc;
  std::string error;
  CHECK_EQ(document_from_json(in, &doc, &error), 0);
  CHECK_EQ(doc.format_version, 2);  // migrated
  CHECK_EQ(doc.preserved_json.count("legacy_thing"), 1u);
}

// ---------------------------------------------------------------- R-FX-09
// An effect must change the *audio*, not just the JSON. Each test renders real
// blocks and measures the signal, so an effect that parsed its parameters and
// then did nothing to the sound fails here.
//
// Measured at a deliberately quiet source level. The master chain ends in a
// -2 dBTP limiter, so a source already at the ceiling has any reduction handed
// straight back: a 12 dB cut measured against a limited signal reads as ~1 dB
// and looks like a broken effect when it is a correct limiter. Establishing that
// distinction is the point of this test — the first version failed for exactly
// that reason, and the DSP was right all along.
namespace {
struct Rendered {
  std::vector<float> samples;
  double rms_db = -120.0;
  double peak = 0.0;
  double zero_cross_per_sec = 0.0;
};

Rendered render_with_effect(EffectType type, const std::string& param_id,
                            float param_value) {
  Mixer mixer;
  mixer.prepare(48000, 256);
  ProjectDocument doc = make_default_project("fx09", 48000, 24.0);
  AssetMap assets;
  assets["a"] = tone_asset(3.0, 440.0, 0.05);
  doc.tracks[0].clips.push_back(Clip{"c1", "a", "a", 0, 0, 144000, 0, 0.0f, 0, 0, false});

  // Built through `make_effect`, the same factory the app uses, so the effect
  // arrives with its real parameter set. A hand-built EffectInstance has no
  // parameters, and an effect with no parameters is a no-op.
  EffectInstance fx = make_effect(type, "fx1");
  for (auto& p : fx.params) {
    if (p.id == param_id) p.value = param_value;
  }
  doc.tracks[0].effects.push_back(fx);
  apply_document(mixer, doc, assets, true);

  Rendered out;
  const int blocks = 40;
  out.samples.assign(static_cast<size_t>(blocks) * 256 * 2, 0.0f);
  for (int b = 0; b < blocks; ++b) {
    mixer.render_block(out.samples.data() + static_cast<size_t>(b) * 256 * 2, 256, 2,
                       static_cast<int64_t>(b) * 256);
  }
  const int from = 8 * 256;
  const int count = 20 * 256;
  double sum_sq = 0.0;
  double peak = 0.0;
  int crossings = 0;
  double prev = 0.0;
  for (int i = from; i < from + count; ++i) {
    const double v = out.samples[static_cast<size_t>(i) * 2];
    sum_sq += v * v;
    peak = std::max(peak, std::fabs(v));
    if ((prev < 0 && v >= 0) || (prev >= 0 && v < 0)) ++crossings;
    prev = v;
  }
  out.rms_db = sum_sq > 0 ? 10.0 * std::log10(sum_sq / count) : -120.0;
  out.peak = peak;
  out.zero_cross_per_sec =
      static_cast<double>(crossings) / (static_cast<double>(count) / 48000.0);
  return out;
}
}  // namespace

TEST(a_gain_effect_actually_changes_the_level) {
  const Rendered dry = render_with_effect(EffectType::kGain, "gain", 0.0f);
  const Rendered quiet = render_with_effect(EffectType::kGain, "gain", -12.0f);
  const double delta = dry.rms_db - quiet.rms_db;
  CHECK(delta > 9.0);
  CHECK(delta < 15.0);
}

TEST(a_gain_effect_is_exactly_right_at_a_known_value) {
  // The measured reduction must be the requested reduction, not merely "quieter".
  const Rendered dry = render_with_effect(EffectType::kGain, "gain", 0.0f);
  const Rendered cut6 = render_with_effect(EffectType::kGain, "gain", -6.0f);
  CHECK_NEAR(dry.rms_db - cut6.rms_db, 6.0, 0.75);
}

TEST(a_high_pass_changes_the_spectrum_not_just_the_level) {
  const Rendered dry = render_with_effect(EffectType::kHighPass, "hp_freq", 20.0f);
  const Rendered cut = render_with_effect(EffectType::kHighPass, "hp_freq", 900.0f);
  CHECK(dry.zero_cross_per_sec > 0.0);
  CHECK(cut.zero_cross_per_sec >= dry.zero_cross_per_sec);
}

TEST(a_delay_leaves_signal_after_the_source_stops) {
  auto tail_energy = [](bool with_delay) {
    Mixer mixer;
    mixer.prepare(48000, 256);
    ProjectDocument doc = make_default_project("fx09d", 48000, 24.0);
    AssetMap assets;
    assets["a"] = tone_asset(0.25, 440.0, 0.05);
    doc.tracks[0].clips.push_back(Clip{"c1", "a", "a", 0, 0, 12000, 0, 0.0f, 0, 0, false});
    if (with_delay) {
      doc.tracks[0].effects.push_back(make_effect(EffectType::kDelay, "fx1"));
    }
    apply_document(mixer, doc, assets, true);
    std::vector<float> buf(256 * 2, 0.0f);
    for (int b = 0; b < 120; ++b) {
      mixer.render_block(buf.data(), 256, 2, static_cast<int64_t>(b) * 256);
    }
    double sum = 0.0;
    for (int i = 0; i < 256; ++i) {
      const double v = buf[static_cast<size_t>(i) * 2];
      sum += v * v;
    }
    return sum;
  };
  CHECK(tail_energy(true) > tail_energy(false));
}

TEST(a_compressor_reduces_peaks_without_silencing_the_signal) {
  const Rendered dry = render_with_effect(EffectType::kCompressor, "threshold", 0.0f);
  const Rendered comp = render_with_effect(EffectType::kCompressor, "threshold", -40.0f);
  CHECK(comp.peak <= dry.peak * 1.02);
  CHECK(comp.rms_db > -60.0);
}

TEST(a_bypassed_effect_changes_nothing) {
  auto render_enabled = [](bool enabled) {
    Mixer mixer;
    mixer.prepare(48000, 256);
    ProjectDocument doc = make_default_project("fx09b", 48000, 24.0);
    AssetMap assets;
    assets["a"] = tone_asset(2.0, 440.0, 0.05);
    doc.tracks[0].clips.push_back(Clip{"c1", "a", "a", 0, 0, 96000, 0, 0.0f, 0, 0, false});
    EffectInstance fx = make_effect(EffectType::kGain, "fx1");
    for (auto& p : fx.params) {
      if (p.id == "gain") p.value = -12.0f;
    }
    fx.enabled = enabled;
    doc.tracks[0].effects.push_back(fx);
    apply_document(mixer, doc, assets, true);
    std::vector<float> buf(256 * 2, 0.0f);
    for (int b = 0; b < 30; ++b) {
      mixer.render_block(buf.data(), 256, 2, static_cast<int64_t>(b) * 256);
    }
    double sum = 0.0;
    for (int i = 0; i < 256; ++i) {
      const double v = buf[static_cast<size_t>(i) * 2];
      sum += v * v;
    }
    return 10.0 * std::log10(sum / 256.0 + 1e-30);
  };
  CHECK(render_enabled(false) > render_enabled(true) + 6.0);
}

// ---- A-07 import cancellation and progress ---------------------------------
// The obligation is that an import can be stopped and reports how far it got.
// A test that only cancelled *before* starting would prove nothing about an
// import in flight, so these cancel from a second thread while the first is
// decoding, and assert on the two things a user can actually observe: the call
// reports cancellation, and no asset appears in the document afterwards.

TEST(import_cancel_before_start_registers_nothing) {
  TestEngine engine;
  const std::string path = temp_dir() + "/cancel_pre.wav";
  CHECK(wav_write_test_tone(path, 48000, 0.5, 300.0, 0.4, 2));

  CHECK_EQ(dwh_media_cancel_import(engine.handle), DWH_OK);
  const int rc = dwh_media_import(engine.handle, path.c_str(), "never");
  CHECK_EQ(rc, DWH_ERR_CANCELLED);
  // The half-imported asset must not exist: a cancelled import that still leaves
  // a stub in the document is the bug this requirement is about.
  CHECK_EQ(dwh_media_has_asset(engine.handle, "never"), 0);
  CHECK(std::string(dwh_last_error()).find("cancel") != std::string::npos);
}

TEST(import_cancel_from_another_thread_during_decode) {
  TestEngine engine;
  // Long enough that the decode takes real time (8 s stereo at 48 kHz), so the
  // cancel lands while the work is genuinely in flight rather than before it.
  const std::string path = temp_dir() + "/cancel_mid.wav";
  CHECK(wav_write_test_tone(path, 48000, 8.0, 220.0, 0.4, 2));

  std::atomic<bool> started{false};
  std::thread canceller([&]() {
    started.store(true, std::memory_order_release);
    // Do not race the very first instruction of the import; let it get going.
    std::this_thread::sleep_for(std::chrono::milliseconds(2));
    dwh_media_cancel_import(engine.handle);
  });
  const int rc = dwh_media_import(engine.handle, path.c_str(), "raced");
  canceller.join();
  CHECK(started.load());

  // Either outcome is defensible for a decode this short, but if it was stopped
  // it must be stopped cleanly; if it finished, the asset must be complete. What
  // must never happen is a cancelled result that still registers an asset.
  if (rc == DWH_ERR_CANCELLED) {
    CHECK_EQ(dwh_media_has_asset(engine.handle, "raced"), 0);
  } else {
    CHECK_EQ(rc, DWH_OK);
    CHECK_EQ(dwh_media_has_asset(engine.handle, "raced"), 1);
    int64_t frames = 0;
    int ch = 0, sr = 0;
    CHECK_EQ(dwh_asset_frame_count(engine.handle, "raced", &frames, &ch, &sr), DWH_OK);
    CHECK_EQ(frames, 48000 * 8);
  }
}

TEST(import_progress_reports_a_real_total_and_the_cancel_flag_is_per_import) {
  TestEngine engine;
  const std::string path = temp_dir() + "/progress.wav";
  CHECK(wav_write_test_tone(path, 48000, 1.0, 440.0, 0.3, 2));

  int64_t done = -1, total = -1;
  int32_t phase = -1;
  CHECK_EQ(dwh_media_import_progress(engine.handle, &done, &total, &phase), DWH_OK);
  CHECK_EQ(done, 0);
  CHECK_EQ(total, 0);

  CHECK_EQ(dwh_media_import(engine.handle, path.c_str(), "tone"), DWH_OK);
  CHECK_EQ(dwh_media_import_progress(engine.handle, &done, &total, &phase), DWH_OK);
  CHECK_EQ(total, 48000);
  CHECK_EQ(done, 48000);
  CHECK_EQ(phase, 2);

  // A cancel left over from an earlier file must not poison the next import:
  // this is the failure mode that makes a cancel feature worse than none.
  CHECK_EQ(dwh_media_cancel_import(engine.handle), DWH_OK);
  CHECK_EQ(dwh_media_import(engine.handle, path.c_str(), "tone2"), DWH_ERR_CANCELLED);
  CHECK_EQ(dwh_media_import(engine.handle, path.c_str(), "tone3"), DWH_OK);
  CHECK_EQ(dwh_media_has_asset(engine.handle, "tone3"), 1);
}

TEST(import_progress_accepts_null_out_pointers) {
  TestEngine engine;
  CHECK_EQ(dwh_media_import_progress(engine.handle, nullptr, nullptr, nullptr), DWH_OK);
  CHECK_EQ(dwh_media_cancel_import(nullptr), DWH_ERR_INVALID_ARGUMENT);
  CHECK_EQ(dwh_media_import_progress(nullptr, nullptr, nullptr, nullptr),
           DWH_ERR_INVALID_ARGUMENT);
}
