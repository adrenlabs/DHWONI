/* Dhwoni engine C ABI (version 1).
 * Copyright (c) 2026 Adren Labs. All rights reserved.
 *
 * The only surface Dart FFI and the platform adapters may use: POD types and
 * opaque pointers only, no C++ types, no exceptions, no ownership ambiguity.
 * Strings produced by the engine are released with dwh_string_free().
 */
#ifndef DHWONI_DHWONI_H
#define DHWONI_DHWONI_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#if defined(_WIN32)
#  define DWH_API __declspec(dllexport)
#elif defined(__GNUC__) || defined(__clang__)
#  define DWH_API __attribute__((visibility("default")))
#else
#  define DWH_API
#endif

#define DWH_ABI_VERSION 1
#define DWH_MAX_TRACKS 64
#define DWH_MAX_CHANNELS DWH_MAX_TRACKS

enum {
  DWH_OK = 0,
  DWH_ERR_INVALID_ARGUMENT = -1,
  DWH_ERR_OUT_OF_MEMORY = -2,
  DWH_ERR_IO = -3,
  DWH_ERR_UNSUPPORTED = -4,
  DWH_ERR_CORRUPT = -5,
  DWH_ERR_NOT_FOUND = -6,
  DWH_ERR_STATE = -7,
  DWH_ERR_RANGE = -8,
  DWH_ERR_BUSY = -9,
  DWH_ERR_CANCELLED = -10
};

enum {
  DWH_CAP_WAV = 1u << 0,
  DWH_CAP_AIFF = 1u << 1,
  DWH_CAP_FLAC = 1u << 2,
  DWH_CAP_MP3 = 1u << 3,
  DWH_CAP_AAC = 1u << 4,
  DWH_CAP_REALTIME = 1u << 5,
  DWH_CAP_RENDER = 1u << 6,
  DWH_CAP_AUTOMATION = 1u << 7,
  DWH_CAP_PEAKS = 1u << 8
};

enum {
  DWH_FORMAT_UNKNOWN = 0,
  DWH_FORMAT_WAV = 1,
  DWH_FORMAT_AIFF = 2,
  DWH_FORMAT_FLAC = 3,
  DWH_FORMAT_MP3 = 4,
  DWH_FORMAT_M4A = 5
};

enum {
  DWH_TRANSPORT_STOPPED = 0,
  DWH_TRANSPORT_PLAYING = 1,
  DWH_TRANSPORT_PAUSED = 2,
  DWH_TRANSPORT_SCANNING = 3
};

enum {
  DWH_SAMPLE_FORMAT_PCM16 = 0,
  DWH_SAMPLE_FORMAT_PCM24 = 1,
  DWH_SAMPLE_FORMAT_PCM32 = 2,
  DWH_SAMPLE_FORMAT_FLOAT32 = 3
};

enum {
  DWH_RENDER_IDLE = 0,
  DWH_RENDER_RUNNING = 1,
  DWH_RENDER_DONE = 2,
  DWH_RENDER_CANCELLED = 3,
  DWH_RENDER_FAILED = 4
};

DWH_API const char* dwh_version_string(void);
DWH_API int32_t     dwh_abi_version(void);
DWH_API uint32_t    dwh_capabilities(void);
DWH_API const char* dwh_last_error(void);
DWH_API void        dwh_string_free(char* s);

typedef struct dwh_engine dwh_engine;

DWH_API int32_t dwh_engine_create(int32_t sample_rate, int32_t max_block_frames,
                                  dwh_engine** out_engine);
DWH_API void    dwh_engine_destroy(dwh_engine* engine);
DWH_API int32_t dwh_engine_reset(dwh_engine* engine);

DWH_API int32_t dwh_project_load_json(dwh_engine* engine, const char* json, size_t len);
DWH_API int32_t dwh_project_save_json(dwh_engine* engine, char** out_json);
DWH_API int32_t dwh_project_save_json_pretty(dwh_engine* engine, char** out_json);
DWH_API int32_t dwh_project_format_version(void);

typedef struct dwh_media_info {
  int32_t sample_rate;
  int32_t channels;
  int64_t frames;
  int32_t bit_depth;
  int32_t format;
  double  duration_sec;
  int32_t peak_level_ok;
  float   peak_db;
  float   rms_db;
} dwh_media_info;

