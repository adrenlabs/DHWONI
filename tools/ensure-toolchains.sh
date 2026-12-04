#!/usr/bin/env bash
# Keep heavy toolchains OUTSIDE the workspace snapshot.
#
# The workspace snapshot is capped at roughly 10,000 files. Flutter alone is
# ~17,500 files and the pub cache another ~12,700; when they live under the
# workspace root they crowd out the source and the snapshot truncates. This
# script relocates them once and leaves symlinks so nothing else has to change.
#
# Recoverable state is never deleted here: a directory is MOVED, and only if the
# destination for it does not already exist.
set -euo pipefail

HOME_ROOT="${HOME_ROOT:-/home/user}"
STORE="${TOOLCHAIN_STORE:-/usr/local/toolchains}"

mkdir -p "$STORE"

relocate() {
  local name="$1"
  local src="$HOME_ROOT/$name"
  local dst="$STORE/$name"

  # Already a symlink: nothing to do.
  if [ -L "$src" ]; then
    echo "ok      $name -> $(readlink "$src")"
    return 0
  fi
  if [ ! -e "$src" ]; then
    echo "absent  $name (will be installed/symlinked as needed)"
    return 0
  fi
  if [ -e "$dst" ]; then
    # Both exist: the workspace copy is the one we must not lose.
    echo "WARN    $name exists in both places; leaving workspace copy untouched" >&2
    return 0
  fi

  mv "$src" "$dst"
  ln -sfn "$dst" "$src"
  echo "moved   $name -> $dst"
}

for d in flutter android-sdk .pub-cache .dartServer; do
  relocate "$d"
done

echo
echo "eligible files under $HOME_ROOT:"
find "$HOME_ROOT" -type f 2>/dev/null \
  | grep -vE "/(\.arena|\.cache|\.local|\.mypy_cache|\.next|\.nox|\.npm|\.nuxt|\.output|\.parcel-cache|\.playwright-cli|\.pytest_cache|\.ruff_cache|\.svelte-kit|\.tox|\.turbo|\.venv|\.vite|__pycache__|build|coverage|dist|node_modules|out|target)/" \
  | wc -l
echo "(the snapshot cap is ~10000; keep this well below it)"

# Flutter regenerates build/ and .dart_tool/ on every run; they are the largest
# thing in the workspace and are reproducible from source. Clear them whenever
# the workspace is being trimmed (SAFE_CLEAN=1), never otherwise.
if [ "${SAFE_CLEAN:-0}" = "1" ]; then
  for d in "$HOME_ROOT/work/branch/app/build" "$HOME_ROOT/work/branch/app/.dart_tool"; do
    [ -d "$d" ] && rm -rf "$d" && echo "cleaned  $d"
  done
fi
