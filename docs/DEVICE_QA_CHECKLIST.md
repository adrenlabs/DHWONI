# Dhwoni 1.0.0 — device testing checklist

**Nothing on this list has been executed on physical hardware.** Every item is a
test to run, not a result. No claim of device verification is made anywhere in
this project.

Source commit: `9a065cb` · Version `1.0.0+1` · Package `com.adrenlabs.dhwoni`

---

## 0. Before you start

- [ ] Record the device: manufacturer, model, SoC, RAM, Android version, build number.
- [ ] Build a QA APK: `flutter build apk --debug --target-platform android-arm64`
      (or `--split-per-abi` and install the matching ABI).
- [ ] Install: `adb install -r app-debug.apk` (expect the "unknown sources" prompt
      if installing from a file manager).
- [ ] `adb logcat -c` then `adb logcat | grep -i dhwoni` in a second terminal.
- [ ] Note the audio route in use: speaker / wired headset / Bluetooth / USB.

Record the actual numbers you observe. "Works" without a number is not evidence.

## 1. Launch and first run

- [ ] App launches without a crash to the workspace, not a blank or black screen.
- [ ] No engine error banner on the start screen.
- [ ] Default project shows 8 tracks and a master bus with a limiter.
- [ ] Rotate to landscape: layout adapts, nothing clipped, no overflow stripes.
- [ ] Rotate back. Layout still correct (this was a real defect once).
- [ ] Kill the app from recents and relaunch: project state is preserved.

## 2. Import

- [ ] Import a WAV from device storage via the file picker.
- [ ] Import a FLAC and an MP3 — both decode and appear on the timeline.
- [ ] Import a 30+ MB file: a progress bar advances and is not stuck at 0 %.
- [ ] Press CANCEL mid-import: it stops, and **no partial clip appears** on the timeline.
- [ ] Import several files at once: the counter advances `done/total`.
- [ ] Import a corrupt/non-audio file: a readable refusal, **no crash**.

## 3. Editing

- [ ] Drag a clip: it moves, and it lands where you left it after release.
- [ ] Trim from both edges. Split at the playhead. Delete a clip.
- [ ] Undo everything back to empty, then redo forward. State must match exactly.
- [ ] Zoom in/out: waveform remains correct and does not blur into a solid block.
- [ ] Two-finger gesture on a fader: the value must **not** jump (a mid-touch
      second finger previously made −6 dB leap to −54 dB).
- [ ] Fades and crossfades render audibly.

## 4. Playback and mixing

- [ ] Play: audio is audible, starts promptly, no clicks at start.
- [ ] Move a fader during playback: level changes, no glitch or dropout.
- [ ] Mute/solo: correct tracks mute and solo.
- [ ] Pan a track hard left/right: audible and correct.
- [ ] Meters move and match what you hear. Peak, RMS and LKFS readouts are
      **different numbers** and none is a copy of another.
- [ ] Master limiter: a hot mix does not clip (watch the CLIP indicator).
- [ ] Seek repeatedly during playback: no crash, no runaway position.

## 5. Effects

- [ ] Insert EQ: a gain change on a band is audible and measurable.
- [ ] Insert compressor: peaks come down, the signal is not silenced.
- [ ] Insert a high-pass: low end disappears (confirm, don't assume).
- [ ] Reorder the insert chain: order actually changes the sound.
- [ ] Bypass an effect: the sound returns to unprocessed.
- [ ] Re-open the project: effect settings survived.

## 6. Recording (needs a microphone)

- [ ] First record press asks for the microphone permission. Decline: recording
      is refused with a clear message, and import/edit/export still work.
- [ ] Grant permission: recording starts, the input meter moves.
- [ ] Monitor: you hear yourself (use headphones to avoid feedback).
- [ ] Stop: the take is written, imported and placed on the timeline.
- [ ] Play back the take: it is your voice, not silence, not distorted.
- [ ] Record while the project rate differs from the device rate: the take is
      still recorded, and a banner states both rates (e.g. "44100 Hz … converted").
- [ ] Unplug a headset mid-take: no crash; note what happens to routing.
- [ ] Take a phone call mid-take: audio focus is handled; note the behaviour.
- [ ] Record 60+ seconds: no dropouts, no memory growth crash.

## 7. Export

- [ ] Export WAV 16-bit, 24-bit, 32-bit float — each completes.
- [ ] The exported file opens in another player and sounds the same as playback.
- [ ] Export to a chosen SAF destination actually writes there.
- [ ] Re-import your own export: it decodes and matches.
- [ ] Cancel an export mid-way: it stops and does not leave a corrupt "finished" file.

## 8. Projects and recovery

- [ ] Save, force-close the app (kill from recents), reopen: project restored.
- [ ] Reboot the phone, reopen: project intact.
- [ ] Start a project, kill the app **without saving**: crash recovery offers it.
- [ ] Open a deliberately truncated project JSON: app boots, does not crash.
- [ ] Rename/move an imported file, reopen the project: the missing-media
      indicator appears and relink works.

## 9. Performance and stability

- [ ] 8 tracks with audio playing: note CPU and whether audio is smooth.
- [ ] Note underruns/glitches during a 5-minute session.
- [ ] Battery/thermal after 15 minutes of playback: note any throttling.
- [ ] Rotate, background/foreground, lock/unlock, 20× — no crash.
- [ ] With Bluetooth: connect, play, disconnect, play again.
- [ ] Airplane mode: everything still works (the app has no network permission).

## 10. What to send back

For each failure: device + Android version, exact steps, what you expected, what
happened, and the `adb logcat` lines around it. A screenshot of the UI state is
worth more than a description.

---

## Remaining release blockers (independent of this checklist)

1. **No owner keystore.** Release builds intentionally refuse to build (§6 of
   `BUILD.md`). Only the owner can create it.
2. **This checklist is unexecuted.** By definition: no device was available.
3. **Store graphic assets** (icon 512×512, feature graphic, screenshots) are not
   produced — they must be captured from a real running build, not fabricated.
4. **Privacy policy must be hosted** at a stable public URL; a repository file does
   not satisfy Play.
5. **`R-LIC-01` / `R-LIC-04` licence decisions are open** and are yours to make
   (see `docs/THIRD_PARTY_POLICY.md` and matrix row `C9`).
