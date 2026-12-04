# Dhwoni 1.0.0 — release notes

**Version:** 1.0.0 (versionCode 1)
**Package:** `com.adrenlabs.dhwoni`
**Date:** 2026-12-03
**Status:** see *Release status* below before distributing

---

## What Dhwoni is

A multitrack audio workstation for Android: record, edit, mix and export, with a
C++ audio engine rather than a wrapped media player. Fully offline.

## First release

This is the first release. Everything below is in 1.0.0.

**Editing** — multitrack timeline, clip drag/trim/split, fades and crossfades,
sample-accurate positioning, undo and redo across every operation.

**Mixing** — channel strips with gain, pan, mute, solo and bus routing; master bus
with limiter and true-peak ceiling; peak, RMS and short-term loudness metering;
automation lanes for level and pan.

**Processing** — parametric EQ, compressor, gate, de-esser, limiter, reverb,
delay, high-pass, low-pass and gain, in reorderable per-track insert chains.

**Recording** — microphone and connected-input capture, input device selection,
input monitoring, takes added straight to the timeline. If the input runs at a
different sample rate than the project, the take is recorded at the device's rate
and converted on import rather than refused.

**Media** — import WAV, AIFF, FLAC and MP3 with progress and cancellation; export
WAV at 16, 24 or 32-bit, or 32-bit float.

**Projects** — autosave and crash recovery; a project survives the app being
killed unexpectedly.

**Privacy** — no account, no advertising, no analytics, and no `INTERNET`
permission. Audio never leaves the device.

## Release status

| Gate | State |
|---|---|
| Native engine tests | **159 / 159 passing** (also 159/159 under ASan + UBSan) |
| Flutter tests | **583 / 583 passing**, `flutter analyze` clean |
| Android APK / AAB | **not built** — no Android SDK in the build environment |
| Signing | **not configured** — no release keystore exists |
| Physical-device QA | **not performed** — no device available in this environment |

Read the next section before treating any of this as a distributable release.

## Known limitations in 1.0.0

Documented rather than hidden. None of these is a silent failure.

1. **Physical-device testing has not been completed.** All verification is by
   automated suite plus a QA build. Recording, monitoring, latency and route
   changes have not been measured on real hardware. The store listing says so.

2. **iOS is deferred.** A scaffold and bridge exist but there is no iOS build. iOS
   is not an Android release gate.

3. **Android release artefacts are not produced in this environment.** Building
   an APK or AAB requires an Android SDK; signing requires a keystore that does
   not exist yet. The build configuration, signing strategy and the exact commands
   are documented in `docs/RELEASE_NOTES.md` § Signing, so the artefacts can be
   produced on a machine with the SDK. They have **not** been built or uploaded.

4. **Sample-rate mismatch on record is converted, not native.** Recording at a
   non-project rate costs one sample-rate conversion on import. This is deliberate
   and avoids changing the project rate under the user.

5. **A known minor defect remains:** a parameter change made in the same audio
   block as an effect-chain change can lag by one block (`mixer.cpp`
   `effect_param`). It is inaudible in normal use and not release-blocking; it is
   recorded here because it is real.

## Signing

**No keystore exists and none has been created.** Release signing requires an
owner-custodied keystore; generating one without the owner would create a key that
nobody controls and that cannot be used to update the app later. This is an owner
decision, not an engineering one.

When a keystore exists, signing is configured through `app/android/key.properties`
(git-ignored, never committed) feeding `build.gradle.kts`. Passwords and key
material must never be committed, packaged, or pasted into build logs. The release
build must be verified with `apksigner verify` and the AAB with `jarsigner -verify`
before upload.

## Verification of any produced artefact

An artefact is only release-ready when all of the following have actually been
run against the exact files being shipped:

1. `flutter test` — 583 passing
2. native suite — 159 passing, and the ASan/UBSan suite clean
3. `apksigner verify --print-certs` on the APK: the certificate is the owner's
   release certificate, not the debug key
4. `jarsigner -verify` on the AAB
5. Install on a physical device, launch, import a file, edit, export, record a
   take, force-close and reopen the project
6. SHA-256 checksums recorded for the shipped files

Point 5 has not been done. Until it has, this is a QA build.

## Support

support@adrenlabs.com
