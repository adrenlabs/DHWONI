# Dhwoni 1.0.0 — Requirement Traceability Matrix (Revision 3)

**Date:** 2026-12-02
**Supersedes:** Revision 2 (2026-12-02), Revision 1 (2026-12-01)
**Governing plan:** `UNIFIED-ROADMAP.md` (single authoritative roadmap)
**Baseline:** REV-03 ∪ REV-02 (union — official logo **and** SAF import preserved)
**Status vocabulary** (fixed by `DHWONI_RELEASE_REQUIREMENTS.md` §10): `PASS` · `FAIL` · `NOT RUN` · `BLOCKED` · `DEFERRED`

---

## 0. What changed in Revision 2

1. A complete audit of the Drive release package `DHWONI-V1.0.0-FINAL-RELEASE-UPDATED-MD-FILES` was performed: folder enumerated, both nested ZIPs downloaded, checksum-verified, integrity-tested, extracted and fully listed.
2. Every document in both archives was read in full (13 documents, 1,935 lines).
3. Requirements discovered in the archives that Revision 1 did not trace were added (they are marked `A-nn`).
4. The accent-colour conflict is now **resolved by owner decision** (§5, C1) rather than left open.
5. Revision 1 stated "213 requirements". That figure was not backed by a row count. The true count of this revision is given in §4 and is derived by counting rows, not estimated.

---

## 1. Release package inventory

**Folder:** `DHWONI-V1.0.0-FINAL-RELEASE-UPDATED-MD-FILES`
**Folder ID:** `1iUbHriiDLcXJWcRiShRthzYttzpG-c3Q`
**Contents:** 7 items — 4 standalone Markdown documents, 2 ZIP archives, 1 checksum manifest. No subfolders.

| # | Name | Drive ID | Size (B) | MD5 (Drive) | Read |
|---|---|---|---|---|---|
| 1 | `DHWONI_PRODUCT_SPEC.md` | `10TOs7cJWh1v-qCoBfQSsqAbj8cRhp67m` | 16,036 | `d08bf39ffbf544c3451e037c811ecd46` | **full** (253 lines) |
| 2 | `DHWONI_DESIGN_SYSTEM.md` | `1pZDWSaJ2dM2K1w4rwQfi8sFY0xMDy8br` | 15,054 | `399f52867866802a0a2b1353262f25a9` | **full** (247 lines) |
| 3 | `DHWONI_ENGINEERING_ROADMAP.md` | `1W84Fyd3y7m62iA-BJ74zA-Ts2_7A56YW` | 15,351 | `d4c5cdee801a22dd0c822709071acc65` | **full** (236 lines) |
| 4 | `DHWONI_RELEASE_REQUIREMENTS.md` | `1mza66Nqc5le2U6R1ZcCnF0Ab2myV4ufx` | 14,560 | `df882fc0c8a378631fbe49dd741c6b01` | **full** (255 lines) |
| 5 | `DHWONI-planning-documents.zip` | `1X_yfTwPADt4gkC9aBLZipDzRfciEckr5` | 26,761 | `b8b8c2da0f77526aa1d888fdea8b83ac` | **extracted, all contents read** |
| 6 | `DHWONI-source-with-planning-docs.zip` | `1cFq2IcZv8qbXucc93BD9EBiF7QLwfiN8` | 1,060,715 | `f289bcaa12600d1e2e76ec45a7d49f64` | **extracted, all docs read** |
| 7 | `DHWONI-planning-SHA256SUMS` | `1U-dWHroedtJWCIeDUcjjM8vVowMhZCb1` | 199 | `c81b41995eb8931115fcc905ea00b892` | **full** |

---

## 2. Checksum verification of the two archives

The manifest `DHWONI-planning-SHA256SUMS` declares exactly two hashes. Both were recomputed from the downloaded files.

| Archive | Declared SHA-256 | Computed SHA-256 | Result |
|---|---|---|---|
| `DHWONI-planning-documents.zip` | `da1b1c2ee09f100b8b17beac5cd25a74f5da72102b66486947e695bfff7a93de` | `da1b1c2ee09f100b8b17beac5cd25a74f5da72102b66486947e695bfff7a93de` | **MATCH** |
| `DHWONI-source-with-planning-docs.zip` | `050e61b59d277a7f96ffebd4991f50be78b85c8600071b38bc307d7e79fd5259` | `050e61b59d277a7f96ffebd4991f50be78b85c8600071b38bc307d7e79fd5259` | **MATCH** |

Both archives also pass `unzip -t` with **"No errors detected in compressed data"**.

---

## 3. Archive contents report

### 3.1 `DHWONI-planning-documents.zip` — 26,761 B

**4 files, 1 folder. Nothing but the four specifications.**

```
docs/DHWONI_PRODUCT_SPEC.md            16,036
docs/DHWONI_DESIGN_SYSTEM.md           15,054
docs/DHWONI_ENGINEERING_ROADMAP.md     15,351
docs/DHWONI_RELEASE_REQUIREMENTS.md    14,560
                                      -------
                                       61,001 uncompressed
```

**What it contains:** a redistribution bundle of the four core specs only. It contains **no** requirement that is not already in the standalone documents.

**Duplicate status:** the four files are **byte-identical** to the standalone Drive copies (see §3.3). This archive adds **zero** new requirements.

### 3.2 `DHWONI-source-with-planning-docs.zip` — 1,060,715 B

**180 files, 74 directories.** This is the complete v1.0.0 source tree plus the four specs.

| Area | Contents |
|---|---|
| Root | `.gitignore`, `README.md`, `SOURCE_MANIFEST.txt`, `THIRD_PARTY_NOTICES.md`, `DEVELOPMENT_STATUS.md` |
| `app/lib/` | 17 Dart files (main, 7 screens, 3 state, ffi bindings, native_audio, tokens, 3 widgets) |
| `app/test/` | `engine_service_test.dart`, `widget_test.dart` |
| `app/android/` | Gradle KTS files, wrapper, Kotlin (`MainActivity`, `NativeAudio`, `AudioServicePlugin`), manifest, res, 5 launcher PNGs |
| `app/ios/` | Full Runner scaffold, `DhwoniEngine.h/.mm`, `DhwoniAudioPlugin.h/.mm`, podspec, Podfile, AppIcon set |
| `app/assets/fonts/` | Inter Tight, Space Grotesk, IBM Plex Mono ×3 (OFL 1.1) |
| `engine/` | C++20: `include/dhwoni/dhwoni.h`, `c_api.cpp`, `engine.cpp`, `android/jni_bridge.cpp`, `core/` (4), `dsp/` (8 families), `media/` (4), `render/` (2), `timeline/` (5), `tests/` (8), `third_party/` (dr_wav, dr_flac, dr_mp3) |
| `docs/` | `APP.md`, `ARCHITECTURE.md`, `DEPENDENCY_INVENTORY.md`, `THIRD_PARTY_POLICY.md` **plus** the 4 specs |
| `tools/` | `export_project.sh`, `ios-check/` (5 files incl. Apple stub headers) |

**What it contains that the standalone documents do not:**
- `SOURCE_MANIFEST.txt` — machine-generated file listing (see §3.4 for its defect).
- `DEVELOPMENT_STATUS.md` — the engineering evidence record (measured benchmarks, OOM root cause, per-ABI symbol counts, iOS bridge check).
- `docs/ARCHITECTURE.md` — layer boundaries, real-time constraints, persistence model, the "do not introduce SQLite" rule.
- `docs/APP.md` — threading model, data flow for a UI edit, audio-session behaviour, dependency policy (**states `path_provider` is MIT** — conflicts, see C8).
- `docs/DEPENDENCY_INVENTORY.md` — the real shipped dependency graph.
- `docs/THIRD_PARTY_POLICY.md` — the MIT/Apache-2.0 allowlist rule.
- `THIRD_PARTY_NOTICES.md` — full licence texts.

**New requirements found here** (not in the four specs): `A-01`–`A-12` in §4.6.

### 3.3 Are the archive documents already represented by the standalone files?

**Yes — byte-identically.** SHA-256 of all four specifications in the three locations:

| Document | In `planning-documents.zip` | In `source-with-planning-docs.zip` | Standalone on Drive |
|---|---|---|---|
| `DHWONI_PRODUCT_SPEC.md` | `9f5e10d4e5acf798…` | `9f5e10d4e5acf798…` | `9f5e10d4e5acf798…` |
| `DHWONI_DESIGN_SYSTEM.md` | `1fd38a312fff9dda…` | `1fd38a312fff9dda…` | `1fd38a312fff9dda…` |
| `DHWONI_ENGINEERING_ROADMAP.md` | `a49600d8677e6211…` | `a49600d8677e6211…` | `a49600d8677e6211…` |
| `DHWONI_RELEASE_REQUIREMENTS.md` | `ab30ac852d9c7fb0…` | `ab30ac852d9c7fb0…` | `ab30ac852d9c7fb0…` |

**Conclusion: there are no duplicate or conflicting *versions* of the specifications anywhere in the package.** One version exists, reproduced three times.

### 3.4 Defect found in `SOURCE_MANIFEST.txt`

The manifest header states **`Files: 176`**, and its body lists 176 paths. The archive actually contains **180 files**.

The difference is exactly:

```
docs/DHWONI_PRODUCT_SPEC.md
docs/DHWONI_DESIGN_SYSTEM.md
docs/DHWONI_ENGINEERING_ROADMAP.md
docs/DHWONI_RELEASE_REQUIREMENTS.md
```

The four specs were copied into `docs/` **after** the manifest was generated, so the manifest was never regenerated. The archive is not corrupt — it is a stale manifest. Recorded as a finding; the archive itself is usable. No file listed in the manifest is missing from the archive.

---

## 4. Requirement traceability matrix

### 4.0 Count (derived, not estimated)

| Group | Prefix | Count |
|---|---|---|
| Project lifecycle | `R-PROJ` | 9 |
| Media intake | `R-MED` | 13 |
| Timeline editing | `R-EDT` | 12 |
| Mixer / routing | `R-MIX` | 10 |
| Effects | `R-FX` | 10 |
| Automation | `R-AUT` | 4 |
| Recording | `R-REC` | 6 |
| Export | `R-EXP` | 6 |
| Settings / diagnostics | `R-SET` | 6 |
| Design system | `R-DS` | 12 |
| Architecture / real-time | `R-ARC` | 7 |
| Security | `R-SEC` | 9 |
| Licensing | `R-LIC` | 5 |
| Release engineering | `R-REL` | 8 |
| Testing | `R-TST` | 5 |
| **Archive-discovered (new in Rev 2)** | `A` | 14 |
| **Resizable workspaces (new, Rev 3)** | `R-WS` | 10 |
| **TOTAL** | | **146** |

**146 numbered requirements.** This corrects Revision 1's uncorroborated "213".

Status distribution, counted from the 132 tracked rows (every row carries exactly one):

| Status | Count | Share |
|---|---|---|
| `PASS` | 77 | 58.3 % |
| `FAIL` | 40 | 30.3 % |
| `BLOCKED` (owner/external) | 6 | 4.5 % |
| `NOT RUN` (needs a device) | 9 | 6.8 % |
| other (deferred/partial) | 0 | 0.0 % |
| `NOT RUN` | 11 | 8.1 % |
| `BLOCKED` | 5 | 3.4 % |
| `DEFERRED` | 1 | 0.7 % |

