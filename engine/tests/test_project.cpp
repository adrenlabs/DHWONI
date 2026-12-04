// Copyright (c) 2026 Adren Labs. All rights reserved.
#include "test_harness.h"

#include <string>

#include "timeline/edits.h"
#include <algorithm>
#include <cstdio>
#include <string>
#include <vector>

#include "timeline/project.h"
#include "timeline/project_json.h"

using namespace dwh;

namespace {
int edit(ProjectDocument* doc, const std::string& json) {
  std::string error;
  const int rc = apply_edit(doc, json, &error);
  if (rc != 0) std::printf("  edit error: %s\n", error.c_str());
  return rc;
}

ProjectDocument seeded() {
  ProjectDocument doc = make_default_project("Unit Test", 48000, 24.0);
  MediaAsset asset;
  asset.id = "asset_a";
  asset.name = "Asset A";
  asset.path = "/tmp/asset_a.wav";
  asset.frames = 96000;
  asset.sample_rate = 48000;
  asset.channels = 2;
  asset.duration_sec = 2.0;
  doc.assets.push_back(asset);
  return doc;
}
}  // namespace

TEST(default_project_has_expected_shape) {
  ProjectDocument doc = make_default_project("Session", 48000, 24.0);
  CHECK_EQ(doc.name, std::string("Session"));
  CHECK_EQ(doc.settings.sample_rate, 48000);
  CHECK_EQ(doc.tracks.size(), 8u);
  CHECK(doc.has_master());
  CHECK(doc.tracks[0].kind == TrackKind::kDialogue);
  CHECK_EQ(std::string(track_kind_code(doc.tracks[0].kind)), std::string("DX"));
  for (const auto& t : doc.tracks) CHECK(!t.output_bus_id.empty());
}

TEST(track_kind_codes_roundtrip) {
  for (int i = 0; i <= 9; ++i) {
    const TrackKind kind = static_cast<TrackKind>(i);
    CHECK(track_kind_from_code(track_kind_code(kind)) == kind);
    CHECK(track_kind_colour(kind) > 0u);
  }
}

TEST(effect_type_names_roundtrip) {
  for (int i = 0; i <= 9; ++i) {
    const EffectType type = static_cast<EffectType>(i);
    EffectType back = EffectType::kGain;
    CHECK(effect_type_from_name(effect_type_name(type), &back));
    CHECK(back == type);
  }
  EffectType none = EffectType::kGain;
  CHECK(!effect_type_from_name("not_an_effect", &none));
}

TEST(effect_param_defaults_are_in_range) {
  for (int i = 0; i <= 9; ++i) {
    const EffectInstance fx = make_effect(static_cast<EffectType>(i), "fx");
    CHECK(!fx.params.empty());
    for (const auto& p : fx.params) {
      CHECK(p.min_value <= p.default_value);
      CHECK(p.default_value <= p.max_value);
      CHECK(!p.id.empty());
      // Unitless parameters are the dimensionless Q and mix ratios.
      CHECK(!p.unit.empty() || p.id == "q" || p.id.rfind("q_", 0) == 0 || p.id == "pingpong");
    }
  }
}

TEST(document_json_roundtrip_is_stable) {
  ProjectDocument doc = make_default_project("Round Trip", 48000, 25.0);
  const std::string once = document_to_json(doc, false);
  ProjectDocument back;
  std::string error;
  CHECK_EQ(document_from_json(once, &back, &error), 0);
  const std::string twice = document_to_json(back, false);
  CHECK_EQ(once.size(), twice.size());
  CHECK_EQ(once, twice);
  CHECK_EQ(back.name, std::string("Round Trip"));
  CHECK_EQ(back.tracks.size(), doc.tracks.size());
}

TEST(document_pretty_contains_param_definitions) {
  ProjectDocument doc = make_default_project("Pretty", 48000, 24.0);
  const std::string pretty = document_to_json(doc, true);
  CHECK(pretty.find("param_defs") != std::string::npos);
  CHECK(pretty.find("format_version") != std::string::npos);
  CHECK_EQ(document_to_json(doc, false).find("param_defs"), std::string::npos);
}

