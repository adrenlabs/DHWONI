# BUILD.md — Dhwoni 1.0.0

Everything needed to build this archive from scratch. Written from the toolchain
that was actually used to produce a working debug and release APK, not from
aspiration.

---

## 1. Identity of this source

| Field | Value |
|---|---|
| Project | Dhwoni — Multitrack Audio Workstation |
| Version | `1.0.0+1` (`app/pubspec.yaml`) |
| Git commit | `9a065cb33625a9787214729c9e41109a078f506b` |
| Short SHA | `9a065cb` |
| Package / applicationId | `com.adrenlabs.dhwoni` |
| Tracked files | 330 |
| Working tree | clean (archive produced from `git archive HEAD`) |

The commit SHA is the authority. If a file here disagrees with the repository at
that SHA, the repository wins.

## 2. Toolchain requirements

These are the versions this source was built and tested with.

| Component | Version | Notes |
|---|---|---|
| Flutter | **3.50.1** (stable) | Framework rev `ae9b586f34`, engine `4d35714800` |
| Dart | **3.14.0** | `environment: sdk: ^3.14.0` |
| JDK | **17** (Temurin 17.0.13 tested) | JDK 11 will **not** work: Gradle 9.5 and the Kotlin `jvmTarget = JVM_17` reject it |
| Gradle | **9.5.0** (wrapper) | Provided by `app/android/gradle/wrapper/`; do not substitute |
| Android Gradle Plugin | **9.3.1** | `app/android/settings.gradle.kts` |
| Kotlin | **2.4.20** | same file |
| Android SDK Platform | **36** (`compileSdk = 36`) | Build tools `36.0.0` |
| Android NDK | **28.2.13676358** | Required by the `jni` / `jni_flutter` plugins; `build.gradle.kts` pins it |
| CMake (SDK) | **3.22.1** with bundled Ninja | Android's CMake package, not the system one |
| Host CMake (desktop engine build) | 3.22 or newer | Any recent version |
| Min SDK / Target SDK | see `app/android/app/build.gradle.kts` (`flutter.minSdkVersion` / `compileSdk = 36`) | |

### Android SDK packages to install

```
platform-tools
platforms;android-36
build-tools;36.0.0
ndk;28.2.13676358
cmake;3.22.1
```

Via command-line tools:

```bash
export ANDROID_HOME=$HOME/android-sdk
yes | sdkmanager --sdk_root="$ANDROID_HOME" --licenses
sdkmanager --sdk_root="$ANDROID_HOME" \
  "platform-tools" "platforms;android-36" "build-tools;36.0.0" \
  "ndk;28.2.13676358" "cmake;3.22.1"
```

`cmake;3.22.1` is required because Gradle's external native build looks for Ninja
**inside the SDK CMake folder**. If it reports `[CXX1416] Could not find Ninja`,
that package is missing — a system-wide `ninja` on `PATH` is not enough.

## 3. Native engine (no Android needed)

The C++ engine builds and tests on any Linux host with CMake and a C++20 compiler.

```bash
cd engine
cmake -S . -B build -DDHWONI_BUILD_TESTS=ON
cmake --build build -j2
./build/tests/dhwoni_tests
```

Expected: `RESULT passed=159 failed=0`.

Sanitizer run (recommended; this is how several defects were found):

```bash
cmake -S . -B build-asan -DDHWONI_BUILD_TESTS=ON \
  -DCMAKE_BUILD_TYPE=Debug \
  -DCMAKE_CXX_FLAGS="-fsanitize=address,undefined -fno-omit-frame-pointer"
cmake --build build-asan -j2
ASAN_OPTIONS=detect_leaks=0 UBSAN_OPTIONS=print_stacktrace=1 ./build-asan/tests/dhwoni_tests
```

Expected: 159 passing, no sanitizer reports.

## 4. Flutter app

```bash
cd app
flutter pub get
flutter analyze          # expected: 0 errors
flutter test             # expected: 583 passing
```

The FFI tests need the engine library. Point the test runner at it:

```bash
DHWONI_ENGINE_PATH="$PWD/../engine/build/libdhwoni_engine.so" flutter test
```

Without that variable the engine-dependent tests **skip** and the suite reports
fewer tests. A skip is not a pass — check the count.

## 5. Android build

