# Dhwoni Android Release Requirements

**Document status:** Draft release gate; not an announcement of release readiness  
**Release focus:** Android-first  
**iOS:** Deferred to a later milestone.

## 1. Release principles

- A debug-key APK is a development/test artifact, not a Play Store release artifact.
- Successful compilation does not prove working audio I/O, safe import, project recovery or acceptable UX.
- Every published artifact must be traceable to a source commit, dependency set, toolchain and test record.
- User data must not be lost silently. Unsupported content must fail clearly and safely.
- Release claims must match what was tested on real devices.

## 2. Current source status and known blockers

This section reflects the supplied source ZIP and its `DEVELOPMENT_STATUS.md`, supplemented by independent source inspection and a native-engine rebuild during the review.

| Area | Current evidence | Release status |
|---|---|---|
| C++ engine | Independently rebuilt from extracted ZIP; native test result 88/88 PASS | Pass for host engine baseline only |
| Dart/FFI | Source status reports 14 tests passing; not rerun in this review pass | Needs reproduction |
| Android APK | Source status reports three ABI APKs built and verified, but signed with Android debug key | Not production-signed |
| Physical Android audio | Source status says no device/emulator available; audible output/routing/latency unverified | Blocking |
| Android file import | Browser only lists app `Documents/media`; no SAF picker | Blocking |
| Recording/input | Current Android bridge is output-oriented; real input recording not established | Blocking if advertised |
| Project browser | No complete create/open/rename/duplicate/backup/delete browser; boot restores autosave/default project | Blocking for polished first-use workflow |
| UI quality | Current screens and control sizing are prototype-level; user reports missing controls and cramped UI | Blocking |
| iOS | Bridge source and syntax check reported; no Xcode build/device validation | Deferred, not an Android blocker |
| Release signing | Debug signing reported in `app/android/app/build.gradle.kts` | Blocking |
| Store AAB | `flutter build appbundle` and Play pre-launch report reported as not started | Blocking |
| License policy | Actual shipped dependency inventory conflicts with the declared allowlist | Blocking until owner decision |

## 3. Build and artifact requirements

### 3.1 Android build matrix

- Build `arm64-v8a` for the main Android audience.
- Build `armeabi-v7a` only if 32-bit support is an intentional product target and is tested.
- Build `x86_64` only if emulator/Chromebook or other product support is required.
- Produce a signed Android App Bundle (AAB) for Google Play.
- Produce APKs for internal QA where useful; label them clearly as QA builds.
- Verify package ID, version name/code, minSdk, targetSdk, native libraries and permissions.
- Confirm every artifact contains the correct native engine ABI and no unintended ABI payload.

### 3.2 Signing and secrets

- Create a production upload key under owner-controlled custody.
- Store keystore and passwords outside source control and agent prompts.
- Use CI secret storage or secure local signing configuration.
- Keep a protected offline backup and recovery procedure for signing credentials.
- Never put a keystore, private key, passwords, access tokens or signing config with secrets in the ZIP or GitHub repository.
- Verify signatures and document certificate fingerprints.
- Establish Play App Signing and upload-key rotation/recovery procedure as required by the chosen Play Console setup.

### 3.3 Reproducibility and integrity

For every release candidate, record:

- Git commit SHA and clean/dirty working-tree status.
- Flutter, Dart, JDK, Gradle, Android SDK/build-tools, NDK and CMake versions.
- Dependency lockfile hash and license/SBOM snapshot.
- Build command and exit code.
- APK/AAB file size and SHA-256.
- Signature verification output.
- Native library ABI and symbol checks.
- Test reports and unresolved failures.
- Release notes and known limitations.

Build the release candidate from a clean source checkout/archive. Do not rely on hidden SDKs, untracked files, previous build directories or machine-specific paths.

## 4. Functional release gates

### 4.1 First-run and project management

- First launch shows a useful Project Browser or guided new-project workflow, not only a default blank session.
- Create/open/rename/duplicate/backup/delete are available and guarded appropriately.
- Autosave interval and recovery behavior are documented and tested.
- Project settings show requested and actual hardware values accurately.

### 4.2 Media intake

