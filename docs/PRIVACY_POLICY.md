# Dhwoni Privacy Policy

**App:** Dhwoni — Multitrack Audio Workstation
**Package:** `com.adrenlabs.dhwoni`
**Version:** 1.0.0
**Effective date:** 2026-12-03
**Contact:** support@adrenlabs.com

---

## The short version

Dhwoni is an offline audio workstation. It does not have a network connection, it
does not contain advertising or analytics code, and no audio, project data or
usage information leaves the device. Everything Dhwoni records, imports, edits
and exports stays in the device's own storage under your control.

This is not an aspiration or a policy commitment about future behaviour — it is a
description of how the shipped application is built. Section 6 states how that
claim can be verified against the binary.

---

## 1. What Dhwoni does not do

Dhwoni contains no advertising SDK, no analytics SDK, no crash-reporting SDK and
no account system. There is no sign-in, no user profile and no identifier that
ties activity to a person.

The application does not request the `INTERNET` permission. Without it the
operating system will refuse a network connection to the app, so these statements
are enforced by Android rather than only promised in this document.

## 2. Audio you record

When you arm a track and record, Dhwoni uses the microphone to capture audio. The
audio is written as a WAV file into the app's private storage directory and then
added to the project you are working on. It is not uploaded, transmitted or shared.

The microphone is only opened when you begin a recording. Dhwoni does not monitor
the microphone in the background, and the `RECORD_AUDIO` permission is requested
at the moment you first press record, not at launch. Declining it disables
recording only; importing, editing, mixing and export continue to work.

You can delete recordings at any time from the app, and uninstalling Dhwoni
deletes the app's private storage.

## 3. Audio you import

Dhwoni can open audio files you choose from device storage. The file you pick is
read, decoded and copied into the project's own storage. Dhwoni reads only the
file you explicitly select through the system file picker; it does not scan,
index or enumerate your music library in the background.

## 4. Projects and settings

Projects are stored as JSON documents in the app's private storage. Autosave and
crash recovery keep recent copies there so that work survives the app being
closed unexpectedly. These files contain your timeline arrangement and mixer
settings — not personal information — and remain on the device.

## 5. Data sharing and third parties

None. Dhwoni does not share data with third parties because it has no mechanism
to do so. There are no embedded third-party servers, no remote configuration, no
telemetry and no licence check.

Exported audio and project files are created only when you explicitly export
them, and are written to the destination you choose. What happens to an exported
file afterwards is governed by where you put it, not by Dhwoni.

## 6. Verifying these claims

The claims above are checkable, which is the point of stating them precisely:

- **No network:** `app/android/app/src/main/AndroidManifest.xml` declares
  `RECORD_AUDIO`, `MODIFY_AUDIO_SETTINGS` and `READ_MEDIA_AUDIO` only. There is no
  `INTERNET` permission.
- **No analytics or advertising SDKs:** `app/pubspec.lock` lists 52 packages, all
  Flutter SDK packages, `path_provider` and their transitive dependencies. Full
  detail, including licences, is in `docs/DEPENDENCY_INVENTORY.md`.
- **No HTTP client in app code:** no source file under `app/lib` imports an HTTP
  client or opens a socket.

## 7. Children

Dhwoni has no user accounts, no social features and no advertising, and collects
no personal information from anyone. It is not directed at children and does not
knowingly collect data from them, because it collects no data at all.

## 8. Changes to this policy

If a future version of Dhwoni adds a feature that changes any of the statements
above — for example cloud sync or crash reporting — this policy will be updated
before that version is released, and the change will be described in the release
notes rather than made quietly. The effective date at the top of this document
records when it last changed.

## 9. Contact

Questions about this policy: **support@adrenlabs.com**
