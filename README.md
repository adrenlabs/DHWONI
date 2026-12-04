# DHWONI

DHWONI is a mobile-first professional audio post-production and sound-design workstation.

The current repository contains a Flutter/Dart application, a shared C++20 audio engine, Android and iOS platform scaffolding, project persistence, tests, and engineering documentation.

## Workspaces

- EDIT
- MIX
- FX
- MEDIA
- SET

## Architecture

- **Application UI:** Flutter and Dart
- **Audio engine:** C++20
- **Native boundary:** C ABI exposed through Dart FFI
- **Native build:** CMake and Android NDK
- **Android audio:** native Android audio APIs
- **iOS:** platform adapter and project scaffold; iOS build is not covered by Android CI

The real-time audio path is native. The audio callback must not call Dart, allocate memory, block, perform I/O, or synchronously log.

## Build

See [BUILD.md](BUILD.md) for the pinned toolchain and local build commands.

GitHub Actions workflow: [Android debug APK](.github/workflows/android-debug.yml). It builds the native engine, runs Flutter checks, and produces an Android ARM64 debug APK artifact. A workflow definition is not proof of a successful build; check the run and artifact.

## Engineering status

See [DEVELOPMENT_STATUS.md](DEVELOPMENT_STATUS.md), [docs/DEVICE_QA_CHECKLIST.md](docs/DEVICE_QA_CHECKLIST.md), and [docs/UNIFIED-ROADMAP.md](docs/UNIFIED-ROADMAP.md). Build, automated test, and physical-device QA status are tracked separately.

## Licensing

DHWONI's original source code is not granted an open-source license by this repository's public visibility. Third-party components retain their own licenses and notices. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) and [docs/DEPENDENCY_INVENTORY.md](docs/DEPENDENCY_INVENTORY.md).