```bash
cd app
export ANDROID_HOME=/path/to/android-sdk
export JAVA_HOME=/path/to/jdk-17
flutter build apk --debug --target-platform android-arm64
```

Output: `app/build/app/outputs/flutter-apk/app-debug.apk`.

For a release build you must supply your own keystore — see §6.

## 6. Release signing — OWNER ACTION REQUIRED

**There is no keystore in this archive, and none was ever generated.** This is
deliberate: a signing key created by anyone other than the app owner can never be
used to update the app, so generating one would produce a key nobody controls.

The build is configured to **refuse** to produce a release APK without a keystore
rather than fall back to the debug key (a debug-signed release cannot be uploaded
to Play and cannot be updated). If you run `flutter build apk --release` now you
will get:

```
No release keystore configured. Create android/key.properties with storeFile,
storePassword, keyAlias and keyPassword. Refusing to build a release that would
be signed with the debug key.
```

To enable release builds, create the keystore yourself:

```bash
keytool -genkeypair -v \
  -keystore ~/dhwoni-release.jks \
  -alias dhwoni \
  -keyalg RSA -keysize 4096 -validity 10000
```

Then create `app/android/key.properties` (**git-ignored — never commit it**):

```properties
storeFile=/absolute/path/to/dhwoni-release.jks
storePassword=...
keyAlias=dhwoni
keyPassword=...
```

Recommended permissions: `chmod 600 app/android/key.properties ~/dhwoni-release.jks`.

Verify what you built:

```bash
flutter build apk --release --target-platform android-arm64
$ANDROID_HOME/build-tools/36.0.0/apksigner verify --print-certs \
  app/build/app/outputs/flutter-apk/app-release.apk
```

The certificate DN must be **yours**, not `CN=Android Debug`.

For Play, build an App Bundle instead:

```bash
flutter build appbundle --release
jarsigner -verify app/build/app/outputs/bundle/release/app-release.aab
```

## 7. Known build limitations

1. **R8 is disabled** for 1.0.0 (`isMinifyEnabled = false`, `isShrinkResources = false`).
   It is not needed for correctness; it exhausted JVM Metaspace while shrinking the
   Flutter embedding on a 2 GB build machine. Re-enable on a larger runner if APK
   size matters.
2. **Building on ~2 GB RAM is painful but possible.** The Gradle daemon, the Kotlin
   compiler and Dart's AOT frontend compete for memory; the AOT frontend was
   OOM-killed repeatedly. `app/android/gradle.properties` is already tuned small
   (`-Xmx256m`, workers 1, no daemon). On 2 GB, close other processes first. On a
   normal 8 GB machine these settings are simply conservative and harmless.
3. **Ninja must come from `cmake;3.22.1`** in the SDK (§2).
4. **iOS is not built.** A scaffold and bridge exist; there is no iOS build and iOS
   is not an Android release gate.
5. **No physical-device testing has been done.** All verification is automated.
   See `docs/DEVICE_QA_CHECKLIST.md`.
6. **Desktop (Linux) targets are not configured** — clang/GTK are absent from the
   build environment used here.
7. **First build is slow** (several minutes): the engine is compiled by CMake inside
   Gradle, and Flutter compiles the engine for each target ABI.
8. `app/android/local.properties` is **intentionally absent** — Flutter regenerates
   it from your SDK path on `flutter pub get`.


## 8. Repository CI: Android debug APK

The repository workflow is
`.github/workflows/android-debug.yml`. It runs on pushes affecting the app,
engine, build guide, or workflow, and can also be started manually with
`workflow_dispatch`.

The workflow pins Flutter 3.50.1 / Dart 3.14.0, Temurin JDK 17, Android SDK
Platform 36, Build Tools 36.0.0, NDK 28.2.13676358, and SDK CMake 3.22.1.
It builds and tests the native engine on the Linux host, runs Flutter analysis
and tests with the host engine library available, then builds an Android
`arm64-v8a` debug APK. The APK is uploaded as a GitHub Actions artifact named
`dhwoni-1.0.0-debug-android-arm64` for 14 days.

A workflow file being present does not mean the workflow passed. Record a
successful run and inspect its artifact before claiming an APK is built.
This CI workflow is for a debug APK only; it does not create or use a production
release keystore.
