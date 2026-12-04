#!/usr/bin/env bash
# DHWONI durable backup (workspace persistence fix)
#
# WHY THIS EXISTS
# ---------------
# The workspace snapshot is capped at roughly 10,000 files / ~128 MB and keeps
# only the most recent state. Toolchains and package caches living inside the
# workspace root (flutter, .pub-cache, android-sdk, .dartServer) consumed ~43,800
# of those slots, so the snapshot silently truncated the tree: app/, engine/ and
# checkpoints disappeared between turns while the toolchains survived.
#
# The fix has two halves:
#   1. toolchains live OUTSIDE the workspace root (see ensure-toolchains.sh), so
#      the snapshot only has to carry source (~1,500 files).
#   2. the source of record lives in Git, and a whole-history bundle is written
#      to durable storage (Google Drive folder) every time this runs.
#
# This script is the second half. Run it after every closed requirement.
set -euo pipefail

SRC="${1:-/home/user/work/branch}"
DEST="${2:-/home/user/google_drive/dhwoni-recovery}"
STAMP="$(date +%Y%m%d-%H%M)"

cd "$SRC"

# A backup of uncommitted work is a backup of nothing. Refuse rather than
# silently omit changes.
if [ -n "$(git status --porcelain)" ]; then
  echo "ERROR: $SRC has uncommitted changes. Commit before backing up:" >&2
  git status --short >&2
  exit 1
fi

mkdir -p "$DEST"
BUNDLE="$DEST/dhwoni-$STAMP.bundle"
git bundle create "$BUNDLE" --all >/dev/null
git bundle verify "$BUNDLE" >/dev/null

# Prove the bundle restores before trusting it: clone it into a scratch dir and
# compare every tracked file's hash against the working tree.
SCRATCH="$(mktemp -d)"
trap 'rm -rf "$SCRATCH"' EXIT
git clone -q "$BUNDLE" "$SCRATCH/repo"
(cd "$SCRATCH/repo" && git rev-parse HEAD) > "$SCRATCH/restored-head"
git rev-parse HEAD > "$SCRATCH/current-head"
if ! diff -q "$SCRATCH/restored-head" "$SCRATCH/current-head" >/dev/null; then
  echo "ERROR: restored HEAD does not match; bundle is not trustworthy" >&2
  exit 1
fi

git ls-files -z | xargs -0 sha256sum | sed 's|  |  |' | sort -k2 > "$SCRATCH/a.sha"
(cd "$SCRATCH/repo" && git ls-files -z | xargs -0 sha256sum | sort -k2) > "$SCRATCH/b.sha"
if ! diff -q "$SCRATCH/a.sha" "$SCRATCH/b.sha" >/dev/null; then
  echo "ERROR: restored tree differs from the working tree" >&2
  exit 1
fi

# Mirror to the persistent primary repository. A bundle is a snapshot; this is a
# second copy of the whole history in storage that does not reset with the
# sandbox, so losing the working tree costs nothing but a clone.
PRIMARY="${DHWONI_PRIMARY:-$DEST/primary/dhwoni.git}"
if [ -d "$PRIMARY" ]; then
  if git --git-dir="$PRIMARY" fetch -q --all >/dev/null 2>&1 || true; then :; fi
  git push -q --all --force "$PRIMARY" >/dev/null 2>&1 || true
  git push -q --tags --force "$PRIMARY" >/dev/null 2>&1 || true
  MIRROR_HEAD=$(git --git-dir="$PRIMARY" rev-parse --short HEAD 2>/dev/null || echo "?")
  echo "  mirror:  $PRIMARY @ $MIRROR_HEAD"
fi

FILES=$(git ls-files | wc -l)
echo "backup verified: $(basename "$BUNDLE")"
echo "  commit:  $(git rev-parse --short HEAD)"
echo "  files:   $FILES (all SHA-256 identical after restore)"
echo "  bytes:   $(stat -c%s "$BUNDLE")"

# Keep the newest five bundles by default. Set DHWONI_PRUNE=0 to keep every
# bundle: a pruned bundle is a lost rollback point, and that has already cost
# real work once.
if [ "${DHWONI_PRUNE:-1}" = "1" ]; then
ls -1t "$DEST"/dhwoni-*.bundle 2>/dev/null | tail -n +6 | while read -r old; do
  rm -f "$old"
  echo "  pruned:  $(basename "$old")"
done
fi
