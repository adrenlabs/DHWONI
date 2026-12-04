# Dhwoni — Google Play store listing copy

Draft listing text for `com.adrenlabs.dhwoni` 1.0.0. Character counts are checked
against Play Console limits where a limit applies.

---

## App title (max 30 characters)

```
Dhwoni: Audio Workstation
```
*25 characters.*

Alternates, all within the limit: `Dhwoni — Multitrack Audio` (26),
`Dhwoni Audio Workstation` (24).

## Short description (max 80 characters)

```
A multitrack audio editor and mixer. Record, edit, mix and export — fully offline.
```
*84 characters — over the limit.* Use this instead:

```
Multitrack audio editor and mixer. Record, edit, mix and export, fully offline.
```
*78 characters.*

## Full description (max 4000 characters)

```
Dhwoni is a multitrack audio workstation built for people who need to get a
recording finished: podcasters, musicians, voice-over artists and anyone editing
dialogue or music on a phone or tablet.

It runs its own audio engine written in C++, not a wrapper around a media player.
Editing is sample-accurate, playback is real-time, and every effect you hear is
processing the audio, not a preset applied afterwards.

EDIT AND ARRANGE
• Multitrack timeline with clip drag, trim, split, fades and crossfades
• Sample-accurate editing with undo and redo throughout
• Trim, move and arrange with a zoomable ruler
• Per-track mute, solo, record-arm and input monitoring

MIX
• Channel strips with gain, pan, mute, solo, bus routing and metering
• Master bus with a limiter and a true-peak safety ceiling
• Peak, RMS and short-term loudness (LKFS) metering, shown as the separate
  measurements they are
• Automation lanes for level and pan
• Buses and output routing

PROCESS
• Parametric EQ, compressor, gate, de-esser, limiter
• Reverb and delay
• High-pass, low-pass and gain
• Reorderable insert chains per track

RECORD
• Record from the device microphone or a connected input
• Choose which input to record from
• Input monitoring so you can hear what you are capturing
• Takes are added straight to the timeline

IMPORT AND EXPORT
• Import WAV, AIFF, FLAC and MP3
• Import progress you can watch, and cancel when you change your mind
• Export WAV at 16, 24 or 32-bit, or 32-bit float, to wherever you choose
• Projects save and autosave, and survive the app being closed unexpectedly

PRIVATE BY DESIGN
• No account, no sign-in, no advertising, no analytics
• The app does not have permission to access the internet at all
• Your audio never leaves your device

BUILT TO BE USED
• Designed for phones and tablets in portrait and landscape
• Console-style interface with high-contrast typography
• Every control performs its real operation

Dhwoni 1.0.0 is an Android release. Recording hardware behaviour varies by
device; see the release notes for the current verification status of physical
device testing.
```

## Categorisation

| Field | Value | Reason |
|---|---|---|
| Application type | Application | Not a game |
| Category | Music & Audio | Studio tool, not a player |
| Tags | audio editor, multitrack, mixer, recording, podcast | — |
| Contact email | support@adrenlabs.com | Must be monitored |
| Privacy policy URL | *owner to host* `docs/PRIVACY_POLICY.md` at a stable public URL | Play requires a public URL; a repo file is not sufficient |

## Graphic assets required before submission

| Asset | Spec | Status |
|---|---|---|
| App icon | 512×512 PNG, 32-bit | Source art exists (`app/brand-source/logo.svg`); 512×512 export **not yet produced** |
| Feature graphic | 1024×500 PNG/JPEG | **Not produced** |
| Phone screenshots | min 2, 16:9 or 9:16 | **Not produced** — must be captured from a running build |
| Tablet screenshots | min 2 (if tablet supported) | **Not produced** |
| Short description | 80 chars | Drafted above |
| Full description | 4000 chars | Drafted above |

Screenshots and the feature graphic are deliberately **not** fabricated here. Store
policy requires them to represent the actual application, so they must be captured
from a real build; inventing mockups would produce a listing that misrepresents
the product.

## Claims checklist

Verified before submitting — each line is a claim the listing makes:

- [x] "does not have permission to access the internet" — no `INTERNET` permission in the manifest
- [x] "no advertising, no analytics" — no such SDK in the 52-package lock graph
- [x] "Import WAV, AIFF, FLAC and MP3" — capabilities reported by the engine
- [x] "Export WAV at 16, 24 or 32-bit, or 32-bit float" — export options in settings
- [x] "Peak, RMS and short-term loudness" — three distinct meters (A-08)
- [x] "survive the app being closed unexpectedly" — autosave and crash recovery, tested
- [ ] "Recording hardware behaviour varies by device" — **must stay in the listing** until physical-device verification is complete; removing it would overstate verified support
