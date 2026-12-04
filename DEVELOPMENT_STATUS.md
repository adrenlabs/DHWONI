# Development status — Dhwoni 1.0.0

Last verified: **2026-12-01** (Asia/Kolkata) on the Linux build sandbox:
2 vCPU, 1.9 GiB RAM + 4 GiB swap, Debian 13, Flutter 3.50.1 / Dart 3.14.0,
Android SDK 36.0.0, build-tools 36.0.0, NDK 27.2.12479018, JDK 17 (Temurin).

This file records what has actually been *built and inspected*, not what is
planned. Anything not verified is listed under "Not verified" rather than
assumed.

---

## 1. Source tree

Complete and preserved. 129 tracked files (excluding build output):

| Area | Files | State |
|---|---|---|
| `engine/` (C++20 core, DSP, timeline, media, render, C ABI, JNI) | 50 C/C++ + CMake | Complete, builds clean with `-Wall -Wextra -Werror` |
| `engine/tests/` (harness + 6 suites) | 8 | 88 assertions, all passing |
| `engine/third_party/` (`dr_wav`, `dr_flac`, `dr_mp3`) | 3 | Vendored unmodified |
| `app/lib/` (Dart UI, state, FFI) | 17 | Analyzer clean (0 errors, 0 warnings) |
| `app/test/` | 2 | 14 tests, all passing |
| `app/android/` (Kotlin, manifest, gradle) | 15 | Builds real APKs |
| `app/assets/fonts/` | 5 | Inter Tight, Space Grotesk, IBM Plex Mono (OFL 1.1) |
| `docs/` | 4 | Architecture, app layer, dependency inventory, licence policy |
| Root | README, THIRD_PARTY_NOTICES, .gitignore, tools/ | Updated |

## 2. Native engine

```
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DDHWONI_BUILD_TESTS=ON
ninja -C build -j2 && ./build/tests/dhwoni_tests
```

* `RESULT passed=88 failed=0`
* Benchmark: 47.2× realtime, 0.226 ms per 256-frame block (2 vCPU sandbox;
  the same binary measured 103.5× on an idle host).
* Tool selftest: tone peak −12.04 dB, mix peak −2.00 dB (unchanged).

## 3. Android Gradle memory — root cause and fix

**Root cause** (confirmed from the kernel log, not guessed):

```
Out of memory: Killed process 3479 (java) total-vm:3686240kB anon-rss:932088kB
```

Gradle's Kotlin-DSL compilation and the Kotlin compiler were both running inside
a single JVM on a host with 1.9 GiB of RAM and no swap. The OOM killer took the
daemon mid-build, which Gradle reports as "daemon disappeared unexpectedly".

**Fixes applied, none of which weaken the build:**

1. `org.gradle.jvmargs=-Xmx900m -XX:MaxMetaspaceSize=512m`, `workers.max=1`,
   `parallel=false` — the daemon no longer over-commits the host.
2. `kotlin.compiler.execution.strategy=daemon` with
   `kotlin.daemon.jvmargs=-Xmx768m` — the Kotlin compiler moved **out** of the
   Gradle JVM into its own process, so its heap is released between modules
   instead of accumulating.
3. `org.gradle.caching=true` — a failed build resumes from the cache instead of
   recompiling the Kotlin DSL scripts (~2.5 min each time).
4. Build sandbox: 4 GiB swap added. Build-host-side only; nothing in the project
   depends on it.
5. Disk pressure (the other failure mode: `No space left on device` during
   `extractReleaseNativeSymbolTables`) resolved by pruning duplicate NDK 28 and
   the Gradle build cache.

The build is **not** trimmed for memory at the expense of correctness: the same
CMake project, the same NDK, the same minify settings, all three ABIs.

## 4. APKs — built and inspected

### Debug (all ABIs in one APK)

`app-debug.apk` — 156 MB, built with `flutter build apk --debug`.

### Release (split per ABI)

| APK | Size | versionCode | native-code |
|---|---|---|---|
| `app-arm64-v8a-release.apk` | 18 MB | 2001 | arm64-v8a |
| `app-armeabi-v7a-release.apk` | 16 MB | 1001 | armeabi-v7a |
| `app-x86_64-release.apk` | 20 MB | 4001 | x86_64 |

Inspected with `aapt2 dump badging`, `unzip -l`, `apksigner verify`:

