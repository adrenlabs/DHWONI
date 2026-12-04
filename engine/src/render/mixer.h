// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// The mixer is the audio-thread half of the engine. It never allocates, never
// locks and never blocks.
//
// Ownership rules that make that possible:
//   * Immutable schedule data (clips, automation) is published as a
//     shared_ptr; the audio thread picks up the newest one with a single
//     atomic exchange at a block boundary. The engine keeps every published
//     object alive until it publishes the next one, so the audio thread can
//     never be the last owner and never triggers a deallocation.
//   * Effect chains are double buffered: configure() builds the new chain on
//     the message thread and then flips an index. The audio thread only reads
//     the chain it finds at the index, which is always fully built.
//   * Continuous values (fader, pan, mute, solo, routing) are atomics; the
//     per-sample smoothing happens inside the strip.
#pragma once

#include <atomic>
#include <cstdint>
#include <map>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

#include "dsp/biquad.h"
#include "dsp/delay.h"
#include "dsp/dynamics.h"
#include "dsp/gain_pan.h"
#include "dsp/reverb.h"
#include "media/audio_decoder.h"
#include "timeline/project.h"

namespace dwh {

constexpr int kMaxStrips = 64;
constexpr int kMaxBuses = 8;
constexpr int kMaxInserts = 12;

// --------------------------------------------------------------- schedule
struct ScheduledClip {
  std::shared_ptr<const AudioBuffer> audio;
  int64_t start = 0;
  int64_t offset = 0;
  int64_t duration = 0;
  int64_t fade_in = 0;
  int64_t fade_out = 0;
  float gain_db = 0.0f;
  bool muted = false;
};

/// One resolved send: destination aux index plus its level.
struct ScheduledSend {
  int bus_index = -1;      // index into the aux bus array; -1 = unresolved
  float level = 1.0f;      // linear, from level_db
  bool pre_fader = false;
};

struct TrackSchedule {
  std::string id;
  std::vector<ScheduledClip> clips;  // sorted by start
  int bus_index = -1;                // -1 routes straight to master
  std::vector<ScheduledSend> sends;
};

struct Timeline {
  std::vector<TrackSchedule> tracks;
  int64_t length = 0;
  bool any_solo = false;
};

struct ParamCurve {
  int effect_index = 0;
  std::string param_id;
  AutomationLane lane;
};

struct TrackAutomation {
  AutomationLane gain;
  AutomationLane pan;
  bool has_gain = false;
  bool has_pan = false;
  std::vector<ParamCurve> params;
};

struct AutomationSet {
  std::vector<TrackAutomation> tracks;
  bool any = false;
  int64_t length = 0;
};

// ------------------------------------------------------------------ effects
struct EffectSpec {
  std::string id;
  EffectType type = EffectType::kGain;
  bool enabled = true;
  float mix = 1.0f;
  std::vector<EffectParam> params;
};

/// One effect instance with its DSP state. Every processor member is cheap when
/// unprepared (its buffers are empty vectors), so an instance costs little more
/// than its own struct and only the matching type allocates in prepare().
class EffectRuntime {
 public:
  EffectRuntime() = default;
  EffectRuntime(const EffectRuntime&) = delete;
  EffectRuntime& operator=(const EffectRuntime&) = delete;

  void prepare(double sample_rate, int max_block);
  void configure(const EffectSpec& spec);
  void reset();
  /// Recompute derived DSP parameters after a value change (no allocation).
  void apply_values();
  void process(float* interleaved, int frames);

  EffectType type() const { return type_; }
  bool enabled() const { return enabled_; }
  void set_enabled(bool on) { enabled_ = on; }
  const EffectSpec& spec() const { return spec_; }
  int param_index(const std::string& id) const;
  void set_value(int index, float value);
  float value(int index) const {
    return (index >= 0 && index < static_cast<int>(values_.size())) ? values_[index] : 0.0f;
  }
  int param_count() const { return static_cast<int>(values_.size()); }

 private:
  void process_eq(float* buf, int frames);
  void process_comp(float* buf, int frames);

  EffectSpec spec_;
  std::vector<float> values_;
  EffectType type_ = EffectType::kGain;
  bool enabled_ = true;
  double sample_rate_ = 48000.0;
  int max_block_ = 512;
  float mix_ = 1.0f;

  Biquad eq_[6];  // 0 = high pass, 1..5 = bands
  Compressor comp_;
  Limiter limiter_;
  Gate gate_;
  DeEsser deesser_;
  RoomReverb reverb_;
  StereoDelay delay_;
  std::vector<float> dry_;
  double comp_gr_ = 0.0;
  double lim_gr_ = 0.0;
};

// ------------------------------------------------------------------- strip
class Strip {
 public:
  void prepare(double sample_rate, int max_block);
  /// Message thread: build the new chain, then flip the active index.
  void configure(const std::vector<EffectSpec>& specs);
  void reset_state();
  void process(float* interleaved, int frames);

  std::atomic<float> gain_db{0.0f};
  std::atomic<float> pan{0.0f};
  std::atomic<int> mute{0};
  std::atomic<int> solo{0};
  std::atomic<int> law{static_cast<int>(PanLaw::kBalance)};
  std::atomic<int> polarity{0};

  float* scratch() { return scratch_.data(); }
  int scratch_frames() const { return max_block_; }
  std::mutex& configure_mutex() { return configure_mutex_; }
  EffectRuntime* effect(int index);
  int effect_count() const;

