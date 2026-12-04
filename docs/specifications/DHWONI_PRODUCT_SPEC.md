# Dhwoni Product Specification

**Document status:** Draft for owner review  
**Product:** Dhwoni  
**Target release focus:** Android-first; iOS deferred  
**Specification baseline:** `dhwoni-v1.0.0-source-clean.zip` supplied on 2026-12-01, plus the owner's UI and hardware-control references in the project conversation.

## 1. Product definition

Dhwoni is a mobile-first audio post-production and sound-design workstation. It is designed primarily for editorial and finishing workflows rather than being a general-purpose beat-making or MIDI composition DAW.

Primary work includes:

- Dialogue editing and cleanup
- ADR and voice replacement editing
- Foley editing and placement
- Production sound effects (PFX)
- Designed sound effects (SFX)
- Backgrounds and ambience
- Music stem placement and editorial
- Layered sound design
- Multitrack mixing, processing, automation, monitoring and delivery

The product must behave like a real audio workstation. A control is not complete because it is visible: it must have a defined state, a working interaction, an engine operation where applicable, and a test.

## 2. Product principles

1. **Audio-first:** audio correctness, stable playback and non-destructive editing outrank decorative UI work.
2. **Local-first:** a user can create, edit, save and export a project without an account or internet connection.
3. **Hardware-informed interaction:** controls should communicate their function through familiar audio-hardware geometry and feedback.
4. **Mobile-usable, not desktop-shrunk:** touch targets, information density and workspace composition must be designed for phone screens and adapt to larger screens.
5. **Non-destructive workflow:** editing operations preserve source media and can be reversed where an undo history is available.
6. **Honest capability reporting:** unsupported media formats, unavailable input devices, missing assets and unverified platform behavior must be stated clearly.
7. **Evidence-based releases:** source code, tests, device results, dependency notices and signed artifacts must agree.

## 3. Target users and jobs

### Primary users

- Video editors and filmmakers who need dialogue, ADR, Foley, PFX, SFX, ambience and music finishing.
- Independent sound designers working mainly from an Android phone or tablet.
- Creators who need precise multitrack editing and mixing without a desktop workstation.

### Core jobs to complete

- Start a session with a known sample rate, bit depth, frame rate and timecode base.
- Import sound files from the device through the Android document picker.
- Organize imported assets and place them on the correct track.
- Edit clips accurately against a timeline and time display.
- Process and balance tracks, route them to buses, and monitor output.
- Save a project, close the app, reopen it and continue without losing work.
- Export a mix to a user-selected destination with known format and loudness/peak settings.

## 4. Product information architecture

The five persistent workspaces remain the primary navigation model:

| Workspace | Primary responsibility | Required major areas |
|---|---|---|
| EDIT | Timeline and clip editing | Timeline ruler, tracks, clips, waveforms, selection, edit tools, inspector, automation view, transport |
| MIX | Track and bus mixing | Channel strips, faders, pan, meters, inserts, sends, bus routing, master section |
| FX | Processing and effect editing | Effect browser, ordered insert chain, effect editor, bypass, presets, parameter values and visual response |
| MEDIA | Asset management | Import, search, categories, metadata, preview, placement, missing-media relink and removal |
| SET | Session, audio and delivery settings | Project format, audio I/O, sample rate, buffer, recording options, autosave, storage, export and diagnostics |

The application also needs a **Project Browser / start screen** for creating, opening, renaming, duplicating, importing, backing up and deleting projects. It is not represented as a complete workflow in the supplied source: the current `BootGate` proceeds from engine boot to `WorkspaceShell`, restores one autosave if available, and otherwise creates the engine's default project.

A persistent transport area should expose at minimum play/pause, stop, position/timecode, loop state and master output indication. Recording controls must appear only when input capture is implemented and available.

## 5. Functional requirements

Priority labels:

- **P0:** required before a credible public Android 1.0 release.
- **P1:** important follow-up for a mature workstation; may be staged if explicitly removed from the first-release promise.
- **P2:** later ecosystem feature.

### 5.1 Project lifecycle — P0

- Create a project with a user-defined name and session settings.
- Open an existing project from the Project Browser.
- Save explicitly and autosave on a documented interval and lifecycle transition.
- Restore from autosave after an interrupted or crashed session.
- Rename, duplicate, export/backup and delete a project with confirmation.
- Detect missing media and provide relink rather than silently rendering silence.
- Version the project format and migrate older projects non-destructively.
- Keep project and media paths portable; do not rely on temporary provider paths.