* `package: com.adrenlabs.dhwoni`, `versionName 1.0.0`, `compileSdk 36`,
  `targetSdk 36`, `application-label: Dhwoni`
* Contents per APK: `libapp.so` (AOT Dart), `libflutter.so`, `libdhwoni_engine.so`,
  `libc++_shared.so`, `libdartjni.so`, `classes*.dex`,
  `assets/flutter_assets/NOTICES.Z`
* `libdhwoni_engine.so` present in **all three** release APKs
  (arm64-v8a 515,144 B stripped; armeabi-v7a 732,268 B; x86_64 1,382,272 B)
* `apksigner verify`: v1/v2/v3 signatures verify.

> **Release signing is NOT production-ready.** The release APKs are signed with
> the Android **debug** key (`CN=Android Debug`) because
> `app/build.gradle.kts` still uses the template's
> `signingConfig = signingConfigs.getByName("debug")`. A Play Store build needs a
> real upload keystore — see "Open items".

## 5. JNI / native libraries per ABI

Built directly with the NDK (independent of Gradle):

| ABI | ELF | Size | `Java_*` exports | `dwh_*` exports |
|---|---|---|---|---|
| arm64-v8a | ELF 64-bit LSB, ARM aarch64 | 10.1 MB (unstripped) | 4 | 46 |
| armeabi-v7a | ELF 32-bit LSB, ARM EABI5 | 7.9 MB (unstripped) | 4 | 46 |
| x86_64 | ELF 64-bit LSB, x86-64 | 9.2 MB (unstripped) | 4 | 46 |

JNI entry points (identical triple for every ABI):

```
Java_com_adrenlabs_dhwoni_NativeAudio_nativeRenderPcm16
Java_com_adrenlabs_dhwoni_NativeAudio_nativeSessionInterruption
Java_com_adrenlabs_dhwoni_NativeAudio_nativeRouteChanged
Java_com_adrenlabs_dhwoni_NativeAudio_nativeVersion
```

The 46 `dwh_*` symbols exported by each Android `.so` were diffed against the
host build: **0 differences** for all three ABIs.

## 6. Dart FFI verification

`app/test/engine_service_test.dart` loads a real shared library through
`dart:ffi` (no mocks) and exercises the whole boundary.

**14 tests, all passing:**

*audio path*
1. realtime blocks carry signal, not silence (peak > 0.05, ≤ 1.0)
2. interruption silences output, pauses transport, and recovery resumes audio
3. route change preserves transport position and keeps rendering
4. export writes a playable WAV (48 kHz, 2 ch, correct frame count, non-silent)
   that re-imports successfully

*engine ABI*
5. ABI version 1, FLAC + MP3 capability bits set
6. default project mirrors into the model (8 tracks, master limiter, format v2)
7. edits round-trip and undo restores the previous document
8. effect parameter edits reach the document
9. transport advances only on pulled blocks; pause/seek behave
10. meter snapshot returns 8 track meters and a CPU load
11. WAV import → clip placement → peak pyramid → render to disk

Plus 3 widget/theme/timecode tests (10 → 14 total with the audio-path suite).

**Verification route:** the suite is executed against the **host** build
(`engine/build/libdhwoni_engine.so`), which exports the identical 46-symbol ABI
as all three packaged Android libraries. The Android `.so` files cannot be
loaded by a glibc host process — they link bionic `liblog.so` — so the packaged
libraries are verified by (a) symbol-identical ABI diff against the library that
the tests do exercise, and (b) on-device execution, which is still pending.

## 7. Audio behaviour verification

| Concern | Evidence |
|---|---|
| Playback produces audio | FFI test 1 and 4 (realtime peak, rendered WAV peak > −60 dBFS) |
| Interruption | FFI test 2: engine emits pure silence while interrupted, transport pauses, audio resumes on release |
| Interruption does not kill the writer thread | `NativeAudio.onSessionInterruption` only forwards to the engine; the writer loop is owned by `start`/`stop` |
| Routing | `AudioServicePlugin` registers an `AudioDeviceCallback`; add/remove calls `dwh_session_route_changed`, which resets DSP tails. FFI test 3 proves transport and rendering survive a route change |
| Audio focus | `requestAudioFocus` / `abandonAudioFocusRequest` around `start`/`stop`; focus loss maps to the interruption path |
| Hardware rate | `NativeAudio.currentSampleRate()` reads back `AudioTrack.sampleRate`; the value goes to `dwh_set_hardware_sample_rate` |
| Export | FFI test 4: WAV on disk, re-probed, re-imported |

