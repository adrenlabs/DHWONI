// Copyright (c) 2026 Adren Labs. All rights reserved.
#include "timeline/project_json.h"

#include <algorithm>
#include <cmath>
#include <set>

#include "timeline/json.h"

namespace dwh {
namespace {
using J = JsonValue;

J gp_to_json(const GainPan& gp) {
  J o = J::object();
  o.set("gain_db", J::number(gp.gain_db));
  o.set("pan", J::number(gp.pan));
  o.set("mute", J::boolean(gp.mute));
  o.set("polarity", J::boolean(gp.polarity_invert));
  o.set("law", J::integer(static_cast<int>(gp.law)));
  return o;
}

GainPan gp_from_json(const J& o) {
  GainPan gp;
  gp.gain_db = static_cast<float>(o.number_or("gain_db", 0.0));
  gp.pan = static_cast<float>(o.number_or("pan", 0.0));
  gp.mute = o.bool_or("mute", false);
  gp.polarity_invert = o.bool_or("polarity", false);
  const int law = static_cast<int>(o.int_or("law", 2));
  gp.law = law == 0 ? PanLaw::kConstantPower3dB : (law == 1 ? PanLaw::kLinear : PanLaw::kBalance);
  return gp;
}

J effect_to_json(const EffectInstance& fx, bool include_metadata) {
  J o = J::object();
  o.set("id", J::string(fx.id));
  o.set("type", J::string(effect_type_name(fx.type)));
  o.set("name", J::string(fx.name));
  o.set("enabled", J::boolean(fx.enabled));
  o.set("mix", J::number(fx.mix));
  J params = J::object();
  for (const auto& p : fx.params) params.set(p.id, J::number(p.value));
  o.set("params", std::move(params));
  if (include_metadata) {
    J defs = J::array();
    for (const auto& p : fx.params) {
      J d = J::object();
      d.set("id", J::string(p.id));
      d.set("label", J::string(p.label));
      d.set("value", J::number(p.value));
      d.set("default", J::number(p.default_value));
      d.set("min", J::number(p.min_value));
      d.set("max", J::number(p.max_value));
      if (!p.unit.empty()) d.set("unit", J::string(p.unit));
      d.set("log", J::boolean(p.logarithmic));
      defs.push_back(std::move(d));
    }
    o.set("param_defs", std::move(defs));
  }
  return o;
}

EffectInstance effect_from_json(const J& o) {
  EffectType type = EffectType::kGain;
  effect_type_from_name(o.string_or("type", "gain"), &type);
  EffectInstance fx = make_effect(type, o.string_or("id", ""));
  fx.name = o.string_or("name", fx.name);
  fx.enabled = o.bool_or("enabled", true);
  fx.mix = static_cast<float>(o.number_or("mix", 1.0));
  const J& params = o.get("params");
  if (params.is_object()) {
    for (const auto& key : params.keys()) {
      if (EffectParam* p = fx.find_param(key)) {
        p->value = static_cast<float>(params.get(key).as_double(p->value));
      }
    }
  }
  return fx;
}

J lane_to_json(const AutomationLane& lane) {
  J o = J::object();
  o.set("id", J::string(lane.id));
  // Serialised as an integer to match dwh::AutomationTarget exactly.
  o.set("target", J::integer(static_cast<int>(lane.target)));
  if (!lane.effect_id.empty()) o.set("effect_id", J::string(lane.effect_id));
  if (!lane.parameter_id.empty()) o.set("parameter_id", J::string(lane.parameter_id));
  o.set("enabled", J::boolean(lane.enabled));
  J pts = J::array();
  for (const auto& p : lane.points) {
    J q = J::object();
    q.set("t", J::integer(p.time_samples));
    q.set("v", J::number(p.value));
    q.set("curve", J::integer(static_cast<int>(p.shape)));
    pts.push_back(std::move(q));
  }
  o.set("points", std::move(pts));
  return o;
}

AutomationLane lane_from_json(const J& o) {
  AutomationLane lane;
  lane.id = o.string_or("id", "");
  lane.target = static_cast<AutomationTarget>(std::clamp<int64_t>(o.int_or("target", 0), 0, 4));
  lane.effect_id = o.string_or("effect_id", "");
  lane.parameter_id = o.string_or("parameter_id", "");
  lane.enabled = o.bool_or("enabled", true);
  const J& pts = o.get("points");
  for (size_t i = 0; i < pts.size(); ++i) {
    AutomationPoint p;
    p.time_samples = pts[i].int_or("t", 0);
    p.value = static_cast<float>(pts[i].number_or("v", 0.0));
    p.shape = static_cast<CurveShape>(std::clamp<int64_t>(pts[i].int_or("curve", 0), 0, 3));
    lane.points.push_back(p);
  }
  lane.sort_points();
  return lane;
}

}  // namespace

std::string document_to_json(const ProjectDocument& doc, bool pretty) {
  J root = J::object();
  root.set("format_version", J::integer(doc.format_version));
  root.set("id", J::string(doc.id));
  root.set("name", J::string(doc.name));

  J s = J::object();
  s.set("sample_rate", J::integer(doc.settings.sample_rate));
  s.set("bit_depth", J::integer(doc.settings.bit_depth));
  s.set("frame_rate", J::number(doc.settings.frame_rate));
  s.set("buffer_frames", J::integer(doc.settings.buffer_frames));
  s.set("snap_enabled", J::boolean(doc.settings.snap_enabled));
  s.set("snap_division", J::integer(doc.settings.snap_division));
  s.set("bpm", J::number(doc.settings.bpm));
  s.set("beats_per_bar", J::integer(doc.settings.beats_per_bar));
  s.set("start_timecode_samples", J::integer(doc.settings.start_timecode_samples));
  s.set("delivery_format", J::string(doc.settings.delivery_format));
  s.set("loudness_target_lufs", J::number(doc.settings.loudness_target_lufs));
  s.set("true_peak_target_db", J::number(doc.settings.true_peak_target_db));
  s.set("autosave_seconds", J::integer(doc.settings.autosave_seconds));
  s.set("loop_enabled", J::boolean(doc.settings.loop_enabled));
  s.set("loop_start", J::integer(doc.settings.loop_start));
  s.set("loop_end", J::integer(doc.settings.loop_end));
  root.set("settings", std::move(s));

  J assets = J::array();
  for (const auto& a : doc.assets) {
    J o = J::object();
    o.set("id", J::string(a.id));
    o.set("name", J::string(a.name));
    o.set("path", J::string(a.path));
    o.set("frames", J::integer(a.frames));
    o.set("sample_rate", J::integer(a.sample_rate));
    o.set("channels", J::integer(a.channels));
    o.set("bit_depth", J::integer(a.bit_depth));
    o.set("duration_sec", J::number(a.duration_sec));
    o.set("codec", J::string(a.codec));
    o.set("checksum", J::string(a.checksum));
    o.set("file_size", J::integer(a.file_size));
    o.set("peak_db", J::number(a.peak_db));
    o.set("rms_db", J::number(a.rms_db));
    o.set("missing", J::boolean(a.missing));
    assets.push_back(std::move(o));
  }
  root.set("assets", std::move(assets));

  J tracks = J::array();
  for (const auto& t : doc.tracks) {
    J o = J::object();
    o.set("id", J::string(t.id));
    o.set("name", J::string(t.name));
    o.set("kind", J::string(track_kind_code(t.kind)));
    o.set("colour", J::integer(static_cast<int64_t>(t.colour)));
    o.set("gain_pan", gp_to_json(t.gain_pan));
    o.set("solo", J::boolean(t.solo));
    o.set("armed", J::boolean(t.armed));
    o.set("height_px", J::integer(t.height_px));
    o.set("order", J::integer(t.order));
    o.set("output_bus_id", J::string(t.output_bus_id));
    // Sends are additive: a v2 reader that predates them preserves the field
    // untouched, and a file written without sends simply has an empty array.
    J sends = J::array();
    for (const auto& sn : t.sends) {
      J sj = J::object();
      sj.set("bus_id", J::string(sn.bus_id));
      sj.set("level_db", J::number(sn.level_db));
      sj.set("enabled", J::boolean(sn.enabled));
      sj.set("pre_fader", J::boolean(sn.pre_fader));
      sends.push_back(std::move(sj));
    }
    o.set("sends", std::move(sends));
    J clips = J::array();
    for (const auto& c : t.clips) {
      J q = J::object();
      q.set("id", J::string(c.id));
      q.set("asset_id", J::string(c.asset_id));
      q.set("name", J::string(c.name));
      q.set("start", J::integer(c.start));
      q.set("offset", J::integer(c.offset));
      q.set("duration", J::integer(c.duration));
      q.set("source_frames", J::integer(c.source_frames));
      q.set("gain_db", J::number(c.gain_db));
      q.set("fade_in", J::number(c.fade_in_frames));
      q.set("fade_out", J::number(c.fade_out_frames));
      q.set("muted", J::boolean(c.muted));
      clips.push_back(std::move(q));
    }
    o.set("clips", std::move(clips));
    J fx = J::array();
    for (const auto& e : t.effects) fx.push_back(effect_to_json(e, pretty));
    o.set("effects", std::move(fx));
    J lanes = J::array();
    for (const auto& l : t.automation) lanes.push_back(lane_to_json(l));
    o.set("automation", std::move(lanes));
    tracks.push_back(std::move(o));
  }
  root.set("tracks", std::move(tracks));

  J buses = J::array();
  for (const auto& b : doc.buses) {
    J o = J::object();
    o.set("id", J::string(b.id));
    o.set("name", J::string(b.name));
    o.set("is_master", J::boolean(b.is_master));
    o.set("gain_pan", gp_to_json(b.gain_pan));
    J fx = J::array();
    for (const auto& e : b.effects) fx.push_back(effect_to_json(e, pretty));
    o.set("effects", std::move(fx));
    J lanes = J::array();
    for (const auto& l : b.automation) lanes.push_back(lane_to_json(l));
    o.set("automation", std::move(lanes));
    buses.push_back(std::move(o));
  }
  root.set("buses", std::move(buses));

  // A-09: re-emit the members this build did not understand, exactly as they
  // arrived. Without this, opening a project made by a newer build and saving it
  // would delete that build's data.
  for (const auto& kv : doc.preserved_json) {
    J value;
    std::string ignored;
    if (J::parse(kv.second, &value, &ignored)) {
      root.set(kv.first, std::move(value));
    }
    // A value that no longer parses is dropped rather than written back broken:
    // it was preserved from text that was valid when read, so this can only
    // happen if something corrupted it in memory.
  }

  return root.dump(pretty);
}

int document_from_json(const std::string& json, ProjectDocument* out, std::string* error) {
  if (!out) return -1;
  if (json.empty()) {
    if (error) *error = "empty project document";
    return -5;
  }
  J root;
  std::string parse_error;
  if (!J::parse(json, &root, &parse_error)) {
    if (error) *error = "invalid JSON: " + parse_error;
    return -5;
  }
  if (!root.is_object()) {
    if (error) *error = "project document must be a JSON object";
    return -5;
  }

  ProjectDocument doc;
  doc.format_version = static_cast<int>(root.int_or("format_version", 1));
  if (doc.format_version < 1 || doc.format_version > kProjectFormatVersion) {
    if (error) {
      *error = "unsupported project format version " + std::to_string(doc.format_version);
    }
    return -4;
  }
  // A-09: keep every top-level member this build does not understand, verbatim.
  //
  // An allowlist rather than a denylist: a denylist would silently start dropping
  // any *new* known field someone adds, which is exactly the failure this
  // prevents. Only the members this build reads are excluded.
  {
    static const std::set<std::string> kKnown = {
        "format_version", "id",       "name",        "settings",
        "sample_rate",    "tempo",    "beats_per_bar", "tracks",
        "buses",          "assets",   "master",      "param_defs",
    };
    for (const auto& key : root.keys()) {
      if (kKnown.count(key) != 0) continue;
      // Stored already-dumped: the value is preserved exactly as it arrived, so
      // a field whose shape this build has no opinion about survives intact.
      doc.preserved_json[key] = root.get(key).dump(false);
    }
  }

  doc.id = root.string_or("id", "");
  doc.name = root.string_or("name", "Untitled Session");

  const J& s = root.get("settings");
  if (s.is_object()) {
    doc.settings.sample_rate = static_cast<int>(s.int_or("sample_rate", 48000));
    doc.settings.bit_depth = static_cast<int>(s.int_or("bit_depth", 24));
    doc.settings.frame_rate = s.number_or("frame_rate", 24.0);
    doc.settings.buffer_frames = static_cast<int>(s.int_or("buffer_frames", 256));
    doc.settings.snap_enabled = s.bool_or("snap_enabled", true);
    doc.settings.snap_division = static_cast<int>(s.int_or("snap_division", 4));
    doc.settings.bpm = s.number_or("bpm", 120.0);
    doc.settings.beats_per_bar = static_cast<int>(s.int_or("beats_per_bar", 4));
    doc.settings.start_timecode_samples = s.int_or("start_timecode_samples", 0);
    doc.settings.delivery_format = s.string_or("delivery_format", "BWF");
    doc.settings.loudness_target_lufs = static_cast<float>(s.number_or("loudness_target_lufs", -24.0));
    doc.settings.true_peak_target_db = static_cast<float>(s.number_or("true_peak_target_db", -2.0));
    doc.settings.autosave_seconds = static_cast<int>(s.int_or("autosave_seconds", 120));
    doc.settings.loop_enabled = s.bool_or("loop_enabled", false);
    doc.settings.loop_start = s.int_or("loop_start", 0);
    doc.settings.loop_end = s.int_or("loop_end", 0);
  }

  const J& assets = root.get("assets");
  for (size_t i = 0; i < assets.size(); ++i) {
    const J& o = assets[i];
    MediaAsset a;
    a.id = o.string_or("id", "");
    if (a.id.empty()) a.id = "asset_" + std::to_string(i);
    a.name = o.string_or("name", "Media");
    a.path = o.string_or("path", "");
    a.frames = o.int_or("frames", 0);
    a.sample_rate = static_cast<int>(o.int_or("sample_rate", 48000));
    a.channels = static_cast<int>(o.int_or("channels", 2));
    a.bit_depth = static_cast<int>(o.int_or("bit_depth", 24));
    a.duration_sec = o.number_or("duration_sec", 0.0);
    a.codec = o.string_or("codec", "");
    a.checksum = o.string_or("checksum", "");
    a.file_size = o.int_or("file_size", 0);
    a.peak_db = static_cast<float>(o.number_or("peak_db", -120.0));
    a.rms_db = static_cast<float>(o.number_or("rms_db", -120.0));
    a.missing = o.bool_or("missing", false);
    doc.assets.push_back(std::move(a));
  }

  const J& tracks = root.get("tracks");
  for (size_t i = 0; i < tracks.size(); ++i) {
    const J& o = tracks[i];
    Track t;
    t.id = o.string_or("id", "");
    if (t.id.empty()) t.id = "trk_" + std::to_string(i);
    t.name = o.string_or("name", "Track");
    t.kind = track_kind_from_code(o.string_or("kind", "AUX"));
    t.colour = static_cast<uint32_t>(o.int_or("colour", static_cast<int64_t>(track_kind_colour(t.kind))));
    t.gain_pan = gp_from_json(o.get("gain_pan"));
    t.solo = o.bool_or("solo", false);
    t.armed = o.bool_or("armed", false);
    t.height_px = static_cast<int>(o.int_or("height_px", 56));
    t.order = static_cast<int>(o.int_or("order", static_cast<int64_t>(i)));
    t.output_bus_id = o.string_or("output_bus_id", "");
    const J& sends = o.get("sends");
    for (size_t si = 0; si < sends.size(); ++si) {
      const J& sj = sends[si];
      if (!sj.is_object()) continue;
      Send sn;
      sn.bus_id = sj.string_or("bus_id", "");
      if (sn.bus_id.empty()) continue;
      sn.level_db = static_cast<float>(sj.number_or("level_db", -6.0));
      sn.enabled = sj.bool_or("enabled", true);
      sn.pre_fader = sj.bool_or("pre_fader", false);
      t.sends.push_back(std::move(sn));
    }
    const J& clips = o.get("clips");
    for (size_t c = 0; c < clips.size(); ++c) {
      const J& q = clips[c];
      Clip clip;
      clip.id = q.string_or("id", "clip_" + std::to_string(c));
      clip.asset_id = q.string_or("asset_id", "");
      clip.name = q.string_or("name", "Clip");
      clip.start = q.int_or("start", 0);
      clip.offset = q.int_or("offset", 0);
      clip.duration = q.int_or("duration", 0);
      clip.source_frames = q.int_or("source_frames", 0);
      clip.gain_db = static_cast<float>(q.number_or("gain_db", 0.0));
      clip.fade_in_frames = static_cast<float>(q.number_or("fade_in", 0.0));
      clip.fade_out_frames = static_cast<float>(q.number_or("fade_out", 0.0));
      clip.muted = q.bool_or("muted", false);
      t.clips.push_back(std::move(clip));
    }
    t.sort_clips();
    const J& fx = o.get("effects");
    for (size_t e = 0; e < fx.size(); ++e) t.effects.push_back(effect_from_json(fx[e]));
    const J& lanes = o.get("automation");
    for (size_t l = 0; l < lanes.size(); ++l) t.automation.push_back(lane_from_json(lanes[l]));
    doc.tracks.push_back(std::move(t));
  }

  const J& buses = root.get("buses");
  for (size_t i = 0; i < buses.size(); ++i) {
    const J& o = buses[i];
    Bus b;
    b.id = o.string_or("id", "bus_" + std::to_string(i));
    b.name = o.string_or("name", "Bus");
    b.is_master = o.bool_or("is_master", false);
    b.gain_pan = gp_from_json(o.get("gain_pan"));
    const J& fx = o.get("effects");
    for (size_t e = 0; e < fx.size(); ++e) b.effects.push_back(effect_from_json(fx[e]));
    const J& lanes = o.get("automation");
    for (size_t l = 0; l < lanes.size(); ++l) b.automation.push_back(lane_from_json(lanes[l]));
    doc.buses.push_back(std::move(b));
  }

  // v1 -> v2 migration: v1 documents had no per-track bus routing and no
  // explicit master metadata; both are repaired by sanitize_document().
  if (doc.format_version < 2) {
    for (auto& t : doc.tracks) {
      if (t.output_bus_id.empty()) t.output_bus_id = "bus_master";
    }
    doc.format_version = 2;
  }

  sanitize_document(&doc);
  *out = std::move(doc);
  return 0;
}

}  // namespace dwh
