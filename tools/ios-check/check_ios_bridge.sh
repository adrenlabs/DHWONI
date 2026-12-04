#!/usr/bin/env bash
# Syntax-checks the iOS bridge (Objective-C++ against the Dhwoni C ABI) on any
# host that has clang but no Apple SDK.
#
# The headers in apple-stub/ are minimal stand-ins for Foundation, AVFoundation,
# os_log and Flutter. They exist ONLY so a Linux CI box can catch C++/Objective-C
# mistakes (wrong ABI signature, bad message send, broken ARC handling) before the
# code reaches a macOS runner. They are not shipped and must never be added to a
# target's header search path.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
ANDROID_NDK="${ANDROID_NDK:-${ANDROID_HOME:-$HOME/android-sdk}/ndk/27.2.12479018}"
CLANG="${CLANG:-$(command -v clang++ || echo "$ANDROID_NDK/toolchains/llvm/prebuilt/linux-x86_64/bin/clang++")}"
STUB="$ROOT/tools/ios-check/apple-stub"

status=0
for file in "$ROOT/app/ios/Runner/DhwoniEngine.mm" "$ROOT/app/ios/Runner/DhwoniAudioPlugin.mm"; do
  echo "== $(basename "$file")"
  if ! "$CLANG" -std=c++20 -fsyntax-only -fblocks -fobjc-arc -fobjc-runtime=ios-15.0 \
      -Wall -Wextra -Wno-nullability-completeness -Wno-unused-parameter \
      -I"$STUB" -I"$ROOT/engine/include" -x objective-c++ "$file"; then
    status=1
  fi
done
if [ "$status" -ne 0 ]; then
  echo "IOS_BRIDGE_CHECK_FAILED"
  exit 1
fi
echo "IOS_BRIDGE_CHECK_OK (syntax only: a real build needs Xcode + CocoaPods)"