**Not verified:** actual audible output on a physical device, speaker/headset
switching, and Bluetooth codec latency. No Android device or emulator can run in
this sandbox (no KVM).

## 8. Licences and notices

`docs/DEPENDENCY_INVENTORY.md` and `THIRD_PARTY_NOTICES.md` rewritten from
"nothing integrated" to the real shipped graph:

* Flutter SDK + `path_provider` (BSD-3-Clause), `material_color_utilities`
  (Apache-2.0), `jni`/`jni_flutter`/`jni_util` (BSD-3-Clause, transitive),
  `libc++_shared` (Apache-2.0 WITH LLVM-exception / MIT).
* `dr_wav` / `dr_flac` / `dr_mp3`: dual public-domain / MIT-0; Dhwoni uses
  MIT-0, files unmodified.
* Fonts: Inter Tight, Space Grotesk, IBM Plex Mono — all SIL OFL 1.1, with the
  full OFL text and per-font copyright lines recorded.
* Flutter's own `NOTICES.Z` ships inside every APK.

No copyleft component is linked into the shipped binaries.

## 9. Export / packaging check

`tools/export_project.sh` produces `dhwoni-<date>-src.tar.gz` and then
*verifies it*: it extracts the archive and opens 34 required files, refusing to
report success if any is missing or if `local.properties` (machine-specific) was
exported.

* Result: `EXPORT_OK`, 124 files, 17 Dart + 2 test Dart + 50 C/C++.
* The extracted archive was then built from scratch in a clean directory:
  `cmake` + `ninja` + `dhwoni_tests` → **88/88 passing**. This proves the export
  is genuinely self-contained and not relying on leftover build state.

## 10. Open items before v1.0.0 release

| # | Item | Status |
|---|---|---|
| 1 | Release keystore + `signingConfigs.release`; remove debug-key signing | **Blocking** |
| 2 | On-device validation (playback, interruption, routing, latency) | **Blocking** |
| 3 | iOS: scaffolded, AVAudioSession + AVAudioSourceNode bridge written, podspec + Podfile wired; **not compiled** — needs a macOS runner with Xcode | **Partial** |
| 4 | `flutter build appbundle` + Play pre-launch report | Not started |
| 5 | Automated UI/widget coverage of the five screens | Partial (theme + boot gate only) |
| 6 | Migrate `package:flutter/material.dart` → `material_ui` (15 deprecation infos from Flutter 3.50) | Non-blocking |
| 7 | Bump `flutter_lints` 5 → 6 | Non-blocking |

## Reproducing this verification

```bash
# toolchain: Flutter 3.50.1 + JDK 17 + Android SDK 36 + NDK 27.2 (any install works)
# engine + native tests
cd engine && cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release \
  -DDHWONI_BUILD_TESTS=ON && ninja -C build -j2 && ./build/tests/dhwoni_tests
# dart tests (FFI suite needs the shared library built above)
cd ../app && flutter pub get && flutter analyze && flutter test
# APKs
flutter build apk --debug
flutter build apk --release --split-per-abi
# export + verify
../tools/export_project.sh ../dist
```

---

# Addendum — iOS integration (same session, 2026-12-01)

## What was added

| File | Purpose |
|---|---|
| `app/ios/` (scaffold) | `flutter create --platforms=ios`; Flutter tooling rewrote `lib/main.dart` with the template, which was then restored from the project's own source |
| `app/ios/Runner/DhwoniEngine.h/.mm` | Objective-C++ wrapper over the C ABI: create/destroy, render, interruption, route, hardware rate. ARC-safe, engine owned by the wrapper |
| `app/ios/Runner/DhwoniAudioPlugin.h/.mm` | Method channel `dhwoni/audio` (`createEngine`, `attachEngine`, `start`, `stop`, `hardwareSampleRate`, `isRunning`) backed by `AVAudioEngine` + `AVAudioSourceNode` |
| `app/ios/Runner/AppDelegate.swift` | Registers the audio plugin alongside `GeneratedPluginRegistrant` |
| `app/ios/Runner/Runner-Bridging-Header.h` | Exposes the plugin header to Swift |
| `app/ios/Runner/Info.plist` | `UIBackgroundModes: audio` |
| `app/ios/dhwoni_engine.podspec` | Compiles `engine/` sources as a static framework (C++20) — one copy of the engine for both platforms |
| `app/ios/Podfile` | Adds the engine pod, pins C++20 and iOS 13 for every pod |
| `app/lib/audio/native_audio.dart` | Now platform-aware: `createEngine` on iOS, `attachEngine` on Android |
| `app/lib/state/session_controller.dart` | Boots the right sequence per platform via `NativeAudio.platformOwnsEngine` |
| `tools/ios-check/` | `check_ios_bridge.sh` + stub headers so CI can syntax-check the bridge without macOS |