**Acceptance:** create → import → edit → save → force close → reopen → continue editing; verify no track, clip, effect, automation or asset reference is lost. Test corrupted and older project files.

### 5.2 Media import and asset management — P0

The current `BrowserScreen` lists audio files found in the app's `Documents/media` directory. It does not expose the Android system document picker. This is the immediate reason that a user cannot browse Downloads or other folders from the installed app.

Required behavior:

- Visible `Import Media` action in MEDIA and a contextual import action in EDIT.
- Android Storage Access Framework (SAF) document picker for one or multiple files.
- Copy selected assets into an app-managed project media area, or use a managed URI reference with persisted permission and a reliable relink path. The project format must not depend on a transient URI.
- Validate file signature/container, not extension alone; apply strict file size, duration, channel-count, sample-rate and memory limits.
- Show import progress, cancellation, duplicates, unsupported formats and decoder errors.
- Probe duration, sample rate, channel count, bit depth/codec and level information.
- Generate and cache multiresolution waveform peaks without decoding the full file repeatedly.
- Preview/play an asset and place it at the playhead or a selected timeline position.
- Search, sort, filter, rename/remove from project, locate on disk and relink missing files.

**Current decoder evidence:** native code identifies WAV/RF64, AIFF/AIFC, FLAC, MP3 and M4A/AAC containers. Native decode is implemented for WAV, AIFF, FLAC and MP3. AAC/M4A is detected but explicitly rejected as unsupported by the v1.0.0 native decoder. Do not advertise AAC/M4A import as supported until a tested platform decoder/transcode path exists.

### 5.3 Timeline editing — P0

- Multitrack timeline with a visible time ruler, playhead and track headers.
- Draw mono/stereo waveforms from engine peak data; display silence and missing-media states distinctly.
- Select, move, trim, split, slip and fade clips.
- Support clip gain and mute.
- Zoom around the playhead/selection and horizontal scroll/pan.
- Snap enable/disable and configurable snap division.
- Track height adjustment and track scrolling.
- Track mute, solo and record-arm states.
- Clear selected clip/track inspector with editable values.
- Undo and redo for every destructive-looking edit operation; actual edits remain non-destructive to source media.
- Multi-touch gestures must not conflict with scroll, selection, fader or knob gestures.
- Provide visible feedback for active tool, selected clip, drag target, snap state and edit completion.

Current source already includes select/trim/split/slip/fade concepts, waveform painters, clip selection and engine edit operations. However, controls are minimal, some operations are only exposed through small/nudge actions, and zoom/gesture/inspection behavior needs a complete usability audit. Existing code must be verified before it is replaced.

### 5.4 Track and bus mixer — P0

- Track volume fader with calibrated dB scale and direct numeric entry.
- Pan/balance control with center detent and numeric display.
- Mute, solo, polarity and record-arm states where supported by the engine.
- Peak and RMS meters with peak hold/clipping indication and reset behavior.
- Insert chain display and per-effect bypass.
- Send slots and send levels.
- Bus/output routing with clear signal-flow labels.
- Master channel with peak/RMS and loudness readout; master processing chain.
- Track names, track type, color and selected-channel state remain readable on a phone.

The native project model includes tracks, buses, gain/pan, mute/solo, output-bus IDs, effect chains and automation lanes. The supplied MIX screen currently uses narrow 76 logical-pixel channel strips and exposes only a subset of the complete channel surface. The design must be rebuilt around real mobile workflows rather than shrinking a desktop console.

### 5.5 Effects and processing — P0 subset / P1 expansion

The native engine currently declares and processes these built-in effect types: parametric EQ, compressor, limiter, gate, de-esser, reverb, delay, high-pass, low-pass and gain.

P0 requirements:

- Add/remove/reorder an effect in an insert chain.
- Enable/bypass an effect.
- Edit every parameter with a suitable control and numeric value.
- Reset parameter to default and save/load an effect preset.
- Display effect order and clearly identify pre/post signal flow where relevant.
- Verify audible output changes for every effect parameter, not only document JSON changes.
- Provide a visual parametric EQ curve backed by the actual filter settings.

P1 requirements:

- More advanced effect types and routing options after CPU/performance and licensing review.
- A documented extension boundary for future plugins.

Do not promise VST/AU/native third-party plugin compatibility in the first Android release. No general plugin host is established by the supplied source. Any future plugin runtime must be sandboxed and separately threat-modelled.

### 5.6 Automation — P1, with P0 data preservation

