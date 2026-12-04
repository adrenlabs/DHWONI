# Workspace persistence

This document records why work was being lost and what now prevents it. It is
written to be followed mechanically by anyone — human or agent — resuming this
project.

## What actually happened

Source files repeatedly vanished between turns: `app/`, `engine/`, checkpoints
and the Flutter SDK. The instinctive explanation, "the 128 MB snapshot limit",
was **wrong**.

Measured state at the time of diagnosis:

| Directory | Files | Size |
|---|---|---|
| `flutter/` | 17,487 | 1.2 GB |
| `.pub-cache/` | 12,708 | — |
| `android-sdk/` | 9,639 | 94 MB |
| `.dartServer/` | 2,785 | — |
| **`work/` (the actual source)** | **476** | 69 MB |

- Disk space was never the constraint: `/` had **19 GB free**.
- **43,815** files were eligible for the workspace snapshot.
- The snapshot keeps roughly the **most recent 10,000 files**, capped near
  128 MB.

With toolchains inside the workspace root, they occupied ~97% of the file budget.
The snapshot filled up and truncated, and because it is not a consistent
filesystem image, the directories that dropped out were the ones captured last —
the source. The toolchains, being most of the content, survived. That is why the
loss looked arbitrary and why it repeated.

## The fix

Two halves, both required.

### 1. Toolchains live outside the workspace

`tools/ensure-toolchains.sh` moves `flutter`, `android-sdk`, `.pub-cache` and
`.dartServer` to `/usr/local/toolchains/` and leaves symlinks in their place.
Nothing else in the project had to change — the paths still resolve.

Result: **43,815 → 1,530 eligible files**, comfortably inside the cap.

The script never deletes anything: it moves, and only when the destination does
not already exist.

### 2. The source of record is Git, with a verified off-workspace copy

`work/branch` is a Git repository (`build/`, `.dart_tool/`, `.gradle/` ignored).
Checkpoints are `git archive` snapshots of tracked files only, not 22 MB
full-tree tarballs that duplicated generated state.

`tools/durable-backup.sh` writes a whole-history bundle to
`/home/user/google_drive/dhwoni-recovery/` and **verifies it before trusting it**:

1. refuse to run if the tree has uncommitted changes (an uncommitted backup is a
   backup of nothing);
2. `git bundle create --all`, then `git bundle verify`;
3. clone the bundle into a scratch directory and compare `HEAD`;
4. compare the SHA-256 of every tracked file between the working tree and the
   restored clone;
5. keep the five most recent bundles.

## Verified recovery

Performed and passing:

- clone from the Drive bundle → same commit, 247 tracked files;
- all 247 files **SHA-256 identical** to the original working tree;
- `flutter pub get` and `flutter analyze` → 0 errors;
- `flutter test test/snap_and_zoom_test.dart test/track_controls_test.dart`
  → 29/29 pass.

## Procedure on resume

```bash
# 1. Confirm the workspace has not been truncated.
cd /home/user/work/branch && git status --short && git log --oneline | head -3

# 2. If source is missing, restore from the newest verified bundle:
ls -t /home/user/google_drive/dhwoni-recovery/*.bundle | head -1
git clone <that bundle> /home/user/work/branch-restored

# 3. Ensure toolchains are outside the workspace:
/home/user/work/branch/tools/ensure-toolchains.sh

# 4. After every closed requirement:
cd /home/user/work/branch && git add -A && git commit -m "..." \
  && ./tools/durable-backup.sh
```

## Rules that follow from this

- **Never** install a toolchain or package cache under the workspace root. If a
  tool insists, relocate it and symlink back.
- **Never** delete, reset or overwrite a working tree without a verified bundle
  in `google_drive/dhwoni-recovery/`.
- **Never** re-download Flutter to "fix" a broken SDK. It is at
  `/usr/local/toolchains/flutter`; a missing `bin/internal` or `bin/cache` there
  means the toolchain store was reset, and the fix is a single `git clone` into
  that path — not into the workspace.
- Commit and back up **before** any step that rewrites the tree.
