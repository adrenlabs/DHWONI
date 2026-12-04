# Dhwoni Brand Assets

**Status:** integrated in REV-03
**Source of record:** `app/brand-source/logo.svg` — the owner-supplied official logo, unmodified.

---

## 1. Source asset

| Property | Value |
|---|---|
| File | `app/brand-source/logo.svg` |
| Bytes | 8,796 |
| SHA-256 | `414dc0d395cd65dabd4e0551c1a5fadbffa874b96ab779e1cdb19608d0f1a66e` |
| viewBox | `0 0 1930 1930` |
| Structure | 6 arc paths (amber `#FDBB59`, stroke 29), 1 circle (blue `#5271FF`, r 241.5), 3 rounded rects (white) |
| Background | transparent |
| Artwork bounds | 966 × 836 units, centred at (965, 965) |
| Max radial extent | 483 units from centre (exactly half the artwork width) |

The file is stored byte-for-byte as received. It is never edited in place.
`sha256sum` of the in-repo copy matches the Drive original.

## 2. How assets are produced

`app/brand-source/generate_icons.py` rasterises the SVG with **cairosvg** — an
SVG-conformant renderer. This matters: ImageMagick's built-in SVG reader silently
drops the arc paths and produces a logo with **no sound waves**. That was caught
during this integration and is the reason the pipeline is pinned to cairosvg.

The script only ever:
1. rasterises the SVG at 2× the target size,
2. crops to the transparent bounds (no artwork lost — the bounds are the artwork),
3. scales uniformly by the longest edge (aspect ratio cannot change),
4. centres it on the target canvas,
5. downsamples to the final size.

It never recolours, rotates, stretches, crops into the artwork, or adds effects.

### Background treatment

Two asset families are opaque and therefore need a plate:

* legacy launcher icon — flat `#121417` (`DwhColors.background`)
* adaptive background layer — flat `#121417`

`#121417` was chosen because both brand colours clear it comfortably: amber
`#FDBB59` and blue `#5271FF` are the two lightest elements in the mark. The mark
is **never** placed on the background layer; the plate carries no artwork.

Transparent-background assets (adaptive foreground, splash mark, Flutter logo)
keep the source transparency untouched.

## 3. Generated assets

| Asset | Location | Sizes |
|---|---|---|
| Legacy launcher | `res/mipmap-*/ic_launcher.png` | 48, 72, 96, 144, 192 |
| Adaptive foreground | `res/mipmap-*/ic_launcher_foreground.png` | 108, 162, 216, 324, 432 |
| Adaptive background | `res/mipmap-*/ic_launcher_background.png` | 108, 162, 216, 324, 432 |
| Adaptive descriptor | `res/mipmap-anydpi-v26/ic_launcher.xml` | — |
| Splash mark | `res/drawable-*/splash_logo.png` | 128, 192, 256, 384, 512 |
| Flutter brand asset | `assets/branding/logo.png`, `logo@2x.png` | 512, 1024 |

## 4. Adaptive icon safe zone — measured, not assumed

Android masks adaptive icons; only the central **72dp of the 108dp layer** is
guaranteed visible.

- Foreground fill ratio: **0.56**
- Measured max radial extent inside the 72dp viewport: **121.7 px** of a **144 px** mask radius
- Radial margin: **22.3 px (15.5%)**

Result: the artwork fits inside the strictest mask (full circle) with margin to
spare, and is therefore safe for every OEM mask shape.

## 5. Integration points

| Location | Reference |
|---|---|
| Launcher icon | `AndroidManifest.xml` → `android:icon="@mipmap/ic_launcher"` |
| Round icon | `AndroidManifest.xml` → `android:roundIcon="@mipmap/ic_launcher_foreground"` |
| Launch screen | `res/drawable/launch_background.xml` + `drawable-v21` — logo centred on `@color/console_background` |
| Boot screen (in-app) | `lib/screens/boot_gate.dart` → `BrandLogo(height: 96)` |
| About panel | `lib/screens/settings_screen.dart` → `BrandLogo(height: 72)` + version |
| Widget | `lib/widgets/brand_logo.dart` |

`BrandLogo` sizes from a single dimension and derives the other from the source
aspect ratio, so a caller cannot stretch the mark. If the asset were ever missing
it renders nothing rather than substituting a placeholder logo.

## 6. Verification performed

| Check | Method | Result |
|---|---|---|
| SVG is well-formed | XML parse | PASS |
| Full artwork renders (arcs present) | cairosvg vs ImageMagick comparison | PASS |
| Artwork centred in source | bbox centre (965.0, 965.0) vs canvas centre (965, 965) | PASS |
| Aspect ratio preserved | uniform scale in generator | PASS |
| Fits circular adaptive mask | radial measurement, 15.5% margin | PASS |
| All densities legible | rendered comparison 48→192 px | PASS |
| Assets present in built APK | extracted `res/*.png` from shipped APK | PASS |
| Adaptive descriptor correct | `aapt2 dump xmltree res/BW.xml` → background/foreground/monochrome | PASS |
| Manifest wiring | `aapt2 dump badging` → `application-icon` per density | PASS |
| Flutter asset bundled | `AssetManifest.bin` lists `assets/branding/logo.png` | PASS |
| Flutter asset byte-identical | extracted from APK, SHA-256 equal | PASS |
| Downloadable from Drive | re-downloaded, SHA-256 match | PASS |

## 7. Not verified

- **No physical Android device.** Launcher masking, splash scaling and in-app
  rendering were verified by simulation and by extracting assets from the built
  APK — not by installing the app on hardware. Requirement 8 of the instructions
  asks for on-device visual confirmation; that remains **NOT RUN** because no
  device or emulator is available in this environment.
- Monochrome (themed icon) reuses the colour foreground, so Android's themed-icon
  tinting may render it flat. This is a known Android behaviour for adaptive
  icons that declare a coloured foreground as monochrome; it does not affect the
  normal launcher icon. Left as-is rather than shipping a guessed silhouette,
  which would mean redrawing the owner's artwork.