- User can pick supported media through Android SAF from Downloads and document providers.
- Import copies or retains media safely with durable access.
- Unsupported formats and corrupt files produce clear actionable messages.
- Media is not silently lost when a provider URI expires or permission is revoked.
- Import is cancellable and robust to low storage, huge files and malformed headers.
- Test actual WAV, AIFF, FLAC and MP3 samples; AAC/M4A stays listed as unsupported unless a working decoder path is implemented and tested.

### 4.3 Editing

- Real media can be placed, played, selected, moved, trimmed, split, slipped, faded, muted and adjusted in gain.
- Zoom, scroll, snapping, playhead and track selection work on touch screens.
- Undo/redo and project save/reopen preserve edits.
- Waveforms represent the actual media and do not block UI/audio threads.

### 4.4 Mixing and processing

- Track gain/pan/mute/solo and master output are audible and measured correctly.
- Insert effects can be added, reordered, edited, bypassed and removed.
- Effect parameter ranges, labels and units are correct.
- Peak/RMS/LUFS displays are not conflated.
- Routing and sends are functionally verified, not just visually represented.

### 4.5 Recording decision

If live recording is included in marketing or UI:

- Microphone permission prompt appears only when needed and explains the feature.
- User can select an input and see a real input meter.
- Record-arm, start/stop and monitoring operate correctly.
- Recording file is finalized, added to project media and survives app interruption/reopen.
- Denied permission and unavailable input devices have clear states.

If these requirements are not met, remove or disable recording claims in the first release.

### 4.6 Export

- Export destination is user-selectable.
- Format/rate/depth/channel options are explicit.
- Cancellation and failure preserve the project.
- Output file is reopened/probed in an independent verification step.
- Sample count, duration, channels, sample rate, bit depth, peak and loudness measurements are recorded as applicable.

## 5. Security and privacy requirements

### 5.1 Threat model scope

Threat-model at minimum:

- Malformed and oversized audio containers.
- ZIP/project archive path traversal, duplicate paths, symlinks and decompression bombs if archives are imported.
- Hostile or malformed project JSON and unbounded nesting/arrays.
- Provider URI/path confusion and revoked permissions.
- File overwrite/path traversal during export.
- Memory exhaustion from long/high-channel/high-rate media.
- Race conditions during import, project close and engine destruction.
- Future plugin code and untrusted preset content.
- Sensitive paths and data leaking through logs or crash reports.

### 5.2 Required controls

- Validate content signatures and parser bounds before decoding.
- Enforce maximum file size, frame count, channel count, sample rate, track/clip/effect count and decompression limits.
- Use app-private storage for managed copies and least-privilege Storage Access Framework permissions.
- Keep source media unmodified; use atomic writes for projects and exports.
- Avoid arbitrary native code loading in the first release.
- Use Android Keystore only when encryption keys are actually required; do not invent a backend or account dependency for local operation.
- Avoid storing secrets; ensure logs redact sensitive paths and tokens.
- Run static analysis, sanitizers, fuzzing and dependency vulnerability checks.
- Maintain a `SECURITY.md` reporting route and an incident-response process before public release.

### 5.3 Security verification

- Unit and regression tests for every fixed parser/storage defect.
- ASan/UBSan host tests for native code where supported.
- Fuzz targets for project JSON, WAV/AIFF/FLAC/MP3 parsers and import metadata.
- Android testing with corrupt, truncated and oversized files.
- Check exported paths and file replacement protections.
- Review Android manifest permissions and exported components.
- No critical/high unresolved security finding at release.

## 6. Dependency, copyright and licensing gate

The current source documents say the dependency allowlist is MIT and Apache-2.0 only, but the current inventory/notices identify additional licenses:

- Flutter SDK and some Flutter ecosystem packages: BSD-3-Clause.
- `path_provider`, `jni`, `jni_flutter`, `jni_util`: listed as BSD-3-Clause.
- `dr_wav`, `dr_flac`, `dr_mp3`: documented as dual Public Domain/MIT-0, with Dhwoni choosing MIT-0.
- Inter Tight, Space Grotesk and IBM Plex Mono: SIL Open Font License 1.1.
- Android NDK C++ runtime: documented as Apache-2.0 with LLVM exceptions / MIT dual licensing.

