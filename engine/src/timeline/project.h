// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// The project document: the single source of truth for session state. It is
// pure data plus helpers, serialised to JSON (schema v2, see
// docs/PROJECT_FORMAT.md) and frozen into a RenderSnapshot for the audio thread.
#pragma once

#include <cstdint>
#include <map>
#include <string>
#include <vector>

#include "dsp/biquad.h"

namespace dwh {

/// Hard limit shared with the C ABI (DWH_MAX_TRACKS).
constexpr size_t kMaxTracks = 64;
/// Clips on one track.
///
/// R-SEC-02 requires a bounded clip count; without one a project can be grown
/// until the timeline walk in the audio callback stops fitting in its block
/// budget, which is a correctness problem rather than merely a memory one. 4096
/// is far beyond any real arrangement on one track (a 5-hour project at one clip
/// per 4 seconds) and small enough that every per-clip walk stays trivial.
constexpr size_t kMaxClipsPerTrack = 4096;

enum class TrackKind : int {
  kDialogue = 0,
  kAdr = 1,
  kFoley = 2,
  kProductionFx = 3,
  kSfx = 4,
  kBackground = 5,
  kMusic = 6,
  kDesign = 7,
  kAux = 8,
  kMaster = 9,
};

enum class EffectType : int {
  kParametricEq = 0,
  kCompressor = 1,
  kLimiter = 2,
  kGate = 3,
  kDeEsser = 4,
  kReverb = 5,
  kDelay = 6,
  kHighPass = 7,
  kLowPass = 8,
  kGain = 9,
};

enum class AutomationTarget : int {
  kTrackGain = 0,
  kTrackPan = 1,
  kTrackMute = 2,
  kSendLevel = 3,
  kEffectParam = 4,
};

enum class CurveShape : int { kLinear = 0, kExponential = 1, kHold = 2, kSCurve = 3 };

struct GainPan {
  float gain_db = 0.0f;
  float pan = 0.0f;
  bool mute = false;
  bool polarity_invert = false;
  PanLaw law = PanLaw::kBalance;
};

struct EffectParam {
  std::string id;
  std::string label;
  float value = 0.0f;
  float default_value = 0.0f;
  float min_value = 0.0f;
  float max_value = 1.0f;
  std::string unit;
  bool logarithmic = false;
};

struct EffectInstance {
  std::string id;
  EffectType type = EffectType::kGain;
  std::string name;
  bool enabled = true;
  float mix = 1.0f;
  std::vector<EffectParam> params;

  EffectParam* find_param(const std::string& param_id);
  const EffectParam* find_param(const std::string& param_id) const;
  float param_or(const std::string& param_id, float fallback) const;
};

struct AutomationPoint {
  int64_t time_samples = 0;
  float value = 0.0f;
  CurveShape shape = CurveShape::kLinear;
};

struct AutomationLane {
  std::string id;
  AutomationTarget target = AutomationTarget::kTrackGain;
  std::string effect_id;
  std::string parameter_id;
  bool enabled = true;
  std::vector<AutomationPoint> points;

  /// Value at a sample position with the segment's curve applied.
  float value_at(int64_t position) const;
  void set_point(int64_t time, float value, CurveShape shape);
  bool remove_point(int64_t time);
  void sort_points();
};

struct Clip {
  std::string id;
  std::string asset_id;
  std::string name;
  int64_t start = 0;
  int64_t offset = 0;
  int64_t duration = 0;
  int64_t source_frames = 0;
  float gain_db = 0.0f;
  float fade_in_frames = 0.0f;
  float fade_out_frames = 0.0f;
  bool muted = false;

