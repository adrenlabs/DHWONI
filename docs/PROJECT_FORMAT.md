# Dhwoni Project Format — schema v2

**Status:** Documents the format **as implemented in the current source**, derived by
reading `engine/src/timeline/project.h`, `project_json.cpp`, `edits.cpp` and
`engine/include/dhwoni/dhwoni.h`.
**Required by:** Engineering Roadmap **M0** ("Add the missing project-format
reference: `engine/src/timeline/project.h` refers to `docs/PROJECT_FORMAT.md`, but
that file is absent").
**Referenced from:** `engine/src/timeline/project.h:5`, `engine/src/timeline/edits.h:5`.

This file closes requirement **A-01**. It describes what the code does. Where the
code contradicts itself, the contradiction is documented in §7 rather than
smoothed over.

---

## 1. Serialisation envelope

A project is a single JSON object. `format_version` gates all compatibility
decisions.

```json
{
  "format_version": 2,
  "id": "prj_...",
  "name": "…",
  "settings": { … },
  "assets": [ … ],
  "tracks": [ … ],
  "buses": [ … ]
}
```

Rules:

- **Serialisation is complete and deterministic.** Field order is fixed by the
  writer, so two identical documents produce byte-identical JSON. This is what
  makes the `checksum` field in §6 meaningful.
- **Unknown fields are preserved on read/write** where the document is passed
  through unchanged. Do not strip fields a newer build wrote.
- All times are in **frames** at the project sample rate, as `int64`. Floating
  seconds are used only for display and in `duration_sec`.
- All gain is in **dB** as `float`. Pan is `-1.0 … +1.0` as `float`.

## 2. `settings`

| Field | Type | Default | Meaning |
|---|---|---|---|
| `sample_rate` | int | 48000 | Project sample rate (Hz) |
| `bit_depth` | int | 24 | Delivery bit depth |
| `frame_rate` | float | 24.0 | Timecode base; clamped to ≥ 1.0 |
| `start_timecode_samples` | int | 0 | Project origin |
| `snap_enabled` | bool | — | Snap state |
| `snap_division` | int | — | Snap grid in frames |
| `loop_enabled` | bool | false | Transport loop |
| `loop_start` / `loop_end` | int64 | 0 | Loop bounds in frames |
| `autosave_seconds` | int | — | Autosave interval |
| `buffer_frames` | int | — | Requested buffer; the **granted** value is reported separately |
| `delivery_format` | string | — | Export container/codec label |
| `loudness_target_lufs` | float | — | **Target**, never a measured value |
| `true_peak_target_db` | float | — | **Target**, never a measured value |

`buffer_frames` is the *requested* buffer. The design system and release
requirements both demand that requested and granted values never be conflated
(`REQUIREMENT-TRACEABILITY-MATRIX.md` R-SET-03).

## 3. `assets`

| Field | Type | Meaning |
|---|---|---|
| `id` | string | Stable identifier, `asset_…` |
| `name` | string | Display name |
| `path` | string | **Relative** path inside the app-managed media area |
| `frames` | int64 | Length in frames |
| `sample_rate` | int | Native rate |
| `channels` | int | 1 = mono, 2 = stereo |
| `codec` | string | Detected container/codec label |
| `file_size` | int64 | Bytes |
| `checksum` | string | Content hash, used for missing-media detection |
| `missing` | bool | Set when the file cannot be found |

**Portability rule:** `path` must never be absolute, must never be a
`content://` provider URI, and must never point into a cache directory. Media is
copied into the managed area on import precisely so this holds. A provider URI in
`path` is a defect, not a supported state.

**Missing media:** `missing: true` must be surfaced in the UI and offered a
relink path (`relink_asset`). Silence must never be rendered in place of a
missing asset without telling the user.

## 4. `tracks`

| Field | Type | Meaning |
|---|---|---|
| `id` | string | `trk_…` |
| `name` | string | Display name |
| `kind` | string | `DIALOGUE`, `ADR`, `FOLEY`, `PRODFX`, `SFX`, `BACKGROUND`, `MUSIC`, `DESIGN`, `AUX`, `MASTER` |
| `colour` | int | ARGB |
| `order` | int | Vertical position |
| `height_px` | int | Lane height, clamped **28 … 240** |
| `gain_db` | float | Fader gain, clamped −72 … +24 |
| `pan` | float | −1 … +1 |
| `law` | int | Fader taper law |
| `mute`, `solo`, `armed` | bool | Channel states |
| `polarity` | bool | Polarity invert |
| `record_enabled`, `input_monitor` | bool | **Model fields only** — no capture exists (§7) |
| `output_bus_id` | string | Routing target |
| `clips` | array | See below |
| `effects` | array | Ordered insert chain |
| `automation` | array | Automation lanes |

**Hard limit:** `kMaxTracks = 64`, shared with the C ABI as `DWH_MAX_TRACKS`.
Exceeding it is rejected, never silently truncated.

### 4.1 `clips`

| Field | Type | Meaning |
|---|---|---|
| `id` | string | `clip_…` |
| `asset_id` | string | Must reference an existing asset |
| `name` | string | Display name |
| `start` | int64 | Timeline position, frames |
| `offset` | int64 | Read offset into the source |
| `duration` | int64 | Visible length, frames |
| `source_frames` | int64 | Available source length |
| `gain_db` | float | Clip gain |
| `fade_in` / `fade_out` | float | Fade lengths, **clamped to ≤ duration** |
| `muted` | bool | Clip mute |

### 4.2 `effects`

Each has `id`, `type`, `order`, `enabled`, and `params[]` of
`{parameter_id, value}`. `param_defs` carries `id`, `label`, `default`, `min`,
`max`, `unit` so a UI can build a control without hardcoding ranges.

Built-in types: parametric EQ, compressor, limiter, gate, de-esser, reverb,
delay, high-pass, low-pass, gain. **All ten process real audio**
(`engine/src/render/mixer.cpp`); none is a placeholder.

### 4.3 `automation`

Each lane has `parameter_id`, `target`, `curve` (`linear`, `exponential`,
`hold`, `s_curve`), and `points[]` of `{t, v}`.

**P0 invariant:** automation must survive load, save and unrelated edits even
while the editing UI is incomplete (Product Spec §5.6).

## 5. `buses`

`id`, `name`, `is_master`, `gain_db`, `pan`, `mute`, `solo`, `output_bus_id`,
`effects[]`. Exactly one bus carries `bus_master: true`.

## 6. Edit grammar

Every mutation is **one JSON operation** with an `"op"` field. This exists so the
engine can validate, apply atomically, and record exactly one undo state.

```json
{ "op": "move_clip", "clip_id": "clip_123", "track_id": "trk_456", "start": 96000 }
```

**Atomicity guarantee:** `apply_edit` copies the document, applies to the copy,
runs `sanitize_document`, and only then commits. A rejected operation returns
non-zero and leaves the original document **byte-identical**. The UI therefore
never has to roll back a partial edit.

Error codes: `-1` missing/invalid `op`, `-5` JSON not a parseable object, other
negative values for specific rejections. The error string is always populated.

### 6.1 The 23 dispatched operations

| # | `op` | Purpose |
|---|---|---|
| 1 | `add_track` | New track |
| 2 | `remove_track` | Delete track |
| 3 | `update_track` | Any track field |
| 4 | `move_track` | Reorder |
| 5 | `add_clip` | Place clip |
| 6 | `move_clip` | Move (may change track) |
| 7 | `trim_clip` | Trim edge, clamps fades |
| 8 | `slip_clip` | Shift source offset |
| 9 | `split_clip` | Split at frame |
| 10 | `update_clip` | Gain, fades, mute, name |
| 11 | `remove_clip` | Delete clip |
| 12 | `add_asset` | Register media |
| 13 | `relink_asset` | Point asset at a new file |
| 14 | `remove_asset` | Delete asset (refused while clips use it) |
| 15 | `add_effect` | Insert effect |
| 16 | `update_effect` | Change params/enabled |
| 17 | `remove_effect` | Delete effect |
| 18 | `move_effect` | Reorder insert chain |
| 19 | `set_automation` | Replace lane points/curve |
| 20 | `update_settings` | Project settings |
| 21 | `rename_project` | Project name (refuses empty) |
| 22 | `add_bus` | New bus |
| 23 | `remove_bus` | Delete bus |

## 7. Known defects and gaps (documented, not hidden)

| # | Finding | Evidence | Impact |
|---|---|---|---|
| **D1** | **`edit_op_count()` returns 24, but 23 operations are dispatched.** | `edits.cpp:522` returns `24`; the dispatch chain in `apply_edit` contains 23 `name == "…"` branches; 23 `op_*` functions are defined. No orphaned or declared-but-unwired function exists. | The count is wrong by one. The test `edit_op_count_matches_documentation` asserts `24`, so **the test enshrines the wrong number** and passes. Not exposed through the C ABI, so no external contract is broken — but any doc or UI generated from this count would be wrong. |
| **D2** | `record_enabled` / `input_monitor` are serialised but no capture subsystem exists. | No `AudioRecord` anywhere in `app/android/`. | Deferred per Product Spec §5.7; must not be advertised. |
| **D3** | `loudness_target_lufs` / `true_peak_target_db` are targets. | No LUFS measurement in the engine. | Must never be displayed as achieved values. |
| **D4** | No schema-v1→v2 migration function exists in the current source. | `format_version` is written, never branched on. | A v1 file's behaviour is undefined. Migration is a Product Spec §5.1 P0 obligation and remains open. |
| **D5** | **Project saves are not atomic.** | `session_controller.dart:690,701` use `File.writeAsString` directly; no temp file, no rename. | An interrupted save can truncate a good project. Release Requirements §5.2 requires atomic writes. `R-SEC-04`. |

**D1 will be fixed** by making the count derive from the dispatch table rather
than being a literal, so it cannot drift again. Until then, this document records
23 as the true count and 24 as a known-wrong value.

## 8. Compatibility policy

1. Bump `format_version` for any change that a reader could not ignore safely.
2. Additive fields do not bump the version; older readers must preserve them.
3. A newer build must migrate an older file **non-destructively** and keep a
   backup before writing.
4. Never delete a field that still carries user intent; deprecate and ignore.
5. Corrupt or unparseable files must fail with a clear message, never silently
   open as an empty project.

## 9. Storage layout

Actual paths, taken from the source (not aspirational):

```
<application documents>/
├── dhwoni_autosave.dhwproject    # rolling autosave (session_controller.dart:186)
└── <project>.dhwproject          # explicit saves (session_controller.dart:690)

<application files>/
└── media/inbox/                  # managed asset copies (FileImportPlugin.kt:145)
    └── .incoming_<ms>_<name>     # staging name during import
```

**Correction to an earlier assumption:** project files are written with a plain
`File.writeAsString` (`session_controller.dart:690` and `:701`). There is **no**
temp-file-plus-rename step, so **project saves are not atomic today**.

This is a genuine gap against Release Requirements §5.2 ("use atomic writes for
projects and exports"), not an unverified one. An interrupted write can therefore
truncate a good project. Recorded as `R-SEC-04` = **FAIL** (previously listed as
`NOT RUN`; inspecting the write path shows the control is absent, not merely
untested).

The import path *does* stage to `.incoming_*` before moving into place, which is
closer to the required behaviour, and is why a failed import does not leave a
half-written asset in the library.
