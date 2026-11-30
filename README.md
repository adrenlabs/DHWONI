# Dhwoni

Dhwoni is a mobile-first sound design and audio post-production workstation for Android and iOS.

The product is intended for professional post-production workflows: dialogue and ADR, Foley, production effects, sound effects, backgrounds, music, sound design, mixing, routing, automation, monitoring, and export.

## Planned technology

- **Application UI:** Flutter and Dart
- **Shared audio engine:** C++20
- **Dart/native boundary:** C-compatible API exposed through Dart FFI
- **Native build system:** CMake
- **Android audio I/O:** Oboe / Android native audio APIs
- **iOS audio I/O:** Core Audio through a platform adapter
- **Project metadata:** SQLite, with a versioned project format

## Repository status

This repository is at the initial planning/bootstrap stage. No production audio engine or application implementation is claimed to exist yet.

## Development principles

1. Reuse mature components instead of rewriting solved functionality.
2. Accept third-party dependencies only after verifying their exact license and dependency tree.
3. MIT and Apache-2.0 are the approved third-party licenses.
4. Keep the shared audio engine independent of Flutter UI code.
5. Keep platform-specific audio I/O behind narrow adapters.
6. Treat real-time audio safety, deterministic tests, and measurable performance as release requirements.
7. Do not claim a build or test passed without recorded evidence.

## Licensing

The repository is public for collaboration and development visibility. **No license is granted to Dhwoni's own source code unless a separate license file is added by the copyright holder.** Third-party components retain their own licenses and notices.

See [Third-party dependency policy](docs/THIRD_PARTY_POLICY.md) and [Architecture](docs/ARCHITECTURE.md).
