# Dhwoni Engineering Roadmap

**Document status:** Draft for owner review  
**Implementation target:** Android-first; iOS deferred  
**Source baseline:** `dhwoni-v1.0.0-source-clean.zip`, supplied 2026-12-01.

## 1. Engineering direction

Keep the current technology direction unless a measured engineering blocker requires change:

- Flutter/Dart: navigation, responsive UI, project workflows, user interaction and visualization.
- C++20: audio project model, timeline operations, DSP, mixing/rendering, meters and offline export.
- Versioned C ABI + Dart FFI: narrow control/data boundary.
- CMake: shared native build.
- Android Kotlin platform adapter: audio output lifecycle and future input capture/file-picker integration.
- Android NDK and native audio APIs: low-latency device I/O.

The audio callback must remain native. No Dart invocation, filesystem I/O, blocking lock, heap allocation, synchronous logging or unbounded computation is allowed in the real-time callback.

## 2. Verified source baseline

The supplied source ZIP contains a Flutter app, a C++20 engine, Android and iOS platform scaffolding, native tests and documentation. The following observations are source inspection, not a claim of hardware validation.

### Existing application structure

- Five tabs: EDIT, MIX, FX, MEDIA and SET.
- `SessionController` owns engine state and publishes an immutable project read model.
- `EngineService` wraps the C ABI.
- The app includes timeline/clip widgets, waveform painters, transport, undo/redo, autosave and offline WAV render UI.
- `BrowserScreen` lists files already under app `Documents/media`; no Android SAF picker is implemented in that screen.
- `BootGate` launches directly into the workspace after creating the engine and attempting one autosave restore; there is no complete Project Browser lifecycle in the supplied app.

### Existing engine model and DSP

- Versioned project document schema v2.
- Up to 64 tracks in the native model.
- Track types include dialogue, ADR, Foley, production FX, SFX, background, music, design, aux and master.
- Track state includes gain, pan, mute, solo, arm, input-monitor, output-bus, clips, effects and automation.
- Bus and master-bus models exist.
- Clip operations include trim/split/slip/fade/mute/gain through edit operations.
- Automation model supports gain, pan, mute, send level and effect parameter targets, with linear/exponential/hold/S-curve shapes.
- Built-in effect types include parametric EQ, compressor, limiter, gate, de-esser, reverb, delay, high-pass, low-pass and gain.
- Audio decoding is implemented for WAV, AIFF, FLAC and MP3; AAC/M4A is detected but explicitly unsupported by native decode.
- Native renderer and WAV export code are present.

### Existing platform path

- Android Kotlin bridge uses an `AudioTrack` writer thread and reports hardware sample rate, audio focus/interruption and route changes.
- iOS Objective-C++/Swift bridge files and podspec are present, but the supplied source status says Xcode compilation/device validation has not been performed.

### Evidence baseline

The package's `DEVELOPMENT_STATUS.md` reports 88 native tests and 14 Dart/FFI tests passing, Android per-ABI builds, and debug-key signing. I independently extracted the supplied ZIP and rebuilt the native engine; 88/88 native tests passed in this review environment. I have not independently reproduced Android APK builds, the reported Flutter tests, physical-device audio or an Xcode build from this document-writing pass.

## 3. Critical gaps to close

1. No user-facing system document picker for audio import.
2. No complete Project Browser / create-open-rename-duplicate-backup workflow.
3. Project/media lifecycle depends on app-managed paths that need portability, integrity and relink design.
4. Current UI has very small/compact control dimensions and weak phone-scale hierarchy; hardware-style components are not implemented to the approved quality bar.
5. Mixer surface is too narrow and exposes only part of the engine model.
6. FX screen must be checked for add/remove/reorder and full parameter editing, not merely displaying existing inserts.
7. Automation editing UI is incomplete despite engine model support.
8. Recording/input capture is not established by the current output-oriented Android bridge.
9. Export destination and delivery UX are incomplete.
10. Security, license policy and dependency inventory contain inconsistencies that block release approval.
11. Device performance, physical audio output/input, routing, Bluetooth/USB interfaces and long-session stability need real-device evidence.

## 4. Milestone plan

Each milestone must end with a source change, tests, evidence and a status update. Do not implement later polish on top of a broken P0 workflow.

### M0 — Freeze baseline and make the repository reproducible