## Verification performed

* `tools/ios-check/check_ios_bridge.sh` → **IOS_BRIDGE_CHECK_OK**. Both `.mm`
  files compile as Objective-C++ in ARC mode (`-fobjc-runtime=ios-15.0 -fblocks
  -Wall -Wextra`) with zero errors and zero warnings. This checks the C-ABI
  usage, message sends, blocks capture semantics and ARC rules.
* The check found and fixed four real defects before they reached a Mac:
  1. `outputNode.outputFormatForBus(0)` was parsed as a *property* access — a
     compile error in any real Xcode build. Replaced with bracketed syntax and a
     proper fallback to 48 kHz.
  2. `setActive:…error:nil` / `setPreferredSampleRate:…error:nil` passed `nil` to
     an `NSError **` parameter; now each call uses its own error variable so the
     failures are observable.
  3. `size_t` was used without `<cstddef>`/`<cstring>`.
  4. Instance variables had been placed in a class extension (illegal for
     fragile-ABI classes); they are now in the `@implementation` block.
* Android re-verified **after** the iOS work: `flutter analyze` clean,
  `flutter test` 14/14, and all three release APKs rebuilt with
  `libdhwoni_engine.so` present.

## What is NOT verified for iOS

* **No Xcode build.** This sandbox is Linux; `xcodebuild` and CocoaPods do not
  exist here. The podspec, Podfile, AppDelegate wiring and Swift bridging header
  are written but have never been compiled by Xcode.
* **No runtime audio.** `AVAudioSourceNode` interleaved buffer handling,
  `AVAudioSessionCategoryPlayback` behaviour and Bluetooth/AirPlay routing are
  reasoned through but untested.
* **No simulator or device run**, no `flutter build ipa`, no App Store
  validation, no provisioning profile.

A macOS runner is required for all of the above; nothing in the Linux build can
substitute for it.

## Real-device validation — still blocked

`adb devices` returns empty and `/dev/kvm` does not exist, so neither a physical
Android device nor an emulator can run in this environment. Items 2 (on-device
audio), and the iOS device work, need a real host with USB debugging or an Apple
developer account.

---

# REV-02 Addendum — 2026-12-01 (SAF media import)

Status vocabulary per `DHWONI_RELEASE_REQUIREMENTS.md` §10: PASS / FAIL / NOT RUN / BLOCKED / DEFERRED.

## What changed in this revision

**SAF (Storage Access Framework) media import — implemented.**

| Item | Evidence | Status |
|---|---|---|
| System document picker (`ACTION_OPEN_DOCUMENT`, multi-select, `audio/*`) | `FileImportPlugin.kt`; `android.intent.action.OPEN_DOCUMENT` present in release dex | **PASS** (build-level) |
| Import copies to app-private storage; project never holds a transient URI | `importOne()` → `filesDir/media/inbox`, unique destinations | **PASS** (code) |
| Content-signature validation, not extension | `AudioSniffer` — RIFF/RF64 WAVE, `fLaC`, `FORM…AIFF/AIFC`, ID3/MPEG sync | **PASS** (code) |
| Size bounding before transfer (512 MiB) | `MAX_BYTES` check against `OpenableColumns.SIZE` and during stream | **PASS** (code) |
| Duplicate detection | SHA-256 of copied bytes vs inbox | **PASS** (code) |
| Path-traversal-safe filenames | `sanitize()` strips separators/control chars | **PASS** (code) |
| AAC/M4A refused rather than falsely advertised | `AudioSniffer` returns null; no ADTS branch | **PASS** (code) |
| UI: prominent IMPORT action, per-file failure reporting, honest empty state | `browser_screen.dart`, `_HeaderAction`, `MediaPicker` | **PASS** (code) |
| Off-UI-thread copy | import runs on a worker `Thread`, result posted to UI thread | **PASS** (code) |
| **Actual import from a real device/Downloads** | no device or emulator available | **NOT RUN** |