 private:
  using Chain = std::vector<std::unique_ptr<EffectRuntime>>;
  Chain chains_[2];
  std::atomic<int> active_chain_{0};
  std::mutex configure_mutex_;
  std::vector<float> scratch_;
  int max_block_ = 512;
  double sample_rate_ = 48000.0;
};

// ------------------------------------------------------------------ meters
struct StripMeter {
  std::atomic<float> peak_db{-120.0f};
  std::atomic<float> rms_db{-120.0f};
  /// Highest peak since the last reset. Cleared only by `reset()`, so it is a
  /// genuine hold rather than a second copy of the instantaneous peak.
  std::atomic<float> peak_hold_db{-120.0f};
  std::atomic<int> clipping{0};
  void reset() {
    peak_db.store(-120.0f, std::memory_order_relaxed);
    rms_db.store(-120.0f, std::memory_order_relaxed);
    peak_hold_db.store(-120.0f, std::memory_order_relaxed);
    clipping.store(0, std::memory_order_relaxed);
  }
};

// ------------------------------------------------------------------- mixer
class Mixer {
 public:
  bool prepare(int sample_rate, int max_block);
  void reset();

  // ---- message thread -----------------------------------------------------
  void publish_timeline(std::shared_ptr<const Timeline> timeline);
  void publish_automation(std::shared_ptr<const AutomationSet> automation);
  void configure_bus(int index, const std::vector<EffectSpec>& specs);
  void configure_master(const std::vector<EffectSpec>& specs);
  void set_active_tracks(int count);
  void set_active_buses(int count);
  /// Clears all meters, peak holds and clip latches. Safe to call from the UI
  /// thread: it only does relaxed stores into atomics.
  void reset_meters();
  Strip* track_strip(int index);
  Strip* bus_strip(int index);
  Strip* master_strip();

  // ---- audio thread ------------------------------------------------------
  /// Renders `frames` of interleaved output. Returns the position after the
  /// block. Safe to call from the audio callback only.
  void process(float* output, int frames, int channels);
  /// Offline helper: render exactly one block at `position` regardless of the
  /// transport state, used by the renderer and the tests.
  void render_block(float* output, int frames, int channels, int64_t position);

  // ---- transport (atomics shared with the engine) ------------------------
  std::atomic<int> transport_state{0};   // dwh transport enum
  std::atomic<int64_t> seek_target{-1};
  std::atomic<int64_t> position{0};
  std::atomic<int> loop_enabled{0};
  std::atomic<int64_t> loop_start{0};
  std::atomic<int64_t> loop_end{0};
  std::atomic<int> active_tracks{0};
  std::atomic<int> active_buses{0};
  std::atomic<int64_t> frames_processed{0};
  std::atomic<int> underruns{0};
  std::atomic<int> callback_count{0};

  StripMeter master_meter;
  StripMeter* track_meter(int index);
  const StripMeter* track_meter(int index) const;
  /// Aux bus meter, for routing tests and for the MIX workspace.
  const StripMeter* bus_meter(int index) const {
    if (index < 0 || index >= kMaxBuses) return nullptr;
    return &bus_meters_[index];
  }

  LoudnessMeter* loudness() { return &loudness_; }
  const LoudnessMeter* loudness() const { return &loudness_; }
  int sample_rate() const { return sample_rate_; }
  int max_block() const { return max_block_; }

 private:
  void render_internal(float* output, int frames, int channels, bool advance);
  void clear_buffers(int frames);

  int sample_rate_ = 48000;
  int max_block_ = 512;

  std::shared_ptr<const Timeline> timeline_;
  std::shared_ptr<const AutomationSet> automation_;
  std::shared_ptr<const Timeline> pending_timeline_;
  std::shared_ptr<const AutomationSet> pending_automation_;

  Strip tracks_[kMaxStrips];
  Strip buses_[kMaxBuses];
  Strip master_;

  StripMeter track_meters_[kMaxStrips];
  StripMeter bus_meters_[kMaxBuses];

  std::vector<float> track_buf_;
  std::vector<float> bus_buf_[kMaxBuses];
  std::vector<float> master_buf_;

  float ramp_gain_db_[kMaxStrips] = {0.0f};
  float ramp_pan_[kMaxStrips] = {0.0f};
  bool ramp_init_[kMaxStrips] = {false};

  double per_track_peak_[kMaxStrips] = {0.0};
  double per_track_sum_[kMaxStrips] = {0.0};
  int64_t per_track_frames_[kMaxStrips] = {0};

  LoudnessMeter loudness_;
};

/// Decoded media keyed by asset id, shared with the engine's asset cache.
using AssetMap = std::map<std::string, std::shared_ptr<const AudioBuffer>>;

/// Map a document to the immutable schedule structures above. `assets` must
/// hold decoded media keyed by asset id; missing entries render silence.
Timeline build_timeline(const ProjectDocument& doc,
                        const std::map<std::string, std::shared_ptr<const AudioBuffer>>& assets);
AutomationSet build_automation(const ProjectDocument& doc);
std::vector<EffectSpec> build_effect_specs(const std::vector<EffectInstance>& effects);

/// Configure a mixer for a whole document: strips, effect chains, routing,
/// automation publishing and transport reset. Used by the renderer and by
/// Engine::rebuild_audio_state().
void apply_document(Mixer& mixer, const ProjectDocument& doc, const AssetMap& assets,
                    bool include_automation);
}  // namespace dwh
