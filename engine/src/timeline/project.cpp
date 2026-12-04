// Copyright (c) 2026 Adren Labs. All rights reserved.
#include "timeline/project.h"

#include <algorithm>
#include <cctype>
#include <cmath>
#include <cstdio>

#include "media/idgen.h"

namespace dwh {
namespace {

const char* kKindCodes[] = {"DX", "ADR", "FOL", "PFX", "SFX", "BG", "MX", "DSGN", "AUX", "MSTR"};
const uint32_t kKindColours[] = {0xFF3B82F6u, 0xFF06B6D4u, 0xFFF59E0Bu, 0xFF3B82F6u, 0xFF10B981u,
                                 0xFF06B6D4u, 0xFF10B981u, 0xFFF59E0Bu, 0xFF94A3B8u, 0xFFE2E8F0u};
const char* kEffectNames[] = {"parametric_eq", "compressor", "limiter",    "gate",   "de_esser",
                              "reverb",        "delay",      "high_pass",  "low_pass", "gain"};

float clampf(float v, float lo, float hi) { return v < lo ? lo : (v > hi ? hi : v); }
int clampi(int v, int lo, int hi) { return v < lo ? lo : (v > hi ? hi : v); }

EffectParam param(const char* id, const char* label, float value, float min_value, float max_value,
                  const char* unit, bool log = false) {
  EffectParam p;
  p.id = id;
  p.label = label;
  p.value = value;
  p.default_value = value;
  p.min_value = min_value;
  p.max_value = max_value;
  p.unit = unit;
  p.logarithmic = log;
  return p;
}

}  // namespace

// -------------------------------------------------------------- EffectInstance
EffectParam* EffectInstance::find_param(const std::string& param_id) {
  for (auto& p : params) {
    if (p.id == param_id) return &p;
  }
  return nullptr;
}

const EffectParam* EffectInstance::find_param(const std::string& param_id) const {
  for (const auto& p : params) {
    if (p.id == param_id) return &p;
  }
  return nullptr;
}

float EffectInstance::param_or(const std::string& param_id, float fallback) const {
  const EffectParam* p = find_param(param_id);
  return p ? p->value : fallback;
}

// ------------------------------------------------------------- AutomationLane
void AutomationLane::sort_points() {
  std::stable_sort(points.begin(), points.end(),
                   [](const AutomationPoint& a, const AutomationPoint& b) {
                     return a.time_samples < b.time_samples;
                   });
}

void AutomationLane::set_point(int64_t time, float value, CurveShape shape) {
  for (auto& p : points) {
    if (p.time_samples == time) {
      p.value = value;
      p.shape = shape;
      return;
    }
  }
  AutomationPoint p;
  p.time_samples = time < 0 ? 0 : time;
  p.value = value;
  p.shape = shape;
  points.push_back(p);
  sort_points();
}

bool AutomationLane::remove_point(int64_t time) {
  const auto before = points.size();
  points.erase(std::remove_if(points.begin(), points.end(),
                              [&](const AutomationPoint& p) { return p.time_samples == time; }),
               points.end());
  return points.size() != before;
}

float AutomationLane::value_at(int64_t position) const {
  if (points.empty()) return 0.0f;
  if (position <= points.front().time_samples) return points.front().value;
  if (position >= points.back().time_samples) return points.back().value;
  for (size_t i = 0; i + 1 < points.size(); ++i) {
    const AutomationPoint& a = points[i];
    const AutomationPoint& b = points[i + 1];
    if (position < a.time_samples || position > b.time_samples) continue;
    const int64_t span = b.time_samples - a.time_samples;
    if (span <= 0) return b.value;
    const double t = static_cast<double>(position - a.time_samples) / static_cast<double>(span);
    switch (a.shape) {
      case CurveShape::kHold:
        return a.value;
      case CurveShape::kSCurve: {
        const double s = t * t * (3.0 - 2.0 * t);
        return static_cast<float>(a.value + (b.value - a.value) * s);
      }
      case CurveShape::kExponential:
        if (a.value > 0.0f && b.value > 0.0f) {
          return static_cast<float>(a.value * std::pow(b.value / a.value, t));
        }
        return static_cast<float>(a.value + (b.value - a.value) * t);
      case CurveShape::kLinear:
      default:
        return static_cast<float>(a.value + (b.value - a.value) * t);
    }
  }
  return points.back().value;
}

// --------------------------------------------------------------------- Track
void Track::sort_clips() {
  std::stable_sort(clips.begin(), clips.end(),
                   [](const Clip& a, const Clip& b) { return a.start < b.start; });
}

const AutomationLane* Track::find_lane(AutomationTarget target, const std::string& effect_id,
                                       const std::string& parameter_id) const {
  for (const auto& lane : automation) {
    if (lane.target == target && lane.effect_id == effect_id &&
        lane.parameter_id == parameter_id) {
      return &lane;
    }
  }
  return nullptr;
}

// ------------------------------------------------------------ ProjectDocument
Track* ProjectDocument::find_track(const std::string& track_id) {
  for (auto& t : tracks) {
    if (t.id == track_id) return &t;
  }
  return nullptr;
}

const Track* ProjectDocument::find_track(const std::string& track_id) const {
  for (const auto& t : tracks) {
    if (t.id == track_id) return &t;
  }
  return nullptr;
}

Bus* ProjectDocument::find_bus(const std::string& bus_id) {
  for (auto& b : buses) {
    if (b.id == bus_id) return &b;
  }
  return nullptr;
}

const Bus* ProjectDocument::find_bus(const std::string& bus_id) const {
  for (const auto& b : buses) {
    if (b.id == bus_id) return &b;
  }
  return nullptr;
}

MediaAsset* ProjectDocument::find_asset(const std::string& asset_id) {
  for (auto& a : assets) {
    if (a.id == asset_id) return &a;
  }
  return nullptr;
}

const MediaAsset* ProjectDocument::find_asset(const std::string& asset_id) const {
  for (const auto& a : assets) {
    if (a.id == asset_id) return &a;
  }
  return nullptr;
}

Track* ProjectDocument::track_for_clip(const std::string& clip_id, Clip** out_clip) {
  for (auto& t : tracks) {
    for (auto& c : t.clips) {
      if (c.id == clip_id) {
        if (out_clip) *out_clip = &c;
        return &t;
      }
    }
  }
  if (out_clip) *out_clip = nullptr;
  return nullptr;
}

void ProjectDocument::sort_tracks() {
  std::stable_sort(tracks.begin(), tracks.end(),
                   [](const Track& a, const Track& b) { return a.order < b.order; });
}

int64_t ProjectDocument::timeline_length() const {
  int64_t end = 0;
  for (const auto& t : tracks) {
    for (const auto& c : t.clips) {
      end = std::max(end, c.end());
    }
  }
  return end;
}

bool ProjectDocument::has_master() const {
  for (const auto& b : buses) {
    if (b.is_master) return true;
  }
  return false;
}

// ----------------------------------------------------------------- factories
TrackKind track_kind_from_code(const std::string& code) {
  for (int i = 0; i <= static_cast<int>(TrackKind::kMaster); ++i) {
    if (code == kKindCodes[i]) return static_cast<TrackKind>(i);
  }
  return TrackKind::kAux;
}

const char* track_kind_code(TrackKind kind) {
  const int i = static_cast<int>(kind);
  return (i >= 0 && i <= 9) ? kKindCodes[i] : "AUX";
}

uint32_t track_kind_colour(TrackKind kind) {
  const int i = static_cast<int>(kind);
  return (i >= 0 && i <= 9) ? kKindColours[i] : 0xFF94A3B8u;
}

EffectType effect_type_from_int(int value) {
  if (value < 0 || value > static_cast<int>(EffectType::kGain)) return EffectType::kGain;
  return static_cast<EffectType>(value);
}

const char* effect_type_name(EffectType type) {
  const int i = static_cast<int>(type);
  return (i >= 0 && i <= 9) ? kEffectNames[i] : "gain";
}

bool effect_type_from_name(const std::string& name, EffectType* out) {
  for (int i = 0; i <= 9; ++i) {
    if (name == kEffectNames[i]) {
      if (out) *out = static_cast<EffectType>(i);
      return true;
    }
  }
  return false;
}

EffectInstance make_effect(EffectType type, const std::string& id) {
  EffectInstance e;
  e.id = id.empty() ? make_id("fx") : id;
  e.type = type;
  e.enabled = true;
  e.mix = 1.0f;
  switch (type) {
    case EffectType::kParametricEq: {
      e.name = "Dhwoni EQ-5";
      e.params.push_back(param("hp_freq", "HPF", 80.0f, 20.0f, 1000.0f, "Hz", true));
      const float defaults[5] = {120.0f, 480.0f, 1800.0f, 6000.0f, 12000.0f};
      for (int i = 0; i < 5; ++i) {
        char n[8];
        std::snprintf(n, sizeof(n), "%d", i + 1);
        e.params.push_back(param(("freq_" + std::string(n)).c_str(),
                                 ("FREQ " + std::string(n)).c_str(), defaults[i], 20.0f, 20000.0f,
                                 "Hz", true));
        e.params.push_back(param(("gain_" + std::string(n)).c_str(),
                                 ("GAIN " + std::string(n)).c_str(), 0.0f, -18.0f, 18.0f, "dB"));
        e.params.push_back(param(("q_" + std::string(n)).c_str(),
                                 ("Q " + std::string(n)).c_str(), 1.0f, 0.2f, 12.0f, ""));
      }
      break;
    }
    case EffectType::kCompressor:
      e.name = "VCA Compressor";
      e.params.push_back(param("threshold", "THRESH", -18.0f, -60.0f, 0.0f, "dB"));
      e.params.push_back(param("ratio", "RATIO", 4.0f, 1.0f, 20.0f, ":1"));
      e.params.push_back(param("attack", "ATTACK", 12.0f, 0.1f, 200.0f, "ms", true));
      e.params.push_back(param("release", "RELEASE", 180.0f, 5.0f, 2000.0f, "ms", true));
      e.params.push_back(param("knee", "KNEE", 6.0f, 0.0f, 24.0f, "dB"));
      e.params.push_back(param("makeup", "MAKEUP", 0.0f, 0.0f, 24.0f, "dB"));
      e.params.push_back(param("mix", "MIX", 100.0f, 0.0f, 100.0f, "%"));
      break;
    case EffectType::kLimiter:
      e.name = "True Peak Limiter";
      e.params.push_back(param("ceiling", "CEILING", -1.0f, -12.0f, 0.0f, "dBTP"));
      e.params.push_back(param("release", "RELEASE", 60.0f, 5.0f, 800.0f, "ms", true));
      e.params.push_back(param("lookahead", "LOOKAHEAD", 5.0f, 1.0f, 20.0f, "ms"));
      break;
    case EffectType::kGate:
      e.name = "Expander Gate";
      e.params.push_back(param("threshold", "THRESH", -45.0f, -80.0f, 0.0f, "dB"));
      e.params.push_back(param("range", "RANGE", -60.0f, -80.0f, 0.0f, "dB"));
      e.params.push_back(param("attack", "ATTACK", 1.0f, 0.1f, 50.0f, "ms", true));
      e.params.push_back(param("hold", "HOLD", 40.0f, 0.0f, 500.0f, "ms"));
      e.params.push_back(param("release", "RELEASE", 120.0f, 5.0f, 1000.0f, "ms", true));
      break;
    case EffectType::kDeEsser:
      e.name = "Dialogue De-Esser";
      e.params.push_back(param("frequency", "FREQ", 6500.0f, 3000.0f, 12000.0f, "Hz", true));
      e.params.push_back(param("threshold", "THRESH", -28.0f, -60.0f, 0.0f, "dB"));
      e.params.push_back(param("ratio", "RATIO", 4.0f, 1.0f, 12.0f, ":1"));
      e.params.push_back(param("range", "RANGE", -12.0f, -24.0f, 0.0f, "dB"));
      break;
    case EffectType::kReverb:
      e.name = "Room Reverb";
      e.params.push_back(param("room", "ROOM", 55.0f, 0.0f, 100.0f, "%"));
      e.params.push_back(param("damping", "DAMP", 45.0f, 0.0f, 100.0f, "%"));
      e.params.push_back(param("width", "WIDTH", 100.0f, 0.0f, 100.0f, "%"));
      e.params.push_back(param("predelay", "PRE-DLY", 12.0f, 0.0f, 200.0f, "ms"));
      e.params.push_back(param("lowcut", "LO-CUT", 120.0f, 20.0f, 800.0f, "Hz", true));
      e.params.push_back(param("mix", "MIX", 28.0f, 0.0f, 100.0f, "%"));
      break;
    case EffectType::kDelay:
      e.name = "Stereo Delay";
      e.params.push_back(param("time", "TIME", 250.0f, 10.0f, 2000.0f, "ms", true));
      e.params.push_back(param("feedback", "FEEDBACK", 35.0f, 0.0f, 95.0f, "%"));
      e.params.push_back(param("damping", "DAMP", 30.0f, 0.0f, 100.0f, "%"));
      e.params.push_back(param("pingpong", "PINGPONG", 0.0f, 0.0f, 100.0f, "%"));
      e.params.push_back(param("mix", "MIX", 25.0f, 0.0f, 100.0f, "%"));
      break;
    case EffectType::kHighPass:
      e.name = "High-Pass";
      e.params.push_back(param("frequency", "FREQ", 80.0f, 20.0f, 2000.0f, "Hz", true));
      e.params.push_back(param("q", "Q", 0.707f, 0.3f, 4.0f, ""));
      break;
    case EffectType::kLowPass:
      e.name = "Low-Pass";
      e.params.push_back(param("frequency", "FREQ", 12000.0f, 200.0f, 20000.0f, "Hz", true));
      e.params.push_back(param("q", "Q", 0.707f, 0.3f, 4.0f, ""));
      break;
    case EffectType::kGain:
    default:
      e.name = "Trim";
      e.params.push_back(param("gain", "GAIN", 0.0f, -24.0f, 24.0f, "dB"));
      break;
  }
  return e;
}

void set_effect_param(EffectInstance* fx, const std::string& param_id, float value) {
  if (!fx) return;
  EffectParam* p = fx->find_param(param_id);
  if (!p) return;
  p->value = clampf(value, p->min_value, p->max_value);
}

ProjectDocument make_default_project(const std::string& name, int sample_rate,
                                     double frame_rate) {
  ProjectDocument doc;
  doc.format_version = 2;
  doc.id = make_id("proj");
  doc.name = name.empty() ? "Untitled Session" : name;
  doc.settings.sample_rate = sample_rate;
  doc.settings.bit_depth = 24;
  doc.settings.frame_rate = frame_rate;
  doc.settings.buffer_frames = 256;

  Bus master;
  master.id = "bus_master";
  // Keep a copy: `master` is moved into the document before the tracks are
  // built, and reading a moved-from std::string is not worth the risk.
  const std::string master_id = master.id;
  master.name = "Master";
  master.is_master = true;
  EffectInstance limiter = make_effect(EffectType::kLimiter, "fx_master_limiter");
  // -2 dBTP delivery ceiling, matching the post-production target in settings.
  if (auto* ceiling = limiter.find_param("ceiling")) ceiling->value = -2.0f;
  master.effects.push_back(std::move(limiter));
  doc.buses.push_back(std::move(master));

  struct Layout {
    TrackKind kind;
    const char* name;
  };
  const Layout kLayout[] = {
      {TrackKind::kDialogue, "Dialogue 1"}, {TrackKind::kAdr, "ADR Line"},
      {TrackKind::kFoley, "Foley Steps"},   {TrackKind::kProductionFx, "Prod FX"},
      {TrackKind::kSfx, "SFX Hits"},        {TrackKind::kBackground, "Ambience"},
      {TrackKind::kMusic, "Music Stem"},    {TrackKind::kDesign, "Design"},
  };
  int order = 0;
  for (const auto& l : kLayout) {
    Track t;
    // Deterministic ids: the UI, the automation lanes and manual edit scripts
    // all address the default tracks by name ("trk_dx", "trk_sfx", ...).
    std::string code = track_kind_code(l.kind);
    for (char& c : code) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    t.id = "trk_" + code;
    t.name = l.name;
    t.kind = l.kind;
    t.colour = track_kind_colour(l.kind);
    t.order = order++;
    t.height_px = 56;
    t.output_bus_id = master_id;
    doc.tracks.push_back(std::move(t));
  }
  return doc;
}

void sanitize_document(ProjectDocument* doc) {
  if (!doc) return;
  if (doc->format_version < 1) doc->format_version = 2;
  if (doc->name.empty()) doc->name = "Untitled Session";
  if (doc->settings.sample_rate < 8000) doc->settings.sample_rate = 48000;
  if (doc->settings.sample_rate > 192000) doc->settings.sample_rate = 192000;
  if (doc->settings.frame_rate < 1.0) doc->settings.frame_rate = 24.0;
  doc->settings.bit_depth = clampi(doc->settings.bit_depth, 16, 32);
  doc->settings.buffer_frames = clampi(doc->settings.buffer_frames, 16, 4096);
  doc->settings.autosave_seconds = clampi(doc->settings.autosave_seconds, 0, 3600);

  if (doc->tracks.size() > kMaxTracks) doc->tracks.resize(kMaxTracks);
  for (size_t i = 0; i < doc->tracks.size(); ++i) {
    Track& t = doc->tracks[i];
    if (t.id.empty()) t.id = make_id("trk");
    if (t.name.empty()) t.name = "Track";
    t.height_px = clampi(t.height_px, 28, 240);
    t.gain_pan.gain_db = clampf(t.gain_pan.gain_db, -72.0f, 24.0f);
    t.gain_pan.pan = clampf(t.gain_pan.pan, -1.0f, 1.0f);
    if (t.order < 0) t.order = static_cast<int>(i);
    if (t.effects.size() > 12) t.effects.resize(12);
    // R-SEC-02: a document written by another tool must not arrive with an
    // unbounded clip list; the same cap applies on load as on edit.
    if (t.clips.size() > kMaxClipsPerTrack) t.clips.resize(kMaxClipsPerTrack);
    for (auto& fx : t.effects) {
      if (fx.id.empty()) fx.id = make_id("fx");
      for (auto& p : fx.params) p.value = clampf(p.value, p.min_value, p.max_value);
    }
    for (auto& c : t.clips) {
      if (c.id.empty()) c.id = make_id("clip");
      if (c.start < 0) c.start = 0;
      if (c.offset < 0) c.offset = 0;
      if (c.duration <= 0) c.duration = 1;
      if (c.fade_in_frames < 0.0f) c.fade_in_frames = 0.0f;
      if (c.fade_out_frames < 0.0f) c.fade_out_frames = 0.0f;
      c.fade_in_frames = std::min(c.fade_in_frames, static_cast<float>(c.duration));
      c.fade_out_frames = std::min(c.fade_out_frames, static_cast<float>(c.duration));
      c.gain_db = clampf(c.gain_db, -72.0f, 24.0f);
    }
    t.sort_clips();
    for (auto& lane : t.automation) {
      lane.sort_points();
      if (lane.points.size() > 4096) lane.points.resize(4096);
    }
  }
  doc->sort_tracks();

  bool has_master = doc->has_master();
  if (!has_master) {
    Bus master;
    master.id = "bus_master";
    master.name = "Master";
    master.is_master = true;
    doc->buses.insert(doc->buses.begin(), std::move(master));
  }
  for (auto& b : doc->buses) {
    if (b.id.empty()) b.id = make_id("bus");
    b.gain_pan.pan = clampf(b.gain_pan.pan, -1.0f, 1.0f);
    if (b.effects.size() > 12) b.effects.resize(12);
  }
}

}  // namespace dwh