TEST(document_load_rejects_garbage) {
  ProjectDocument doc;
  std::string error;
  CHECK_EQ(document_from_json("not json", &doc, &error), -5);
  CHECK(!error.empty());
  CHECK_EQ(document_from_json("", &doc, &error), -5);
  CHECK_EQ(document_from_json("[1,2,3]", &doc, &error), -5);
}

TEST(document_load_rejects_future_version) {
  ProjectDocument doc;
  std::string error;
  CHECK_EQ(document_from_json(R"({"format_version":99,"tracks":[]})", &doc, &error), -4);
}

TEST(document_load_migrates_v1) {
  ProjectDocument doc;
  std::string error;
  const char* v1 = R"({"format_version":1,"name":"Old","tracks":[{"id":"t1","name":"DX","kind":"DX"}]})";
  CHECK_EQ(document_from_json(v1, &doc, &error), 0);
  CHECK_EQ(doc.format_version, 2);
  CHECK_EQ(doc.tracks.size(), 1u);
  CHECK_EQ(doc.tracks[0].output_bus_id, std::string("bus_master"));
}

TEST(sanitize_clamps_and_sorts) {
  ProjectDocument doc = make_default_project("Sanitize", 48000, 24.0);
  doc.tracks[0].height_px = 9000;
  doc.tracks[1].height_px = 1;
  doc.settings.sample_rate = 1;
  doc.tracks[2].clips.push_back(Clip{"c2", "asset_a", "b", 400, 0, 100, 0, 0.0f, 0, 0, false});
  doc.tracks[2].clips.push_back(Clip{"c1", "asset_a", "a", 100, 0, 100, 0, 0.0f, 0, 0, false});
  sanitize_document(&doc);
  CHECK(doc.tracks[0].height_px <= 240);
  CHECK(doc.tracks[1].height_px >= 28);
  CHECK(doc.settings.sample_rate >= 8000);
  CHECK_EQ(doc.tracks[2].clips[0].id, std::string("c1"));
  CHECK_EQ(doc.tracks[2].clips[1].id, std::string("c2"));
}

TEST(edit_add_and_move_clip) {
  ProjectDocument doc = seeded();
  // These tests pin trim/split mechanics, not grid placement; snap is
  // exercised separately in the R-EDT-06 tests.
  doc.settings.snap_enabled = false;
  const std::string track = "\"" + doc.tracks[0].id + "\"";
  CHECK_EQ(edit(&doc, R"({"op":"add_clip","track_id":)" + track +
                           R"(,"asset_id":"asset_a","start":1000,"duration":5000})"),
           0);
  CHECK_EQ(doc.tracks[0].clips.size(), 1u);
  CHECK_EQ(doc.tracks[0].clips[0].duration, 5000);
  const std::string clip = "\"" + doc.tracks[0].clips[0].id + "\"";
  const std::string target = "\"" + doc.tracks[1].id + "\"";
  CHECK_EQ(edit(&doc, R"({"op":"move_clip","clip_id":)" + clip + R"(,"track_id":)" + target +
                           R"(,"start":2000})"),
           0);
  CHECK(doc.tracks[0].clips.empty());
  CHECK_EQ(doc.tracks[1].clips.size(), 1u);
  CHECK_EQ(doc.tracks[1].clips[0].start, 2000);
}

TEST(edit_rejects_unknown_asset) {
  ProjectDocument doc = seeded();
  const std::string track = "\"" + doc.tracks[0].id + "\"";
  CHECK_NE(edit(&doc, R"({"op":"add_clip","track_id":)" + track +
                           R"(,"asset_id":"nope","duration":10})"),
           0);
  CHECK(doc.tracks[0].clips.empty());
}

TEST(edit_rejected_operation_leaves_document_untouched) {
  ProjectDocument doc = seeded();
  const std::string before = document_to_json(doc, false);
  CHECK_NE(edit(&doc, R"({"op":"add_clip","track_id":"missing","asset_id":"asset_a"})"), 0);
  CHECK_EQ(document_to_json(doc, false), before);
}

