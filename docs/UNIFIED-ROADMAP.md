# Dhwoni 1.0.0 — Unified Development Roadmap

**Status:** Single authoritative plan. Supersedes and consolidates every prior plan.
**Date:** 2026-12-02
**Target:** **one** integrated DHWONI 1.0.0 FINAL release.

---

## 1. What this document replaces

Earlier planning existed in six places that overlapped and, in two cases,
contradicted each other. All are now subsumed here. The originals are preserved
unmodified as history; **this file governs**.

| Source plan | Where it lived | What survives | What is dropped |
|---|---|---|---|
| Engineering Roadmap M0–M9 | `docs/specifications/DHWONI_ENGINEERING_ROADMAP.md` | All P0 intent; M0–M8 merged into phases below | M9 (iOS) removed from the release scope; M5 recording re-scoped |
| REV-02 milestone notes | `DEVELOPMENT_STATUS.md` @ REV-02 | SAF import evidence, 88-test baseline | Revision numbering as a *destination* |
| REV-03 milestone notes | `DEVELOPMENT_STATUS.md` @ REV-03 | Logo pipeline evidence | "REV-03 is the latest verified revision" — superseded by the union baseline |
| Phase 1 (correctness) | delivered 2026-12-02 | Complete; see §7 | — |
| Phase 2 (Project Browser) | planned | Merged into Phase 3 here | Its standalone numbering |
| Master prompt gates A–H | `uploads/DHWONI_1.0.0_FINAL_MASTER_PROMPT.md` §17 | Gate structure kept as the **definition of done** | Gate C's "Recording works" (see C-REC below) |

### 1.1 Duplicate and conflicting instructions removed

| # | Conflict | Prior texts | Resolution |
|---|---|---|---|
| **U-1** | ~~Revision targets~~ | REV-01, REV-02, REV-03, "Phase 1", "Phase 2" each implied a shippable state | **Revisions are internal checkpoints only.** There is exactly one release: **DHWONI 1.0.0 FINAL**. No intermediate archive is labelled final. |
| **U-2** | ~~Recording~~ | Master prompt Gate C: "Recording works". Product Spec §5.7: P0 *if marketed*, else defer. Execution prompt listed recording. | **DEFERRED to post-1.0.0.** Recording is absent from the owner's own priority list in the current directive (core functionality, engine, project management, editing, mixing, effects, media, export, security). Deferral is explicitly permitted by §5.7 provided it is not advertised — enforced by `test/no_fake_controls_test.dart`. Gate C is therefore scored as **C-partial** with this deviation recorded, not silently passed. |
| **U-3** | ~~Hardware UI priority~~ | Roadmap M6: "parallel after design approval", polish | **Elevated to core.** Owner directive: "mandatory full-product workstream, not an optional polish task." Now Phase 5, gating release. |
| **U-4** | ~~iOS~~ | Roadmap M9 listed an iOS release | **Out of scope.** Not advertised, not built, scaffold preserved. |
| **U-5** | ~~Two baselines~~ | Stored REV-03 ZIP lacked SAF import; REV-02 lacked the logo | **Union baseline** (REV-03 ∪ REV-02) is the only baseline. Never revert to one archive. |
| **U-6** | ~~Accent colour~~ | `#2563EB` vs `#3B82F6` | **`#3B82F6`**, per owner decision. Locked by test. |
| **U-7** | ~~Requirement count~~ | "213" (uncorroborated) vs 134 vs 136 | **136 rows**, reconciled programmatically. |
| **U-8** | ~~`edit_op_count`~~ | Returned 24, dispatched 23 | Derived from dispatch table; 23. Fixed and tested. |

---

## 2. Release definition

**DHWONI 1.0.0 FINAL is one Android APK/AAB set**, built from the union baseline,
that satisfies Phases 1–8 below. "Done" means: every requirement row is `PASS`
or is an explicitly accepted `DEFERRED`/`BLOCKED` with a stated reason; the
artifacts are signed and checksummed; and the evidence tables in the matrix are
populated from actual runs.