  int64_t end() const { return start + duration; }
};

/// A post-fader send from a track into an aux bus.
///
/// Post-fader is deliberate: a send that ignored the fader would keep feeding
/// the reverb when the fader is pulled down, which no console does.
struct Send {
  std::string bus_id;   ///< destination aux bus
  float level_db = -6.0f;
  bool enabled = true;
  bool pre_fader = false;
};

struct Track {
  std::string id;
  std::string name;
  TrackKind kind = TrackKind::kAux;
  uint32_t colour = 0xFF3B82F6u;
  GainPan gain_pan;
  bool solo = false;
  bool armed = false;
  bool record_enabled = false;
  bool input_monitor = false;
  int height_px = 56;
  int order = 0;
  std::string output_bus_id;
  std::vector<Send> sends;
  std::vector<Clip> clips;
  std::vector<EffectInstance> effects;
  std::vector<AutomationLane> automation;

  void sort_clips();
  const AutomationLane* find_lane(AutomationTarget target, const std::string& effect_id,
                                  const std::string& parameter_id) const;
};

struct Bus {
  std::string id;
  std::string name;
  GainPan gain_pan;
  bool is_master = false;
  std::vector<EffectInstance> effects;
  std::vector<AutomationLane> automation;
};

struct MediaAsset {
  std::string id;
  std::string name;
  std::string path;
  int64_t frames = 0;
  int sample_rate = 48000;
  int channels = 2;
  int bit_depth = 24;
  double duration_sec = 0.0;
  std::string codec;
  std::string checksum;
  int64_t file_size = 0;
  float peak_db = -120.0f;
  float rms_db = -120.0f;
  bool missing = false;
};

struct ProjectSettings {
  int sample_rate = 48000;
  int bit_depth = 24;
  double frame_rate = 24.0;
  int buffer_frames = 256;
  bool snap_enabled = true;
  int snap_division = 4;
  // Tempo and metre define the musical grid that `snap_division` subdivides
  // (R-EDT-06). Without them `snap_division` was a number with no meaning: there
  // was nothing for a "4" to be a quarter of.
  double bpm = 120.0;
  int beats_per_bar = 4;
  int64_t start_timecode_samples = 0;
  std::string delivery_format = "BWF";
  float loudness_target_lufs = -24.0f;
  float true_peak_target_db = -2.0f;
  int autosave_seconds = 120;
  bool loop_enabled = false;
  int64_t loop_start = 0;
  int64_t loop_end = 0;
};

struct ProjectDocument {
  int format_version = 2;
  std::string id;
  std::string name = "Untitled Session";
  ProjectSettings settings;
  std::vector<Track> tracks;
  std::vector<Bus> buses;
  std::vector<MediaAsset> assets;

  /// JSON members this build does not understand, kept verbatim (A-09).
  ///
  /// A project written by a newer version, or by a fork, can carry fields this
  /// build has no concept of. Dropping them on load would mean that opening such
  /// a project in an older build and saving it silently destroys the other
  /// build's data — a migration must never be lossy in the direction of the
  /// future. The block is the raw JSON value per unknown top-level key, re-emitted
  /// unchanged on save.
  std::map<std::string, std::string> preserved_json;

  Track* find_track(const std::string& track_id);
  const Track* find_track(const std::string& track_id) const;
  Bus* find_bus(const std::string& bus_id);
  const Bus* find_bus(const std::string& bus_id) const;
  MediaAsset* find_asset(const std::string& asset_id);
  const MediaAsset* find_asset(const std::string& asset_id) const;
  Track* track_for_clip(const std::string& clip_id, Clip** out_clip);
  void sort_tracks();
  int64_t timeline_length() const;
  bool has_master() const;
};

// --------------------------------------------------------------- factories
TrackKind track_kind_from_code(const std::string& code);
const char* track_kind_code(TrackKind kind);
uint32_t track_kind_colour(TrackKind kind);
EffectType effect_type_from_int(int value);
const char* effect_type_name(EffectType type);
bool effect_type_from_name(const std::string& name, EffectType* out);
EffectInstance make_effect(EffectType type, const std::string& id);
void set_effect_param(EffectInstance* fx, const std::string& param_id, float value);
ProjectDocument make_default_project(const std::string& name, int sample_rate,
                                     double frame_rate);
/// Repair invariants the editor relies on (sorted clips, clamped ranges, sane
/// automation, master bus present).
void sanitize_document(ProjectDocument* doc);

}  // namespace dwh