## Verification actually executed

| Check | Command | Result |
|---|---|---|
| Static analysis | `flutter analyze --no-pub` | **0 errors** (23 infos, pre-existing style/deprecation) |
| Dart/FFI tests | `flutter test` | **14/14 PASS** |
| Native tests | `./build/tests/dhwoni_tests` | **88/88 PASS** |
| Release build, 3 ABIs | `flutter build apk --release --split-per-abi` | **`RELEASE_DONE rc=0`** |
| SAF code packaged | `apkanalyzer dex packages` + dex string scan | `dhwoni/files`, `pickAudio`, `probeLimits`, `OPEN_DOCUMENT`, `media/inbox`, `fLaC`, `AIFC`, `RF64` all present |
| Source archive integrity | `unzip -t`, independent rebuild | clean, **88/88** from extracted copy |

## Newly discovered finding (pre-existing, not introduced here)

`AudioServicePlugin` does **not** appear as a separate class in the release dex —
including in the original v1.0.0 APK shipped earlier. It is **R8-merged into
`MainActivity`**; the `dhwoni/audio` channel name, `attachEngine`, `requestAudioFocus`
and `registerAudioDeviceCallback` strings are all present in the dex, so the audio
bridge is functional. Recorded so a future audit does not mistake this for a
stripped plugin.

## Still open — unchanged by this revision

| Blocker | Status |
|---|---|
| GitHub repository inspection / push | **BLOCKED** — GitHub connector unavailable in this environment |
| Project Browser (create/open/rename/duplicate/backup/delete) | **NOT RUN** — not implemented |
| Audio input capture / recording | **NOT RUN** — no `AudioRecord`; must be deferred and not advertised |
| Production signing (owner keystore) | **BLOCKED** — no keystore; APKs remain debug-signed |
| Signed AAB | **NOT RUN** — never built |
| Physical-device QA (audio, routing, interruption, SAF end-to-end) | **BLOCKED** — no device, no `/dev/kvm` |
| Dependency licence policy conflict (BSD-3-Clause / MIT-0 / SIL OFL vs MIT+Apache-2.0) | **BLOCKED** — requires owner decision |
| Root `LICENSE` file | **NOT RUN** — owner has not selected a model |
| `docs/PROJECT_FORMAT.md` | **NOT RUN** — still absent |
| Hardware control component library (M6) | **NOT RUN** |
| Automation editing UI (P1) | **DEFERRED** |

Nothing above is claimed as complete.

## Phase 3 & 4 — 2026-12-02 (Project lifecycle + all workspaces resizable)

**Evidence**
- Flutter: **146 pass / 0 fail / 1 skip** (skip = FFI test needs a built `.so`).
- `flutter analyze`: **0 errors, 0 warnings** (46 infos, all the SDK's own
  `material.dart` deprecation notice).
- Native: **90 passed / 0 failed** (`ctest` + `dhwoni_tests`), engine untouched.

**Phase 3 — project lifecycle (R-PROJ-01…09)**
- `ProjectRepository` + `ProjectSummary`/`MissingAsset`/`RecentProject`:
  list/create/save/duplicate/backup/delete/rename/findMissingMedia/relink,
  all atomic, never overwriting on create, hostile names sanitised.
- Crash recovery: `writeResume` → `recovery/last-session.dhwproject` with a
  `.dhwbak` generation, validated as JSON before it is ever offered (a torn
  crash copy is rejected, not handed to the engine). Clean-exit marker
  suppresses the offer after a normal shutdown.
- Autosave: 30 s timer + debounced writes on lifecycle transitions.
- Recents: newest-first, de-duplicated, dead entries pruned.
- Migration: `project_migration.dart` closes PROJECT_FORMAT.md **D4** —
  v1→v2 (clip `offset`→`start`, linear→dB, implicit master bus), newer
  versions refused, unknown fields preserved, input never mutated.
- Media: `relink` copies replacements into `media/inbox` and rewrites the
  asset (stale checksum dropped, rollback on failed rewrite).

