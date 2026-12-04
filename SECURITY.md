# Security policy

DHWONI is a local audio recorder and editor. It has no accounts, no cloud
service and no network code: every recording, project and export stays on the
device it was made on. That removes a large class of risk, but it does not
remove all of it. The remaining exposure is the data the app *reads* — project
documents and audio files, which arrive from other machines — and the data it
*writes*, which a user expects to still be there after the app crashes.

This document states how to report a problem, what happens next, and how a fix
is released.

## Reporting a vulnerability

Email **release@adrenlabs.local** with the subject line starting `DHWONI
SECURITY`.

Please include, as much as you have:

- what you did, and what happened instead of what should have happened;
- the app version (Settings → About) and the Android version and device;
- the file that triggers it, if one does — **do not** send a file you believe is
  malicious in ordinary email; say you have one and a safer route will be
  arranged;
- whether you believe the problem is already public.

**Do not** open a public issue, a pull request or a discussion for a suspected
vulnerability, and do not publish details before a fix ships. If you must
demonstrate the problem, use a device with no important recordings on it.

If you would rather not use email, open a GitHub issue that says only "I have a
security report, please contact me" with no technical detail, and a maintainer
will reply with a private channel.

### What to expect

| Stage | Target |
|---|---|
| We acknowledge the report | 3 working days |
| We confirm or reject it, with reasoning | 10 working days |
| A fix ships, or a documented workaround | 90 days from acknowledgement |
| We tell you before publishing anything about it | before the fix ships |

These are targets, not guarantees. If a report is rejected you will be told why,
and you are free to disagree in writing; a rejection that cannot be explained in
plain language is treated as a bug in this process.

### Credit

Reporters are credited in the release notes by the name they ask for, or
anonymously, or not at all — your choice, stated when you report. There is no
bounty programme.

## Supported versions

Security fixes are made on the current release line only. A version that is no
longer the current release does not receive patches; the fix is to update. The
current version is the one in `app/pubspec.yaml`.

## What counts as a security issue here

In scope:

- a project document or audio file that makes the app **crash**, **hang**, read
  or write outside its buffers, or **delete or corrupt** data that is not its
  own (including a neighbouring file, and including the user's other projects);
- a way to make the app **lose a recording that was saved**, through a crash,
  a force-close or a full disk;
- a way for one app's data to be **read by another** on the same device, for
  example a world-readable file or an exported path that escapes the app's
  storage;
- a way to make the app **overwrite** a file it did not create;
- anything that makes the export or sharing path write outside its chosen
  destination.

Out of scope:

- the app having no network hardening — it has no network features;
- denial of service by feeding the app a very large legitimate file, beyond the
  documented import limits (those limits are the answer to it);
- anything requiring a rooted device, a modified app package, or physical access
  to an unlocked device with developer tools enabled;
- the contents of a project or recording being visible to whoever holds the
  unlocked device: the app has no encryption-at-rest and does not claim it.

## Incident response

An incident is a confirmed security issue that affects a released version.
The process is deliberately short, because so is the product.

1. **Contain (day 0).** The maintainer confirms the issue, decides whether it is
   exploitable by a normal user double-tapping a file (a *high* severity) or
   needs unusual conditions (*lower*), and writes down both judgements in the
   tracking issue. If a build is in flight, it is stopped.
2. **Assess the blast radius (days 0–3).** Which versions are affected; whether
   the problem can destroy user data (recordings, projects) as opposed to merely
   crash; whether a workaround exists that a user can act on today.
3. **Fix (days 3–60).** The fix lands with a regression test that fails without
   it. For a parser issue that means a corpus entry under
   `engine/fuzz/corpus/` that reproduces the crash, so the fuzzer keeps it fixed
   (see `engine/fuzz/fuzz_targets.cpp`).
4. **Verify (before release).** Full test suite, the native suite, the fuzz
   corpus, and — where the issue is in file handling — a manual run against the
   file that caused it, on a device, with the release build.
5. **Release (within 90 days of acknowledgement).** A patch release. Release
   notes state that a security fix is included, its severity, and what a user
   must do (usually: update). Details stay withheld until reporters and, where
   relevant, downstream users have had the release for 14 days.
6. **Disclose.** After the 14-day window, the issue, its cause and its fix are
   written up in the release notes and, for anything instructive, in
   `docs/`. The aim is that the next person writing this code does not repeat it.
7. **Learn (within 14 days of release).** Add the class of bug to the review
   checklist or to the fuzz corpus. An incident whose lesson is not written down
   is one that will happen again.

### Severity

| Severity | Meaning | Release |
|---|---|---|
| Critical | Loses or corrupts recordings/projects for a normal user, or executes code | Immediate patch release |
| High | Crashes the app from a file a user could plausibly open, or exposes one project's data to another app | Patch release within 14 days |
| Medium | Crash or misbehaviour under unusual but reachable conditions | Next scheduled release |
| Low | Hardening; no known user impact | Next scheduled release |

### If the problem is in a third-party component

DHWONI embeds `dr_flac` and `dr_mp3` (single-header audio decoders) and Flutter.
An issue in one of those is reported upstream as well as tracked here, and this
project's fix is to update the pinned version and re-run the fuzz corpus. The
pinned versions and their licences are recorded in `THIRD_PARTY_NOTICES.md` and
`docs/DEPENDENCY_INVENTORY.md`.

## Security-relevant properties of this codebase

These are the things a security review should assume, and the tests that hold
them in place:

| Property | Where it is enforced | Test |
|---|---|---|
| Import limits are checked before allocation, so a lying header cannot exhaust memory | `engine/src/media/audio_decoder.cpp` (`check_import_limits`, and the byte bound in `decode_media`) | `app/test/import_limits_test.dart`, native `test_engine.cpp` |
| Track, clip and effect counts are bounded on both the edit and the load path | `engine/src/timeline/edits.cpp`, `project.cpp` (`sanitize_document`) | native `test_engine.cpp` (R-SEC-02 group) |
| Project and audio parsers survive arbitrary bytes | `engine/fuzz/fuzz_targets.cpp` | `app/test/fuzz_harness_test.dart` plus the native fuzz binary |
| A project file is written atomically, so a crash mid-save leaves the previous version intact | `AtomicFile` | `app/test/atomic_file_test.dart` |
| A recording interrupted mid-write is recovered rather than lost | recovery scan on boot | `app/test/recording_recovery_test.dart`, `app/test/crash_recovery_test.dart` |
| An empty or corrupt layout never prevents the app from starting | `WorkspaceLayoutStore.load` | `app/test/workspace_layout_test.dart`, `layout_manager_test.dart` |

Anything in this table that stops being true is a security regression, not a
refactor.
