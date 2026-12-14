#!/usr/bin/env bash
set -euo pipefail
[[ ${GITHUB_ACTIONS:-} == true && $(uname -s) == Darwin ]]
export CC="$(xcrun --sdk macosx --find clang)"
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
export PATH="$(dirname "$CC"):$PATH"
status=0
for name in run_cloud run_gesture cloud_run_lifecycle run_next run_appearance run_release; do
  python3 "plugin/tests/$name.py" "$GITHUB_WORKSPACE/ci-out/$name" || status=1
done
for opt in O0 O2; do
  "$CC" -std=c11 -"$opt" -Wall -Wextra -Werror -Iplugin/Sources ci/activation.c plugin/Sources/LocalSystemKeyboardUnifierAppearanceCore.c -o "$RUNNER_TEMP/activation-$opt"
  "$RUNNER_TEMP/activation-$opt"
  "$CC" -std=c11 -"$opt" -Wall -Wextra -Werror -Iplugin/Sources \
    plugin/Sources/LocalSystemKeyboardUnifierRime.c plugin/tests/rime_limits.c -o "$RUNNER_TEMP/rime-limits-$opt"
  "$RUNNER_TEMP/rime-limits-$opt"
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
  "$CC" -"$opt" -isysroot "$sdk" -fobjc-arc -fblocks -Wall -Wextra -Iplugin/Sources \
    ci/journal_foundation.m -framework Foundation -framework CoreFoundation -o "$out/journal-$opt"
  "$out/journal-$opt"
  "$CC" -"$opt" -isysroot "$sdk" -fobjc-arc -fblocks -Wall -Wextra -Werror -Iplugin/Sources \
    ci/bindings_foundation.m -framework Foundation -framework CoreFoundation -o "$out/bindings-$opt"
  "$out/bindings-$opt"
  "$CC" -"$opt" -isysroot "$sdk" -fobjc-arc -fblocks -Wall -Wextra -Werror -Iplugin/Sources \
    ci/appearance_foundation.m -framework Foundation -framework CoreFoundation -o "$out/appearance-$opt"
  "$out/appearance-$opt"
done
test "$status" = 0
printf '%s\n' 'PASS native macOS Foundation and host C only; no UIKit or iOS runtime claim'