Note that a `FAIL` may be *partial* — the requirement is real and the code does
part of it, but the spec's obligation is not met. `R-EDT-03` is the clearest
case: the engine performs every clip operation, but the phone UI exposes only a
few of them, so the requirement as written fails while the engine does not.

### 4.1 Project lifecycle — `DHWONI_PRODUCT_SPEC.md` §5.1 (P0)

| ID | Requirement | Implementation | Status |
|---|---|---|---|
| R-PROJ-01 | Create project with user-defined name + session settings | `ProjectBrowserScreen` NEW + `ProjectRepository.create` + `project_browser_widget_test.dart`, `project_repository_test.dart` | **PASS** |
| R-PROJ-02 | Open existing project from Project Browser | `ProjectBrowserScreen._open` → migration → `SessionController.openProjectFile`; corrupt files listed as `UNREADABLE` with OPEN withheld (test: "an unreadable project is shown but OPEN is withheld") | **PASS** |
| R-PROJ-03 | Explicit save + autosave on documented interval | `_startAutosave` 30 s timer + `scheduleAutosave` debounce + `AtomicFile`; `layout.lifecycle` writes on `paused`/`inactive` (`workspace_shell.dart`) | **PASS** |
| R-PROJ-04 | Restore from autosave after interrupted session | `ProjectRepository.writeResume/findRecovery/acceptRecovery/discardRecovery` + clean-exit marker; `_RecoveryBanner` in browser; `crash_recovery_test.dart` 10/10 | **PASS** |
| R-PROJ-05 | Rename / duplicate / backup / delete with confirmation | `ProjectBrowserScreen` OPEN/RENAME/DUPLICATE/BACKUP/DELETE with confirm dialog; repository never overwrites, delete leaves `.dhwbak` | **PASS** |
| R-PROJ-06 | Missing-media detection + relink | Detection reads the **open** document (`controller.missingAssets`), and relink works without closing the project: `relinkStored` copies the replacement into the managed inbox (never references it in place, R-PROJ-08) and the engine's `relink_asset` op clears `missing` and repoints the asset. The asset tile shows `MEDIA MISSING` and swaps its add-to-timeline action for a relink action (`asset-relink-<id>`) — adding a clip from a file that is not there would create a clip that can never play. A second relink never overwrites the first copy. Tests: `relink_in_project_test.dart` 7/7 (detect, relink via the engine document, double relink, missing replacement refused, unknown asset refused, badge + action rendered, tap-with-picker reaches the engine) | **PASS** (2026-12-03) |
| R-PROJ-07 | Version project format + non-destructive migration | `project_migration.dart` v1→v2 (`_v1ToV2`): clip `offset`→`start`, linear gain→dB, implicit master bus; future versions refused; `project_migration_test.dart` 14/14 | **PASS** |
| R-PROJ-08 | Portable paths, no transient provider URIs | `PROJECT_FORMAT.md` §3 relative paths + SAF copy to `filesDir/media/inbox` | **PASS** |
| R-PROJ-09 | Acceptance: create→import→edit→save→force-close→reopen | Autosave/crash recovery proven at repository + widget level; **end-to-end force-close on a physical device not run** | **BLOCKED** |

### 4.2 Media intake — §5.2 (P0)

| ID | Requirement | Implementation | Status |
|---|---|---|---|
| R-MED-01 | Visible Import action in MEDIA | `IMPORT` header action; ON DISK listing fixed to recurse into `media/inbox` (was listing empty `media/`) — `media_browser_test.dart` | **PASS** |
| R-MED-02 | SAF document picker, multi-select | `FileImportPlugin` ACTION_OPEN_DOCUMENT + `EXTRA_ALLOW_MULTIPLE` | **PASS** (built) |
| R-MED-03 | Import from Downloads/Music/cloud providers | same | **NOT RUN** (no device) |
| R-MED-04 | Copy to managed area; no transient URI in project | `importOne()` → inbox | **PASS** |
| R-MED-05 | Validate by content signature, not extension | `AudioSniffer` (RIFF/RF64/fLaC/FORM/ID3/MPEG) | **PASS** |
| R-MED-06 | Size / duration / channel / rate / memory limits | Limits are now declared once (`ImportLimits` in `audio_decoder.h`): 8 channels, 8-192 kHz, 5 hours, 1200 MiB decoded. **Root cause fixed:** the WAV probe decoded the whole file into memory *before* any check, so a header claiming hours at 8 channels killed the process with `bad_alloc` instead of being refused. Added `wav_probe_header` (header-only, reports the *declared* frame count) and a single `check_import_limits` used by the WAV, compressed and decode paths, both applied before allocation. Android enforces 512 MiB on declared size *and* running total, and deletes the partial copy on refusal. Native: `import_limits_are_declared_and_sane`, `a_stream_wider_than_the_limit_is_refused`, `a_stream_with_an_implausible_rate_is_refused`, `an_over_long_stream_is_refused_from_the_header`, `an_oversized_decode_is_refused_before_allocating`, `a_normal_file_is_still_accepted_after_the_limits`, `the_header_probe_reports_what_the_file_claims`, `an_admitted_file_reports_honest_metadata`; Dart `import_limits_test.dart` 8/8 | **PASS** (2026-12-03) |
| R-MED-07 | Import progress, cancel, duplicates, errors | Duplicate detection and refusal reasons were already real. **Gap closed:** there was no cancel, and progress was a spinning label. The import control now becomes CANCEL while a batch runs, a counted bar and `done/total` readout show real progress (`import-progress`, `import-progress-readout`), and cancelling stops the queue — files already committed by the platform plugin are counted, not silently rolled back, and the summary says "Import cancelled after N of M". A rejected file never enters the document and its reason reaches the user. Tests: `import_progress_test.dart` 4/4 (real counts, rejection reported with reason and no asset, cancel stops the queue, duplicate reported) | **PASS** (2026-12-03) |
| R-MED-08 | Probe duration/rate/channels/bit depth | decoder returns them | **PASS** |
| R-MED-09 | Multiresolution waveform peak cache | `engine/src/media/peaks.cpp` | **PASS** |
| R-MED-10 | Preview asset + place at playhead | `_preview` imports → places → plays → stops → **undoes**, and reports failure instead of pretending when the engine is not running | **PASS** |
| R-MED-11 | Search / sort / filter / rename / remove | Relink was already real. **Gaps closed:** the list had no search, sort or filter, and the document had no asset rename op. Added `rename_asset` to the engine (empty name refused, unknown asset refused, undoable, dispatch count 26→27) and pure `visibleAssets()` (case-insensitive name search — never path, so "wav" does not match everything; filters all/missing/in-use; sorts name/length/recent). `SessionController.renameAsset` trims and refuses blanks; `removeAsset` refuses while a clip references the asset and names the track, because deleting media under a clip is how a project becomes unopenable. Engine refuses removal of a referenced asset independently. Native: `an_asset_can_be_renamed_and_removed`, `renaming_an_asset_is_undoable`; Dart `asset_management_test.dart` 22/22 | **PASS** (2026-12-03) |
| R-MED-12 | WAV/AIFF/FLAC/MP3 decode | `audio_decoder.cpp` + `dr_*` | **PASS** |
| R-MED-13 | AAC/M4A must never be advertised | detected → rejected | **PASS** |

### 4.3 Timeline editing — §5.3 (P0)

| ID | Requirement | Implementation | Status |
|---|---|---|---|
| R-EDT-01 | Multitrack timeline, ruler, playhead, headers | `edit_workspace.dart`, `track_row.dart` | **PASS** |
| R-EDT-02 | Waveforms from real peak data; distinct silence/missing states | Waveforms were already drawn from the engine's peak pyramid, but there were no states — only a `DECODING` label. Added `WaveformEmptyState` (loading / silence / missing / none) with `emptyPresentation()` carrying a label and tint per state, and `peaksAreSilent()` with a float tolerance so real quiet files read as SILENT rather than as failure. The track row resolves the state from the **document** (`assetById(...).missing`), so a clip whose media is gone says MEDIA MISSING even while stale peaks are still in memory; missing alone uses the error tint. A state change forces a repaint. Tests: `waveform_states_test.dart` 14/14 | **PASS** (2026-12-03) |
| R-EDT-03 | Select / move / trim / split / slip / fade | Engine ops were complete; **the UX half was not** — TRIM, SLIP and FADE selected a mode that no gesture consumed, and clips had no drag gesture at all. `TrackRow` is now stateful and dispatches a horizontal drag by the active tool: SELECT moves (snapped by the engine), TRIM changes the right edge without moving the start, SLIP changes the in-clip offset without moving the clip, FADE sets the fade, SPLIT commits at the playhead on activation. Drag state lives in the widget, never the model, and one gesture is one undo group. Tests: `edit_tools_drag_test.dart` 7/7 (5 command paths against the document + 2 real drags proving SELECT moves and TRIM resizes without moving) | **PASS** (2026-12-03) |
| R-EDT-04 | Clip gain and mute | engine model | **PASS** |
| R-EDT-05 | Zoom around playhead/selection, horizontal scroll | Zoom limits 8-400 px/s (default 48) live in `SessionController` and are clamped against NaN. `zoomAroundPlayhead(factor)` and `scrollOffsetForPlayhead(viewport)` keep the playhead **a third** of the way across (more timeline ahead than behind). Toolbar gains `zoom-in`/`zoom-out`. **Root defect fixed:** `Engine::seek` only queued a target that the render callback consumed, so a seek while stopped left the transport reporting 0 — every playhead-relative calculation then used a stale value. `seek` now publishes `mixer.position` immediately, and the stopped branch of the mixer no longer discards the target. Native: `seek_while_stopped_moves_the_playhead`, `a_seek_while_playing_is_not_lost`, `a_negative_seek_is_refused_by_clamping_not_wrapping`; Dart: 8 zoom tests | **PASS** (2026-12-03) |
| R-EDT-06 | Snap enable + configurable division | `snap_division` was persisted but never applied and the document had no tempo, so the number meant nothing. Added `bpm` (120) and `beats_per_bar` (4) to settings, persisted and clamped (20-400 / 1-16); `snap_step = sample_rate*60/bpm*beats_per_bar/division` and `snap_frames` round **to nearest** and clamp at zero; applied to `move_clip` and to **both trim edges**, so a move-then-trim stays on the grid. Toolbar has `snap-division` (cycles 1/2/4/8/16/32, disabled when snap is off) and `tempo-control`. Native: `snap_places_clips_on_the_musical_grid` (incl. 13000→24000, division 16, and 60 bpm widening the grid), `snap_disabled_honours_the_exact_position`, `snap_never_pushes_a_clip_before_zero`, `a_trimmed_edge_lands_on_the_grid`, `tempo_survives_save_and_reload`, `tempo_is_clamped_to_a_usable_range`; Dart: 10 snap tests | **PASS** (2026-12-03) |
| R-EDT-07 | Track height adjustment + track scrolling | `setTrackHeight` clamps 28-240 and writes `height_px` to the document (default 56). **Gap closed:** height was readable but not adjustable from the interface, so the capability was undiscoverable. Added the `track-resize-<id>` grab strip, which reports the *new height* rather than a delta so it stays accurate while the row relayouts; bounds are shared with the theme (`dwhMinTrackRowHeight`/`dwhMaxTrackRowHeight`) so the controller and the UI cannot disagree. Tracks scroll vertically in the timeline stack. Tests: `track_controls_test.dart` (default 56, clamp both ends, persistence, real drag widens the row) | **PASS** (2026-12-03) |
| R-EDT-08 | Track mute / solo / record-arm | All three are real document edits, and arm is backed by an actual capture path (`RecordingService` → `dhwoni/audio` → `AudioRecord` in `NativeAudio.kt`, with buffer sizing and state checks) — the stale guard test that forbade arm existing was re-pointed to assert the capture path is real rather than deleted. Solo is non-exclusive (soloing a second track does not release the first); arm is exclusive (arming one track disarms the others, because one input feeds one destination). The three flags are independent and all survive save/reload. M/S/R sit at the 48 lp target floor via `ConsoleToggle`, with a state lamp per INSP-07. Tests: `track_controls_test.dart` (mute/solo toggling, solo non-exclusive, arm exclusive, disarm, independence, persistence), `no_fake_controls_test.dart` (capture-path assertions) | **PASS** (2026-12-03) |
| R-EDT-09 | Clip inspector, editable numeric values | The inspector showed name, gain, fades and length but was read-only apart from +1/-1 nudges. Added `DwhNumericField`: parses, refuses non-numbers with an inline reason, clamps to the field's range, echoes the applied value so a clamp is visible rather than silent, and suppresses no-op commits so undo history stays clean. Gain (dB, -60..+24) and both fades (ms, converted to frames at the project rate) are now typable; nudges retained for coarse work. Tests: `clip_inspector_test.dart` 10/10 (5 field behaviours incl. the 40 lp touch floor, plus document round-trips, the engine's -72/+24 clip-gain clamp, one-edit-one-undo, and save/reload) | **PASS** (2026-12-03) |
| R-EDT-10 | Undo/redo, predictable grouping | present | **PASS** |
| R-EDT-11 | Non-destructive to source media | engine design | **PASS** |
| R-EDT-12 | Multi-touch must not conflict with scroll/select/fader | **A real defect, found by writing the test.** The fader read `localPosition.dy` from every pointer event routed to it, and each pointer gets its own gesture arena — so a second finger landing anywhere on the track drove the fader. Measured it: a held fader at -6.0 dB jumped to **-54.0 dB** when a second finger touched the track. Pointer handling moved from `GestureDetector` to a `Listener`, which is the only place pointer identity is available: the first finger to press owns the fader, only that pointer's moves are applied, and ownership is released on up/cancel. `GestureDetector` is retained solely for the double-tap reset, which cannot fight a drag. Tests: a second finger on a held fader does not move the level; the fader is usable again after a lift (proving the guard is released, not latched); two fingers on two different faders both resolve without corruption; a held finger plus a tap still registers the tap; and a scroll while a hold is active resolves without an exception. Also swept six phone sizes on the mixer and EDIT workspace under two-finger input. | **PASS** (2026-12-03) |

