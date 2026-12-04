# Dhwoni app layer

The Flutter shell around `engine/`. The engine owns the document, the mixer and
the audio thread; the app only issues intents and paints what the engine reports.
Nothing in `app/lib` re-implements DSP, timing or format logic.

## Layer map

```
app/lib
├── main.dart                    DhwoniApp + MaterialApp, boots SessionController
├── screens/
│   ├── boot_gate.dart           spinner -> workspace, or the engine's own error
│   ├── workspace_shell.dart     top bar, transport bar, tab bar
│   ├── edit_workspace.dart      monitor, ruler, track lanes, tool row, inspector
│   ├── mixer_screen.dart        channel strips + master strip
│   ├── plugins_screen.dart      insert chain and parameter editor
│   ├── browser_screen.dart      imported assets, on-disk audio, import
│   └── settings_screen.dart     project/transport/export/engine panels
├── widgets/
│   ├── console.dart             console primitives (panel, toggle, fader, meter)
│   ├── track_row.dart           one timeline lane with header + clips
│   └── waveform_painter.dart    peak painting, fades, overview downsampler
├── state/
│   ├── session_controller.dart  single source of UI truth (ChangeNotifier)
│   ├── engine_service.dart      typed wrapper over the C ABI
│   └── project_model.dart       read model of the engine document JSON
├── ffi/engine_bindings.dart     raw dart:ffi declarations + native allocator
├── audio/native_audio.dart      MethodChannel('dhwoni/audio')
└── theme/tokens.dart            colour / type / spacing / motion tokens
```

## Threading model

```
 Dart isolate                       Android writer thread (NativeAudio.kt)
 ------------                       ---------------------------------------
 dwh_engine_create  --+
 transport / edits    |- same dwh_engine* -> dwh_process_realtime -> PCM16 -> AudioTrack
 Dart control calls  --+             (JNI: nativeRenderPcm16)
```

* The audio callback never enters the Dart isolate. JNI renders straight into a
  `jshort[]` that the writer thread hands to `AudioTrack`.
* Dart only issues control calls, which the engine serialises against the mixer
  mutex; the mixer publishes a new timeline by adopting the pending document at
  the top of the render block.
* `SessionController` polls transport and meters every 80 ms for the UI. That
  poll is display-rate, not audio-rate, and never blocks rendering.

## Data flow for a UI edit

1. A control calls an intent on `SessionController` (`setTrackGain`, `moveClip`,
   `setEffectParam`, ...).
2. The controller calls `EngineService.applyEdit({...})` with the engine's own
   edit-op JSON. Validation and the undo group happen inside the engine.
3. The controller re-reads `dwh_project_save_json` into a `ProjectModel` and
   notifies listeners; widgets repaint from the new immutable model.

The app never mutates a model in place, so a rejected edit shows the engine's
error in the banner and the UI stays consistent with the document.

## Audio session behaviour

* `AudioServicePlugin` requests `AUDIOFOCUS_GAIN` when the stream opens and
  abandons it on stop.
* Focus loss -> `dwh_session_interruption(engine, 1)`: the engine pauses and
  feeds silence. The writer thread keeps running, so playback resumes instantly
  when focus returns.
* Device add/remove -> `dwh_session_route_changed`: DSP tails (reverb, delay) are
  reset so no stale content survives a route change.
* The granted hardware rate is read back from `AudioTrack.sampleRate` and passed
  to `dwh_set_hardware_sample_rate`; a mismatch is reported by the engine rather
  than silently resampled.

## Build

The app builds the engine itself through CMake; there is no second copy of the
sources.

```bash
cd app
flutter build apk --debug            # or --release
```

`android/app/build.gradle.kts` points `externalNativeBuild.cmake.path` at
`engine/CMakeLists.txt`. The engine emits `libdhwoni_engine.so`, which is the
name both the FFI bindings and `NativeAudio.kt` load.

Standalone engine build (used by the FFI tests, no Gradle involved):

```bash
cd engine
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DDHWONI_BUILD_TESTS=ON
ninja -C build -j2
./build/tests/dhwoni_tests
```

Cross-compiling the engine alone for a device (fast sanity check of the JNI
bridge without Gradle):

