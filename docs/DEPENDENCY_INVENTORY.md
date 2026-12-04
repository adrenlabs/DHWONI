# Dependency Inventory

Every component that ends up in a shipped APK/IPA is listed here with an
explicit status. A dependency is not approved merely because it appears in this
file. Verified against `app/pubspec.lock`, `app/.flutter-plugins-dependencies`
and `engine/third_party/` on 2026-12-01.

## Direct runtime dependencies

| Component | Purpose | Version | License | Platforms | Linkage | Modifications | Status |
|---|---|---|---|---|---|---|---|
| Flutter SDK (`flutter`) | UI runtime, Material widgets, Impeller renderer | 3.50.1 (engine rev 4d35714800) | BSD-3-Clause | Android, iOS | Compiled into `libflutter.so` / `Flutter.framework` | None | **Approved** |
| `path_provider` | App documents / cache directories | 2.1.6 | BSD-3-Clause | Android, iOS, desktop | Dart + federated platform packages | None | **Approved** |

## Direct dev dependencies (not shipped)

| Component | Purpose | Version | License | Status |
|---|---|---|---|---|
| `flutter_lints` | Static analysis ruleset | 5.0.0 | BSD-3-Clause | Approved (dev only) |
| `flutter_test` | Widget/unit test harness | SDK | BSD-3-Clause | Approved (dev only) |

## Transitive runtime dependencies

Pulled in automatically; all resolved versions are pinned in `pubspec.lock`.

| Component | Version | License | Ships in APK | Notes |
|---|---|---|---|---|
| `path_provider_android` | 2.3.1 | BSD-3-Clause | Yes | Android implementation |
| `path_provider_foundation` | 2.6.0 | BSD-3-Clause | iOS only | iOS implementation |
| `path_provider_linux` / `_windows` | 2.2.2 / 2.3.0 | BSD-3-Clause | No | Desktop only |
| `path_provider_platform_interface` | 2.1.3 | BSD-3-Clause | Yes | Plugin interface |
| `jni` | 1.2.1 | BSD-3-Clause | Yes | Transitively required by the Flutter tooling/plugin graph; ships `libdartjni.so` |
| `jni_flutter` | 1.1.0 | BSD-3-Clause | Yes | Same graph |
| `jni_util` | 1.0.0 | BSD-3-Clause | Yes | Same graph |
| `material_color_utilities` | 0.13.0 | Apache-2.0 | Yes | Theme colour maths |
| `plugin_platform_interface` | 2.1.8 | BSD-3-Clause | Yes | Plugin interface |
| `objective_c` | 9.6.4 | BSD-3-Clause | iOS only | Not in the Android APK |
| `ffi` | 2.2.0 | Apache-2.0 | No | Present in the test graph only; the app marshals UTF-8 and allocates through libc itself |
| `meta`, `collection`, `vector_math`, `characters`, `async`, `path`, `clock`, `matcher`, `test_api`, `leak_tracker*` | various | BSD-3-Clause / Apache-2.0 | Mostly tree-shaken | Part of the Flutter/Dart core graph |

## Vendored native sources (compiled into `libdhwoni_engine.so`)

| Component | Version | License | Modifications | Status |
|---|---|---|---|---|
| `dr_wav.h` | single-header, v0.13.x | Public domain **or** MIT-0 (chosen: MIT-0) | None; warnings suppressed with `#pragma` at the include site | Approved |
| `dr_flac.h` | single-header | Public domain **or** MIT-0 (chosen: MIT-0) | None | Approved |
| `dr_mp3.h` | single-header | Public domain **or** MIT-0 (chosen: MIT-0) | None | Approved |

The `dr_*` headers are never modified — the build wraps the include in
`#pragma GCC diagnostic push/pop`, which keeps the vendored files byte-identical
to upstream and auditable.

## Bundled fonts

| Font | Files | License | Source |
|---|---|---|---|
| Inter Tight | `InterTight.ttf` (variable) | SIL Open Font License 1.1 | Google Fonts repository (`ofl/intertight`) |
| Space Grotesk | `SpaceGrotesk.ttf` (variable) | SIL Open Font License 1.1 | Google Fonts repository (`ofl/spacegrotesk`) |
| IBM Plex Mono | `IBMPlexMono.ttf`, `IBMPlexMonoMedium.ttf`, `IBMPlexMonoSemiBold.ttf` | SIL Open Font License 1.1 | Google Fonts repository (`ofl/ibmplexmono`) |

OFL 1.1 permits bundling inside a larger work as long as the fonts are not sold
on their own and the copyright notice travels with them; the notices are
reproduced in `THIRD_PARTY_NOTICES.md`, which is the file to extend if a future
build embeds fonts in another form.

## Review checklist

- [x] Exact source repository verified (pub.dev + upstream Google Fonts)
- [x] Exact versions pinned (`pubspec.lock` committed; Flutter SDK pinned in `.metadata`)
- [x] License texts inspected for every shipped package
- [x] Direct dependencies inspected
- [x] Transitive dependencies inspected (`flutter pub deps --style=compact`)
- [x] Commercial/closed-source compatibility reviewed (no copyleft in the shipped graph)
- [x] Android compatibility evidenced by an actual APK build and inspection
- [ ] iOS compatibility evidenced by an actual iOS build (pending a macOS runner)
- [x] Security and maintenance status reviewed (all packages current, Dart-team owned)
- [x] Attribution and NOTICE obligations recorded in `THIRD_PARTY_NOTICES.md`
- [x] Local patches documented (none outside our own sources)
- [x] Third-party notices updated