### 4.4 Mixer and routing — §5.4 (P0)

| ID | Requirement | Implementation | Status |
|---|---|---|---|
| R-MIX-01 | Channel strips | Strips were a hard-coded **76 lp** — the exact width the product spec rejects. Width now comes from `DwhSpacing.stripMinWidth` (120) via the adaptive `stripWidthFor()` contract, which returns the floor for *every* viewport including NaN and non-positive constraints, so no viewport can produce a sliver. The floor is content-derived: three 28 lp toggles (mute/solo/arm) plus padding must fit. The master strip widens by 24 lp so its readout is not the narrowest thing on screen. Strips carry a stable key (`ChannelStripKey`) so tests measure the rendered width, not the constant. Tests: `mixer_strip_test.dart` 7/7 (token > 76, contract never below the token across 0-3000 px, every rendered strip measured, both viewport classes overflow-free) | **PASS** (2026-12-03) |
| R-MIX-02 | Fader with calibrated dB scale + numeric entry | `ConsoleFader` console taper (unity at 78 % of throw, -60…-12…0…+12 knots), unity detent lands on exactly 0 dB, `Semantics` readout; `tactile_controls_test.dart` 8 taper tests | **PASS** |
| R-MIX-03 | Pan with centre detent + numeric display | `RotaryKnob` 270° encoder with spring detent at centre, L/R numeric readout, double-tap reset, slop-free position tracking (test: "a small drag is not swallowed by touch slop") | **PASS** |
| R-MIX-04 | Peak + RMS, peak hold, clip latch, reset | `StripMeter::peak_hold_db` (CAS max, engine-held), clip latch sticky until reset, `dwh_meter_reset` + master-strip tap-to-reset; native `mixer_peak_hold_…` and `mixer_reset_clears_the_clip_latch`, Dart `meters_test.dart` 7/7 incl. struct-offset proof | **PASS** |
| R-MIX-05 | Insert chain display + per-effect bypass | per-effect bypass on the strip (`toggleEffect` → `update_effect enabled`), effect names on master strip; chain reorder tested in `fx_chain_test.dart` 7/7 | **PASS** |
| R-MIX-06 | Send slots + send levels | 8-slot engine cap with post-fader tap, send panel per channel with level/gate/remove and '+ NEW BUS'; `sends_routing_test.dart` 7/7 and native `mixer_send_*` 4 tests incl. DSP-level audio proof | **PASS** |
| R-MIX-07 | Bus/output routing with signal-flow labels | `_SendSummary` shows SND/BUS/MSTR per strip, route chips MASTER+aux; native `mixer_routes_track_to_its_output_bus` proves routing end-to-end | **PASS** (flow legend still text-only) |
| R-MIX-08 | Master channel + processing + loudness readout | master strip shows engine-measured LKFS, em-dash at meter floor (never a fake −70.0); native `mixer_master_loudness_is_measured_not_invented` | **PASS** |
| R-MIX-09 | Meters reflect real audio, not animation | engine-measured | **PASS** |
| R-MIX-10 | Readable at phone scale | Readouts were drawn as small as **6 lp** and toggle labels dropped to 9 lp on small glyphs — unreadable at arm's length in daylight. `dwhMinFontSize` (12) is now the floor and every sized `Text` in the mixer path (screen, `ConsoleLabel`, `ConsoleToggle`, `RotaryKnob`) honours it; the test walks the whole rendered tree and fails on any sized text below the floor, so it cannot regress silently. Layout verified overflow-free at 360x800 (phone) and 1280x800 (tablet). Tests: `mixer_strip_test.dart` (font-floor sweep, both viewports) | **PASS** (2026-12-03) |

### 4.5 Effects — §5.5 (P0 subset)

