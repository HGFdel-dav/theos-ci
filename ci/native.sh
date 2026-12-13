#!/usr/bin/env bash
set -euo pipefail
[[ ${GITHUB_ACTIONS:-} == true && $(uname -s) == Darwin ]]
export CC="$(xcrun --sdk macosx --find clang)"
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
export PATH="$(dirname "$CC"):$PATH"
status=0
for name in run_cloud run_gesture cloud_run_lifecycle; do
  python3 "plugin/tests/$name.py" "$GITHUB_WORKSPACE/ci-out/$name" || status=1
done
out="$RUNNER_TEMP/keyboard-foundation-tests"
mkdir "$out"
sdk="$(xcrun --sdk macosx --show-sdk-path)"
for opt in O0 O2; do
  "$CC" -std=c11 -"$opt" -isysroot "$sdk" -Wall -Wextra -Werror -Iplugin/Sources \
    -c plugin/Sources/LocalSystemKeyboardUnifierCloudCore.c -o "$out/core-$opt.o"
  "$CC" -"$opt" -isysroot "$sdk" -fobjc-arc -fblocks -Wall -Wextra -Iplugin/Sources \
    ci/cloud_foundation.m plugin/Sources/LocalSystemKeyboardUnifierCloudCodec.m \
    "$out/core-$opt.o" -framework Foundation -o "$out/foundation-$opt"
  "$out/foundation-$opt"
  "$CC" -"$opt" -isysroot "$sdk" -fobjc-arc -fblocks -Wall -Wextra -Iplugin/Sources \
    ci/schema_foundation.m -framework Foundation -framework CoreFoundation -o "$out/schema-$opt"
  "$out/schema-$opt"
done
test "$status" = 0
printf '%s\n' 'PASS native macOS Foundation and host C only; no UIKit or iOS runtime claim'