TEST(edit_split_and_trim_clip) {
  ProjectDocument doc = seeded();
  // These tests pin trim/split mechanics, not grid placement; snap is
  // exercised separately in the R-EDT-06 tests.
  doc.settings.snap_enabled = false;
  const std::string track = "\"" + doc.tracks[0].id + "\"";
  CHECK_EQ(edit(&doc, R"({"op":"add_clip","track_id":)" + track +
                           R"(,"asset_id":"asset_a","start":0,"duration":10000})"),
           0);
  const std::string clip = "\"" + doc.tracks[0].clips[0].id + "\"";
  CHECK_EQ(edit(&doc, R"({"op":"split_clip","clip_id":)" + clip + R"(,"at":4000,"new_id":"tail"})"),
           0);
  CHECK_EQ(doc.tracks[0].clips.size(), 2u);
  CHECK_EQ(doc.tracks[0].clips[0].duration, 4000);
  CHECK_EQ(doc.tracks[0].clips[1].id, std::string("tail"));
  CHECK_EQ(doc.tracks[0].clips[1].offset, 4000);
  CHECK_EQ(edit(&doc, R"({"op":"trim_clip","clip_id":"tail","duration":2500})"), 0);
  CHECK_EQ(doc.tracks[0].clips[1].duration, 2500);
  CHECK_EQ(edit(&doc, R"({"op":"slip_clip","clip_id":"tail","delta":500})"), 0);
  CHECK_EQ(doc.tracks[0].clips[1].offset, 4500);
}

TEST(edit_trim_left_keeps_media_alignment) {
  ProjectDocument doc = seeded();
  // These tests pin trim/split mechanics, not grid placement; snap is
  // exercised separately in the R-EDT-06 tests.
  doc.settings.snap_enabled = false;
  const std::string track = "\"" + doc.tracks[0].id + "\"";
  CHECK_EQ(edit(&doc, R"({"op":"add_clip","track_id":)" + track +
                           R"(,"asset_id":"asset_a","start":1000,"duration":5000})"),
           0);
  const std::string clip = "\"" + doc.tracks[0].clips[0].id + "\"";
  CHECK_EQ(edit(&doc, R"({"op":"trim_clip","clip_id":)" + clip +
                           R"(,"start":1500,"left_trim":true})"),
           0);
  const Clip& c = doc.tracks[0].clips[0];
  CHECK_EQ(c.start, 1500);
  CHECK_EQ(c.offset, 500);
  CHECK_EQ(c.duration, 4500);
}

TEST(edit_effects_add_move_remove) {
  ProjectDocument doc = seeded();
  const std::string track = "\"" + doc.tracks[0].id + "\"";
  CHECK_EQ(edit(&doc, R"({"op":"add_effect","track_id":)" + track + R"(,"type":"compressor"})"), 0);
  CHECK_EQ(edit(&doc, R"({"op":"add_effect","track_id":)" + track + R"(,"type":"reverb"})"), 0);
  CHECK_EQ(doc.tracks[0].effects.size(), 2u);
  CHECK(doc.tracks[0].effects[0].type == EffectType::kCompressor);
  const std::string fx = "\"" + doc.tracks[0].effects[0].id + "\"";
  const std::string fx_id = fx.substr(1, fx.size() - 2);
  const std::string reverb_id = doc.tracks[0].effects[1].id;
  CHECK_EQ(edit(&doc, R"({"op":"move_effect","track_id":)" + track + R"(,"effect_id":)" + fx +
                           R"(,"index":1})"),
           0);
  // The compressor must actually have moved past the reverb. This previously
  // asserted effects[1].id == effects[1].id, which is true no matter what the
  // reorder did, so a broken move_effect would have passed.
  CHECK_EQ(doc.tracks[0].effects[0].id, reverb_id);
  CHECK_EQ(doc.tracks[0].effects[1].id, fx_id);
  CHECK(doc.tracks[0].effects[1].type == EffectType::kCompressor);
  // Moving back must restore the original order.
  CHECK_EQ(edit(&doc, R"({"op":"move_effect","track_id":)" + track + R"(,"effect_id":)" + fx +
                           R"(,"index":0})"),
           0);
  CHECK_EQ(doc.tracks[0].effects[0].id, fx_id);
  CHECK_EQ(edit(&doc, R"({"op":"update_effect","track_id":)" + track +
                           R"(,"effect_id":)" + fx + R"(,"params":{"threshold":-24.5}})"),
           0);
  const EffectInstance* comp = nullptr;
  for (const auto& e : doc.tracks[0].effects) {
    if (e.id == fx.substr(1, fx.size() - 2)) comp = &e;
  }
  CHECK(comp != nullptr);
  if (comp) CHECK_NEAR(comp->param_or("threshold", 0.0f), -24.5, 1e-4);
  CHECK_EQ(edit(&doc, R"({"op":"remove_effect","track_id":)" + track + R"(,"effect_id":)" + fx +
                           R"(})"),
           0);
  CHECK_EQ(doc.tracks[0].effects.size(), 1u);
}