This conflicts with the narrow MIT + Apache-2.0 policy. A release must not silently ignore that conflict. Owner must either approve an explicit expanded allowlist with exact conditions (for example, BSD-3-Clause, MIT-0 and SIL OFL for fonts) or require replacements. Verify actual exact license files and transitive dependencies, not just the current inventory prose.

Keep these questions separate:

1. **Dhwoni's own source license:** owner has expressed interest in PolyForm Noncommercial or Commons Clause. These are different licensing models; Commons Clause is generally an add-on to a permissive base license and restricts certain commercial activities. Do not combine or apply them without a deliberate selection and legal review. The supplied repository currently has no root `LICENSE` file, so no final choice should be inferred.
2. **Third-party licenses:** these govern their own components and cannot be replaced by Dhwoni's source license.
3. **Marketplace/preset/media content:** any distributed samples, presets, logos or user-contributed content need separate rights and attribution review.

Before publication, include the exact selected project license, copyright notices, third-party notices and any required attribution/NOTICE files. Seek qualified legal review for restrictions on commercial use, downstream redistribution and compatibility.

## 7. User experience and accessibility gates

- No clipped, overlapping or illegibly small controls on supported screen sizes.
- Minimum practical touch targets, labels and numeric values.
- Portrait and landscape layouts tested.
- System font scaling and accessibility semantics checked.
- Controls provide state feedback beyond color alone.
- Important actions are discoverable; no hidden manual file-copy workflow.
- Empty, loading, success, error, unsupported and permission-denied states are designed.
- Hardware-inspired controls are original and geometrically precise; no low-quality AI-generated UI artwork or unlicensed paid-kit assets.
- Screenshot/golden tests complement real-device usability review; they do not replace it.

## 8. Real-device QA matrix

At minimum test:

- One current arm64 Android phone.
- One lower-memory or mid-tier Android phone.
- Relevant Android API levels supported by the selected minSdk/targetSdk policy.
- Built-in speaker/headphone output.
- Wired headset and USB audio interface where available.
- Bluetooth route change and latency behavior where supported.
- Audio focus loss, phone call/interruption, app background/foreground and screen lock.
- Long playback and long editing sessions.
- Low storage and app process termination.
- Import from Downloads and at least one cloud document provider.
- Project save/reopen and backup restore.
- Export destination and file verification.

Record device model, Android version, route, sample rate, buffer, observed latency method, underruns, crash logs and result. Do not claim a low-latency number without a reproducible measurement method.

## 9. Google Play publication checklist

- Owner-controlled Play Console account and app record.
- Package ID, store listing name, icon, feature graphic and screenshots.
- Signed AAB uploaded to internal/closed testing first.
- Privacy policy hosted at a stable public URL.
- Data safety form based on actual SDK/network/data behavior; do not claim no data collection without verifying the complete shipped SDK graph.
- Permission declarations and explanation for microphone/audio access if applicable.
- Content rating, target audience and app access/test credentials if required.
- Play pre-launch report reviewed and blockers fixed.
- Crash/ANR monitoring prepared with a documented privacy policy.
- Release notes and support contact.
- Rollback procedure and previous known-good artifact retained.

Store form requirements and policy deadlines can change; verify current Play Console guidance immediately before submission.

## 10. Release decision states

Use only these labels in status reports:

- **PASS:** implemented and evidence attached.
- **FAIL:** test ran and failed.
- **NOT RUN:** no test evidence exists.
- **BLOCKED:** cannot test due to missing toolchain, device, account or dependency decision.
- **DEFERRED:** intentionally outside the current Android release scope and not advertised.

Do not use “complete”, “production-ready” or “release-ready” based on screenshots or compilation alone.

## 11. Go/no-go rule

Android release is **NO-GO** if any of these remain:

- Production signing unresolved.
- Critical import/save/reopen/export workflow broken.
- Physical-device audio playback and route/interruption tests not completed.
- Recording advertised but not tested end-to-end.
- Critical/high security finding unresolved.
- Dependency license conflict unresolved.
- Missing privacy/store declarations or unverified permissions.
- Major workspace controls are still placeholders or too small/unusable.

The iOS App Store release is not part of this Android go/no-go decision. It will have its own Xcode build, signing, device test and App Store acceptance gates later.