The project model and engine contain automation lanes and targets for track gain, track pan, track mute, send level and effect parameters, with linear, exponential, hold and S-curve shapes. The current UI does not provide a complete automation editing workflow.

Required when implemented:

- Show/hide automation lanes per track.
- Select a target parameter.
- Add, move, delete and edit automation points.
- Choose interpolation/curve shape.
- Draw/read automation against the audio timeline.
- Render automation deterministically and test it against reference values.

Until automation UI is implemented, existing automation must survive project load/save and unrelated edits.

### 5.7 Recording and monitoring — P0 if marketed as a recorder; otherwise explicitly deferred

The current Android bridge is output-oriented: `AudioTrack` writer thread, audio focus, interruptions and device-route notifications. The project model has `record_enabled` and `input_monitor` fields, but this alone does not establish functioning audio input capture.

Before advertising recording:

- Implement Android input capture using a supported low-latency input path.
- Request microphone permission only when the user invokes recording/monitoring.
- Add input-device selection, input meter, record-arm and input monitoring.
- Define sample-rate/channel negotiation and input/output clock mismatch behavior.
- Handle headset/USB interface changes and interruptions.
- Record to a managed file, finalize safely, add the recording to project media and recover interrupted recordings.
- Verify audible monitoring and recorded file contents on physical hardware.

If input capture is not included in Android 1.0, label Dhwoni as an editing/mixing workstation without live recording rather than implying a recorder exists.

### 5.8 Export and delivery — P0

- User-selectable destination through Android system document picker/SAF.
- WAV PCM 16/24/32-bit and float32 only where implemented and validated.
- Channel configuration, sample rate, bit depth and file naming.
- BWF metadata only when correctly written and verified.
- Loudness/true-peak targets must be measured; do not display targets as achieved values.
- Render progress, cancel, failure details and completion state.
- Re-open/probe exported file and verify duration, sample rate, channels, bit depth and peak.

The source already has an offline render path and WAV writer, but the current settings screen renders to an internal app path and shows a path string. A user-facing destination/export dialog and delivery verification remain required.

### 5.9 Settings and diagnostics — P0

- Project sample rate, bit depth, frame rate/timecode and snap settings.
- Actual available audio device/input/output state and selected route.
- Buffer configuration and hardware sample rate, with clear distinction between requested and granted values.
- Recording options if capture is supported.
- Autosave interval, media storage and recovery options.
- Export configuration.
- Engine version, CPU load, underruns, clipping and recent errors.
- Accessible labels and usable controls at phone scale.

Do not render placeholder controls as working settings. Current source includes a no-op `Automation on render` switch; this must be wired to a real setting or removed until supported.

## 6. Android-first product boundary

For the current milestone, Android is the only release target. Keep shared C++ and Flutter code portable where practical, but do not spend release-critical time polishing iOS packaging before Android functionality and device QA pass.

The iOS scaffold can remain in the repository, but it is not an acceptance target for this milestone. A later iOS release will require a macOS/Xcode build, signing, device tests and App Store checks.

## 7. Backend and online services

No backend is required for the first local-first release. Do not add login, accounts, cloud sync, telemetry, marketplace or payment infrastructure to the critical path.

Possible future services (not v1 requirements): cloud backup/sync, account-based license management, online preset/plugin distribution and team collaboration. Each must have a separate privacy, security, cost and data-retention design before implementation.

## 8. Out of scope until separately approved

- Third-party native plugin hosting (VST/AU or arbitrary shared libraries).
- Cloud rendering and collaboration.
- Account registration and cloud project sync.
- AI sound generation or cloud AI features.
- iOS App Store release for this milestone.
- Claims of full broadcast compliance until delivery measurements and independent tests support them.

## 9. First-release acceptance summary

The Android product is eligible for release consideration only when a new user can:

1. Create a session and understand its audio/time settings.
2. Import supported media from any user-selected accessible location.
3. Place media into a track and see a correct waveform.
4. Edit clips accurately and undo/redo.
5. Play back the arrangement with stable real-device audio output.
6. Mix tracks and master output using readable, accurate controls.
7. Apply and hear the included DSP effects.
8. Save, close, reopen and recover a project without losing data.
9. Export to a user-selected destination and verify the exported file.
10. Understand all unsupported or deferred capabilities without misleading UI.

See `DHWONI_ENGINEERING_ROADMAP.md` and `DHWONI_RELEASE_REQUIREMENTS.md` for implementation order and gates.
