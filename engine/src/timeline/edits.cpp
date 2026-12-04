// Copyright (c) 2026 Adren Labs. All rights reserved.
#include "timeline/edits.h"

#include <algorithm>
#include <cmath>

#include "media/idgen.h"
#include "timeline/json.h"

namespace dwh {
namespace {
using J = JsonValue;

int fail(std::string* error, const std::string& message) {
  if (error) *error = message;
  return -1;
}

struct Ctx {
  ProjectDocument* doc;
  std::string* error;
};

int op_add_track(Ctx ctx, const J& op) {
  Track t;
  t.id = op.string_or("id", make_id("trk"));
  if (ctx.doc->find_track(t.id)) return fail(ctx.error, "track id already exists");
  if (ctx.doc->tracks.size() >= 64) return fail(ctx.error, "track limit reached (64)");
  t.name = op.string_or("name", "New Track");
  t.kind = track_kind_from_code(op.string_or("kind", "AUX"));
  t.colour = static_cast<uint32_t>(
      op.int_or("colour", static_cast<int64_t>(track_kind_colour(t.kind))));
  t.height_px = static_cast<int>(op.int_or("height_px", 56));
  t.order = static_cast<int>(op.int_or("order", static_cast<int64_t>(ctx.doc->tracks.size())));
  t.output_bus_id = op.string_or("output_bus_id", "");
  ctx.doc->tracks.push_back(std::move(t));
  ctx.doc->sort_tracks();
  return 0;
}

int op_remove_track(Ctx ctx, const J& op) {
  const std::string id = op.string_or("track_id", "");
  if (!ctx.doc->find_track(id)) return fail(ctx.error, "track not found");
  ctx.doc->tracks.erase(std::remove_if(ctx.doc->tracks.begin(), ctx.doc->tracks.end(),
                                       [&](const Track& t) { return t.id == id; }),
                        ctx.doc->tracks.end());
  return 0;
}

int op_update_track(Ctx ctx, const J& op) {
  Track* t = ctx.doc->find_track(op.string_or("track_id", ""));
  if (!t) return fail(ctx.error, "track not found");
  if (op.has("name")) t->name = op.string_or("name", t->name);
  if (op.has("colour")) t->colour = static_cast<uint32_t>(op.int_or("colour", t->colour));
  if (op.has("kind")) t->kind = track_kind_from_code(op.string_or("kind", track_kind_code(t->kind)));
  if (op.has("gain_db")) t->gain_pan.gain_db = static_cast<float>(op.number_or("gain_db", t->gain_pan.gain_db));
  if (op.has("pan")) t->gain_pan.pan = static_cast<float>(op.number_or("pan", t->gain_pan.pan));
  if (op.has("mute")) t->gain_pan.mute = op.bool_or("mute", t->gain_pan.mute);
  if (op.has("polarity")) t->gain_pan.polarity_invert = op.bool_or("polarity", t->gain_pan.polarity_invert);
  if (op.has("solo")) t->solo = op.bool_or("solo", t->solo);
  if (op.has("armed")) t->armed = op.bool_or("armed", t->armed);
  if (op.has("record_enabled")) t->record_enabled = op.bool_or("record_enabled", t->record_enabled);
  if (op.has("input_monitor")) t->input_monitor = op.bool_or("input_monitor", t->input_monitor);
  if (op.has("height_px")) {
    const int h = static_cast<int>(op.int_or("height_px", t->height_px));
    t->height_px = std::clamp(h, 28, 240);
  }
  if (op.has("order")) t->order = static_cast<int>(op.int_or("order", t->order));
  if (op.has("output_bus_id")) t->output_bus_id = op.string_or("output_bus_id", t->output_bus_id);
  if (op.has("law")) {
    const int law = static_cast<int>(op.int_or("law", static_cast<int>(t->gain_pan.law)));
    t->gain_pan.law = law == 0 ? PanLaw::kConstantPower3dB : (law == 1 ? PanLaw::kLinear : PanLaw::kBalance);
  }
  ctx.doc->sort_tracks();
  return 0;
}

int op_move_track(Ctx ctx, const J& op) {
  Track* t = ctx.doc->find_track(op.string_or("track_id", ""));
  if (!t) return fail(ctx.error, "track not found");
  t->order = static_cast<int>(op.int_or("order", t->order));
  ctx.doc->sort_tracks();
  return 0;
}

int op_add_clip(Ctx ctx, const J& op) {
  Track* t = ctx.doc->find_track(op.string_or("track_id", ""));
  if (!t) return fail(ctx.error, "track not found");
  // R-SEC-02: a bounded clip count, refused at the point of insertion with a
  // stated reason rather than by silently dropping the clip.
  if (t->clips.size() >= kMaxClipsPerTrack) {
    return fail(ctx.error, "clip limit reached on this track (" +
                               std::to_string(kMaxClipsPerTrack) + ")");
  }
  Clip c;
  c.id = op.string_or("id", make_id("clip"));
  c.asset_id = op.string_or("asset_id", "");
  if (c.asset_id.empty()) return fail(ctx.error, "clip requires an asset_id");
  const MediaAsset* asset = ctx.doc->find_asset(c.asset_id);
  if (!asset) return fail(ctx.error, "asset not found: " + c.asset_id);
  c.name = op.string_or("name", asset->name);
  c.start = op.int_or("start", 0);
  c.offset = op.int_or("offset", 0);
  c.duration = op.int_or("duration", asset->frames);
  c.source_frames = op.int_or("source_frames", asset->frames);
  c.gain_db = static_cast<float>(op.number_or("gain_db", 0.0));
  c.fade_in_frames = static_cast<float>(op.number_or("fade_in", 0.0));
  c.fade_out_frames = static_cast<float>(op.number_or("fade_out", 0.0));
  c.muted = op.bool_or("muted", false);
  if (c.start < 0) c.start = 0;
  if (c.offset < 0) c.offset = 0;
  if (asset->frames > 0 && c.offset >= asset->frames) {
    return fail(ctx.error, "clip offset beyond media length");
  }
  const int64_t avail = asset->frames - c.offset;
  if (c.duration <= 0) c.duration = avail;
  c.duration = std::min(c.duration, avail);
  if (c.duration <= 0) return fail(ctx.error, "clip has zero duration");
  c.fade_in_frames = std::clamp(c.fade_in_frames, 0.0f, static_cast<float>(c.duration));
  c.fade_out_frames = std::clamp(c.fade_out_frames, 0.0f, static_cast<float>(c.duration));
  t->clips.push_back(c);
  t->sort_clips();
  return 0;
}

/// Frames per snap step, from the document's tempo and division.
///
/// The grid is a musical one: one step is a `snap_division`-th of a bar, so at
/// 120 bpm / 4/4 a division of 4 gives one beat (24000 frames at 48 kHz) and a
/// division of 16 gives a sixteenth.
int64_t snap_step(const ProjectDocument& doc) {
  const ProjectSettings& st = doc.settings;
  const double bpm = st.bpm > 0.0 ? st.bpm : 120.0;
  const int beats = st.beats_per_bar > 0 ? st.beats_per_bar : 4;
  const int division = st.snap_division > 0 ? st.snap_division : 4;
  const double frames_per_bar =
      static_cast<double>(st.sample_rate) * 60.0 / bpm * beats;
  const double step = frames_per_bar / static_cast<double>(division);
  if (!(step >= 1.0)) return 1;  // never a zero step
  return static_cast<int64_t>(std::llround(step));
}

/// The position a move lands on: snapped to the nearest grid point when snap is
/// on, otherwise the exact requested position. Never negative.
int64_t snap_frames(const ProjectDocument& doc, int64_t position) {
  if (position < 0) return 0;
  if (!doc.settings.snap_enabled) return position;
  const int64_t step = snap_step(doc);
  if (step <= 0) return position;
  // Round to nearest: snapping that always pushes forward makes a one-frame
  // move impossible and feels wrong under the hand.
  const int64_t snapped =
      ((position + step / 2) / step) * step;
  return snapped < 0 ? 0 : snapped;
}

int op_move_clip(Ctx ctx, const J& op) {
  Clip* c = nullptr;
  Track* src = ctx.doc->track_for_clip(op.string_or("clip_id", ""), &c);
  if (!c || !src) return fail(ctx.error, "clip not found");
  const std::string dest_id = op.string_or("track_id", src->id);
  Track* dst = ctx.doc->find_track(dest_id);
  if (!dst) return fail(ctx.error, "destination track not found");
  const int64_t new_start =
      snap_frames(*ctx.doc, op.int_or("start", c->start));
  if (dst == src) {
    c->start = new_start;
    src->sort_clips();
    return 0;
  }
  Clip moved = *c;
  moved.start = new_start;
  src->clips.erase(std::remove_if(src->clips.begin(), src->clips.end(),
                                  [&](const Clip& x) { return x.id == moved.id; }),
                   src->clips.end());
  dst->clips.push_back(moved);
  dst->sort_clips();
  return 0;
}

int op_trim_clip(Ctx ctx, const J& op) {
  Clip* c = nullptr;
  Track* t = ctx.doc->track_for_clip(op.string_or("clip_id", ""), &c);
  if (!c || !t) return fail(ctx.error, "clip not found");
  const MediaAsset* asset = ctx.doc->find_asset(c->asset_id);
  const int64_t source_limit = asset ? asset->frames : c->source_frames;
  const int64_t old_start = c->start;
  int64_t new_start = op.int_or("start", c->start);
  int64_t new_offset = op.int_or("offset", c->offset);
  int64_t new_duration = op.int_or("duration", c->duration);
  // R-EDT-06: a trim lands on the same grid a move does, otherwise a snapped
  // move followed by a trim leaves the clip off the grid — which is the bug a
  // user would actually notice. The snapped edge is the one being dragged: the
  // right edge for a length change, the left edge for a left trim.
  if (!op.bool_or("left_trim", false) && op.has("duration")) {
    const int64_t end = snap_frames(*ctx.doc, new_start + new_duration);
    new_duration = std::max<int64_t>(1, end - new_start);
  } else if (op.bool_or("left_trim", false) && op.has("start")) {
    new_start = snap_frames(*ctx.doc, new_start);
  }
  if (op.bool_or("left_trim", false)) {
    const int64_t delta = new_start - old_start;
    new_offset += delta;
    new_duration -= delta;
  }
  if (new_start < 0) {
    new_offset -= new_start;
    new_start = 0;
  }
  if (new_offset < 0) {
    new_duration += new_offset;
    new_start -= new_offset;
    new_offset = 0;
  }
  if (source_limit > 0 && new_offset + new_duration > source_limit) {
    new_duration = source_limit - new_offset;
  }
  if (new_duration < 1) return fail(ctx.error, "trim would produce an empty clip");
  c->start = new_start;
  c->offset = new_offset;
  c->duration = new_duration;
  c->fade_in_frames = std::min(c->fade_in_frames, static_cast<float>(new_duration));
  c->fade_out_frames = std::min(c->fade_out_frames, static_cast<float>(new_duration));
  t->sort_clips();
  return 0;
}

int op_slip_clip(Ctx ctx, const J& op) {
  Clip* c = nullptr;
  if (!ctx.doc->track_for_clip(op.string_or("clip_id", ""), &c)) return fail(ctx.error, "clip not found");
  const MediaAsset* asset = ctx.doc->find_asset(c->asset_id);
  const int64_t limit = asset ? asset->frames : c->source_frames;
  int64_t offset = c->offset + op.int_or("delta", 0);
  if (offset < 0) offset = 0;
  if (limit > 0 && offset + c->duration > limit) offset = std::max<int64_t>(0, limit - c->duration);
  c->offset = offset;
  return 0;
}

int op_split_clip(Ctx ctx, const J& op) {
  Clip* c = nullptr;
  Track* t = ctx.doc->track_for_clip(op.string_or("clip_id", ""), &c);
  if (!c || !t) return fail(ctx.error, "clip not found");
  const int64_t at = op.int_or("at", 0);
  if (at <= c->start || at >= c->end()) return fail(ctx.error, "split point outside clip");
  Clip tail = *c;
  const int64_t head_duration = at - c->start;
  tail.id = op.string_or("new_id", make_id("clip"));
  tail.start = at;
  tail.offset = c->offset + head_duration;
  tail.duration = c->duration - head_duration;
  c->duration = head_duration;
  c->fade_out_frames = std::min(c->fade_out_frames, static_cast<float>(c->duration));
  tail.fade_in_frames = std::min(tail.fade_in_frames, static_cast<float>(tail.duration));
  t->clips.push_back(tail);
  t->sort_clips();
  return 0;
}

int op_update_clip(Ctx ctx, const J& op) {
  Clip* c = nullptr;
  if (!ctx.doc->track_for_clip(op.string_or("clip_id", ""), &c)) return fail(ctx.error, "clip not found");
  if (op.has("name")) c->name = op.string_or("name", c->name);
  if (op.has("gain_db")) c->gain_db = std::clamp(static_cast<float>(op.number_or("gain_db", c->gain_db)), -72.0f, 24.0f);
  if (op.has("fade_in")) {
    c->fade_in_frames = static_cast<float>(std::max<int64_t>(0, op.int_or("fade_in", static_cast<int64_t>(c->fade_in_frames))));
  }
  if (op.has("fade_out")) {
    c->fade_out_frames = static_cast<float>(std::max<int64_t>(0, op.int_or("fade_out", static_cast<int64_t>(c->fade_out_frames))));
  }
  if (op.has("muted")) c->muted = op.bool_or("muted", c->muted);
  c->fade_in_frames = std::min(c->fade_in_frames, static_cast<float>(c->duration));
  c->fade_out_frames = std::min(c->fade_out_frames, static_cast<float>(c->duration));
  return 0;
}

int op_remove_clip(Ctx ctx, const J& op) {
  const std::string id = op.string_or("clip_id", "");
  for (auto& t : ctx.doc->tracks) {
    for (size_t i = 0; i < t.clips.size(); ++i) {
      if (t.clips[i].id == id) {
        t.clips.erase(t.clips.begin() + static_cast<long>(i));
        return 0;
      }
    }
  }
  return fail(ctx.error, "clip not found");
}

int op_add_asset(Ctx ctx, const J& op) {
  MediaAsset a;
  a.id = op.string_or("id", "");
  if (a.id.empty()) return fail(ctx.error, "add_asset requires an id");
  if (ctx.doc->find_asset(a.id)) return fail(ctx.error, "asset id already exists");
  a.name = op.string_or("name", "Media");
  a.path = op.string_or("path", "");
  if (a.path.empty()) return fail(ctx.error, "add_asset requires a path");
  a.frames = op.int_or("frames", 0);
  a.sample_rate = static_cast<int>(op.int_or("sample_rate", 48000));
  a.channels = static_cast<int>(op.int_or("channels", 2));
  a.bit_depth = static_cast<int>(op.int_or("bit_depth", 24));
  a.duration_sec = op.number_or("duration_sec", 0.0);
  a.codec = op.string_or("codec", "");
  a.checksum = op.string_or("checksum", short_hash(a.path));
  a.file_size = op.int_or("file_size", 0);
  a.peak_db = static_cast<float>(op.number_or("peak_db", -120.0));
  a.rms_db = static_cast<float>(op.number_or("rms_db", -120.0));
  a.missing = op.bool_or("missing", false);
  ctx.doc->assets.push_back(std::move(a));
  return 0;
}

int op_relink_asset(Ctx ctx, const J& op) {
  MediaAsset* a = ctx.doc->find_asset(op.string_or("asset_id", ""));
  if (!a) return fail(ctx.error, "asset not found");
  a->path = op.string_or("path", a->path);
  if (a->path.empty()) return fail(ctx.error, "relink requires a path");
  a->missing = false;
  if (op.has("checksum")) a->checksum = op.string_or("checksum", a->checksum);
  return 0;
}

int op_rename_asset(Ctx ctx, const J& op) {
  MediaAsset* a = ctx.doc->find_asset(op.string_or("asset_id", ""));
  if (!a) return fail(ctx.error, "asset not found");
  const std::string name = op.string_or("name", "");
  if (name.empty()) return fail(ctx.error, "rename requires a name");
  a->name = name;
  return 0;
}

int op_remove_asset(Ctx ctx, const J& op) {
  const std::string id = op.string_or("asset_id", "");
  for (const auto& t : ctx.doc->tracks) {
    for (const auto& c : t.clips) {
      if (c.asset_id == id) return fail(ctx.error, "asset is still used by a clip");
    }
  }
  const auto before = ctx.doc->assets.size();
  ctx.doc->assets.erase(std::remove_if(ctx.doc->assets.begin(), ctx.doc->assets.end(),
                                       [&](const MediaAsset& a) { return a.id == id; }),
                        ctx.doc->assets.end());
  if (ctx.doc->assets.size() == before) return fail(ctx.error, "asset not found");
  return 0;
}

bool find_chain(Ctx ctx, const J& op, std::vector<EffectInstance>** chain) {
  const std::string track_id = op.string_or("track_id", "");
  const std::string bus_id = op.string_or("bus_id", "");
  if (!track_id.empty()) {
    Track* t = ctx.doc->find_track(track_id);
    if (!t) {
      fail(ctx.error, "track not found");
      return false;
    }
    *chain = &t->effects;
    return true;
  }
  if (!bus_id.empty()) {
    Bus* b = ctx.doc->find_bus(bus_id);
    if (!b) {
      fail(ctx.error, "bus not found");
      return false;
    }
    *chain = &b->effects;
    return true;
  }
  fail(ctx.error, "operation needs track_id or bus_id");
  return false;
}

int op_add_effect(Ctx ctx, const J& op) {
  std::vector<EffectInstance>* chain = nullptr;
  if (!find_chain(ctx, op, &chain)) return -1;
  if (chain->size() >= 12) return fail(ctx.error, "effect chain is full (12 inserts)");
  EffectType type = EffectType::kGain;
  if (!effect_type_from_name(op.string_or("type", "gain"), &type)) {
    return fail(ctx.error, "unknown effect type");
  }
  EffectInstance fx = make_effect(type, op.string_or("id", ""));
  // Initial parameters in the same operation, so applying a preset is one atomic
  // edit (and therefore one undo step) rather than an add followed by a dozen
  // updates that a user could half-undo (R-FX-06).
  const J& initial = op.get("params");
  if (initial.is_object()) {
    for (const auto& key : initial.keys()) {
      EffectParam* p = fx.find_param(key);
      if (!p) continue;  // unknown parameters are ignored, never fatal
      const double v = initial.get(key).as_double(p->value);
      p->value = static_cast<float>(
          std::clamp(v, static_cast<double>(p->min_value),
                     static_cast<double>(p->max_value)));
    }
  }
  if (op.has("mix")) {
    fx.mix = static_cast<float>(std::clamp(op.number_or("mix", 1.0), 0.0, 1.0));
  }
  const int64_t index = op.int_or("index", static_cast<int64_t>(chain->size()));
  const size_t pos = static_cast<size_t>(std::clamp<int64_t>(index, 0, static_cast<int64_t>(chain->size())));
  chain->insert(chain->begin() + static_cast<long>(pos), std::move(fx));
  return 0;
}

int op_update_effect(Ctx ctx, const J& op) {
  std::vector<EffectInstance>* chain = nullptr;
  if (!find_chain(ctx, op, &chain)) return -1;
  const std::string id = op.string_or("effect_id", "");
  EffectInstance* fx = nullptr;
  for (auto& e : *chain) {
    if (e.id == id) {
      fx = &e;
      break;
    }
  }
  if (!fx) return fail(ctx.error, "effect not found");
  if (op.has("enabled")) fx->enabled = op.bool_or("enabled", fx->enabled);
  if (op.has("name")) fx->name = op.string_or("name", fx->name);
  if (op.has("mix")) fx->mix = static_cast<float>(op.number_or("mix", fx->mix));
  const J& params = op.get("params");
  if (params.is_object()) {
    for (const auto& key : params.keys()) {
      EffectParam* p = fx->find_param(key);
      if (!p) continue;  // unknown params are ignored, not fatal
      const double v = params.get(key).as_double(p->value);
      p->value = static_cast<float>(std::clamp(v, static_cast<double>(p->min_value),
                                               static_cast<double>(p->max_value)));
    }
  }
  return 0;
}

int op_remove_effect(Ctx ctx, const J& op) {
  std::vector<EffectInstance>* chain = nullptr;
  if (!find_chain(ctx, op, &chain)) return -1;
  const std::string id = op.string_or("effect_id", "");
  const auto before = chain->size();
  chain->erase(std::remove_if(chain->begin(), chain->end(),
                              [&](const EffectInstance& e) { return e.id == id; }),
               chain->end());
  if (chain->size() == before) return fail(ctx.error, "effect not found");
  return 0;
}

int op_move_effect(Ctx ctx, const J& op) {
  std::vector<EffectInstance>* chain = nullptr;
  if (!find_chain(ctx, op, &chain)) return -1;
  const std::string id = op.string_or("effect_id", "");
  auto it = std::find_if(chain->begin(), chain->end(),
                         [&](const EffectInstance& e) { return e.id == id; });
  if (it == chain->end()) return fail(ctx.error, "effect not found");
  EffectInstance moved = *it;
  chain->erase(it);
  const int64_t index = op.int_or("index", static_cast<int64_t>(chain->size()));
  const size_t pos = static_cast<size_t>(std::clamp<int64_t>(index, 0, static_cast<int64_t>(chain->size())));
  chain->insert(chain->begin() + static_cast<long>(pos), std::move(moved));
  return 0;
}

int op_set_automation(Ctx ctx, const J& op) {
  const std::string track_id = op.string_or("track_id", "");
  const std::string bus_id = op.string_or("bus_id", "");
  std::vector<AutomationLane>* lanes = nullptr;
  if (!track_id.empty()) {
    Track* t = ctx.doc->find_track(track_id);
    if (!t) return fail(ctx.error, "track not found");
    lanes = &t->automation;
  } else if (!bus_id.empty()) {
    Bus* b = ctx.doc->find_bus(bus_id);
    if (!b) return fail(ctx.error, "bus not found");
    lanes = &b->automation;
  } else {
    return fail(ctx.error, "automation needs track_id or bus_id");
  }

  AutomationTarget target = AutomationTarget::kTrackGain;
  const std::string target_name = op.string_or("target", "track_gain");
  if (target_name == "track_pan") target = AutomationTarget::kTrackPan;
  else if (target_name == "track_mute") target = AutomationTarget::kTrackMute;
  else if (target_name == "send_level") target = AutomationTarget::kSendLevel;
  else if (target_name == "effect_param") target = AutomationTarget::kEffectParam;

  const std::string effect_id = op.string_or("effect_id", "");
  const std::string parameter_id = op.string_or("parameter_id", "");
  AutomationLane* lane = nullptr;
  for (auto& l : *lanes) {
    if (l.target == target && l.effect_id == effect_id && l.parameter_id == parameter_id) {
      lane = &l;
      break;
    }
  }
  const std::string action = op.string_or("action", "set_point");
  if (action == "clear") {
    if (lane) {
      lanes->erase(std::remove_if(lanes->begin(), lanes->end(),
                                  [&](const AutomationLane& l) { return &l == lane; }),
                   lanes->end());
    }
    return 0;
  }
  if (!lane) {
    AutomationLane fresh;
    fresh.id = op.string_or("lane_id", make_id("lane"));
    fresh.target = target;
    fresh.effect_id = effect_id;
    fresh.parameter_id = parameter_id;
    lanes->push_back(fresh);
    lane = &lanes->back();
  }
  if (action == "set_point") {
    lane->set_point(op.int_or("time", 0), static_cast<float>(op.number_or("value", 0.0)),
                    static_cast<CurveShape>(static_cast<int>(op.int_or("curve", 0))));
    return 0;
  }
  if (action == "remove_point") {
    if (!lane->remove_point(op.int_or("time", 0))) return fail(ctx.error, "automation point not found");
    return 0;
  }
  if (action == "set_enabled") {
    lane->enabled = op.bool_or("enabled", true);
    return 0;
  }
  if (action == "replace_points") {
    lane->points.clear();
    const J& pts = op.get("points");
    for (size_t i = 0; i < pts.size(); ++i) {
      lane->set_point(pts[i].int_or("t", 0), static_cast<float>(pts[i].number_or("v", 0.0)),
                      static_cast<CurveShape>(static_cast<int>(pts[i].int_or("curve", 0))));
    }
    return 0;
  }
  return fail(ctx.error, "unknown automation action: " + action);
}

int op_update_settings(Ctx ctx, const J& op) {
  const J& s = op.get("settings");
  if (!s.is_object()) return fail(ctx.error, "update_settings needs a settings object");
  ProjectSettings& st = ctx.doc->settings;
  if (s.has("sample_rate")) {
    const int sr = static_cast<int>(s.int_or("sample_rate", st.sample_rate));
    if (sr < 8000 || sr > 192000) return fail(ctx.error, "sample rate out of supported range");
    if (sr != st.sample_rate && ctx.doc->timeline_length() > 0) {
      return fail(ctx.error, "cannot change sample rate while the timeline contains clips");
    }
    st.sample_rate = sr;
  }
  if (s.has("bit_depth")) st.bit_depth = std::clamp(static_cast<int>(s.int_or("bit_depth", st.bit_depth)), 16, 32);
  if (s.has("frame_rate")) st.frame_rate = s.number_or("frame_rate", st.frame_rate);
  if (s.has("start_timecode_samples")) st.start_timecode_samples = s.int_or("start_timecode_samples", st.start_timecode_samples);
  if (s.has("buffer_frames")) st.buffer_frames = std::clamp(static_cast<int>(s.int_or("buffer_frames", st.buffer_frames)), 16, 4096);
  if (s.has("snap_enabled")) st.snap_enabled = s.bool_or("snap_enabled", st.snap_enabled);
  if (s.has("snap_division")) st.snap_division = std::clamp(static_cast<int>(s.int_or("snap_division", st.snap_division)), 1, 960);
  if (s.has("bpm")) st.bpm = std::clamp(s.number_or("bpm", st.bpm), 20.0, 400.0);
  if (s.has("beats_per_bar")) st.beats_per_bar = std::clamp(static_cast<int>(s.int_or("beats_per_bar", st.beats_per_bar)), 1, 16);
  if (s.has("delivery_format")) st.delivery_format = s.string_or("delivery_format", st.delivery_format);
  if (s.has("loudness_target_lufs")) st.loudness_target_lufs = static_cast<float>(s.number_or("loudness_target_lufs", st.loudness_target_lufs));
  if (s.has("true_peak_target_db")) st.true_peak_target_db = static_cast<float>(s.number_or("true_peak_target_db", st.true_peak_target_db));
  if (s.has("autosave_seconds")) st.autosave_seconds = std::clamp(static_cast<int>(s.int_or("autosave_seconds", st.autosave_seconds)), 0, 3600);
  if (s.has("loop_start")) st.loop_start = s.int_or("loop_start", st.loop_start);
  if (s.has("loop_end")) st.loop_end = s.int_or("loop_end", st.loop_end);
  if (s.has("loop_enabled")) st.loop_enabled = s.bool_or("loop_enabled", st.loop_enabled);
  return 0;
}

int op_rename_project(Ctx ctx, const J& op) {
  const std::string name = op.string_or("name", "");
  if (name.empty()) return fail(ctx.error, "project name cannot be empty");
  if (name.size() > 128) return fail(ctx.error, "project name too long");
  ctx.doc->name = name;
  return 0;
}

/// Adds a send from a track to an aux bus (R-MIX-06).
///
/// Rejects the master as a destination: a send to the master would sum the
/// same signal twice with no independent level, which is never what a send is
/// for. The bus must already exist.
int op_add_send(Ctx ctx, const J& op) {
  Track* t = ctx.doc->find_track(op.string_or("track_id", ""));
  if (!t) return fail(ctx.error, "track not found");
  const std::string bus_id = op.string_or("bus_id", "");
  if (bus_id.empty()) return fail(ctx.error, "send needs bus_id");
  const Bus* bus = ctx.doc->find_bus(bus_id);
  if (!bus) return fail(ctx.error, "send destination bus not found");
  if (bus->is_master) return fail(ctx.error, "cannot send to the master bus");
  if (t->sends.size() >= 8) return fail(ctx.error, "send slots are full (8)");
  for (const auto& sn : t->sends) {
    if (sn.bus_id == bus_id) return fail(ctx.error, "track already sends to this bus");
  }
  Send sn;
  sn.bus_id = bus_id;
  sn.level_db = static_cast<float>(op.number_or("level_db", -6.0));
  sn.enabled = op.bool_or("enabled", true);
  sn.pre_fader = op.bool_or("pre_fader", false);
  t->sends.push_back(std::move(sn));
  return 0;
}

int op_update_send(Ctx ctx, const J& op) {
  Track* t = ctx.doc->find_track(op.string_or("track_id", ""));
  if (!t) return fail(ctx.error, "track not found");
  const std::string bus_id = op.string_or("bus_id", "");
  for (auto& sn : t->sends) {
    if (sn.bus_id != bus_id) continue;
    if (op.has("level_db")) {
      sn.level_db = static_cast<float>(op.number_or("level_db", sn.level_db));
      // Clamp to a sane send range rather than letting a bad caller mute or
      // blow up the bus.
      if (sn.level_db < -60.0f) sn.level_db = -60.0f;
      if (sn.level_db > 12.0f) sn.level_db = 12.0f;
    }
    if (op.has("enabled")) sn.enabled = op.bool_or("enabled", sn.enabled);
    if (op.has("pre_fader")) sn.pre_fader = op.bool_or("pre_fader", sn.pre_fader);
    return 0;
  }
  return fail(ctx.error, "send not found on track");
}

int op_remove_send(Ctx ctx, const J& op) {
  Track* t = ctx.doc->find_track(op.string_or("track_id", ""));
  if (!t) return fail(ctx.error, "track not found");
  const std::string bus_id = op.string_or("bus_id", "");
  const auto before = t->sends.size();
  t->sends.erase(std::remove_if(t->sends.begin(), t->sends.end(),
                                [&](const Send& sn) { return sn.bus_id == bus_id; }),
                 t->sends.end());
  if (t->sends.size() == before) return fail(ctx.error, "send not found on track");
  return 0;
}

int op_add_bus(Ctx ctx, const J& op) {
  Bus b;
  b.id = op.string_or("id", make_id("bus"));
  if (ctx.doc->find_bus(b.id)) return fail(ctx.error, "bus id already exists");
  b.name = op.string_or("name", "Bus");
  b.is_master = op.bool_or("is_master", false);
  ctx.doc->buses.push_back(std::move(b));
  return 0;
}

int op_remove_bus(Ctx ctx, const J& op) {
  const std::string id = op.string_or("bus_id", "");
  const Bus* b = ctx.doc->find_bus(id);
  if (!b) return fail(ctx.error, "bus not found");
  if (b->is_master) return fail(ctx.error, "cannot remove the master bus");
  for (const auto& t : ctx.doc->tracks) {
    if (t.output_bus_id == id) return fail(ctx.error, "bus is still used by a track");
    // A bus that still has sends pointed at it must not vanish, or those sends
    // would silently resolve to a destination that no longer exists.
    for (const auto& sn : t.sends) {
      if (sn.bus_id == id) return fail(ctx.error, "bus is still used by a send");
    }
  }
  ctx.doc->buses.erase(std::remove_if(ctx.doc->buses.begin(), ctx.doc->buses.end(),
                                      [&](const Bus& x) { return x.id == id; }),
                       ctx.doc->buses.end());
  return 0;
}

}  // namespace

// The dispatch table is the single source of truth for both behaviour and
// count. Previously this returned a hard-coded 24 while only 23 operations were
// dispatchable, and the test asserted the same wrong number, so the defect was
// invisible. Deriving the count from the table makes drift impossible.
namespace {

using OpFn = int (*)(Ctx, const J&);

struct OpEntry {
  const char* name;
  OpFn fn;
};

constexpr OpEntry kOps[] = {
    {"add_track", op_add_track},
    {"remove_track", op_remove_track},
    {"update_track", op_update_track},
    {"move_track", op_move_track},
    {"add_clip", op_add_clip},
    {"move_clip", op_move_clip},
    {"trim_clip", op_trim_clip},
    {"slip_clip", op_slip_clip},
    {"split_clip", op_split_clip},
    {"update_clip", op_update_clip},
    {"remove_clip", op_remove_clip},
    {"add_asset", op_add_asset},
    {"relink_asset", op_relink_asset},
    {"remove_asset", op_remove_asset},
    {"rename_asset", op_rename_asset},
    {"add_effect", op_add_effect},
    {"update_effect", op_update_effect},
    {"remove_effect", op_remove_effect},
    {"move_effect", op_move_effect},
    {"set_automation", op_set_automation},
    {"update_settings", op_update_settings},
    {"rename_project", op_rename_project},
    {"add_send", op_add_send},
    {"update_send", op_update_send},
    {"remove_send", op_remove_send},
    {"add_bus", op_add_bus},
    {"remove_bus", op_remove_bus},
};

}  // namespace

int edit_op_count() { return static_cast<int>(sizeof(kOps) / sizeof(kOps[0])); }

const char* edit_op_name(int index) {
  const int count = edit_op_count();
  if (index < 0 || index >= count) return nullptr;
  return kOps[index].name;
}

int apply_edit(ProjectDocument* doc, const std::string& op_json, std::string* error) {
  if (!doc) return -1;
  J op;
  std::string parse_error;
  if (!J::parse(op_json, &op, &parse_error) || !op.is_object()) {
    if (error) *error = "edit must be a JSON object: " + parse_error;
    return -5;
  }
  const std::string name = op.string_or("op", "");
  if (name.empty()) {
    if (error) *error = "edit is missing \"op\"";
    return -1;
  }

  // Apply to a copy so a rejected operation leaves the document untouched.
  ProjectDocument working = *doc;
  Ctx ctx{&working, error};

  OpFn fn = nullptr;
  for (const OpEntry& entry : kOps) {
    if (name == entry.name) {
      fn = entry.fn;
      break;
    }
  }
  if (!fn) return fail(error, "unknown edit operation: " + name);

  const int rc = fn(ctx, op);

  if (rc != 0) return rc;
  sanitize_document(&working);
  *doc = std::move(working);
  return 0;
}

}  // namespace dwh