DWH_API int32_t dwh_media_probe(const char* path, dwh_media_info* out_info);
DWH_API int32_t dwh_media_import(dwh_engine* engine, const char* path, const char* asset_id);

/// Ask an in-flight import to stop. Safe to call from any thread, including
/// while dwh_media_import is running; the import then fails with
/// DWH_ERR_CANCELLED and registers no asset.
DWH_API int32_t dwh_media_cancel_import(dwh_engine* engine);

/// Progress of the import in flight, in frames. Any out pointer may be NULL.
/// done==0 && total==0 means no import has started since the last one finished.
DWH_API int32_t dwh_media_import_progress(dwh_engine* engine, int64_t* done, int64_t* total,
                                          int32_t* phase);
DWH_API int32_t dwh_media_release(dwh_engine* engine, const char* asset_id);
DWH_API int32_t dwh_media_has_asset(dwh_engine* engine, const char* asset_id);

DWH_API int32_t dwh_transport_play(dwh_engine* engine);
DWH_API int32_t dwh_transport_pause(dwh_engine* engine);
DWH_API int32_t dwh_transport_seek(dwh_engine* engine, int64_t position_samples);
DWH_API int32_t dwh_transport_seek_seconds(dwh_engine* engine, double seconds);
DWH_API int32_t dwh_transport_set_loop(dwh_engine* engine, int32_t enabled,
                                       int64_t start_samples, int64_t end_samples);
DWH_API int32_t dwh_transport_get_state(dwh_engine* engine);

typedef struct dwh_transport_snapshot {
  int64_t position_samples;
  double  position_seconds;
  int32_t state;
  int32_t loop_enabled;
  int64_t loop_start;
  int64_t loop_end;
  int32_t sample_rate;
  int64_t frames_since_start;
  double  cpu_load;
  int32_t underruns;
} dwh_transport_snapshot;

DWH_API int32_t dwh_transport_snapshot_get(dwh_engine* engine, dwh_transport_snapshot* out);

DWH_API int32_t dwh_session_interruption(dwh_engine* engine, int32_t began);
DWH_API int32_t dwh_session_route_changed(dwh_engine* engine);
DWH_API int32_t dwh_set_hardware_sample_rate(dwh_engine* engine, int32_t hardware_rate);

DWH_API int32_t dwh_process_realtime(dwh_engine* engine, float* interleaved_output,
                                     int32_t frames, int32_t channels);

typedef struct dwh_track_meter {
  float   peak_db;
  float   rms_db;
  int32_t clipping;
  float   peak_hold_db;
} dwh_track_meter;

typedef struct dwh_meter_snapshot {
  int32_t master_clipping;
  float   master_peak_db;
  float   master_rms_db;
  float   master_lufs_short;
  float   master_peak_hold_db;
  int32_t track_count;
  dwh_track_meter tracks[DWH_MAX_CHANNELS];
} dwh_meter_snapshot;

DWH_API int32_t dwh_meter_snapshot_get(dwh_engine* engine, dwh_meter_snapshot* out);

// ------------------------------------------------------------------ capture
// Live input capture. The platform record thread pushes blocks with
// dwh_capture_push (real-time safe); the app drains them with dwh_capture_pump
// and finalises with dwh_capture_stop. The file is written as <path>.part and
// renamed only on a clean stop, so a killed take is identifiable.

typedef struct dwh_capture_state {
  /// 0 idle, 1 recording, 2 finalising, 3 failed.
  int32_t state;
  int32_t sample_rate;
  int32_t channels;
  /// Frames accepted into the capture ring.
  int64_t frames_captured;
  /// Frames dropped because the writer fell behind — a real defect indicator.
  int64_t overruns;
  /// Input peak since capture started, in dBFS.
  float   peak_db;
} dwh_capture_state;

DWH_API int32_t dwh_capture_start(dwh_engine* engine, const char* path, int32_t sample_rate,
                                  int32_t channels, int32_t sample_format);
