#!/usr/bin/env bash
# Rebuild the build toolchain after a workspace reset.
#
# WHY THIS IS SEPARATE FROM ensure-toolchains.sh
# ----------------------------------------------
# Two different durability facts, measured:
#
#   * Source under /home/user persists (subject to the snapshot file cap), and
#     google_drive/ persists — verified: bundles written there survived a reset
#     that wiped /usr/local.
#   * /usr/local does NOT persist. Relocating toolchains there kept the snapshot
#     small enough that the source survived, but the toolchain itself is gone
#     after every reset.
#
# So the toolchain is treated as regenerable build infrastructure, not state:
# it is rebuilt by this script, outside the workspace root so it cannot crowd
# out the source. Nothing here touches the source tree.
#
# Usage:  tools/bootstrap-toolchain.sh          # install if missing
#         tools/bootstrap-toolchain.sh --check  # report state, change nothing
set -euo pipefail

STORE="${TOOLCHAIN_STORE:-/usr/local/toolchains}"
FLUTTER_CHANNEL="${FLUTTER_CHANNEL:-3.50.1}"
CHECK_ONLY=0
[ "${1:-}" = "--check" ] && CHECK_ONLY=1

status() { echo "  $1"; }

flutter_ok() {
  [ -x "$STORE/flutter/bin/flutter" ] &&
    [ -f "$STORE/flutter/bin/internal/shared.sh" ] &&
    [ -d "$STORE/flutter/bin/cache/dart-sdk" ]
}

if [ "$CHECK_ONLY" = "1" ]; then
  echo "toolchain store: $STORE"
  flutter_ok && status "flutter: OK ($(cat "$STORE/flutter/version" 2>/dev/null || echo unknown))" \
              || status "flutter: MISSING (run without --check)"
  [ -d "$STORE/.pub-cache" ] && status "pub cache: OK" || status "pub cache: MISSING"
  [ -d "$STORE/android-sdk" ] && status "android sdk: OK" || status "android sdk: MISSING"
  exit 0
fi

mkdir -p "$STORE"

# ---------------------------------------------------------------- Flutter
if ! flutter_ok; then
  echo "installing Flutter $FLUTTER_CHANNEL into $STORE/flutter"
  rm -rf "$STORE/flutter"
  # A shallow clone of the release tag is the smallest correct install; the
  # engine artifacts are fetched by the first `flutter` invocation.
  git clone --depth 1 -b "$FLUTTER_CHANNEL" \
      https://github.com/flutter/flutter.git "$STORE/flutter" 2>&1 | tail -2
fi

# Force the one-time artifact download and confirm the toolchain actually runs.
export PATH="$STORE/flutter/bin:$PATH"
export PUB_CACHE="$STORE/.pub-cache"
mkdir -p "$PUB_CACHE"
"$STORE/flutter/bin/flutter" --version 2>&1 | head -2

# ---------------------------------------------------------------- Android SDK
# Only the pieces the release build needs; a full SDK is unnecessary weight.
if [ ! -d "$STORE/android-sdk/platform-tools" ]; then
  echo "android sdk: not present"
  echo "  the release build needs it; set ANDROID_SDK_ROOT or rerun once it is available"
else
  echo "android sdk: present"
fi

# ---------------------------------------------------------------- workspace
# Symlink the toolchain back into $HOME so existing paths keep resolving, and
# report the file count the snapshot has to carry.
for name in flutter .pub-cache; do
  src="$HOME/$name"
  if [ ! -e "$src" ] && [ ! -L "$src" ]; then
    ln -sfn "$STORE/$name" "$src"
  fi
done

echo
echo "eligible files under $HOME (snapshot cap ~10000):"
find "$HOME" -type f 2>/dev/null \
  | grep -vE "/(\.arena|\.cache|\.local|\.mypy_cache|\.next|\.nox|\.npm|\.nuxt|\.output|\.parcel-cache|\.playwright-cli|\.pytest_cache|\.ruff_cache|\.svelte-kit|\.tox|\.turbo|\.venv|\.vite|__pycache__|build|coverage|dist|node_modules|out|target)/" \
  | wc -l