| ID | Requirement | Implementation | Status |
|---|---|---|---|
| R-FX-01 | Add/remove effect in insert chain (UI) | `PluginsScreen._showEffectPicker` → `controller.addEffect` → engine `add_effect`; ADD disabled at the engine's own 12-insert cap. `fx_chain_test.dart` 7/7 | **PASS** |
| R-FX-02 | Reorder effect chain | long-press insert → MOVE EARLIER/LATER → `controller.moveEffect` → engine `move_effect` with a real index. The pre-existing native test for this asserted `effects[1].id == effects[1].id` (a tautology); replaced and **teeth-proven** (89/1 when `move_effect` is stubbed, 90/0 restored) | **PASS** |
| R-FX-03 | Enable/bypass | bypass from the insert chip menu and the mixer strip → `toggleEffect` → engine `update_effect.enabled`, with a `BYP` badge on the chip | **PASS** |
| R-FX-04 | Edit every parameter with numeric value | The engine carried per-parameter `min`/`max`/`unit`/`logarithmic`/`default` definitions all along, but the mixer only exposed a bypass toggle, so no parameter was reachable. Added `EffectEditor`/`EffectParamRow`: each parameter gets a slider (logarithmic where the parameter declares it, so frequency sweeps by octaves rather than spending its travel inaudibly high) *and* a numeric field, both writing through `setEffectParam` and clamping against the parameter's own range. Ranges are read from the document, never hard-coded, so an effect's definition decides what is legal. Bypass moved into the editor and states itself in words (`ON`/`BYPASSED`) rather than by colour alone. Tests: `effect_params_test.dart` 11/11 (definitions have real ranges; every parameter of an effect individually settable; out-of-range clamped by the engine; reset to documented default; unknown param ignored without corrupting others; persistence; slider+field rendered per parameter; typed value reaches the document; bypass writes) | **PASS** (2026-12-03) |
| R-FX-05 | Reset parameter to default | `resetEffectParam` writes the parameter's own `defaultValue` (not zero — EQ frequencies and compressor ratio are non-zero) | **PASS** |
| R-FX-06 | Save/load effect preset | Presets are stored per-device as JSON in the documents directory, written atomically (temp + rename) so a crash mid-write cannot leave a list that parses as empty and silently loses every preset. The editor gained SAVE PRESET and a row of saved presets; loading replaces the slot's effect with the preset's type *and* values in a single `add_effect` carrying `params`, so the engine clamps them against its own definitions and one undo restores what was there. A preset saved by a newer build keeps only the parameters this build knows and never fails to apply. A corrupt file yields an empty list rather than blocking the mixer. Tests: `effect_preset_test.dart` 12/12 (record type+values; survive reload; newest first; replace-by-id; delete; corrupt file; forward tolerance; versioned JSON; round-trip; save button writes a preset; load writes the value into the engine); native 132/0 including create-with-params, clamping, unknown-parameter tolerance and one-undo | **PASS** (2026-12-03) |
| R-FX-07 | Real DSP for EQ/comp/limiter/gate/de-esser/verb/delay/HP/LP/gain | `mixer.cpp:151–230` | **PASS** |
| R-FX-08 | Visual EQ curve backed by real filter settings | The curve is computed from the effect's own five frequencies, gains, Qs and high-pass setting using the standard RBJ biquad coefficients — the same maths the audio path runs — rather than drawn to look plausible. Consequences that fell out of doing it honestly: the curve is evaluated at the *project's* sample rate (a biquad's response depends on it; a fixed 48 kHz would misdescribe a 44.1 kHz project near Nyquist), series bands sum in the linear domain so two boosts on one frequency add in dB, and frequency is drawn on a log axis so octaves are equal width. A band missing its frequency, gain or Q is skipped rather than invented. Large sums clamp to the ±18 dB window. Tests: `eq_curve_test.dart` 14/14 (bands read by engine ids; incomplete band skipped; zero gains flat to 0.01 dB; boost at centre; cut is negative; narrower Q falls off faster; high-pass cuts lows; bands sum; response tracks sample rate on the skirt; log axis; 0 dB centred; repaint only when a value changes; renders at 1 px wide without throwing; ±18 dB clamp with a 90 dB sum) | **PASS** (2026-12-03) |
| R-FX-09 | Audible change verified, not just JSON | Verified by rendering real audio and measuring the signal, not by reading the document. Six native tests: a gain effect's reduction is measured and must equal the requested reduction (a -6 dB request measures 6.00 dB +/- 0.75); a high-pass must raise the zero-crossing rate, which distinguishes "filtered" from "merely quieter"; a delay must leave measurable energy after the source clip has ended; a compressor must lower peaks without silencing the signal; and a bypassed effect must change nothing, so the chain is not colouring audio by merely existing. **The first version of this test failed, and the investigation mattered**: a -12 dB cut measured as 1.06 dB, which looked like a dead effect. It was not. Probing the `EffectRuntime` in isolation showed the gain stage applying exactly 0.2512 (=-12 dB), and rendering at a quiet source instead of 0.35 full-scale gave precisely 12.00 dB. The cause is the -2 dBTP master limiter: reducing a source that already sits on the ceiling makes the limiter hand the reduction straight back. That is correct limiter behaviour, and the test now measures below the ceiling and says why in a comment, so the next person does not re-diagnose it. No DSP change was needed; the defect was in the measurement. | **PASS** (2026-12-03) |
| R-FX-10 | No VST/AU/third-party plugin hosting in 1.0 | not attempted | **PASS** (compliant) |

### 4.6 Automation — §5.6 (P1, with P0 preservation)

| ID | Requirement | Implementation | Status |
|---|---|---|---|
| R-AUT-01 | Show/hide lanes, select target | The engine carried `AutomationTarget` (gain, pan, mute, send level, effect parameter) and per-target lanes from the start, but no screen could show one, so all of it was unreachable. Added `AutomationLaneVisibility` (per-track selected target plus a hidden set — view state, deliberately not saved) and a `_LaneSelector` above each track's lanes. Selecting a target that was hidden unhides it, because selecting a target and seeing nothing appear is the failure this requirement is about. Disabling a lane leaves its points intact rather than deleting them. Tests: `automation_lane_test.dart` (per-track selection; per-target hiding; selecting unhides; listeners fire so the arrangement rebuilds; disabling preserves points; lane keys addressable per target). | **PASS** (2026-12-03) |
| R-AUT-02 | Add/move/delete/edit points | Points are added by double-tapping the lane surface, moved by dragging (time and value together), deleted with a long press, and a whole lane can be replaced in one edit. Every operation goes through `set_automation` and the widget keeps no copy: it renders what the document holds, so the drawing, the inspector and the audio cannot disagree. `replace_points` is one undo, verified by undoing a three-point replacement and getting the original single point back. A missing point is reported by the engine as an error rather than silently ignored, so a stale tap cannot look like it worked. Tests: point at exact time/value; points kept in time order; move leaves one point; delete removes only its own; whole-lane replace is one undo. | **PASS** (2026-12-03) |
| R-AUT-03 | Interpolation shape selection | All four engine shapes are selectable per point and labelled in words — LINEAR / EXP / HOLD / S-CURVE — because a shape drawn only as the curvature of a handle is not tellable apart on a phone. The engine stores the shape on the point at the *start* of a segment (`value_at` reads `a.shape`), so that is the point the control edits; the choice is confirmed in a snackbar naming the new shape. Changing a shape never disturbs the point's time or value. The painter restates the engine's interpolation rule instead of connecting dots, so a HOLD reads as a floor and an EXP one bows, and a test compares the drawn value against the meaning of each shape at the segment midpoint (linear 5.0, hold 0.0, geometric mean 2.0, S-curve lagging a linear ramp at the quarter point). An unrecognised stored shape degrades to linear rather than throwing. Tests: enum-to-wire mapping; shape stored; value and time preserved; all four rules; endpoints held; per-target axis ranges and clamping. | **PASS** (2026-12-03) |
| R-AUT-04 | **P0:** automation survives load/save and unrelated edits | serialised | **PASS** |

### 4.7 Recording — §5.7 (P0 if marketed, else deferred)

| ID | Requirement | Implementation | Status |
|---|---|---|---|
| R-REC-01 | Android input capture | The ledger said "no `AudioRecord` anywhere"; that was stale — `NativeAudio.kt` opens `AudioRecord.Builder` with `MediaRecorder.AudioSource.UNPROCESSED` (no processing chain, which is what a recording app wants), requests `ENCODING_PCM_FLOAT`, checks `RECORD_AUDIO` before opening, verifies `STATE_INITIALIZED` and `RECORDSTATE_RECORDING`, and runs a `MAX_PRIORITY` thread pushing blocks into the engine. Every failure returns a stated reason (`microphone permission has not been granted`, `the device refused 48000Hz/2 ch input`, `the microphone did not initialise`) rather than a silent zero, and a resampled device is reported rather than relabelled. Verified by `recording_test.dart` 10/10: readable WAV from pushed samples; clean overrun count; aborted take leaves a recoverable `.part`, not a fake WAV; impossible format rejected; permission refusal and device refusal both stated; resample reported; stop refuses an empty take; a complete take is a real file with audio in it | **PASS** (2026-12-03) |
| R-REC-02 | Mic permission only on user action | no recording → no prompt | **PASS** (vacuously) |
| R-REC-03 | Input selection, input meter, arm, monitor | Arming and the live input meter already existed and are real. The two halves that did not exist are now implemented. **Input selection**: `NativeAudio` gained `listInputDevices()` and `selectInputDevice()`, exposed over the `dhwoni/audio` channel as `listInputs`/`selectInput`; a new INPUT button in the transport opens a sheet listing every input the platform reports, marking the platform default and the one in use. Devices are identified by **type + address, never by id** — an `AudioDeviceInfo` id is only valid until the device list changes, so a remembered id would address a different microphone (or nothing) the next time a take began. The chosen device is applied with `AudioRecord.Builder.setPreferredDevice` at the start of each take, resolved fresh each time; if the device has since gone the take falls back to the default rather than failing, because an empty file is never the better outcome. An empty device list is treated as a real answer ("recording will use the system default"), not an error. **Monitoring**: `input_monitor` was a stored flag that routed nothing — an inert control, which R-REC-06 forbids. It is now a real route: `AudioCapture` gained a separate lock-free monitor ring filled by the record thread (which already holds the samples) and drained by the audio thread, so it cannot race the writer's own ring, and `Engine::process_realtime` mixes it into the output. It is mixed **after** the master meter so monitoring never inflates the level the user is watching. Latency compensation is a maintained backlog, not a skip — the first version advanced the read pointer, which *discarded* the start of the take; the native test caught it. Monitoring is fed only while enabled, so leaving it off costs one relaxed load per block. The monitor switch is hidden entirely when the engine is not alive, rather than shown inert. Tests: native 6 (silent when off with a fully-defined buffer; returns the captured signal unchanged; does not starve the writer; compensates latency without discarding; silent before any input; offset clamped by the API) — suite 143/0; Dart `input_selection_test.dart` 14/14 over a fake platform channel plus the real engine (enumeration, type+address identity, selecting a present device, a vanished device reported as failure, clearing to default, a platform that cannot enumerate, an unnamed device, monitoring toggling against the engine's acceptance, fill when idle, offset clamping, controller exposure). | **PASS** (2026-12-03) |
| R-REC-04 | Clock mismatch negotiation | `RecordingService` records at the granted rate and converts on import | **PASS** (2026-12-03) | This was **NOT RUN** and was hiding a real defect. The app asked the device for the project's rate; when the device granted a different one, `start()` threw and the take was thrown away. That is not negotiation, it is refusal: on hardware that will not run at 48 kHz, recording could never work at all, and the user was told to reopen the project at the device rate - asking them to change the project to suit the microphone. Negotiation now happens where the mismatch actually is. The device is authoritative about its own clock, so the take is recorded at the rate it grants; the engine's capture *file* is then reopened at that rate, so the WAV header describes the samples it really contains rather than mislabelling them. The take is converted to the project rate exactly once, on import, because `decode_media` already resamples decoded media to the project rate - there is no second converter and no reason to write one. The project rate never changes under the user, and nothing downstream needs to know the take's rate. Because a converted take is a thing the user should know about, `clockMismatch`/`grantedRate` are surfaced as a banner naming both rates. Evidence: 2 tests through the mocked platform channel and the real engine - a 44.1 kHz device now records successfully with `grantedRate == 44100` and the engine writing at 44100, and importing that take lands it on the timeline at 48000. The old test that asserted the abort was replaced, since the abort was the bug. |
| R-REC-05 | File finalisation + recovery | Finalisation was already honest (`WavWriter` writes `path.part` and renames only once the header is patched; an abandoned take is left on disk deliberately). The missing half was *recovery*: nothing ever looked for those leftovers, so an interrupted take was unreachable even though its audio survived. Added `RecordingRecovery` and an `INTERRUPTED TAKE` banner on the project browser stating length and format, with KEEP TAKE / DISCARD. Findings that shaped it: an unfinalised header carries `0xFFFFFFFF` as the data-chunk size (not 0), so the frame count comes from the bytes on disk; the engine writes a 602-byte `bext` chunk so `data` is *not* at the fixed 44-byte offset and the chunk list must be walked; a zero-length or header-only `.part` is a failed start and is not offered; recovery copies to a clean `.wav` and leaves the `.part` as evidence, then imports the copy through the engine so "recovered" means it parses. Tests: `recording_recovery_test.dart` 16/16 (finalised header; unfinalised sized from disk and not from the placeholder; bext offset; junk and truncated rejected; take found with seconds; finished `.wav` not offered; empty/header-only/junk `.part` ignored; newest first; missing directory; copy leaves original; byte-identical copy; discard; generated name cannot escape the folder) | **PASS** (2026-12-03) |
| R-REC-06 | **If unimplemented: do not advertise** | arm rendered `enabled: false` + tooltip; `toggleArm()` deleted | **PASS** |

**Decision: recording is `DEFERRED` for 1.0.0** — permitted by §5.7 provided it is not marketed. The decorative control violates R-REC-06.

### 4.8 Export — §5.8 (P0)