- Preserve supplied ZIP as the review baseline and record its SHA-256.
- Run source audit: Flutter/Dart, C++/CMake, Android Gradle/NDK, iOS source, third-party contents and licenses.
- Reconcile `README.md`, `docs/ARCHITECTURE.md`, `docs/APP.md`, `DEVELOPMENT_STATUS.md`, dependency inventory and actual source.
- Add the missing project-format reference: `engine/src/timeline/project.h` refers to `docs/PROJECT_FORMAT.md`, but that file is absent from the supplied ZIP. Document schema v2, invariants, compatibility and migration behavior.
- Fix stale statements; avoid rewriting code solely to match stale documentation.
- Add CI for native tests and static analysis where runners/toolchains permit.
- Establish a clean, repeatable Android build command and build-artifact manifest.

**Exit criteria:** clean source archive builds native engine from scratch; exact test outputs recorded; no contradictory project status statements.

### M1 — Project lifecycle and safe media intake (P0)

- Implement SAF document picker with multi-select.
- Copy or retain permitted URI with an explicit managed-asset policy.
- Validate file size, signature, stream metadata, channels, sample rate and duration before full decode.
- Ensure cancellation and failure never create partial/ghost assets.
- Implement media search, preview, placement and relink.
- Add project browser, create/open/save/rename/duplicate/backup/delete.
- Define a portable project package layout and relative asset references; version the manifest and migration rules.
- Add checksums and missing-media detection.

**Tests:** WAV/AIFF/FLAC/MP3 valid and malformed samples; fake extension; truncated headers; huge declared sizes; multi-select; permission revocation; missing media; save/reopen on a second location; corrupt project; cancellation and low-storage failures.

**Exit criteria:** user imports from Downloads/Drive/other document providers, places the asset, saves and reopens without manually copying files into a private folder.

### M2 — Timeline editing and touch interaction (P0)

- Rework timeline responsive layout and track-header density.
- Add reliable pinch zoom, horizontal pan, vertical track scroll and playhead seek with gesture arbitration.
- Provide full clip select/move/trim/split/slip/fade/gain/mute workflow.
- Add clip inspector with editable numeric values.
- Add waveform cache invalidation and stereo display modes.
- Make undo/redo grouping predictable for gestures.

**Tests:** coordinate/sample conversion, edge trims, adjacent clip behavior, snapping, multi-touch conflicts, long sessions, waveform cache invalidation, undo/redo sequences and exact edit round trips.

**Exit criteria:** complete an actual dialogue/SFX edit on phone without needing hidden filesystem operations or inaccessible controls.

### M3 — Mixer and signal-flow UX (P0)

- Redesign channel strips and selected-channel focus mode.
- Add numeric gain entry, pan, mute, solo, arm where available, polarity and meter reset.
- Expose insert chain, effect bypass, sends, buses and output routing.
- Build a coherent master section.
- Distinguish peak, RMS and loudness readings correctly.

**Tests:** gain and pan numeric mapping, mute/solo interactions, routing graph correctness, meter calibration, clip indication/reset, master processing and render/live parity.

**Exit criteria:** mix a multi-track session and confirm routing/level changes audibly and in measured outputs.

### M4 — FX and automation workflows (P0 core effects; staged automation)

- Implement full effect browser/add/remove/reorder/bypass and parameter editors for current native effect types.
- Design hardware-informed EQ, dynamics and time-effect panels.
- Verify parameter ranges, units, logarithmic mappings and engine response.
- Implement automation UI after editing/mixer interaction foundations are stable.
- Do not enable arbitrary third-party native plugin binaries in this milestone.

**Tests:** every effect type with signal-level reference tests, parameter boundary tests, bypass null/identity behavior where applicable, effect order, automation interpolation and automation save/load/render parity.

**Exit criteria:** user can add and hear each advertised effect; UI state and serialized project state match audible processing.

### M5 — Recording and monitoring decision (P0 if promised)

- Decide whether the first Android product promises live recording.
- If yes, implement Android input capture, permissions, input selection, meters, arm/monitor, file finalization and interrupted-recording recovery.
- If not, remove or clearly label record/monitor controls as unavailable and do not market live recording.

**Tests:** microphone permission denied/granted, device input changes, headset/USB route changes, interruption, sample-rate negotiation, clipping, long recording, low storage and file recovery.

### M6 — Hardware UI system and polish (parallel after design approval; no fake controls)

- Implement reusable original Flutter controls: power switch, rocker, push button, encoder/rotary, linear fader, LED ring, VU/peak meter, numeric readout, segmented selector and jog wheel.
- Apply graphite default material; optional anodized-aluminium theme only after default is coherent.
- Add calibrated dB/Hz/ms scales and accessible numeric entry.
- Replace the compact prototype UI with responsive workspace composition.
- Add visual regression/golden tests and real-device usability checks.