TEST(edit_effect_param_is_clamped) {
  ProjectDocument doc = seeded();
  const std::string track = "\"" + doc.tracks[0].id + "\"";
  CHECK_EQ(edit(&doc, R"({"op":"add_effect","track_id":)" + track + R"(,"type":"limiter"})"), 0);
  const std::string fx = "\"" + doc.tracks[0].effects[0].id + "\"";
  CHECK_EQ(edit(&doc, R"({"op":"update_effect","track_id":)" + track + R"(,"effect_id":)" + fx +
                           R"(,"params":{"ceiling":500}})" ),
           0);
  CHECK(doc.tracks[0].effects[0].param_or("ceiling", 0.0f) <= 0.0f);
}

TEST(edit_automation_set_and_clear) {
  ProjectDocument doc = seeded();
  const std::string track = "\"" + doc.tracks[0].id + "\"";
  CHECK_EQ(edit(&doc, R"({"op":"set_automation","track_id":)" + track +
                           R"(,"target":"track_gain","action":"set_point","time":0,"value":-6})"),
           0);
  CHECK_EQ(edit(&doc, R"({"op":"set_automation","track_id":)" + track +
                           R"(,"target":"track_gain","action":"set_point","time":48000,"value":0})"),
           0);
  CHECK_EQ(doc.tracks[0].automation.size(), 1u);
  CHECK_EQ(doc.tracks[0].automation[0].points.size(), 2u);
  CHECK_NEAR(doc.tracks[0].automation[0].value_at(24000), -3.0, 0.01);
  CHECK_EQ(edit(&doc, R"({"op":"set_automation","track_id":)" + track +
                           R"(,"target":"track_gain","action":"clear"})"),
           0);
  CHECK(doc.tracks[0].automation.empty());
}

TEST(automation_curve_shapes) {
  AutomationLane lane;
  lane.set_point(0, 0.0f, CurveShape::kLinear);
  lane.set_point(100, 1.0f, CurveShape::kLinear);
  CHECK_NEAR(lane.value_at(50), 0.5, 1e-4);
  lane.points[0].shape = CurveShape::kHold;
  CHECK_NEAR(lane.value_at(50), 0.0, 1e-6);
  lane.points[0].shape = CurveShape::kSCurve;
  CHECK_NEAR(lane.value_at(50), 0.5, 0.05);
  CHECK_NEAR(lane.value_at(-10), 0.0, 1e-6);
  CHECK_NEAR(lane.value_at(1000), 1.0, 1e-6);
}

TEST(edit_remove_asset_in_use_is_rejected) {
  ProjectDocument doc = seeded();
  const std::string track = "\"" + doc.tracks[0].id + "\"";
  CHECK_EQ(edit(&doc, R"({"op":"add_clip","track_id":)" + track +
                           R"(,"asset_id":"asset_a","duration":1000})"),
           0);
  CHECK_NE(edit(&doc, R"({"op":"remove_asset","asset_id":"asset_a"})"), 0);
  CHECK_EQ(doc.assets.size(), 1u);
}

TEST(edit_settings_and_rename) {
  ProjectDocument doc = seeded();
  CHECK_EQ(edit(&doc, R"({"op":"rename_project","name":"Episode 12"})"), 0);
  CHECK_EQ(doc.name, std::string("Episode 12"));
  CHECK_NE(edit(&doc, R"({"op":"rename_project","name":""})"), 0);
  CHECK_EQ(edit(&doc, R"({"op":"update_settings","settings":{"loudness_target_lufs":-23.0,
    "delivery_format":"WAV"}})"),
           0);
  CHECK_NEAR(doc.settings.loudness_target_lufs, -23.0, 1e-4);
  CHECK_EQ(doc.settings.delivery_format, std::string("WAV"));
  CHECK_NE(edit(&doc, R"({"op":"update_settings","settings":{"sample_rate":1}})"), 0);
}