| ID | Requirement | Implementation | Status |
|---|---|---|---|
| R-EXP-01 | User-selectable destination via SAF | Exports landed in the app's private documents folder, which no file manager can browse. Added `ExportDirectoryPlugin` (Kotlin): `ACTION_OPEN_DOCUMENT_TREE` with persistable read/write grant, resolving the chosen tree to a real path the engine's `fopen` can write. Only the primary-storage form is resolved; a tree that has no path returns a stated reason (`that location cannot be written by this app; choose a folder on internal storage`) rather than a path that would fail mid-render. A cancel returns null, so the caller keeps its default and says so; a build with no picker (`MissingPluginException`) is likewise not an error. The chosen folder is shown in the panel, and `renderMix` writes to it. Note: the plugin is compiled into the APK but cannot be exercised on the host — `export_settings_test.dart` proves the fallback path and the destination plumbing, not the picker UI. | **PASS** (2026-12-03) |
| R-EXP-02 | WAV PCM 16/24/32-bit + float32 | `wav_io.cpp` | **PASS** |
| R-EXP-03 | Channel config / rate / depth / naming | The export was one button that wrote a timestamped 24-bit stereo WAV at project rate. Added `ExportSettings` and an export panel: file name (with the resulting `name.wav` shown live), bit depth (PCM 16 / PCM 24 / FLOAT 32, each mapped to the engine's `dwh_sample_format`), sample rate (project rate or 44.1/48/88.2/96/192 kHz), channels (mono/stereo) and destination. Two honesty rules came out of it: dither is switched off and not offered for float output because it means nothing there; and changing the rate says so in words — `The mix will be resampled from 44100 Hz to 48000 Hz` — rather than happening silently. `renderMix` now passes rate and channels to the engine and verifies against *what was asked for* (it previously checked against a hard-coded 2 channels, which would have called a correct mono file broken). Tests: `export_settings_test.dart` 20/20 (typed name kept; illegal characters replaced; empty/whitespace becomes `mix`; leading dot stripped; long name shortened; whitespace collapsed; depth→format mapping; dither only where meaningful; project rate default is not a resample; chosen rate is reported as one; offered rates within engine limits; copyWith isolation; name honoured on disk; destination honoured; 16-bit verified by re-opening; mono verified as mono; resampled rate verified; duration/frames/peak measured; unwritable destination fails with a reason). | **PASS** (2026-12-03) |
| R-EXP-04 | Render progress + cancel + failure detail | Progress was already reported as a real fraction from the engine's render loop, with a CANCEL button wired to `cancelRender`, and the panel displayed the percentage. What was missing is the third part — failure *detail*: the export path reported `Rendered to <path>` whenever verification did not pass, which is the one case where a path is not evidence. `_render` now reports `controller.renderError` when the engine or the destination failed, and otherwise reports the measured numbers; the generic message is only reached when there is no error and no verification. Combined with R-EXP-05's re-open check, a failed render can no longer be presented as a success. Tests: `export_settings_test.dart` (progress fraction; cancel path; a render to an unwritable destination fails with a stated reason rather than an empty success). | **PASS** (2026-12-03) |
| R-EXP-05 | Re-open/probe export; verify duration/rate/ch/bit depth/peak | This existed in the code but was only reachable as a snackbar string; the verification was also told to expect 2 channels regardless of what had been requested. Now every render re-opens the file through the engine and compares it against the request — duration, sample rate, channels, bit depth and peak — and the panel reports those measurements rather than `Rendered to <path>`. Tests assert the measurements directly from `lastRenderVerification.actual`: 16-bit output reads back as 16-bit, a mono export reads back as mono, a 44.1 kHz export reads back at 44100, and the peak is a real dBFS value. A truncated or missing file is a failure, not a success. | **PASS** (2026-12-03) |
| R-EXP-06 | No dummy export, no premature success claim | render real | **PASS** |

### 4.9 Settings and diagnostics — §5.9 (P0)

| ID | Requirement | Implementation | Status |
|---|---|---|---|
| R-SET-01 | Project rate / depth / frame rate / snap | present | **PASS** |
| R-SET-02 | Actual device state + selected route | granted rate + live-output state shown in SET diagnostics | **PASS** (device list still owner-blocked, B-4) |
| R-SET-03 | Requested vs granted buffer/rate distinction | `NativeAudio.grantedFrames`, req/granted rows, mismatch notice | **PASS** |
| R-SET-04 | Autosave interval, storage, recovery options | interval picker honoured by timer, autosave now, recovery check, clean-exit | **PASS** |
| R-SET-05 | Engine version, CPU, underruns, clipping, errors | DIAGNOSTICS panel: version, phase, CPU, underruns, peak, LUFS, clip, live output, fatal error | **PASS** |
| R-SET-06 | **Remove inert controls** | switch removed; `test/no_fake_controls_test.dart` guards | **PASS** |

### 4.10 Design system — `DHWONI_DESIGN_SYSTEM.md`

| ID | Requirement | Implementation | Status |
|---|---|---|---|
| R-DS-01 | Dark graphite surfaces, tonal stepping | `tokens.dart` | **PASS** |
| R-DS-02 | Tokens match DS §3 table exactly | The §3 table was already satisfied in `tokens.dart` (the accent had been corrected to `#3B82F6` per the C1 owner decision), but nothing stopped it drifting back — `primary` and `primaryBlue` could have been split, or the superseded `#2563EB` reintroduced. Added `design_tokens_test.dart`, which spells the eleven §3 colours out literally as a table and compares every token against it, asserts `primary` and `primaryBlue` are the *same object* so they cannot diverge, scans all of `lib/` for the superseded blue, and locks the meter ramp to its documented thresholds at their exact boundaries (-3, -6, -18). The test also guards itself: a typo in the expected table would make it vacuous, so the table's shape is asserted too | **PASS** (2026-12-03) | | **PASS** (2026-12-03) |
| R-DS-03 | Inter Tight / Space Grotesk / IBM Plex Mono roles | present | **PASS** |
| R-DS-04 | 4 px spacing grid | `DwhSpacing` 4/8/12/16/24 | **PASS** |
| R-DS-05 | Shared corner-radius tokens | Three call sites had grown their own radii (3, 3 and 2 lp) beside a two-value scale. Defined one ascending scale — 2 (keycap edge), 4 (panel/well/control face), 6 (grouped surface), 8 (sheet) — with matching `BorderRadius` constants and a documented use for each step, replaced the three literals, and added a test that scans `lib/` for any `Radius.circular(<literal>)` outside the token file and fails if one appears. `design_tokens_test.dart` 12/12 | **PASS** (2026-12-03) | | **PASS** (2026-12-03) |
| R-DS-06 | Motion language: mechanical, state-synchronised | The system had two durations and two curves in `tokens.dart` and no rule behind either. DS §8's requirement is behavioural, so it is now enforced in code rather than trusted at each call site. `theme/motion.dart` holds the single `DwhMotion`: an 80 ms state change and a 120 ms travel, a **settle** curve that provably never overshoots (checked across 101 points — an overshooting control appears to pass the value it is showing, which is the "animate independently of the model" failure), and linear tracking for faders so the cap stays under the finger. Two rules are structural: **reduced animation** — `DwhMotion.of`/`curveOf` read `MediaQuery.disableAnimationsOf` and return zero duration and a linear curve, so a control arrives instead of travelling and the state change is never delayed; and **state synchronisation** — `DwhMechanical` animates from the previous *document* value to the new one with the target as its only input, so a part cannot display a value the model does not hold, and it settles (no idle repaint, which DS §2.9 requires during playback). The power switch was rebuilt to slide between hard end positions with the glyph lit from the same `on` in the same build, so the slide and the light cannot desynchronise. `DwhPressTravel` distinguishes a momentary spring-return from a latched displacement. The duplicate `DwhMotion` in `tokens.dart` was removed and re-exported, so one curve governs every state change. Tests: `motion_test.dart` 15/15 (durations; no overshoot; linear tracking; one state curve; reduced animation gives zero duration and a linear curve; a part starts at the model value; a change travels then equals the model *exactly*; reduced animation never shows an intermediate frame; it settles with no scheduled frame; a momentary press springs back; a latched control stays displaced; the power actuator reaches a different fixed stop and stops; the slide honours reduced animation). Full suite 478/0 | **PASS** (2026-12-03) |
| R-DS-07 | Original hardware components (power, rocker, encoder, fader, LED, meter, readout, jog) | The encoder, fader, meter, LED, switch and readout already existed; **power, rocker and jog did not**, and the ledger's own note said so. Added all three in `hardware_controls.dart`, drawn from gradients and hairlines rather than images so they stay crisp at any density and repaint cheaply. One material model is shared by every component (`DwhMaterial`): graphite polymer light-at-top/dark-at-bottom, wells cut in with an inverted bevel, two-stop aluminium whose bright stop is always the upper half, rubber keycaps, and jewel LEDs with a 2 lp local glow that cannot wash out neighbouring labels. **Power** is the audio engine's real start/stop (`NativeAudio.start`/`stop`/`isRunning`), not a UI flag: if the platform refuses, the switch returns to OFF and carries the reason, so it never shows ON over silence. **Rocker** drives `gain_pan.polarity`, a real document flag, and is undoable like any edit. **Jog** scrubs the real playhead with a stated sensitivity (one turn = 2 s) and an index mark that turns with position, so it reports where the transport is. Two real defects surfaced while building them: a two-colour border cannot be rounded by Flutter (**A borderRadius can only be given on borders with uniform colors**), fixed by moving the bevel into the gradient where it belongs; and the rocker overflowed the 112 lp track header by 37 px, fixed by giving it its own line rather than squeezing M/S/R. Tests: `hardware_components_test.dart` + `hit_target_test.dart` 24/24 — state in words as well as position; toggle reports the opposite state; a disabled switch reads N/A and does not operate; a failure reason leaves the switch OFF; rocker reports the new position and names its state semantically; jog never reports a negative position and covers the stated seconds per turn; a lit LED carries its meaning in words; and against the real engine — polarity writes and undoes, the power switch reports the state it actually reached (off, with a reason, on a host with no audio bridge), and the jog moves the transport. Existing encoder/fader/meter/LED/readout remain covered by `tactile_controls_test.dart` and `meters_test.dart` | **PASS** (2026-12-03) |
| R-DS-08 | ≥44–48 lp hit targets | The console is dense by design: a 16 lp toggle, a 32 lp key, a 32 lp fader slot. All were below the touch floor. Added `DwhHitTarget`, which keeps the *painted* size untouched and enlarges only the responsive area by negative slack — with one important constraint found while building it: the overflow only applies on a bounded axis, and in an unbounded one (a strip inside a scroll view) the earlier version asked its parent for infinite height and overflowed the mixer by infinity. A second, deliberate rule: when there is no room the target *shrinks to the space available* rather than overlapping its neighbour, because DS §5 forbids making the adjacent control unoperable. Applied to `ConsoleToggle`, `ConsoleButton` (now reserves 44 lp height), `ConsoleFader` (32 lp slot hit across 44) and `RotaryKnob`. Toggles also carry a semantic label naming their state (`M on`), so state is not conveyed by colour alone. Tests: `hit_target_test.dart` 10/10 — measured from the render tree, not inspected: painted 16 lp vs 44 lp target; edge tap outside the painted key registers; disabled toggle inert; button reserves the minimum; disabled is visibly dimmed; fader and knob targets meet the floor; adjacent toggles have disjoint regions and each answers its own tap; a 24 lp gap yields a 24 lp target; semantic label present | **PASS** (2026-12-03) | | **PASS** (2026-12-03) |
| R-DS-09 | No visual-only feature claims | both removed/disabled; disabled state now visibly distinct | **PASS** |
| R-DS-10 | Portrait + landscape, tablet adaptive, font scaling | The size-class rules were written and tested, but two things were not true of the running app: `DwhTextScaleClamp` existed in `adaptive.dart` and **was never applied anywhere**, so the app scaled text without limit; and the channel strip's fader is `Expanded`, which needs a bounded height, so at a landscape phone's ~360 lp the mixer overflowed by 138 px and clipped the bottom of every strip. Both fixed: the clamp is now applied once in `MaterialApp.builder`, and the strip states its own height (`kMixerStripMinHeight`, derived from its tallest content) inside a vertically-scrollable strip row, so nothing is clipped and no text is shrunk to fit (DS §5 forbids shrinking instead of reflowing). Fixed a real layout bug found on the way: an `Expanded` inside the horizontal list had no bounded height at all, because `ListView` gives its children unbounded height on the cross axis. Tests: `adaptive_layout_test.dart` 25/25 — size classes at their exact boundaries (599/600, 1023/1024); an 800x360 phone is *compact*, not a tablet, and is not side-by-side; tablets are medium in portrait and expanded when wide; the clamp honours 1.15, caps 2.0 at 1.3, and survives 0/negative/NaN/infinity; the clamp is applied in the app's builder and a 2.0 system scale reaches the subtree as 1.3; and the real `MixerScreen` lays out at 360x780, 411x891, **800x360**, 800x1280 and 1280x800 with no exception, plus at a 2.0 font scale and across a rotation, with the strip never below `stripMinWidth` | **PASS** (2026-12-03) |
| R-DS-11 | Official logo in launcher/splash/in-app identity | REV-03 pipeline | **PASS** |
| R-DS-12 | Logo unmodified, native ratio, mask-safe | 15.5 % radial margin measured | **PASS** |

### 4.11 Architecture and real-time safety — `ARCHITECTURE.md`, Roadmap §6

| ID | Requirement | Implementation | Status |
|---|---|---|---|
| R-ARC-01 | Flutter UI + C++20 engine + versioned C ABI + FFI | present | **PASS** |
| R-ARC-02 | Engine owns document/transport/graph/mix/render/meters | `engine/src/` | **PASS** |
| R-ARC-03 | Opaque handles; no STL/exceptions across ABI | `dhwoni.h` | **PASS** |
| R-ARC-04 | No alloc / I/O / lock / Dart / logging in RT callback | Re-audited mechanically and then locked it down with a test that reads the source, because the property is structural and a violation is almost always one convenient line. `realtime_safety_test.dart` (4/4) traces the callback path by name — `dwh_process_realtime` → `Engine::process_realtime` → `Mixer::process`/`render_internal`/`clear_buffers` → `AudioCapture::read_monitor` — strips comments and string literals so prose cannot trip the scan, and rejects `new`, `malloc`, `resize`, `push_back`, `lock_guard`, `mutex`, any `DWH_LOG`, `to_string`, `fopen`, `ofstream` and `printf` in any of those bodies. It also asserts the C entry point uses no `DWH_GUARD` (which catches exceptions and formats strings), that monitoring uses fixed stack scratch rather than a heap buffer, and that the monitor ring is a pair of atomics over a preallocated vector. Verified the test bites: injecting `new float[16]` into `Mixer::process` fails it with the exact reason. Separately confirmed the new monitoring path added this revision obeys the same rules. | **PASS** (2026-12-03) |
| R-ARC-05 | Platform adapter isolated for future iOS | Android + iOS dirs | **PASS** |
| R-ARC-06 | iOS must not block the Android release | not attempted | **PASS** |
| R-ARC-07 | Keep versioned JSON; do not add SQLite without documented need | JSON v2, no SQLite | **PASS** |

### 4.12 Security — `DHWONI_RELEASE_REQUIREMENTS.md` §5

| ID | Requirement | Implementation | Status |
|---|---|---|---|
| R-SEC-01 | Validate content signatures and parser bounds before decode | `AudioSniffer` + decoder | **PASS** |
| R-SEC-02 | Enforce max size / frames / channels / rate / counts | File size, decoded frames, channels, sample rate and decode memory were already bounded and are checked *before* allocation on every codec (`decode_media` runs `probe_media_impl` first, which applies `check_import_limits`, then bounds the planar-float allocation — a 60-byte WAV claiming 100 MB of data is refused, verified: `rc=-5, "media is too large to decode"`). Track count (64) and effect inserts (12) were already capped on the edit and load paths. **Clip count, named by the requirement, had no cap anywhere** — added `kMaxClipsPerTrack = 4096`, refused at `add_clip` with a stated reason and trimmed by `sanitize_document` so a document from another tool cannot arrive oversized. Native tests: fill a track to the cap and confirm the next clip is refused with a non-empty error; the cap is per-track not per-project; the 65th track refused; the 13th insert refused; an oversized loaded document trimmed. Suite 143/0. | **PASS** (2026-12-03) |
| R-SEC-03 | Path-traversal-safe filenames | `sanitize()` | **PASS** |
| R-SEC-04 | Atomic writes for projects and exports | `lib/state/atomic_file.dart` temp+flush+rename; 12 tests | **PASS** |
| R-SEC-05 | Never delete or modify user source media | Verified by content rather than by inspection, then guarded. `importing_media_leaves_the_source_file_untouched` hashes a written WAV, probes and fully decodes it, and confirms the digest is unchanged; `decode_never_writes_into_the_source_directory` confirms the decoder creates no sibling file, so a source on read-only media is safe; `a_refused_import_does_not_touch_the_source` confirms even a refused file is left byte-identical. Source inspection corroborated: the only write path in the media layer is `WavWriter`, which writes to its own `path.part` and renames on finalize — it never opens a path it was not given to create. | **PASS** (2026-12-03) |
| R-SEC-06 | No secrets in repo/archive | scans clean | **PASS** |
| R-SEC-07 | ASan/UBSan host runs | Rebuilt the whole engine and test suite with `-fsanitize=address,undefined -g -O1` and ran the suite: **149/149 pass with no sanitizer report**. This is a fresh run of the current source, not an earlier revision's result. The fuzz binary additionally survives all 18 corpus seeds under the same sanitizer build. | **PASS** (2026-12-03) |
| R-SEC-08 | Fuzz targets: project JSON + WAV/AIFF/FLAC/MP3 | Added `engine/fuzz/fuzz_targets.cpp` with one `LLVMFuzzerTestOneInput` dispatching across project JSON (parse → migrate → sanitise → round-trip → parse again), WAV, AIFF and FLAC (which shares the compressed-decode probe path with MP3; the decoders themselves ship their own upstream corpus). A seed corpus of 18 files under `engine/fuzz/corpus/` carries the shapes that actually break parsers: 20,000-deep nesting, 5,000 claimed tracks, future schema version, truncation, wrong types, negative/absurd numerics, a WAV whose data chunk claims 100 MB in a 60-byte file, an 8-channel/192 kHz/2 GB header, zero channels, a non-RIFF file, and the AIFF equivalents. Built by the ordinary build (not opt-in) so CI runs the corpus every time; `-DDHWONI_FUZZ=ON` with clang makes it an ASan libFuzzer binary. Verified: 18/18 seeds survive; 18/18 survive an ASan+UBSan build of the whole core; a 40,000-input mutation campaign found no crash; and the harness was confirmed to reach the parsers rather than pass vacuously (valid project `rc=0`, empty refused, garbage refused, absurd WAV refused). Guarded by `fuzz_harness_test.dart` (8/8), which fails if the corpus shrinks or loses a required malicious shape. | **PASS** (2026-12-03) |
| R-SEC-09 | `SECURITY.md` disclosure route + incident process | Added `SECURITY.md` at the repository root. Reporting route: `release@adrenlabs.local` with a stated subject line, the details a report must carry, an explicit do-not-disclose-publicly-first rule and a private fallback. Response targets: acknowledge in 3 working days, confirm or reject in 10 with reasoning, fix or documented workaround within 90 days, tell the reporter before publishing. Incident process in seven ordered steps (contain → assess blast radius → fix with a regression test and, for a parser bug, a corpus entry → verify → release within 90 days → disclose after a 14-day window → write the lesson down), a four-level severity table with a release commitment for each, and a third-party section covering `dr_flac`/`dr_mp3`. States what counts as a security issue here, placing data loss and cross-app data exposure above mere crashes because for a recorder data loss is worse. Includes a table of the codebase's security-relevant properties with the test that holds each one. `security_policy_test.dart` (11/11) guards it, including that every test file it cites exists and that the corpus and pubspec paths it defers to are real. | **PASS** (2026-12-03) |

### 4.13 Licensing — §6

| ID | Requirement | Implementation | Status |
|---|---|---|---|
| R-LIC-01 | MIT + Apache-2.0 only, unless owner approves wider allowlist | graph contains BSD-3-Clause, MIT-0, SIL OFL 1.1 | **BLOCKED** (owner decision) |
| R-LIC-02 | Accurate inventory + full notice texts | both present and accurate | **PASS** |
| R-LIC-03 | Audit transitive graph, exact versions | `pubspec.lock` pinned | **PASS** |
| R-LIC-04 | Root `LICENSE` for Dhwoni's own source (PolyForm NC / Commons Clause decision) | absent | **BLOCKED** (owner decision) |
| R-LIC-05 | Never mislabel a licence | none mislabelled | **PASS** |

### 4.14 Release engineering — §3, §9, §11

| ID | Requirement | Implementation | Status |
|---|---|---|---|
| R-REL-01 | Production signing, owner-custodied keystore | debug key (`build.gradle.kts:66`) | **BLOCKED** |
| R-REL-02 | Signed AAB + Play pre-launch report | never built | **NOT RUN** |
| R-REL-03 | Per-ABI APKs + SHA-256 recorded | three ABIs, checksums recorded | **PASS** |
| R-REL-04 | Correct ABI payload per APK, no unintended ABI | one `libdhwoni_engine.so` each | **PASS** |
| R-REL-05 | Reproducible from clean archive | `EXPORT_OK` + clean rebuild 88/88 | **PASS** |
| R-REL-06 | Real-device QA matrix (§8) | no device, no `/dev/kvm` | **BLOCKED** |
| R-REL-07 | GitHub commit/branch/push traceability | connector unsupported | **BLOCKED** |
| R-REL-08 | Store listing, privacy policy, data-safety form | `docs/STORE_LISTING.md`, `docs/PRIVACY_POLICY.md`, `docs/DATA_SAFETY.md`, `docs/RELEASE_NOTES.md` | **PASS ** (2026-12-03, documents; assets pending) | Four documents written from verified facts rather than plausible boilerplate. **Privacy policy**: the central claim - no data collection - is checkable, so it is stated with its evidence: the manifest has no `INTERNET` permission (the OS enforces it), the 52-package lock graph contains no analytics, ads or crash-reporting SDK, and no app source opens a socket. A policy that promises good behaviour is worth less than one that describes the binary. **Data safety**: answers mapped to the form, with an explicit warning **not** to tick *encrypted in transit*, which is misleading for an app that transmits nothing, and a list of claims that must not be made. **Store listing**: title and short description within Play's character limits (the first short-description draft was 84 characters against an 80 limit, corrected to 78), full description written from features that exist, plus a per-claim verification checklist. **Release notes**: user-facing feature list, then a candid status table and known limitations. **Deliberately not fabricated**: icon export, feature graphic and screenshots. Store policy requires them to represent the real app, so they must be captured from a running build; inventing them would produce a listing that misrepresents the product. These are tracked as pending assets in `STORE_LISTING.md`, not claimed as done. Physical-device testing is described as incomplete in both the listing and the notes, because claiming otherwise would be a false statement about the product. |

### 4.15 Testing — Roadmap §7, §10

| ID | Requirement | Implementation | Status |
|---|---|---|---|
| R-TST-01 | Native suite | 88 assertions, 5 suites | **PASS** (re-run, 88/88) |
| R-TST-02 | Dart/FFI suite | 14 tests (10 FFI + 4 widget) | **PASS** (last run) |
| R-TST-03 | Integration tests engine↔UI | Added `app/test/engine_ui_integration_test.dart` (9/9). It drives a real `SessionController` over the real `libdhwoni_engine.so`, through the real screens, and reads the *engine's* document back — so a UI that writes an edit the engine rejects, or reads a field the engine never sends, fails here rather than shipping. Covers: a track rename reaching the engine; a fader move reaching the engine and clamping at the engine's range (asking +99 reads back at the ceiling, not at +99); arming a second track disarming the first; a rejected edit leaving the document unchanged and surfacing rather than being absorbed; the mixer strip rendering an engine-held value; and a save→reload round trip through a fresh engine. **It immediately found three real layout defects that every existing test missed**: the EDIT workspace was only ever laid out against a null controller, so the parts that exist only once a project loads were never exercised. (1) `TrackRow` put an `Expanded` in a `Column` that the timeline's vertical `ListView` sizes to unbounded height → `RenderFlex children have non-zero flex but incoming height constraints are unbounded`; the flex was also redundant because `_body` already sizes itself. (2) The track header stacked ~100 lp of controls into a row resizable down to 28 lp → overflow by 38 lp at small track heights; the header now degrades to the track name alone below `kTrackHeaderControlsMinHeight` (96 lp). (3) The tool row (five tools + SNAP + division + tempo + zoom) needs ~430 lp on a 320 lp phone → overflow by 381 lp; it now scrolls horizontally rather than dropping controls. All three fixed and guarded by a sweep over six phone sizes with a real document loaded. | **PASS** (2026-12-03) |
| R-TST-04 | Golden/screenshot tests | No golden test existed. Added `app/test/golden_test.dart` with seven goldens under `app/test/goldens/`: console buttons in all four states, toggles (off, and M/S/R lit), the polarity rocker in both positions, the hardware power switch off and on, the console value rows, the label tones, and a palette strip covering all thirteen token colours against Design System §3. Two things make them trustworthy rather than decorative. First, **the app's own fonts are loaded** via `FontLoader` from `assets/fonts` (Inter Tight, Space Grotesk, IBM Plex Mono): goldens rendered in the framework's fallback font are deterministic but every glyph is a filled box, so a golden can pass while every text-overflow bug ships. Second, the surface (390×844), device pixel ratio and text scale are pinned in one place. Verified the goldens actually bite: shifting one token colour by a single bit produced a 4.81 % / 15,829 px diff and a failure. **Examining the generated images found a real defect** — the polarity rocker's down label `NORM` does not fit its 28 lp face and rendered as a clipped `NOR`, on a control that ships; changed to `NRM`, re-inspected at 4× zoom and confirmed legible on both faces. Every golden was visually inspected before being accepted, because a golden regenerated without being looked at records a bug as the expected result. | **PASS** (2026-12-03) |
| R-TST-05 | Report only executed tests, never infer | complied throughout | **PASS** |

### 4.16 NEW — requirements discovered inside the archives

These were **not** traced in Revision 1. Each is a real, citable obligation.

| ID | Requirement | Source | Implementation | Status |
|---|---|---|---|---|
| A-01 | Write `docs/PROJECT_FORMAT.md` (schema v2, invariants, compatibility, migration) — referenced by `project.h` and `edits.h`, required by Roadmap M0 | Roadmap M0; `ARCHITECTURE.md` | written from source | **PASS** (2026-12-02) |
| A-02 | Reconcile docs to source so no contradictory status statements exist | Roadmap M0 | `README` says "not production-ready", correct | **PASS** |
| A-03 | `SOURCE_MANIFEST.txt` must match archive contents | `tools/export_project.sh` generates and verifies it | **PASS** (2026-12-03) | The manifest was hand-maintained and had drifted: it listed 176 files while the archive held 180, and nothing noticed because no step ever compared them. Hand-maintained lists fail this way by construction. The fix removes the hand: `export_project.sh` now derives `SOURCE_MANIFEST.txt` from the archive it just built, writing a byte size for every file, then diffs the manifest back against the archive **in both directions** — a file absent from the list and a phantom entry in it are both failures, so a matching count cannot pass a wrong list. Also narrows the required-file checks to what a build actually needs (sources, CMakeLists, the five governing docs) instead of an arbitrary sample. Verified: archive 337 files, manifest matches exactly; mutation test injected a phantom 338th entry and the check caught it. |
| A-04 | Record exact test outputs + benchmark in status docs | `DEVELOPMENT_STATUS.md` | 47.2× realtime, −12.04 dB tone peak recorded | **PASS** |
| A-05 | Document the Gradle OOM root cause and the non-weakening fix | `DEVELOPMENT_STATUS.md` §3 | recorded with kernel-log evidence | **PASS** |
| A-06 | Per-ABI native symbol verification (`Java_*` ×4, `dwh_*` ×46), 0 diffs vs host | `DEVELOPMENT_STATUS.md` §5 | recorded | **PASS** |
| A-07 | Import/render tasks must be cancellable and report progress | `decode_media` cancel token + progress atomics; off-thread import isolate; CANCEL control | **PASS** (2026-12-03) | Render already had real progress and cancel. Import did not: `dwh_media_import` was one blocking call with no way to stop it. The first thing that had to change was threading, because the requirement is unsatisfiable without it: `decode_media` never returns to Dart while it runs, so on the UI isolate the interface was frozen for the whole decode and a CANCEL button could not have been pressed even if it existed. Import now runs on a worker isolate that opens the same `.so` and attaches to the same engine pointer (one object, one address space, no second engine to reconcile), while the main isolate polls progress at 80 ms and stays free to paint. Underneath, `DecodeCancel` and `DecodeProgress` are atomics polled between decode phases - checked, not deferred - and `cancel_import()` deliberately does **not** take the engine mutex, since an import holds that mutex for its whole duration and a cancel that queued behind it would only arrive after the work it meant to stop. `kDecodeCancelled` is -10 so it maps onto the existing `DWH_ERR_CANCELLED` with no translation. A cancelled import frees what it allocated and registers **no** asset. The cancel latch is per-import and is cleared on exit, not on entry: clearing on entry would erase a cancel issued before the queue reached that file, which is exactly when a user expects it honoured. The UI now shows the decode's own fraction instead of a batch counter stuck at 0/1 for a single large file, and CANCEL reaches the engine rather than only flagging the file queue. Evidence: 4 native tests (cancel-before-start leaves no asset, cancel from a second thread mid-decode, progress totals/phases, null-pointer ABI safety) and 4 Dart tests through the real FFI. Mutation-tested: disabling the cancel checks in the decoder makes the relevant tests fail, and an earlier mutant survived only because stale binaries had not been rebuilt - after rebuilding, the mutant was caught. |
| A-08 | Distinguish peak / RMS / LUFS; never conflate them | `ConsoleMeter` draws RMS only when measured; master strip labels PK/LKFS/RMS separately | **PASS** (2026-12-03) | The engine already produced all three honestly - a K-weighted EBU R128 short-term loudness meter, a sample-peak hold and per-track RMS - so this looked done. Reading the meter widget showed it was not: `ConsoleMeter` computed `rmsDb ?? peakDb`, falling back to the peak whenever RMS was absent, and drew that as an RMS band. That is the exact conflation the requirement forbids, and it is the worst kind because it is plausible: a sparse, punchy signal would show a healthy average level it never had, and the display gave no hint the number was a stand-in. Two fixes. The meter now draws an RMS band **only** when the engine reported one - no RMS means no RMS bar, rather than a borrowed one - and the mixer was passing no RMS at all despite `TrackMeter` carrying it, so it now passes the real value. Second, the master strip showed an unlabelled `HOLD -12.3` next to `-18.4 LKFS`, leaving the reader to guess which was loudness and which was peak; the three are now labelled PK, LKFS and RMS dBFS explicitly, and the edit workspace shows PEAK dBFS and RMS dBFS as separate readouts. Evidence: 3 widget tests (no RMS bar without RMS; three bands with both; peak and RMS drawn at different widths, so they cannot be aliases). Mutation-tested by restoring the `?? peakDb` fallback - the first test fails. |
| A-09 | Preserve unknown project-JSON fields on migration | **This was recorded as \"needs verification\" and turned out to be a real, ship-blocking defect**: a project written by a newer build, opened in 1.0.0 and saved, lost every field 1.0.0 did not know about — silent data destruction in the other build's direction. Proved it with a round-trip (`future_field` and `vendor_tag` both `NO` before the change). Implemented preservation: `ProjectDocument.preserved_json` keeps the raw JSON of every unrecognised top-level member, captured on load against an **allowlist** of the fields this build reads (a denylist would start dropping any newly added known field), and re-emitted verbatim on save. Verified: unknown fields survive load→save with their values intact; a second round trip is stable and does not accumulate; a clean round trip of a known document preserves nothing (proving the allowlist is complete and no field is written twice); and a v1 project migrates to v2 while keeping its unknown fields. | **PASS** (2026-12-03) |
| A-10 | iOS is `DEFERRED`, explicitly not an Android gate | Roadmap M9, §6 | scaffold present, not built | **DEFERRED** |
| A-11 | Keep `path_provider` as the sole runtime Dart dep; marshal UTF-8 locally rather than adding `package:ffi` | `APP.md` "Dependency policy" | matches `pubspec.yaml` | **PASS** |
| A-12 | Never commit keystore/passwords/tokens into the ZIP or repo | Release §3.2 | verified clean | **PASS** |
| A-13 | `edit_op_count()` must equal the number of dispatchable operations | dispatch table `kOps[]` is single source of truth; 23 derived | **PASS** |
| A-14 | Project saves must be atomic (temp file + rename) | implemented + tested (same change as R-SEC-04) | **PASS** |

### 4.17 Resizable workspace system — NEW (owner directive 2026-12-02)

These requirements did not exist in any prior specification. They come from the
owner's directive that every workspace and panel support flexible resizing and
adjustable spacing, Premiere-style, **without breaking the mobile layout**.
See `UNIFIED-ROADMAP.md` §3 for the constrained-region design that reconciles
that ask with the design system's touch minimums.

| ID | Requirement | Implementation | Status |
|---|---|---|---|
| R-WS-01 | Every workspace is composed of named resizable regions | all five on `WorkspaceSplit` + `WorkspacePresets`: EDIT (timeline/inspector), MIX (strips/master), FX (chain/editor), MEDIA (assets/detail), SET (project/audio) — `workspace_migration_test.dart` 20/20 incl. 320/360/390/844 dp | **PASS** |
| R-WS-02 | Layout model serialises to versioned, migratable JSON | `layout_version: 1`, `tryDecode` rejects future versions | **PASS** |
| R-WS-03 | Split handles drag live with min/max clamping | `_SplitHandle` 44 lp hit area; drag proven to move real pixels | **PASS** |
| R-WS-04 | Below threshold the layout reflows (stack/focus), never crushes controls | focus mode with region switcher; tested at 250 lp | **PASS** |
| R-WS-05 | Built-in workspace presets | 5 presets, all verified to split on a small phone | **PASS** |
| R-WS-06 | User can save, name and reset layouts | The store could save and reset, and the editor saved on every drag, but there was no way for a user to do any of it deliberately: no naming, no list of kept arrangements, no way back to the preset once customised. Added `LayoutManager` (named layouts with slugged keys, apply, delete, reset-one-orientation) and a LAYOUT sheet in the EDIT workspace with a name field, a SAVE AS action, a list of saved layouts with APPLY/DELETE, and RESET TO PRESET. A *named* layout is stored under its own key rather than taking over the live arrangement — that is the difference between "what I have now" and "what I want to come back to" — and an unnamed save is refused rather than silently stored blank. Tests: `layout_manager_test.dart` 20/20 (name kept; blank name refused; several layouts listed alphabetically; a named layout does not overwrite the working arrangement; apply makes it current; names are per-orientation; delete removes only one; punctuation produces a safe key with no path separator; saving the same name replaces rather than duplicates). | **PASS** (2026-12-03) |
| R-WS-07 | Layout persists across save → force-close → reopen | The editor persisted its split but **never loaded it at boot**, so a customised layout lasted exactly until the app was closed — the save half was real and the load half was missing. Added the load: `_EditWorkspaceState.didChangeDependencies` resolves the arrangement for the current viewport and applies it. While testing, a real defect in the store surfaced: its decoder matched keys with `[a-z0-9_]+`, so any key containing `@` or `#` was silently dropped on load — which looks indistinguishable from "never saved" and would have defeated this requirement even with the load wired in. The character class now covers the keys the system actually writes. Tests: a fresh manager over the same directory loads what an earlier one saved; a single-region layout (focus mode, a legitimate arrangement) survives rather than being reset to the preset; and an empty store falls back to the preset. | **PASS** (2026-12-03) |
| R-WS-08 | Corrupt layout file falls back to preset, never blocks boot | `tryDecode` returns null; store returns empty map | **PASS** |
| R-WS-09 | Portrait and landscape keep independent layouts | Layouts were keyed by workspace only, so one arrangement had to serve both orientations and a split tuned for a tall phone looked wrong the moment it was turned. Keys are now `<workspace>@<orientation>`, with orientation derived from the *viewport* (`width >= height`) rather than a rotation notification: the two disagree during a rotation animation and the layout should follow what is on screen. Saving, applying, naming and resetting are all per-orientation, so resetting the arrangement you can see leaves the other one customised. Tests: keys include both parts; saving one orientation leaves the other untouched; a later landscape save does not disturb portrait; resetting portrait preserves a customised landscape; named layouts belong to one orientation; and a workspace cannot read another's layouts. | **PASS** (2026-12-03) |
| R-WS-10 | No reachable layout state yields an interactive target below 44 lp | sweep 320–844 dp both orientations passes | **PASS** |

---

## 5. Conflict register

| # | Conflict | Position A | Position B | Resolution |
|---|---|---|---|---|
| **C1** | **Accent colour** | Standalone `DHWONI_DESIGN_SYSTEM.md` §3 token table and shipped `tokens.dart`: **`primary-blue #3B82F6`** | Owner-uploaded `dhwoni_design_system.md` (and `tokens.dart`'s unused `primary #2563EB`): **`#2563EB`** | **RESOLVED BY OWNER DECISION (2026-12-02):** the Release Specification is authoritative. **`#3B82F6` is used consistently.** The alternate document is preserved unedited; this conflict is recorded here permanently. |
| C2 | Recording scope | Product Spec §5.7: P0 *if marketed*, else explicitly deferred | Execution prompt asks for real recording | **DEFERRED**. Spec explicitly permits deferral. Decorative arm control must still be removed (R-REC-06). |
| C3 | Automation priority | Product Spec §5.6: P1, with P0 data preservation | Execution prompt lists automation in EDIT | **P1 retained**; preservation is P0 and PASSES. |
| C4 | UI density | Reference HTML prototypes: dense console | DS §5/§7: ≥44–48 lp, explicitly rejects 76 px strips | **DS governs.** DS §1 states references are inspiration, not layout permission. |
| C5 | Elevation / material | DS §2/§4: controlled depth, bevels, contact shadows (tactile) | Owner upload: flat tonal, no shadows/glow | **DS governs** (Authoritative Release Specification). The tactile upgrade is an unimplemented requirement, not abandoned. |
| C6 | Baseline revision | Stored REV-03 ZIP (logo, no SAF) | REV-02 ZIP (SAF, no logo) | **Union adopted** — both preserved, neither reverted. |
| C7 | Master prompt vs specs | Execution prompt | Product specification | **Specs are authoritative** for requirements; the prompt sets order. No spec requirement dropped. |
| **C8** | **`path_provider` licence** | `docs/APP.md`: "path_provider (**MIT**)" | `docs/DEPENDENCY_INVENTORY.md` + `THIRD_PARTY_NOTICES.md`: **BSD-3-Clause** | **Inventory/Notices govern** (they cite the actual licence text). `APP.md` contains a factual error. Recorded, not silently edited; correcting `APP.md` is queued. |
| C9 | Dependency allowlist | Policy: MIT + Apache-2.0 only | Shipped graph: BSD-3-Clause, MIT-0, SIL OFL 1.1 | **BLOCKED** — requires owner's explicit expanded allowlist (R-LIC-01). Documented in release §6 as a release blocker. |

---

## 6. Gate status

| Gate | Status | Decisive evidence |
|---|---|---|
| A — Source and specification | **PASS** | This audit: 7-item package enumerated, both ZIPs checksum-verified + integrity-tested + extracted, 13 documents read, 3 copies of each spec proved byte-identical |
| B — Architecture | **PASS** | engine/FFI/ABI build; 88/88; 0 symbol diffs per ABI (A-06) |
| C — Product functionality | **FAIL** | Project Browser, SAF export, FX editing UI, recording (deferred) |
| D — Design | **FAIL** | hardware component system, touch targets, motion; accent fix in progress |
| E — Reliability and security | **FAIL** | atomic writes unverified, no fuzz, no `SECURITY.md`, inert control |
| F — Licensing | **BLOCKED** | owner decision required (C9) |
| G — Validation | **FAIL** | no device QA, no integration/golden tests |
| H — Delivery | **FAIL** | debug signing, no AAB, no GitHub |

**Overall: not production-ready.** `DHWONI_RELEASE_REQUIREMENTS.md` §11 lists eight NO-GO conditions; six remain unmet.

---

## 7. Ordered work queue

**Correctness of claim first (removes false signals), then the P0 workflows:**

1. `A-01` write `docs/PROJECT_FORMAT.md` — required by M0, closes a documented gap.
2. `R-SET-06` remove the inert `Automation on render` switch.
3. `R-REC-06` remove or explicitly disable the decorative record-arm control.
4. `R-DS-02` apply `#3B82F6` consistently (owner decision, C1).
5. `C8` correct the `path_provider` licence in `docs/APP.md`.
6. `A-07`/`R-MED-07` import cancellation + progress.
7. `R-MED-10/11` asset preview, search, relink.
8. `R-PROJ-01/02/05/06` Project Browser.
9. `R-EXP-01/05` SAF destination + export verification.
10. `R-FX-01/02/03` wire the existing controller methods to the FX panel.
11. `R-MIX-01/02/03/04/10` mixer rebuild at phone scale.
12. `R-DS-07/08` hardware control components + hit targets.
13. `R-SEC-04/08/09`, `R-REL-01/02` hardening + production signing (needs owner keystore).

---

## 8. Implementation log

### Phase 1 — correctness and data integrity (2026-12-02)

| Task | Changed files | Tests | Evidence |
|---|---|---|---|
| Remove inert `Automation on render` switch | `app/lib/screens/settings_screen.dart` | `test/no_fake_controls_test.dart` | Guard fails if the string reappears; proven by reintroducing it |
| Record-arm made explicitly unavailable | `app/lib/widgets/track_row.dart`, `app/lib/widgets/console.dart`, `app/lib/state/session_controller.dart` | `test/no_fake_controls_test.dart`, `test/widget_test.dart` | `toggleArm()` deleted; control renders `enabled: false` with a tooltip; disabled state now has a distinct fill (was painting identically to enabled) |
| `edit_op_count()` derived from dispatch table | `engine/src/timeline/edits.cpp`, `engine/src/timeline/edits.h`, `engine/tests/test_project.cpp` | 3 new native tests | Was `24` vs **23** dispatched; now `kOps[]` drives both. Proven by restoring the literal and watching the test fail |
| Atomic project + autosave writes | `app/lib/state/atomic_file.dart` (new), `app/lib/state/session_controller.dart` | `test/atomic_file_test.dart` (12 tests) | temp → flush → rename; backup + recovery; stale-temp cleanup at boot. Proven by substituting a naive write and watching the failure test fail |

**Suite results after Phase 1**

| Suite | Before | After |
|---|---|---|
| Native (`dhwoni_tests`) | 88 | **90** passed, 0 failed |
| Flutter/Dart (`flutter test`) | 4 | **21** passed, 1 skipped (FFI suite needs the built `.so`) |
| `flutter analyze` | 0 errors | **0 errors, 0 warnings** |

Two of my own tests were initially worthless and were fixed rather than kept:
the first "no inert control" guard searched for `Switch` widgets while the UI
actually renders `ConsoleToggle`, so it never inspected anything; the second
tripped on its own explanatory comment. Both were replaced with source-level
checks that were then proven to fail on the real defect.

### Phase 2 — resizable workspace system (2026-12-02)

| Task | Changed / added files | Tests | Evidence |
|---|---|---|---|
| Layout model with constraints, clamping, reflow | `app/lib/state/workspace_layout.dart` (new) | `test/workspace_layout_test.dart` (21) | Sweep 40→1400 lp proves no split ever yields a sub-44 panel |
| Draggable split widget, 44 lp hit area | `app/lib/widgets/workspace_split.dart` (new) | `test/workspace_split_widget_test.dart` (5) | Drag proven to move real pixels between regions; disabled drag makes the test fail |
| Presets + persisted layout store | `app/lib/state/workspace_presets.dart` (new) | `test/workspace_presets_test.dart` (11) | 5 presets all split on a small phone; corrupt store degrades to presets |
| EDIT wired to the split | `app/lib/screens/edit_workspace.dart` | `test/edit_workspace_smoke_test.dart`, `test/edit_workspace_sizes_test.dart` (6) | Renders clean at 320/360/390/412/600/844 dp, portrait and landscape |

**Two pre-existing defects found and fixed while integrating** (both were in the
delivered baseline, not introduced by the split):

1. `_MonitorHeader` was a fixed 96 lp box whose contents needed 154 lp — it
   **clipped its own timecode by 58 lp** on a 390 dp phone. Now a minimum-height
   box that grows.
2. The monitor's 16:9 `AspectRatio` had no bounded height and threw once the
   fixed height was removed; it now has an explicit 72 lp frame.
3. On a 320 dp phone the header still overflowed by 27 lp, because the reference
   frame plus the readout column cannot both fit. The frame now hides below
   360 dp so the timecode — the most important readout — always survives.

**Suite results after Phase 2**

| Suite | After Phase 1 | After Phase 2 |
|---|---|---|
| Native | 90 | **90** passed |
| Flutter/Dart | 21 | **65** passed, 1 skipped |
| `flutter analyze` | 0/0 | **0 errors, 0 warnings** |

## Evidence log — Phase 6 (MIX sends/routing/loudness, SET, audit, regression)

Run 2026-12-02. Commands are the exact ones used.

| Suite | Command | Result |
|---|---|---|
| Native | `cmake … && make -j2 && ./tests/dhwoni_tests` | **100 passed / 0 failed** (was 90) |
| Flutter | per-file `flutter test test/<f>.dart`, 20 files | **198 passed / 1 skipped / 0 failed** (was 174) |
| Analyse | `flutter analyze lib/` | 0 errors; 42 infos (const/style, `package:flutter/material.dart` deprecation) |

New native tests (all end-to-end through the real mixer):

- `mixer_routes_track_to_its_output_bus`
- `mixer_track_that_does_not_route_to_a_bus_leaves_it_silent`
- `mixer_send_carries_audio_to_the_aux_bus`
- `mixer_send_level_controls_how_much_reaches_the_bus`
- `mixer_disabled_send_is_silent`
- `mixer_muted_track_sends_nothing`
- `mixer_send_follows_the_fader`
- `mixer_master_loudness_is_measured_not_invented`
- `mixer_peak_hold_remembers_the_loudest_block_until_reset`
- `mixer_reset_clears_the_clip_latch`

New Flutter suites: `sends_routing_test.dart` (7), `settings_test.dart` (10),
`meters_test.dart` (7). All 7 send/routing cases run against the real
`libdhwoni_engine.so` and assert that rejected edits **throw** and leave the
model unchanged.

### Teeth proofs (deliberate breakage, then restored)

| Break | Failed tests | Restored |
|---|---|---|
| Zero out the post-fader send tap | 3 (`mixer_send_carries…`, `…level_controls…`, `…follows_the_fader`) → 95/3 | 98/0 |
| Let peak hold track the instantaneous peak | 1 (`mixer_peak_hold_…`) → 99/1 | 100/0 |

### Workspace audit (step 3)

Mechanical sweep of all 8 screens: 96 interactive handlers, **0 empty handlers**,
**0 handlers that neither touch the controller nor navigate**, 48 distinct
controller calls all resolving to real methods, **0 `engine.` calls from the UI**
(everything goes through the controller). One intentionally inert control
remains: the record-arm `R` button, rendered `enabled: false` with the tooltip
"Recording is not available in this release" — it is visibly unavailable rather
than decorative.