**Phase 4 — workspaces (R-WS-01)**
- MIX, FX, MEDIA and SET moved onto `WorkspaceSplit` + `WorkspacePresets`;
  EDIT already had it. All five verified at 320/360/390/844 dp.

**Defects found and fixed this cycle**
1. `BrowserScreen._refresh` listed `Documents/media` non-recursively while the
   native importer writes to `Documents/media/inbox` — a successful import
   showed an empty folder. Now recursive; covered by `media_browser_test.dart`.
2. `AtomicFile.readWithRecovery` only rejects *empty* files, so a half-written
   crash copy would have been offered for restore. Recovery now validates JSON
   and falls back to the backup generation.
3. `ProjectRepository.create` wrote a name that disagreed with the file name.
4. `SessionController.undo/redo` returned `void`, making it impossible to tell
   the user the document could not be restored; now returns `bool`.
5. `pumpAndSettle` deadlock: the browser's async `initState` never resolves
   under fake async. Tests now alternate real-time slices with pumps.

**Still open (unchanged blockers)**: production keystore, physical device,
licence allowlist (B-1/B-2/B-3/B-4), signed APK/AAB.

## Phase 5 — 2026-12-02 (tactile hardware UI + FX chain)

**Evidence**
- Flutter: **174 pass / 0 fail / 1 skip**; `flutter analyze` **0 errors, 0 warnings**.
- Native: **90 passed / 0 failed**, after replacing a tautological reorder
  assertion (see below).

**Tactile controls (R-DS-07, R-MIX-02/03)**
- `lib/widgets/rotary_knob.dart` — functional encoder: 270° sweep, spring
  detent, machined body/bezel/hub, indicator line, `Semantics` value.
  Position-based drag tracking, so touch slop no longer eats the first ~18 px
  of a gesture (a delta-summed knob silently loses most of a small pan move).
- `ConsoleFader` rebuilt: console taper with unity at 78 % of throw, unity
  detent landing on exactly 0 dB, recessed slot + gradient cap, `Semantics`.
- Mixer: pan is a detented encoder; faders open/close undo groups and trigger a
  debounced autosave.

**FX chain (R-FX-01/02/03/05)**
- Insert browser offering exactly the ten effect types the engine builds.
- Long-press an insert → MOVE EARLIER / MOVE LATER / BYPASS / REMOVE, all real
  engine ops; ADD disabled at the engine's own 12-insert cap.
- `resetEffectParam` restores each parameter's own default (not zero).

**Defects found and fixed this cycle**
1. Native `edit_effects_add_move_remove` asserted `effects[1].id ==
   effects[1].id` — a tautology, so reorder was never actually verified.
   Replaced with a real ordered comparison and **teeth-proven**: stubbing
   `move_effect` yields 89/1, restoring yields 90/0.
2. `move_effect` existed in the engine but no Dart code could reach it.

**Environment note**: the sandbox reset twice mid-cycle (full filesystem
restore, no files lost). Toolchain re-provisioned at the project's exact SDK
(Flutter 3.50.1); cmake re-installed via pip.


---

## 10. Repository import and CI status — 2026-12-04

The supplied Dhwoni 1.0.0 source archive was imported into
`adrenlabs/DHWONI` on branch `main` by commit
`68c9791` (`chore: import DHWONI 1.0.0 source snapshot`). This is the
repository import commit, not the source archive's manifest commit.

Verified in this session:
- The GitHub repository reports `main` with the imported source commit.
- On the user's Debian ARM64 environment, the native C++20 engine built and
  its test executable reported `RESULT passed=159 failed=0`.
- A GitHub Actions workflow was added at
  `.github/workflows/android-debug.yml` to run native tests, Flutter analysis
  and tests, and build the Android ARM64 debug APK.

Not yet verified:
- The GitHub Actions workflow has not yet produced a run for the import or
  workflow commit.
- Flutter analysis and Flutter tests have not yet been run against this import
  in CI.
- No Android APK artifact has yet been produced or inspected from this
  repository workflow.
- Physical-device audio QA remains separate from a successful compile.

Do not interpret earlier status sections in this file as evidence for the
current imported snapshot where their file counts, test counts, toolchain
versions, or signing setup differ. The current source and latest CI run are
authoritative for this import.