/// Real-time safe. Called from the platform record thread with interleaved float.
DWH_API int32_t dwh_capture_push(dwh_engine* engine, const float* interleaved, int32_t frames);
/// Drains the ring into the file. Returns frames written, or a negative error.
DWH_API int32_t dwh_capture_pump(dwh_engine* engine);
DWH_API int32_t dwh_capture_stop(dwh_engine* engine);
DWH_API int32_t dwh_capture_abort(dwh_engine* engine);
DWH_API int32_t dwh_capture_state_get(dwh_engine* engine, dwh_capture_state* out);

/// Turns live input monitoring on or off (R-REC-03).
///
/// When on, the captured input is mixed into the engine's output so the performer
/// hears what is being recorded. It is added after the master meter, so it never
/// inflates the mix level the user is watching. Monitoring is fed only while it
/// is enabled, so leaving it off costs one relaxed load per capture block.
DWH_API int32_t dwh_monitor_set(dwh_engine* engine, int32_t enabled);

/// Latency compensation, in frames, for monitoring (R-REC-03).
///
/// The performer hears the monitored input `frames` late, which lines it up with
/// the timeline when the round-trip latency of the device is known. Pass 0 to
/// disable compensation. The value is clamped to a sane range; a nonsensical
/// request is corrected rather than refused, because a wrong compensation is
/// audible but a refused one is not.
DWH_API int32_t dwh_monitor_set_offset(dwh_engine* engine, int32_t frames);

/// How many frames of input are waiting to be monitored. Diagnostic only.
DWH_API int32_t dwh_monitor_fill(dwh_engine* engine);

/// Clears every peak/RMS value, peak hold and clip latch.
///
/// The clip latch is deliberately sticky during playback — a clipped sample
/// that scrolled off screen must stay visible — so this is the only way to
/// clear it, and it exists so the UI reset button has something real to call.
DWH_API int32_t dwh_meter_reset(dwh_engine* engine);

DWH_API int32_t dwh_peaks_level_count(dwh_engine* engine, const char* asset_id);
DWH_API int32_t dwh_peaks_read(dwh_engine* engine, const char* asset_id, int32_t level,
                               int64_t first_bin, int32_t bins, float* out);
DWH_API int32_t dwh_asset_frame_count(dwh_engine* engine, const char* asset_id,
                                      int64_t* out_frames, int32_t* out_channels,
                                      int32_t* out_sample_rate);

DWH_API int32_t dwh_edit_apply(dwh_engine* engine, const char* json, size_t len);
DWH_API int32_t dwh_undo(dwh_engine* engine);
DWH_API int32_t dwh_redo(dwh_engine* engine);
DWH_API int32_t dwh_can_undo(dwh_engine* engine);
DWH_API int32_t dwh_can_redo(dwh_engine* engine);
DWH_API int32_t dwh_undo_begin_group(dwh_engine* engine, const char* label);
DWH_API int32_t dwh_undo_end_group(dwh_engine* engine);
DWH_API int32_t dwh_undo_clear(dwh_engine* engine);

typedef struct dwh_render_options {
  const char* output_path;
  int32_t start_sample;
  int32_t end_sample;
  int32_t sample_rate;
  int32_t sample_format;
  int32_t channels;
  int32_t include_automation;
  int32_t normalize_to_peak;
  int32_t dither;
  int32_t progress_interval_ms;
} dwh_render_options;

typedef struct dwh_render_progress {
  int32_t state;
  double  fraction;
  int64_t frames_written;
  int64_t frames_total;
} dwh_render_progress;

DWH_API int32_t dwh_render_start(dwh_engine* engine, const dwh_render_options* opts);
DWH_API int32_t dwh_render_progress_get(dwh_engine* engine, dwh_render_progress* out);
DWH_API int32_t dwh_render_cancel(dwh_engine* engine);
DWH_API int32_t dwh_render_wait(dwh_engine* engine, int32_t timeout_ms);
DWH_API const char* dwh_render_last_error(dwh_engine* engine);

typedef struct dwh_engine_stats {
  int64_t frames_processed;
  int32_t callback_count;
  int32_t underrun_count;
  int32_t peak_block_frames;
  double  cpu_load;
  double  render_rate;
  int32_t worker_threads;
  int64_t memory_bytes;
} dwh_engine_stats;

DWH_API int32_t dwh_stats_get(dwh_engine* engine, dwh_engine_stats* out);
DWH_API void    dwh_set_log_level(int32_t level);

#ifdef __cplusplus
}
#endif
#endif