**Exit criteria:** visual review at normal phone viewing size, touch testing and actual state binding pass. AI-generated generic UI graphics and copied paid UI-kit code are prohibited.

### M7 — Security, reliability and performance hardening

- Apply a threat model to project import, compressed media, project serialization, path/URI handling, native decoder boundaries, export and future plugin support.
- Add parser/decoder fuzzing, ASan/UBSan host CI, Android native testing and malformed-file regression corpus.
- Bound file sizes, track/clip/effect counts, decode memory and render duration.
- Ensure real-time audio path has bounded work and no allocation/blocking I/O.
- Review lifecycle, thread ownership and engine destruction while audio is active.
- Add crash diagnostics with privacy-preserving logs; no secret/path leakage.
- Verify project backups and crash recovery.

**Exit criteria:** no known critical/high findings, tests cover fixed vulnerabilities, no unexplained data loss or audio-thread violations.

### M8 — Android release candidate

- Configure production signing without committing secrets.
- Build universal/split APK for internal test and signed AAB for Play testing.
- Test on physical Android devices, at least one low/mid-tier and one modern device.
- Test API levels supported by the final minSdk/targetSdk policy.
- Test wired, Bluetooth and USB audio routes where available.
- Run long-session, thermal, battery, low-storage and interruption tests.
- Run Play pre-launch report/internal testing and resolve blockers.

**Exit criteria:** every release gate in `DHWONI_RELEASE_REQUIREMENTS.md` passes.

### M9 — Deferred iOS release

- Do not block Android-first release on iOS.
- Preserve shared engine portability and keep iOS bridge source compiling where practical.
- Later build on macOS/Xcode, resolve Apple-specific APIs/permissions/entitlements, test iPhone/iPad devices, sign, archive and submit.

An iOS release is possible later, but cannot be guaranteed until the project is built and tested using Xcode and physical Apple hardware.

## 5. Dependency and license controls

- No new dependency before exact version, transitive tree, source, license text, platform support and maintenance review.
- The current policy says MIT and Apache-2.0 only, while the supplied inventory lists Flutter SDK, path_provider and JNI packages under BSD-3-Clause, dr_libs under MIT-0, and fonts under SIL OFL 1.1. This is a policy conflict, not a detail to silently waive.
- The owner must explicitly decide whether the third-party policy is widened to named additional licenses (for example BSD-3-Clause, MIT-0 and SIL OFL for fonts), or whether dependencies must be replaced. Until then the dependency/license gate remains open.
- Dhwoni's own source-code license is a separate decision. PolyForm Noncommercial and Commons Clause are different models; do not add a license file until the owner selects a specific legal model and the exact text is reviewed.
- Do not add JUCE or Qt without a separate explicit dependency/licensing decision. Neither appears in the supplied source manifest or searched source files during this review.

## 6. Architecture rules

### UI/state

- Flutter screens call intent methods on `SessionController`.
- `SessionController` owns application state and mirrors the engine project into immutable read models.
- Widgets do not call FFI directly.
- Long-running import, waveform generation and render tasks must be cancellable and report progress.
- Avoid large blocking work on the UI isolate.

### Native engine

- C++20 core stays independent of Flutter/UI classes.
- Keep a versioned, opaque-handle C ABI.
- Avoid STL/exceptions crossing the C ABI.
- Serialize control edits away from the audio callback; publish immutable/prepared state at a safe boundary.
- Preallocate audio buffers and bound all callback work.
- Use deterministic offline render tests and live/offline parity checks.

### Storage

- Keep source media unmodified.
- Use app-managed project files and asset copies or an explicit robust URI+permission strategy.
- Prefer a versioned project manifest and stable IDs; use SQLite only if query/transaction needs justify its added complexity.
- Never couple a project to a cache directory or temporary URI.

## 7. Delivery cadence and agent instructions

The coding agent should work milestone by milestone, not attempt a broad rewrite in one pass.

For every task it must:

1. Inspect the current source and identify exact affected files.
2. State intended behavior and tests before editing.
3. Make the smallest coherent change.
4. Run focused tests, then the relevant full suite.
5. Capture screenshots for user-visible changes.
6. Update `DEVELOPMENT_STATUS.md` with PASS/FAIL/NOT RUN and evidence.
7. Record blockers rather than masking them.
8. Preserve working code and avoid regenerating toolchains/caches unnecessarily.

No milestone is complete from code compilation alone; actual workflow and hardware tests are required where specified.