```bash
cd engine
cmake -S . -B build-android -G Ninja \
  -DCMAKE_TOOLCHAIN_FILE=$ANDROID_HOME/ndk/27.2.12479018/build/cmake/android.toolchain.cmake \
  -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-30 \
  -DCMAKE_BUILD_TYPE=Release -DDHWONI_BUILD_TESTS=OFF
ninja -C build-android
```

## Tests

```bash
cd engine && ./build/tests/dhwoni_tests     # 88 native tests
cd app    && flutter test                   # widget + FFI integration
```

`app/test/engine_service_test.dart` loads the real `libdhwoni_engine.so`
(`DHWONI_ENGINE_PATH` overrides the path) and exercises ABI version, document
round-trip, undo, effect parameters, the realtime callback path, media import,
peaks and an end-to-end render to WAV. It skips itself when the library has not
been built.

## Dependency policy

Only MIT and Apache-2.0 runtime dependencies. `path_provider` is the sole
runtime package; UTF-8 marshalling and the native allocator are implemented
locally against libc rather than pulling in `package:ffi`.

> **Licence correction (2026-12-02).** This paragraph previously described
> `path_provider` as MIT. It is **BSD-3-Clause**, as recorded in
> `docs/DEPENDENCY_INVENTORY.md` and `THIRD_PARTY_NOTICES.md`, which cite the
> actual licence text. The earlier statement was a documentation error, not a
> licensing change. BSD-3-Clause is outside the MIT + Apache-2.0 allowlist, which
> is why the policy conflict in `DHWONI_RELEASE_REQUIREMENTS.md` §6 remains open
> and blocking — see conflict C8 in `REQUIREMENT-TRACEABILITY-MATRIX.md`.

## iOS

The engine and the UI are shared; only the audio output path and the App Store
packaging differ.

```
app/ios/Runner
├── DhwoniEngine.h / .mm        Objective-C++ wrapper over the C ABI (ARC-safe)
├── DhwoniAudioPlugin.h / .mm   AVAudioEngine source node + AVAudioSession
├── AppDelegate.swift           registers the plugin with the Flutter engine
└── Runner-Bridging-Header.h    exposes the plugin to Swift
app/ios/dhwoni_engine.podspec   builds engine/ as a static framework
app/ios/Podfile                 adds that pod and pins C++20 for all pods
```

How it differs from Android:

| | Android | iOS |
|---|---|---|
| Who pulls the engine | Java writer thread (`AudioTrack.write`) | Core Audio render block (`AVAudioSourceNode`) |
| Engine instance | Created in Dart (FFI), handle passed over `attachEngine` | Created natively by `createEngine`, because the render block needs an owner that outlives it |
| Transport clock | `dwh_transport_seek`, JS-style push model | same engine, pulled by the HAL |
| Interruptions | `AudioFocus` + `onPause` → `dwh_session_interruption` | `AVAudioSessionInterruptionNotification` |
| Route changes | `AudioDeviceCallback` | `AVAudioSessionRouteChangeNotification` + `AVAudioEngineConfigurationChangeNotification` |
| Session category | `USAGE_MEDIA` / `CONTENT_TYPE_MOVIE` | `AVAudioSessionCategoryPlayback`, 5.8 ms IO buffer |
| Background audio | n/a | `UIBackgroundModes: audio` in `Info.plist` |

`SessionController` picks the right sequence at boot:
`NativeAudio.platformOwnsEngine` is true on iOS, so `createEngine` runs before
`start` and `attachEngine` is Android-only.

### Verifying the iOS bridge without a Mac

`tools/ios-check/check_ios_bridge.sh` compiles `DhwoniEngine.mm` and
`DhwoniAudioPlugin.mm` as Objective-C++ against minimal stub headers
(`tools/ios-check/apple-stub/`) using clang in ARC mode with the iOS runtime.
This cannot replace an Xcode build, but it does catch the mistakes that would
otherwise only surface on a macOS runner: wrong C-ABI signature, a bad message
send, ARC violations in the render block, or a missing nullability annotation.

```bash
tools/ios-check/check_ios_bridge.sh   # → IOS_BRIDGE_CHECK_OK
```