TEST(edit_track_crud) {
  ProjectDocument doc = seeded();
  CHECK_EQ(edit(&doc, R"({"op":"add_track","id":"test_track","name":"SFX 2","kind":"SFX"})"), 0);
  CHECK(doc.find_track("test_track") != nullptr);
  CHECK_EQ(edit(&doc, R"({"op":"update_track","track_id":"test_track","height_px":500,
    "gain_db":-3.5,"solo":true})"),
           0);
  const Track* t = doc.find_track("test_track");
  CHECK(t != nullptr);
  if (t) {
    CHECK(t->height_px <= 240);
    CHECK_NEAR(t->gain_pan.gain_db, -3.5, 1e-4);
    CHECK(t->solo);
  }
  CHECK_EQ(edit(&doc, R"({"op":"remove_track","track_id":"test_track"})"), 0);
  CHECK(doc.find_track("test_track") == nullptr);
}

TEST(edit_unknown_op_is_rejected) {
  ProjectDocument doc = seeded();
  CHECK_NE(edit(&doc, R"({"op":"frobnicate"})"), 0);
  CHECK_NE(edit(&doc, R"({})"), 0);
  CHECK_NE(edit(&doc, "not json"), 0);
}

// The count is derived from the dispatch table, so it can no longer disagree
// with what apply_edit can actually route. This test additionally proves each
// advertised operation is reachable: an advertised name that apply_edit rejects
// as "unknown edit operation" would mean the UI could offer a dead action.
TEST(edit_op_count_is_derived_from_dispatch_table) {
  // 23 → 26 when sends landed (add_send / update_send / remove_send).
  // 26 → 27 when asset rename landed (rename_asset, R-MED-11).
  CHECK_EQ(edit_op_count(), 27);
  CHECK_EQ(std::string(edit_op_name(0)), std::string("add_track"));
  // rename_asset was inserted next to the other asset ops, not appended, so the
  // last entry stays remove_bus. The count is what must change deliberately.
  CHECK_EQ(std::string(edit_op_name(edit_op_count() - 1)), std::string("remove_bus"));
  bool has_rename = false;
  for (int i = 0; i < edit_op_count(); ++i) {
    if (std::string(edit_op_name(i)) == "rename_asset") has_rename = true;
  }
  CHECK(has_rename);
  CHECK(edit_op_name(-1) == nullptr);
  CHECK(edit_op_name(edit_op_count()) == nullptr);
}

TEST(every_advertised_edit_op_is_dispatchable) {
  // An empty operation object is enough: every handler either succeeds or fails
  // with a validation message, but none should reach the "unknown edit
  // operation" path if the name is advertised by edit_op_name().
  for (int i = 0; i < edit_op_count(); ++i) {
    const char* op_name = edit_op_name(i);
    CHECK(op_name != nullptr);

    ProjectDocument doc = seeded();
    std::string error;
    const std::string json = std::string("{\"op\":\"") + op_name + "\"}";
    apply_edit(&doc, json, &error);

    const bool routed =
        error.find("unknown edit operation") == std::string::npos;
    CHECK(routed);
    if (!routed) {
      std::printf("  op advertised but not dispatchable: %s\n", op_name);
    }
  }
}

TEST(edit_op_names_are_unique) {
  // A duplicate name would make one entry unreachable behind an earlier one.
  std::vector<std::string> names;
  for (int i = 0; i < edit_op_count(); ++i) names.emplace_back(edit_op_name(i));
  std::sort(names.begin(), names.end());
  for (size_t i = 1; i < names.size(); ++i) CHECK(names[i] != names[i - 1]);
}

TEST(project_timeline_length_tracks_clips) {
  ProjectDocument doc = seeded();
  const std::string track = "\"" + doc.tracks[0].id + "\"";
  CHECK_EQ(edit(&doc, R"({"op":"add_clip","track_id":)" + track +
                           R"(,"asset_id":"asset_a","start":5000,"duration":2000})"),
           0);
  CHECK_EQ(doc.timeline_length(), 7000);
}
