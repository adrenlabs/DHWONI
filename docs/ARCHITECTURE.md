# Dhwoni Architecture (Initial Proposal)

**Status:** Proposed baseline. Implementation details must be validated with small prototypes before they become permanent interfaces.

## 1. Product boundary

Dhwoni is a sound design and audio post-production workstation, not a general-purpose music composition DAW.

Primary workflows:
- Dialogue editing and ADR
- Foley and production effects
- Sound effects and backgrounds
- Music placement and editorial
- Layered sound design
- Multitrack mixing, buses, routing, and automation
- Monitoring and delivery/export

## 2. Application layers

### Flutter / Dart
Owns:
- Navigation and application state
- Project browser and project metadata UI
- Timeline, clip and track interaction
- Mixer and plugin UI
- Waveform and analysis visualization
- User preferences and accessibility

Flutter must not perform real-time DSP or block the UI isolate with long-running native operations.

### Shared C++20 engine
Owns:
- Audio graph and processing scheduler
- Playback transport and timeline evaluation
- Track, clip, bus, and routing model
- DSP processing and effect hosting boundary
- Audio buffer management
- Offline rendering and export pipeline
- Metering and analysis data production
- Real-time-safe communication with the UI layer

The engine must not depend on Flutter headers or UI classes.

### Platform audio adapters
Android:
- Oboe as the initial candidate for low-latency audio I/O.
- Android-specific device and lifecycle handling stays in the Android adapter.

iOS:
- Core Audio / AVAudioEngine integration must be evaluated for the required low-latency and routing behavior.
- Apple-specific device and lifecycle handling stays in the iOS adapter.

The engine consumes and produces platform-neutral audio buffers. Platform adapters connect those buffers to the operating system audio APIs.

## 3. Dart/native boundary

Expose a small, versioned C ABI over the C++ engine. Do not expose C++ classes, templates, STL containers, exceptions, or compiler-specific ABI details directly to Dart.

Initial boundary responsibilities:
- Engine create/destroy
- Engine version and capability query
- Project open/close
- Transport commands
- Audio device/session lifecycle commands
- Track and clip metadata queries
- Meter and playhead snapshots
- Error retrieval

Use opaque handles and explicitly documented ownership rules. Avoid per-sample or per-buffer Dart FFI calls. Audio callbacks must remain entirely native.

Evaluate Flutter's current FFI package/build-hook workflow and FFIgen for generated bindings. Confirm the selected workflow against the pinned Flutter SDK before implementation.

## 4. Real-time audio rules

The real-time audio callback must not:
- Allocate or free memory
- Perform file, network, or database I/O
- Acquire blocking mutexes
- Wait on futures, condition variables, or UI threads
- Log synchronously
- Call Dart or Flutter
- Perform unbounded work

Use preallocated buffers, bounded queues, lock-free or carefully bounded communication, and explicit ownership/lifetime rules. Non-real-time threads prepare commands and assets; the audio thread consumes prepared state.

## 5. Project format and persistence

Use SQLite for project metadata only where relational querying and transactions are useful. Large media assets should be stored as managed files, not embedded by default.

Define a versioned project manifest/schema with:
- Project format version
- Stable IDs for tracks, clips, buses, and assets
- Media references and checksums
- Timeline timebase and sample-rate metadata
- Routing and automation data
- Plugin/effect identifiers and parameter state
- Migration strategy

Never make a project format migration destructive. Preserve unknown fields where feasible.

## 6. Build targets

Android:
- Flutter Android runner
- Android NDK and CMake for native engine
- Per-ABI native builds; universal APK and Play Store AAB are packaging outputs

iOS:
- Flutter iOS runner
- Xcode toolchain and Apple SDKs for compilation, signing, and IPA export
- CMake may build shared C++ sources, while Xcode remains the iOS build/signing environment

A Linux/Colab environment can be used for source work and Android builds when the required SDK/NDK toolchain is configured. It cannot produce a signed iOS IPA; that requires macOS and Xcode.

## 7. Proposed source layout

The exact layout may change after the first prototype.

```text
DHWONI/
  app/
    lib/
      app/
      features/
      shared/
    test/
  engine/
    CMakeLists.txt
    include/dhwoni/
    src/
      core/
      timeline/
      graph/
      dsp/
      analysis/
      render/
      io/
      platform/
        android/
        ios/
    tests/
  packages/
    dhwoni_engine_ffi/
  docs/
  third_party/
  tools/
  .github/
```

Third-party source should be vendored only when required. Prefer pinned, reproducible package or CMake dependencies with recorded versions and hashes.

## 8. Validation gates

Before calling a phase complete:
- Build the affected target(s).
- Run relevant unit and integration tests.
- Record exact commands, toolchain versions, and outputs.
- Check memory ownership, thread safety, and real-time constraints.
- Verify all newly introduced dependency licenses and notices.
- Test at least one physical Android device for audio I/O before claiming low-latency support.
- Keep iOS compatibility claims separate until an Xcode build and device test are available.
