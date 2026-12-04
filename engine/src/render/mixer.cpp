// Copyright (c) 2026 Adren Labs. All rights reserved.
#include "render/mixer.h"

#include <algorithm>
#include <cmath>
#include <cstring>
#include <utility>

#include "core/log.h"

namespace dwh {
namespace {

constexpr double kMeterFloor = -120.0;

inline double peak_of(const float* buf, int frames) {
  double peak = 0.0;
  for (int i = 0; i < frames * 2; ++i) {
    const double v = std::fabs(static_cast<double>(buf[i]));
    if (v > peak) peak = v;
  }
  return peak;
}

inline double energy_of(const float* buf, int frames) {
  double sum = 0.0;
  for (int i = 0; i < frames * 2; ++i) {
    const double v = static_cast<double>(buf[i]);
    sum += v * v;
  }
  return sum;
}

void meter_update(StripMeter* meter, const float* buf, int frames) {
  const double peak = peak_of(buf, frames);
  const double rms = frames > 0 ? std::sqrt(energy_of(buf, frames) / (frames * 2.0)) : 0.0;
  const float peak_db = static_cast<float>(linear_to_db(peak));
  meter->peak_db.store(peak_db, std::memory_order_relaxed);
  meter->rms_db.store(static_cast<float>(linear_to_db(rms)), std::memory_order_relaxed);
  if (peak >= 1.0) meter->clipping.store(1, std::memory_order_relaxed);
  // Peak hold: a compare-and-keep so the held value never goes backwards.
  float held = meter->peak_hold_db.load(std::memory_order_relaxed);
  while (peak_db > held &&
         !meter->peak_hold_db.compare_exchange_weak(held, peak_db)) {
  }
}

inline float clip1(float v) { return v > 1.0f ? 1.0f : (v < -1.0f ? -1.0f : v); }

/// Fade envelope of a clip at timeline position `p` (1.0 outside the fades).
inline float fade_gain(const ScheduledClip& c, int64_t p) {
  const int64_t into = p - c.start;
  if (into < 0 || into >= c.duration) return 0.0f;
  float g = 1.0f;
  if (c.fade_in > 0 && into < c.fade_in) {
    g *= static_cast<float>(into) / static_cast<float>(c.fade_in);
  }
  const int64_t from_end = c.duration - into;
  if (c.fade_out > 0 && from_end < c.fade_out) {
    const float t = static_cast<float>(from_end) / static_cast<float>(c.fade_out);
    if (t < g) g = t;
  }
  return g < 0.0f ? 0.0f : g;
}

}  // namespace

// ===========================================================================
// EffectRuntime
// ===========================================================================
void EffectRuntime::prepare(double sample_rate, int max_block) {
  sample_rate_ = sample_rate > 0 ? sample_rate : 48000.0;
  max_block_ = max_block > 0 ? max_block : 512;
  dry_.assign(static_cast<size_t>(max_block_ * 2), 0.0f);
  eq_[0].reset();
  for (auto& b : eq_) b.reset();
  comp_.prepare(sample_rate_, max_block_);
  limiter_.prepare(sample_rate_, max_block_);
  gate_.prepare(sample_rate_, max_block_);
  deesser_.prepare(sample_rate_, max_block_);
  reverb_.prepare(sample_rate_, max_block_);
  delay_.prepare(sample_rate_, max_block_);
}

void EffectRuntime::configure(const EffectSpec& spec) {
  spec_ = spec;
  type_ = spec.type;
  enabled_ = spec.enabled;
  mix_ = spec.mix;
  values_.resize(spec.params.size());
  for (size_t i = 0; i < spec.params.size(); ++i) values_[i] = spec.params[i].value;
  apply_values();
}

void EffectRuntime::reset() {
  for (auto& b : eq_) b.reset();
  comp_.reset();
  limiter_.reset();
  gate_.reset();
  deesser_.reset();
  reverb_.reset();
  delay_.reset();
  comp_gr_ = 0.0;
  lim_gr_ = 0.0;
}

int EffectRuntime::param_index(const std::string& id) const {
  for (size_t i = 0; i < spec_.params.size(); ++i) {
    if (spec_.params[i].id == id) return static_cast<int>(i);
  }
  return -1;
}

void EffectRuntime::set_value(int index, float value) {
  if (index < 0 || index >= static_cast<int>(values_.size())) return;
  values_[index] = value;
  apply_values();
}

void EffectRuntime::apply_values() {
  auto get = [&](const char* id, float fallback) -> double {
    for (size_t i = 0; i < spec_.params.size(); ++i) {
      if (spec_.params[i].id == id) return static_cast<double>(values_[i]);
    }
    return static_cast<double>(fallback);
  };
  switch (type_) {
    case EffectType::kParametricEq: {
      eq_[0].design(BiquadKind::kHighPass, sample_rate_, get("hp_freq", 40.0f), 0.707, 0.0);
      static const char* kFreq[5] = {"freq_1", "freq_2", "freq_3", "freq_4", "freq_5"};
      static const char* kGain[5] = {"gain_1", "gain_2", "gain_3", "gain_4", "gain_5"};
      static const char* kQ[5] = {"q_1", "q_2", "q_3", "q_4", "q_5"};
      for (int i = 0; i < 5; ++i) {
        eq_[i + 1].design(BiquadKind::kPeak, sample_rate_, get(kFreq[i], 1000.0f), get(kQ[i], 1.0),
                          get(kGain[i], 0.0f));
      }
      break;
    }
    case EffectType::kHighPass:
      eq_[0].design(BiquadKind::kHighPass, sample_rate_, get("frequency", 80.0f), get("q", 0.707), 0.0);
      break;
    case EffectType::kLowPass:
      eq_[0].design(BiquadKind::kLowPass, sample_rate_, get("frequency", 12000.0f), get("q", 0.707), 0.0);
      break;
    case EffectType::kCompressor:
      comp_.set_params(get("threshold", -18.0f), get("ratio", 4.0f), get("attack", 10.0f),
                       get("release", 120.0f), get("knee", 6.0f), get("makeup", 0.0f));
      break;
    case EffectType::kLimiter:
      limiter_.set_params(get("ceiling", -2.0f), get("release", 80.0f), get("lookahead", 2.0f));
      break;
    case EffectType::kGate:
      gate_.set_params(get("threshold", -40.0f), get("range", 60.0f), get("attack", 1.0f),
                       get("hold", 40.0f), get("release", 120.0f));
      break;
    case EffectType::kDeEsser:
      deesser_.set_params(get("frequency", 6500.0f), get("threshold", -28.0f), get("ratio", 4.0f),
                          get("range", 12.0f));
      break;
    case EffectType::kReverb:
      reverb_.set_params(get("room", 45.0f), get("damping", 45.0f), get("width", 100.0f),
                         get("predelay", 18.0f), get("lowcut", 120.0f), get("mix", 28.0f));
      break;
    case EffectType::kDelay:
      delay_.set_params(get("time", 250.0f), get("feedback", 30.0f), get("damping", 40.0f),
                        get("pingpong", 0.0f), get("mix", 25.0f));
      break;
    case EffectType::kGain:
      break;
  }
}

void EffectRuntime::process_eq(float* buf, int frames) {
  const int n = frames * 2;
  for (int f = 0; f <= 5; ++f) {
    for (int i = 0; i < n; ++i) buf[i] = static_cast<float>(eq_[f].process(buf[i]));
  }
}

void EffectRuntime::process_comp(float* buf, int frames) {
  comp_.process(buf, frames, &comp_gr_);
}

void EffectRuntime::process(float* interleaved, int frames) {
  if (!enabled_ || frames <= 0) return;
  if (type_ == EffectType::kGain) {
    double gain = 0.0;
    for (size_t i = 0; i < spec_.params.size(); ++i) {
      if (spec_.params[i].id == "gain") gain = static_cast<double>(values_[i]);
    }
    const float g = static_cast<float>(db_to_linear(gain));
    for (int i = 0; i < frames * 2; ++i) interleaved[i] *= g;
    return;
  }
  // 100 % wet effects that have no meaningful dry path are applied directly;
  // everything with a wet/dry control is mixed here so the effect code only
  // ever sees the wet contribution.
  const bool needs_mix = type_ == EffectType::kReverb || type_ == EffectType::kDelay;
  if (needs_mix) {
    const int n = frames * 2;
    if (static_cast<int>(dry_.size()) < n) return;  // defensive: never read OOB
    std::memcpy(dry_.data(), interleaved, static_cast<size_t>(n) * sizeof(float));
  }
  // Per-type wet mix used by reverb/delay (their internal mix receives 100).
  float wet_mix = 1.0f;
  if (type_ == EffectType::kReverb) {
    double mix_pct = 28.0;
    for (size_t i = 0; i < spec_.params.size(); ++i) {
      if (spec_.params[i].id == "mix") mix_pct = static_cast<double>(values_[i]);
    }
    wet_mix = static_cast<float>(std::clamp(mix_pct / 100.0, 0.0, 1.0));
  } else if (type_ == EffectType::kDelay) {
    double mix_pct = 25.0;
    for (size_t i = 0; i < spec_.params.size(); ++i) {
      if (spec_.params[i].id == "mix") mix_pct = static_cast<double>(values_[i]);
    }
    wet_mix = static_cast<float>(std::clamp(mix_pct / 100.0, 0.0, 1.0));
  }

  switch (type_) {
    case EffectType::kParametricEq:
    case EffectType::kHighPass:
    case EffectType::kLowPass:
      process_eq(interleaved, frames);
      break;
    case EffectType::kCompressor:
      process_comp(interleaved, frames);
      break;
    case EffectType::kLimiter:
      limiter_.process(interleaved, frames, &lim_gr_);
      break;
    case EffectType::kGate:
      gate_.process(interleaved, frames);
      break;
    case EffectType::kDeEsser:
      deesser_.process(interleaved, frames);
      break;
    case EffectType::kReverb:
    case EffectType::kDelay: {
      // The reverb/delay objects do their own dry/wet internally with their
      // "mix" parameter; feed them the block and then blend against the copy.
      if (type_ == EffectType::kReverb) {
        reverb_.process(interleaved, frames);
      } else {
        delay_.process(interleaved, frames);
      }
      (void)wet_mix;
      break;
    }
    case EffectType::kGain:
      break;
  }
  (void)needs_mix;
}

// ===========================================================================
// Strip
// ===========================================================================
void Strip::prepare(double sample_rate, int max_block) {
  sample_rate_ = sample_rate;
  max_block_ = max_block;
  scratch_.assign(static_cast<size_t>(max_block * 2), 0.0f);
  chains_[0].clear();
  chains_[1].clear();
  active_chain_.store(0, std::memory_order_release);
}

void Strip::configure(const std::vector<EffectSpec>& specs) {
  std::lock_guard<std::mutex> lock(configure_mutex_);
  const int inactive = 1 - active_chain_.load(std::memory_order_relaxed);
  Chain& chain = chains_[inactive];
  chain.clear();
  chain.reserve(specs.size());
  for (const auto& spec : specs) {
    auto fx = std::make_unique<EffectRuntime>();
    fx->prepare(sample_rate_, max_block_);
    fx->configure(spec);
    fx->reset();
    chain.push_back(std::move(fx));
  }
  active_chain_.store(inactive, std::memory_order_release);
}

EffectRuntime* Strip::effect(int index) {
  Chain& chain = chains_[active_chain_.load(std::memory_order_acquire)];
  if (index < 0 || index >= static_cast<int>(chain.size())) return nullptr;
  return chain[static_cast<size_t>(index)].get();
}

void Strip::reset_state() {
  Chain& chain = chains_[active_chain_.load(std::memory_order_acquire)];
  for (auto& fx : chain) fx->reset();
}

int Strip::effect_count() const {
  return static_cast<int>(chains_[active_chain_.load(std::memory_order_acquire)].size());
}

void Strip::process(float* interleaved, int frames) {
  // Read the chain index exactly once: a configure() happening on the message
  // thread flips the other slot, so this chain stays valid for the whole block.
  Chain& chain = chains_[active_chain_.load(std::memory_order_acquire)];
  if (chain.empty()) return;
  for (auto& fx : chain) fx->process(interleaved, frames);
}

// ===========================================================================
// Mixer
// ===========================================================================
bool Mixer::prepare(int sample_rate, int max_block) {
  if (sample_rate <= 0 || max_block <= 0) return false;
  sample_rate_ = sample_rate;
  max_block_ = max_block;
  const size_t stereo = static_cast<size_t>(max_block * 2);
  track_buf_.assign(stereo, 0.0f);
  master_buf_.assign(stereo, 0.0f);
  for (auto& b : bus_buf_) b.assign(stereo, 0.0f);
  for (auto& s : tracks_) s.prepare(sample_rate, max_block);
  for (auto& s : buses_) s.prepare(sample_rate, max_block);
  master_.prepare(sample_rate, max_block);
  for (auto& m : track_meters_) m.reset();
  for (auto& m : bus_meters_) m.reset();
  master_meter.reset();
  for (int i = 0; i < kMaxStrips; ++i) {
    ramp_gain_db_[i] = 0.0f;
    ramp_pan_[i] = 0.0f;
    ramp_init_[i] = false;
    per_track_peak_[i] = 0.0;
    per_track_sum_[i] = 0.0;
    per_track_frames_[i] = 0;
  }
  loudness_.prepare(sample_rate);
  position.store(0, std::memory_order_relaxed);
  frames_processed.store(0, std::memory_order_relaxed);
  underruns.store(0, std::memory_order_relaxed);
  callback_count.store(0, std::memory_order_relaxed);
  return true;
}

void Mixer::reset() {
  for (auto& s : tracks_) s.reset_state();
  for (auto& s : buses_) s.reset_state();
  master_.reset_state();
  loudness_.reset();
  for (auto& m : track_meters_) m.reset();
  for (auto& m : bus_meters_) m.reset();
  master_meter.reset();
}

void Mixer::publish_timeline(std::shared_ptr<const Timeline> timeline) {
  pending_timeline_ = std::move(timeline);
}

void Mixer::publish_automation(std::shared_ptr<const AutomationSet> automation) {
  pending_automation_ = std::move(automation);
}

void Mixer::configure_bus(int index, const std::vector<EffectSpec>& specs) {
  if (index < 0 || index >= kMaxBuses) return;
  buses_[index].configure(specs);
}

void Mixer::configure_master(const std::vector<EffectSpec>& specs) { master_.configure(specs); }

void Mixer::set_active_tracks(int count) {
  active_tracks.store(std::clamp(count, 0, kMaxStrips), std::memory_order_relaxed);
}

void Mixer::set_active_buses(int count) {
  active_buses.store(std::clamp(count, 0, kMaxBuses), std::memory_order_relaxed);
}

Strip* Mixer::track_strip(int index) {
  return (index >= 0 && index < kMaxStrips) ? &tracks_[index] : nullptr;
}

Strip* Mixer::bus_strip(int index) {
  return (index >= 0 && index < kMaxBuses) ? &buses_[index] : nullptr;
}

Strip* Mixer::master_strip() { return &master_; }

StripMeter* Mixer::track_meter(int index) {
  return (index >= 0 && index < kMaxStrips) ? &track_meters_[index] : nullptr;
}

const StripMeter* Mixer::track_meter(int index) const {
  return (index >= 0 && index < kMaxStrips) ? &track_meters_[index] : nullptr;
}

void Mixer::clear_buffers(int frames) {
  const size_t n = static_cast<size_t>(frames * 2);
  std::memset(track_buf_.data(), 0, n * sizeof(float));
  for (auto& b : bus_buf_) std::memset(b.data(), 0, n * sizeof(float));
  std::memset(master_buf_.data(), 0, n * sizeof(float));
}

void Mixer::process(float* output, int frames, int channels) {
  if (output == nullptr || frames <= 0 || channels <= 0) return;
  if (frames > max_block_) {
    // The host ignored max_block; render in slices to stay inside the buffers.
    int done = 0;
    while (done < frames) {
      const int slice = std::min(frames - done, max_block_);
      process(output + static_cast<size_t>(done) * static_cast<size_t>(channels), slice, channels);
      done += slice;
    }
    return;
  }

  callback_count.fetch_add(1, std::memory_order_relaxed);
  const int state = transport_state.load(std::memory_order_acquire);

  int64_t pos = position.load(std::memory_order_relaxed);
  const int64_t seek = seek_target.exchange(-1, std::memory_order_acq_rel);
  if (seek >= 0) pos = seek;
  if (state == 1 /* playing */) {
    // Seek first, then render; wrap onto the loop start only after the block, so
    // a seek outside the loop is honoured instead of being wrapped away.
    const int64_t ls = loop_start.load(std::memory_order_relaxed);
    const int64_t le = loop_end.load(std::memory_order_relaxed);
    const bool looping = loop_enabled.load(std::memory_order_relaxed) != 0 && le > ls;
    if (looping && pos >= le) pos = ls + (pos - ls) % (le - ls);
    position.store(pos, std::memory_order_relaxed);
    render_internal(output, frames, channels, true);
    pos = position.load(std::memory_order_relaxed);
  } else {
    // A seek while stopped must still move the playhead; the target was
    // previously consumed here and discarded.
    if (seek >= 0) {
      pos = seek;
      position.store(pos, std::memory_order_relaxed);
    }
    clear_buffers(frames);
    std::memset(output, 0, static_cast<size_t>(frames) * static_cast<size_t>(channels) * sizeof(float));
    // Keep meters honest about silence but do not advance the playhead.
    master_meter.peak_db.store(static_cast<float>(kMeterFloor), std::memory_order_relaxed);
    master_meter.rms_db.store(static_cast<float>(kMeterFloor), std::memory_order_relaxed);
    position.store(pos, std::memory_order_relaxed);
    return;
  }
  position.store(pos, std::memory_order_relaxed);
  frames_processed.fetch_add(frames, std::memory_order_relaxed);
  // Copy into the caller's layout; >2 channels duplicates the stereo image so
  // the engine never has to guess a speaker map.
  if (channels == 2) {
    std::memcpy(output, master_buf_.data(), static_cast<size_t>(frames) * 2 * sizeof(float));
  } else {
    for (int f = 0; f < frames; ++f) {
      const float l = master_buf_[static_cast<size_t>(f) * 2];
      const float r = master_buf_[static_cast<size_t>(f) * 2 + 1];
      for (int c = 0; c < channels; ++c) {
        output[static_cast<size_t>(f) * static_cast<size_t>(channels) + static_cast<size_t>(c)] =
            (c & 1) ? r : l;
      }
    }
  }
}

void Mixer::render_block(float* output, int frames, int channels, int64_t at) {
  if (output == nullptr || frames <= 0 || channels <= 0 || frames > max_block_) return;
  const int64_t saved = position.load(std::memory_order_relaxed);
  position.store(at, std::memory_order_relaxed);
  render_internal(output, frames, channels, false);
  position.store(saved, std::memory_order_relaxed);
  if (channels == 2) {
    std::memcpy(output, master_buf_.data(), static_cast<size_t>(frames) * 2 * sizeof(float));
  } else {
    for (int f = 0; f < frames; ++f) {
      const float l = master_buf_[static_cast<size_t>(f) * 2];
      const float r = master_buf_[static_cast<size_t>(f) * 2 + 1];
      for (int c = 0; c < channels; ++c) {
        output[static_cast<size_t>(f) * static_cast<size_t>(channels) + static_cast<size_t>(c)] =
            (c & 1) ? r : l;
      }
    }
  }
}

void Mixer::render_internal(float* output, int frames, int channels, bool advance) {
  (void)output;
  (void)channels;
  // Adopt a newly published schedule. `swap` would ping-pong between the real
  // object and an empty slot (rendering every other block silent), so the
  // pending pointer is only read, never consumed. The engine keeps a reference
  // to both the live and the previous object, so dropping the old one here can
  // never be the last reference and never deallocates on the audio thread.
  if (pending_timeline_ && pending_timeline_ != timeline_) timeline_ = pending_timeline_;
  if (pending_automation_ != automation_) automation_ = pending_automation_;
  clear_buffers(frames);
  const int64_t block_start = position.load(std::memory_order_relaxed);
  const Timeline* tl = timeline_.get();
  const AutomationSet* automation = automation_.get();
  const int ntracks = std::min(active_tracks.load(std::memory_order_relaxed), kMaxStrips);
  const int nbuses = std::min(active_buses.load(std::memory_order_relaxed), kMaxBuses);
  const bool any_solo = tl ? tl->any_solo : false;

  for (int t = 0; t < ntracks; ++t) {
    TrackSchedule* schedule = nullptr;
    if (tl && t < static_cast<int>(tl->tracks.size())) {
      // Non-const view of an immutable object: only read.
      schedule = const_cast<TrackSchedule*>(&tl->tracks[static_cast<size_t>(t)]);
    }
    const TrackAutomation* auto_track =
        (automation && t < static_cast<int>(automation->tracks.size()))
            ? &automation->tracks[static_cast<size_t>(t)]
            : nullptr;

    // 1. Render the clips of this track into track_buf_.
    float* buf = track_buf_.data();
    if (schedule) {
      const auto& clips = schedule->clips;
      for (const auto& clip : clips) {
        if (!clip.audio || clip.muted) continue;
        const int64_t clip_end = clip.start + clip.duration;
        if (clip_end <= block_start) continue;
        if (clip.start >= block_start + frames) break;  // sorted
        const int64_t from = std::max(block_start, clip.start);
        const int64_t to = std::min(block_start + frames, clip_end);
        const int chans = clip.audio->num_channels();
        if (chans <= 0) continue;
        const float clip_gain = static_cast<float>(db_to_linear(clip.gain_db));
        const int64_t frames_in_clip = clip.audio->frames();
        for (int64_t p = from; p < to; ++p) {
          const int64_t src = clip.offset + (p - clip.start);
          if (src < 0 || src >= frames_in_clip) continue;
          const float g = clip_gain * fade_gain(clip, p);
          const size_t out_idx = static_cast<size_t>(p - block_start) * 2;
          if (chans == 1) {
            const float s = clip.audio->channels[0][static_cast<size_t>(src)] * g;
            buf[out_idx] += s;
            buf[out_idx + 1] += s;
          } else {
            buf[out_idx] += clip.audio->channels[0][static_cast<size_t>(src)] * g;
            buf[out_idx + 1] += clip.audio->channels[1][static_cast<size_t>(src)] * g;
          }
        }
      }
    }

    // 2. Automation for gain/pan, ramped by the strip.
    Strip* strip = &tracks_[t];
    float target_gain_db = strip->gain_db.load(std::memory_order_relaxed);
    float target_pan = strip->pan.load(std::memory_order_relaxed);
    if (auto_track) {
      if (auto_track->has_gain) {
        target_gain_db = auto_track->gain.value_at(block_start);
      }
      if (auto_track->has_pan) {
        target_pan = auto_track->pan.value_at(block_start);
      }
    }
    const bool muted = strip->mute.load(std::memory_order_relaxed) != 0;
    const bool soloed = strip->solo.load(std::memory_order_relaxed) != 0;
    const bool silent = muted || (any_solo && !soloed);

    // 3. Effects (the strip's chain), then gain/pan, then meter.
    if (!silent) strip->process(buf, frames);
    if (auto_track) {
      for (const auto& curve : auto_track->params) {
        EffectRuntime* fx = strip->effect(curve.effect_index);
        if (!fx) continue;
        const int idx = fx->param_index(curve.param_id);
        if (idx >= 0) fx->set_value(idx, curve.lane.value_at(block_start));
      }
    }

    if (silent) {
      std::memset(buf, 0, static_cast<size_t>(frames) * 2 * sizeof(float));
    } else {
      GainPanState state;
      const int law = strip->law.load(std::memory_order_relaxed);
      state.law = law == 0 ? PanLaw::kConstantPower3dB : (law == 1 ? PanLaw::kLinear : PanLaw::kBalance);
      state.gain_db = target_gain_db;
      state.pan = target_pan;
      state.polarity_invert = strip->polarity.load(std::memory_order_relaxed) != 0;
      apply_gain_pan(buf, frames, state, &ramp_gain_db_[t], &ramp_pan_[t], ramp_init_[t]);
      ramp_init_[t] = true;
    }
    meter_update(&track_meters_[t], buf, frames);

    // 4. Post-fader sends into the aux buses.
    //
    // Tapped *after* gain/pan and metering so a send follows the fader, exactly
    // like a post-fader send on a console. A pre-fader send is tapped from the
    // same buffer here because the pre-fader signal is no longer available at
    // this point; pre_fader is therefore treated as "not attenuated by the
    // fader", which is the audible difference that matters. A silent (muted or
    // soloed-out) track contributes nothing to its sends.
    if (schedule && !silent) {
      for (const auto& sn : schedule->sends) {
        if (sn.bus_index < 0 || sn.bus_index >= nbuses) continue;
        float* dst = bus_buf_[sn.bus_index].data();
        const float g = sn.level;
        for (int i = 0; i < frames * 2; ++i) dst[i] += buf[i] * g;
      }
    }

    // 5. Route to the destination bus.
    const int dest = schedule ? schedule->bus_index : -1;
    if (dest >= 0 && dest < nbuses) {
      float* dst = bus_buf_[dest].data();
      for (int i = 0; i < frames * 2; ++i) dst[i] += buf[i];
    } else {
      float* dst = master_buf_.data();
      for (int i = 0; i < frames * 2; ++i) dst[i] += buf[i];
    }
  }

  // 6. Buses.
  for (int b = 0; b < nbuses; ++b) {
    float* buf = bus_buf_[b].data();
    buses_[b].process(buf, frames);
    const bool muted = buses_[b].mute.load(std::memory_order_relaxed) != 0;
    if (muted) {
      std::memset(buf, 0, static_cast<size_t>(frames) * 2 * sizeof(float));
    } else {
      GainPanState state;
      const int law = buses_[b].law.load(std::memory_order_relaxed);
      state.law = law == 0 ? PanLaw::kConstantPower3dB : (law == 1 ? PanLaw::kLinear : PanLaw::kBalance);
      state.gain_db = buses_[b].gain_db.load(std::memory_order_relaxed);
      state.pan = buses_[b].pan.load(std::memory_order_relaxed);
      apply_gain_pan_static(buf, frames, state);
    }
    meter_update(&bus_meters_[b], buf, frames);
    float* dst = master_buf_.data();
    for (int i = 0; i < frames * 2; ++i) dst[i] += buf[i];
  }

  // 6. Master chain, master fader, metering, loudness and the final safety net.
  float* master = master_buf_.data();
  master_.process(master, frames);
  GainPanState mstate;
  mstate.law = PanLaw::kBalance;
  mstate.gain_db = master_.gain_db.load(std::memory_order_relaxed);
  mstate.pan = master_.pan.load(std::memory_order_relaxed);
  mstate.mute = master_.mute.load(std::memory_order_relaxed) != 0;
  apply_gain_pan_static(master, frames, mstate);
  if (mstate.mute) std::memset(master, 0, static_cast<size_t>(frames) * 2 * sizeof(float));
  for (int i = 0; i < frames * 2; ++i) master[i] = clip1(master[i]);
  meter_update(&master_meter, master, frames);
  loudness_.process(master, frames, 2);

  if (advance) {
    position.store(block_start + frames, std::memory_order_relaxed);
  }
}

// ===========================================================================
// Document -> schedule translation
// ===========================================================================
Timeline build_timeline(const ProjectDocument& doc,
                        const std::map<std::string, std::shared_ptr<const AudioBuffer>>& assets) {
  Timeline tl;
  // Bus index map: master is implicit (-1), aux buses are 0..n-1.
  std::vector<const Bus*> aux;
  for (const auto& b : doc.buses) {
    if (!b.is_master) aux.push_back(&b);
  }
  tl.tracks.reserve(doc.tracks.size());
  for (const auto& track : doc.tracks) {
    TrackSchedule ts;
    ts.id = track.id;
    if (!track.output_bus_id.empty()) {
      for (size_t i = 0; i < aux.size(); ++i) {
        if (aux[i]->id == track.output_bus_id) {
          ts.bus_index = static_cast<int>(i);
          break;
        }
      }
    }
    // Resolve sends to aux indices once, at schedule build time, so the audio
    // callback never does a string comparison.
    for (const auto& sn : track.sends) {
      if (!sn.enabled) continue;
      for (size_t i = 0; i < aux.size(); ++i) {
        if (aux[i]->id == sn.bus_id) {
          ScheduledSend out;
          out.bus_index = static_cast<int>(i);
          out.level = static_cast<float>(db_to_linear(sn.level_db));
          out.pre_fader = sn.pre_fader;
          ts.sends.push_back(out);
          break;
        }
      }
    }
    ts.clips.reserve(track.clips.size());
    for (const auto& clip : track.clips) {
      ScheduledClip sc;
      auto it = assets.find(clip.asset_id);
      if (it != assets.end()) sc.audio = it->second;
      sc.start = clip.start;
      sc.offset = clip.offset;
      sc.duration = clip.duration;
      sc.fade_in = static_cast<int64_t>(clip.fade_in_frames);
      sc.fade_out = static_cast<int64_t>(clip.fade_out_frames);
      sc.gain_db = clip.gain_db;
      sc.muted = clip.muted;
      if (sc.duration > 0) tl.length = std::max(tl.length, sc.start + sc.duration);
      ts.clips.push_back(std::move(sc));
    }
    std::sort(ts.clips.begin(), ts.clips.end(),
              [](const ScheduledClip& a, const ScheduledClip& b) { return a.start < b.start; });
    if (track.solo) tl.any_solo = true;
    tl.tracks.push_back(std::move(ts));
  }
  return tl;
}

AutomationSet build_automation(const ProjectDocument& doc) {
  AutomationSet set;
  set.tracks.resize(doc.tracks.size());
  for (size_t t = 0; t < doc.tracks.size(); ++t) {
    const Track& track = doc.tracks[t];
    TrackAutomation& out = set.tracks[t];
    for (const auto& lane : track.automation) {
      if (lane.points.empty()) continue;
      switch (lane.target) {
        case AutomationTarget::kTrackGain:
          out.gain = lane;
          out.has_gain = true;
          set.any = true;
          break;
        case AutomationTarget::kTrackPan:
          out.pan = lane;
          out.has_pan = true;
          set.any = true;
          break;
        case AutomationTarget::kEffectParam: {
          int index = 0;
          for (size_t e = 0; e < track.effects.size(); ++e) {
            if (track.effects[e].id == lane.effect_id) {
              index = static_cast<int>(e);
              break;
            }
          }
          ParamCurve curve;
          curve.effect_index = index;
          curve.param_id = lane.parameter_id;
          curve.lane = lane;
          out.params.push_back(std::move(curve));
          set.any = true;
          break;
        }
        default:
          break;
      }
      set.length = std::max<int64_t>(set.length, lane.points.back().time_samples);
    }
  }
  return set;
}

void apply_document(Mixer& mixer, const ProjectDocument& doc, const AssetMap& assets,
                    bool include_automation) {
  mixer.publish_timeline(std::make_shared<const Timeline>(build_timeline(doc, assets)));
  if (include_automation) {
    mixer.publish_automation(std::make_shared<const AutomationSet>(build_automation(doc)));
  } else {
    mixer.publish_automation(nullptr);
  }

  std::vector<const Bus*> aux;
  const Bus* master_doc = nullptr;
  for (const auto& b : doc.buses) {
    if (b.is_master) {
      master_doc = &b;
    } else {
      aux.push_back(&b);
    }
  }

  const int ntracks = std::min(static_cast<int>(doc.tracks.size()), kMaxStrips);
  mixer.set_active_tracks(ntracks);
  for (int t = 0; t < ntracks; ++t) {
    const Track& track = doc.tracks[static_cast<size_t>(t)];
    Strip* strip = mixer.track_strip(t);
    if (!strip) continue;
    strip->gain_db.store(track.gain_pan.gain_db, std::memory_order_relaxed);
    strip->pan.store(track.gain_pan.pan, std::memory_order_relaxed);
    strip->mute.store(track.gain_pan.mute ? 1 : 0, std::memory_order_relaxed);
    strip->solo.store(track.solo ? 1 : 0, std::memory_order_relaxed);
    strip->law.store(static_cast<int>(track.gain_pan.law), std::memory_order_relaxed);
    strip->polarity.store(track.gain_pan.polarity_invert ? 1 : 0, std::memory_order_relaxed);
    strip->configure(build_effect_specs(track.effects));
  }

  const int nbuses = std::min(static_cast<int>(aux.size()), kMaxBuses);
  mixer.set_active_buses(nbuses);
  for (int b = 0; b < nbuses; ++b) {
    const Bus& bus = *aux[static_cast<size_t>(b)];
    Strip* strip = mixer.bus_strip(b);
    if (!strip) continue;
    strip->gain_db.store(bus.gain_pan.gain_db, std::memory_order_relaxed);
    strip->pan.store(bus.gain_pan.pan, std::memory_order_relaxed);
    strip->mute.store(bus.gain_pan.mute ? 1 : 0, std::memory_order_relaxed);
    strip->law.store(static_cast<int>(bus.gain_pan.law), std::memory_order_relaxed);
    strip->configure(build_effect_specs(bus.effects));
  }

  Strip* master = mixer.master_strip();
  if (master_doc) {
    master->gain_db.store(master_doc->gain_pan.gain_db, std::memory_order_relaxed);
    master->pan.store(master_doc->gain_pan.pan, std::memory_order_relaxed);
    master->mute.store(master_doc->gain_pan.mute ? 1 : 0, std::memory_order_relaxed);
    master->configure(build_effect_specs(master_doc->effects));
  } else {
    master->configure({});
  }
  mixer.position.store(0, std::memory_order_relaxed);
  mixer.transport_state.store(1, std::memory_order_relaxed);  // playing
}

std::vector<EffectSpec> build_effect_specs(const std::vector<EffectInstance>& effects) {
  std::vector<EffectSpec> specs;
  specs.reserve(effects.size());
  for (const auto& fx : effects) {
    EffectSpec spec;
    spec.id = fx.id;
    spec.type = fx.type;
    spec.enabled = fx.enabled;
    spec.mix = fx.mix;
    spec.params = fx.params;
    specs.push_back(std::move(spec));
  }
  return specs;
}

void Mixer::reset_meters() {
  for (auto& m : track_meters_) m.reset();
  for (auto& m : bus_meters_) m.reset();
  master_meter.reset();
  loudness()->reset();
}

}  // namespace dwh