**Explicitly in scope:** project lifecycle, media intake, timeline editing,
mixer/routing, effects, automation data preservation, export, settings,
diagnostics, the tactile UI system, the resizable workspace system, security
hardening, licensing reconciliation, release engineering.

**Explicitly out of scope for 1.0.0** (post-1.0.0, not advertised anywhere in the
product): live recording and input monitoring, iOS, third-party plugin hosting,
cloud sync/accounts, AI features, MIDI, video, broadcast loudness certification.

---

## 3. The new UI requirement — resizable, adjustable workspaces

**This requirement does not appear in any prior specification. It is new and
binding.** It is the largest single addition in this roadmap and is treated as a
first-class subsystem, not a layout tweak.

### 3.1 Requirement

Every workspace and panel must support flexible resizing and adjustable spacing,
in the spirit of Adobe Premiere Pro's workspace system: users can resize,
rearrange and customise panels — **without breaking the mobile layout.**

### 3.2 The tension that must be engineered, not ignored

Premiere's model assumes a desktop: many panels, mouse precision, metres of
space. Dhwoni targets phones first. A naive port produces unusable 40 px panels
and controls below the touch minimum. The design system already forbids exactly
this (`DESIGN_SYSTEM.md` §5: "Never use fixed widths that make core controls
clipped"; §7 rejects the 76 px mixer strip).

**Resolution — a constrained-but-real customisation model:**

| Concept | Behaviour |
|---|---|
| Dock regions | Each workspace is a set of named **regions** (e.g. EDIT = `timeline`, `inspector`, `transport`). Regions, not free-floating windows. |
| Resize | Split handles between adjacent regions. Live drag; nothing reflows mid-gesture. |
| Constraints | Every region declares `minSize` / `maxSize`. The engine of the layout clamps to **touch-safe minimums** derived from the design system (≥44 lp interactive, ≥48 lp for primary controls). |
| Reflow | Below a threshold the layout **reflows** rather than crushing: a split becomes a stacked swipeable pager or a focus mode (one region at a time). This is the "without breaking the mobile layout" guarantee. |
| Rearrange | Regions can be reordered within a workspace, and collapsed/expanded. Dragging is never required to reach a core function. |
| Presets | Built-in workspace presets (e.g. `Editing`, `Mixing`, `Cleanup`) plus **user-saved layouts**. |
| Persistence | Layout is saved per workspace, versioned, and migrated non-destructively with the project — and also retained globally when no project is open. |
| Reset | One action restores the preset default, so a user can never get stuck. |
| Orientation | Portrait and landscape have independent saved layouts. |
| Accessibility | Font scaling must not clip; region minimums account for `textScaleFactor`. |

### 3.3 Acceptance

- No reachable layout state renders an interactive target below 44 lp.
- Resizing to the minimum on a 360 dp-wide phone leaves every core action reachable.
- Layout survives save → force-close → reopen.
- Golden tests at narrow/typical/large widths, portrait and landscape.
- A corrupted layout file falls back to the preset default instead of failing to boot.

### 3.4 New requirement IDs (added to the matrix)

`R-WS-01` … `R-WS-10` — see matrix §4.17.

---

## 4. Phases

Ordered by dependency. Each phase exits only when its tests pass and the matrix
is updated with evidence.

### Phase 1 — Correctness and data integrity ✅ COMPLETE (2026-12-02)

| # | Task | Status |
|---|---|---|
| 1.1 | Remove inert `Automation on render` switch | PASS |
| 1.2 | Record-arm explicitly unavailable; `toggleArm()` deleted | PASS |
| 1.3 | `edit_op_count()` derived from dispatch table | PASS |
| 1.4 | Atomic project + autosave writes with backup/recovery | PASS |
| 1.5 | Guards that fail if any of the above regress | PASS |

Evidence: 90 native tests, 21 Flutter tests, 0 analyzer errors/warnings.

### Phase 2 — Workspace layout engine (NEW; blocks the UI phases)

Build the resizable-region system *before* rebuilding screens on top of it, so
screens are written once against the final layout primitives.

| # | Task | Matrix |
|---|---|---|
| 2.1 | `WorkspaceLayout` model: regions, constraints, serialisation v1 | R-WS-01/02 |
| 2.2 | Split-handle widget with drag, clamping, haptics | R-WS-03 |
| 2.3 | Reflow/focus-mode behaviour below threshold | R-WS-04 |
| 2.4 | Presets + user-saved layouts + reset | R-WS-05/06 |
| 2.5 | Persistence, versioning, corrupt-file fallback | R-WS-07/08 |
| 2.6 | Portrait/landscape independent layouts | R-WS-09 |
| 2.7 | Golden tests at 360/390/600/840 dp, both orientations | R-WS-10 |

### Phase 3 — Project lifecycle and media (P0)

| # | Task | Matrix |
|---|---|---|
| 3.1 | Project Browser: create / open / rename / duplicate / backup / delete | R-PROJ-01/02/05 |
| 3.2 | Recent projects + metadata (name, modified, duration, track count) | R-PROJ-10 |
| 3.3 | Autosave interval control + crash-recovery UX | R-PROJ-04, R-SET-04 |
| 3.4 | Missing-media detection and relink UI | R-PROJ-06 |
| 3.5 | Non-destructive project migration (v1→v2 path) | R-PROJ-07 |
| 3.6 | Import cancellation + progress | R-MED-07 |
| 3.7 | Asset preview, search, sort, filter, rename, remove | R-MED-10/11 |
| 3.8 | Full lifecycle test: save → force-close → reopen → recover | R-PROJ-09 |

### Phase 4 — Editing, mixing, effects (P0)

| # | Task | Matrix |
|---|---|---|
| 4.1 | Timeline gestures: pinch zoom, pan, track scroll, playhead seek | R-EDT-05/12 |
| 4.2 | Clip inspector with editable numeric values | R-EDT-09 |
| 4.3 | Track height adjustment; snap division | R-EDT-06/07 |
| 4.4 | Mixer rebuild around selected-channel focus, dB-calibrated faders | R-MIX-01/02/03/10 |
| 4.5 | Peak hold, clip latch, reset; LUFS clearly separated from peak | R-MIX-04, A-08 |
| 4.6 | Sends + bus routing UI | R-MIX-06/07 |
| 4.7 | FX add/remove/reorder/bypass wired to existing controller | R-FX-01/02/03 |
| 4.8 | Per-effect parameter editors, reset, presets | R-FX-04/05/06 |
| 4.9 | Parametric EQ response curve from real filter settings | R-FX-08 |
| 4.10 | Automation editing (P1; data preservation already PASS) | R-AUT-01/02/03 |

### Phase 5 — Tactile UI system (MANDATORY, not polish)

| # | Task | Matrix |
|---|---|---|
| 5.1 | Original components: power switch, rocker, push button, encoder, fader, LED, meter, readout, jog | R-DS-07 |
| 5.2 | Material recipes (graphite polymer, anodised, black rubber) per DS §4 | R-DS-05 |
| 5.3 | Calibrated dB/Hz/ms scales, accessible numeric entry | R-DS-08 |
| 5.4 | Motion language per DS §8 | R-DS-06 |
| 5.5 | ≥44–48 lp hit targets audited across every screen | R-DS-08 |
| 5.6 | Golden tests per component family at real phone size | R-TST-04 |

### Phase 6 — Export, settings, diagnostics (P0)

| # | Task | Matrix |
|---|---|---|
| 6.1 | SAF export destination picker | R-EXP-01 |
| 6.2 | Format/rate/depth/channel options + naming | R-EXP-03 |
| 6.3 | Render cancel + failure detail | R-EXP-04 |
| 6.4 | Re-open/probe exported file and verify | R-EXP-05 |
| 6.5 | Requested vs granted buffer/rate | R-SET-02/03 |
| 6.6 | Engine version, CPU, underruns, clipping, recent errors | R-SET-05 |

### Phase 7 — Security, licensing, hardening

| # | Task | Matrix |
|---|---|---|
| 7.1 | Bounds on size/frames/channels/rate/counts | R-SEC-02 |
| 7.2 | Fuzz targets: project JSON + WAV/AIFF/FLAC/MP3 | R-SEC-08 |
| 7.3 | ASan/UBSan host run recorded | R-SEC-07 |
| 7.4 | `SECURITY.md` + disclosure route | R-SEC-09 |
| 7.5 | Verify atomic exports; never delete user media | R-SEC-04/05 |
| 7.6 | Reconcile licence policy — **owner decision required** | R-LIC-01/04 |

### Phase 8 — Release engineering and verification

| # | Task | Matrix |
|---|---|---|
| 8.1 | Production keystore + `signingConfigs.release` — **owner-supplied** | R-REL-01 |
| 8.2 | Signed AAB + split APKs, per-ABI verified | R-REL-02/03/04 |
| 8.3 | Reproducible clean-archive build | R-REL-05 |
| 8.4 | Physical-device QA matrix — **needs hardware** | R-REL-06 |
| 8.5 | Store listing, privacy policy, data-safety | R-REL-08 |
| 8.6 | Integration + golden test coverage | R-TST-03/04 |

---

## 5. What is externally blocked (cannot be closed by engineering)

These are recorded as `BLOCKED`, never faked:

| # | Blocker | Owner action needed |
|---|---|---|
| B-1 | Third-party licence allowlist (shipped graph has BSD-3-Clause, MIT-0, SIL OFL 1.1) | Approve an expanded allowlist **or** require replacements |
| B-2 | Dhwoni's own source licence (PolyForm Noncommercial vs Commons Clause) | Select one; legal review |
| B-3 | Production upload keystore | Generate under your custody; never share it with me |
| B-4 | Physical Android device for audio/route/latency QA | Provide a device or run the QA script on yours |
| B-5 | GitHub connector unavailable | Supply a PAT or accept Drive as the artifact store |

Until B-1…B-5 resolve, the release is **NO-GO** under Release Requirements §11 —
that is a property of the project, not of the schedule.

---

## 6. Gate mapping (definition of done)

| Gate | Phase(s) | Note |
|---|---|---|
| A — Source and specification | done | Audit complete; GitHub still B-5 |
| B — Architecture | done | Engine/FFI/ABI green, 90/90 |
| C — Product functionality | 3, 4, 6 | **C-partial:** recording deferred per U-2 |
| D — Design | 2, 5 | Resizable system + tactile components |
| E — Reliability and security | 1, 7 | Atomic writes done; fuzz/ASan pending |
| F — Licensing | 7 | **BLOCKED on B-1/B-2** |
| G — Validation | 8 | Device QA **BLOCKED on B-4** |
| H — Delivery | 8 | Signing **BLOCKED on B-3** |

---

## 7. Working rules

1. Inspect source before every change; run relevant tests after every coherent task.
2. Preserve SAF import, the official logo, and the Flutter + C++20 + C ABI/FFI architecture.
3. Never overwrite `dhwoni-v1.0.0-logo-source.zip`, `dhwoni-v1.0.1-saf-import-source.zip`, or any audited archive.
4. No control may render as active unless bound to real state; enforced by test.
5. Status words are only PASS / FAIL / NOT RUN / BLOCKED / DEFERRED.
6. Never write keystore, passwords or signing credentials into source, archives, prompts or Git.
7. The MIT/Apache-2.0 policy stands until the owner changes it — the build must not silently expand it.
8. Checkpoints are internal. Only DHWONI 1.0.0 FINAL is released.
