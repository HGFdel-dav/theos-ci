#!/bin/sh
# Future approved GitHub macOS only. No local native/iOS compilation.
set -eu
if [ "${GITHUB_ACTIONS:-}" != true ] || [ "$(uname -s)" != Darwin ]; then
    echo 'NATIVE_NOT_RUN: requires approved GitHub macOS runner; local/iSH refused.' >&2
    exit 2
fi
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/swaptune-native.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
xcrun --sdk macosx clang -fobjc-arc -fblocks -Wall -ISources Tools/test_paths_native.m -framework Foundation -o "$work/paths"
for mode in save invalid migrate unsafe_parent failed_cache bad_current journal coexist old_type pending inventory; do
    "$work/paths" "$mode"
done
xcrun --sdk macosx clang -std=c11 -Wall -Wextra -Werror -O2 -ISources Tools/test_migration_core.c -o "$work/capture"
# No skip permitted in the native gate. errno=EINVAL/unsupported returns77.
"$work/capture" --require-exclusive
xcrun --sdk macosx clang -fobjc-arc -fblocks -Wall -ISources Tools/test_migration_transaction.m -framework Foundation -o "$work/transaction"
for mode in commit cancel conflict open_fd resume_captured resume_published resume_receipt resume_archived rollback_after_exit bad_checkpoint bad_plan; do
    "$work/transaction" "$mode"
done
xcrun --sdk macosx clang -fobjc-arc -fblocks -Wall -fsyntax-only -ISources Sources/main.m Sources/STMaintenance.m
xcrun --sdk macosx clang -std=c11 -Wall -Wextra -Werror -O2 -ISources Tools/test_maintenance_abi.c -o "$work/proc-abi"
"$work/proc-abi"
# macOS Foundation success is not an iOS15.5/RootHide UI or kernel proof.
printf '%s\n' 'NATIVE_FOUNDATION_CASES_PASS; DEVICE_NOT_TESTED'
