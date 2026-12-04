# Google Play — Data safety declaration

Prepared for the Play Console *Data safety* form. Every answer below is derived
from the shipped 1.0.0 build, not from intent, and each is traceable to a fact in
the repository. The Play Console does change its questions between seasons, so
the mapping to form sections is noted but the **answers** are the durable part.

## Basis for these answers

| Question | Answer | Evidence |
|---|---|---|
| Does the app use the `INTERNET` permission? | **No** | `app/android/app/src/main/AndroidManifest.xml` — only `RECORD_AUDIO`, `MODIFY_AUDIO_SETTINGS`, `READ_MEDIA_AUDIO` |
| Does any Dart code open a socket or HTTP client? | **No** | no `HttpClient`/`Socket`/`http` usage under `app/lib` |
| Any analytics, ads, crash-reporting or attribution SDK? | **No** | `app/pubspec.lock` (52 packages) — Flutter SDK, `path_provider`, transitive platform packages only |
| Any account, sign-in or user identifier? | **No** | no auth code path; no identifier persisted |
| Package graph | `com.adrenlabs.dhwoni` 1.0.0+1 | `app/android/app/build.gradle.kts`, `app/pubspec.yaml` |

## Form answers

**Data collection and sharing: the app does not collect or share any user data.**

That single answer is correct here in the strict sense the form means it: no data
is transmitted off the device to the developer or any third party, so there is
nothing to declare under any category — not "collected but not shared", but not
collected at all.

### Data types

No data types are declared. Specifically:

- **Audio files / voice recordings** — recorded and edited audio is written to
  app-private storage on the device and is never transmitted. Because it never
  leaves the device, it is not "collected" in the form's sense.
- **Files and docs** — user-selected audio is read locally for import only.
- **Personal info, location, contacts, messages, calendar, health, financial,
  browsing history, app activity, device or other IDs** — none accessed, none
  collected.
- **Crash logs and diagnostics** — there is no crash-reporting SDK, so none are
  produced or transmitted.

### Security practices

| Form question | Answer | Reason |
|---|---|---|
| Is data encrypted in transit? | **N/A — no data is transmitted** | Answering "yes" would imply transmission exists |
| Do you provide a way to request data deletion? | **N/A — no data is collected** | Uninstalling removes all local app storage |
| Committed to Play Families policy? | Not applicable | Not a children-directed app |
| Independent security review? | No | — |

Do **not** tick "data is encrypted in transit" as a safety claim. It is a
misleading answer for an app that transmits nothing, and the form treats it as a
statement about collection.

### Permissions declaration

| Permission | Why it is needed | When it is requested |
|---|---|---|
| `RECORD_AUDIO` | To record takes from the microphone — a core feature of an audio workstation | At the moment the user first arms and starts a recording, never at launch |
| `MODIFY_AUDIO_SETTINGS` | To route monitoring to the selected output and manage audio focus during playback | Implicit; no prompt |
| `READ_MEDIA_AUDIO` | To let the user import existing audio files through the system file picker | Implicit; scoped to user-selected files |

The microphone is never opened for background listening. If the user declines
`RECORD_AUDIO`, recording is disabled but every other function — import, edit,
mix, export — continues to work. This should be described in the Play Console
"Recording" and "Music & audio" declarations.

### Ads and content

- Contains ads: **No**
- In-app purchases: **No**
- User-generated content sharing between users: **No** — projects and audio stay
  on the device, and there is no sharing, feed or messaging surface.

### Target audience and content rating

- Target age group: 13+ / general (professional and hobbyist audio work)
- Not designed for children; no advertising; no data collection
- Content rating questionnaire: no violence, sexual content, profanity, gambling,
  drugs, or user interaction features

## Things that must NOT be claimed

Recorded here because an inaccurate declaration is a policy violation:

1. Do not claim "no data collected" on the basis of this document alone — the
   claims are true **for 1.0.0 as shipped**. If a later build adds crash
   reporting or sync, the form must change with it.
2. Do not claim encryption in transit; there is no transit.
3. Do not describe the app as a recorder in the store listing without the
   device-verification caveat in `docs/STORE_LISTING.md` — see the release
   limitations in `docs/RELEASE_NOTES.md`.
