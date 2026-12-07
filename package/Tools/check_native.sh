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
python3 Tools/test_prefs_recovery.py --native
python3 Tools/test_diagnostics.py --native
python3 Tools/test_diagnostics_storage.py --native
python3 Tools/test_diagnostics_runtime.py --native
python3 Tools/test_paths_input.py --native
python3 Tools/test_compat0620.py --native
xcrun --sdk macosx clang -fobjc-arc -fblocks -Wall -Werror=nullability-completeness -Werror=nullability -Werror=nonnull -ISources Tools/test_paths_native.m -framework Foundation -o "$work/paths"
for mode in save invalid migrate unsafe_parent failed_cache bad_current journal coexist old_type pending inventory no_root_missing_image save_broken_alias cancel; do
    "$work/paths" "$mode"
done
python3 Tools/test_paths_recheck.py --native
python3 Tools/test_budget.py --native
python3 Tools/test_runtime_contracts.py --native
python3 Tools/test_service_runtime.py --native
xcrun --sdk macosx clang -std=c11 -Wall -Wextra -Werror -O2 -ISources Tools/test_migration_core.c -o "$work/capture"
# No skip permitted in the native gate. errno=EINVAL/unsupported returns77.
"$work/capture" --require-exclusive
xcrun --sdk macosx clang -fobjc-arc -fblocks -Wall -Werror=nullability-completeness -Werror=nullability -Werror=nonnull -ISources Tools/test_migration_transaction.m -framework Foundation -o "$work/transaction"
for mode in commit cancel conflict open_fd resume_captured resume_published resume_receipt resume_archived rollback_after_exit bad_checkpoint bad_plan; do
    "$work/transaction" "$mode"
done
xcrun --sdk macosx clang -fobjc-arc -fblocks -Wall -Werror=nullability-completeness -Werror=nullability -Werror=nonnull -fsyntax-only -ISources Sources/main.m Sources/STMaintenance.m
xcrun --sdk macosx clang -std=c11 -Wall -Wextra -Werror -O2 -ISources Tools/test_maintenance_abi.c -o "$work/proc-abi"
"$work/proc-abi"
xcrun --sdk macosx clang -std=c11 -Wall -Wextra -Werror -O2 -ISources Tools/test_maintenance_scan_native.c -o "$work/maintenance-scan"
"$work/maintenance-scan"
xcrun --sdk macosx clang -fobjc-arc -fblocks -Wall -Werror=nullability-completeness -Werror=nullability -Werror=nonnull -fsyntax-only -ISources Tools/test_probe_contracts.m
if xcrun --sdk macosx clang -fobjc-arc -fblocks -Wall -Werror=nonnull -fsyntax-only -DST_PROBE_EXPECT_INVALID_NONNULL=1 -ISources Tools/test_probe_contracts.m >"$work/nonnull-negative.log" 2>&1; then
    echo 'Mandatory-output negative fixture unexpectedly compiled' >&2
    exit 1
fi
cat "$work/nonnull-negative.log"
grep -q 'null passed to a callee that requires a non-null argument' "$work/nonnull-negative.log"
printf '%s\n' 'NATIVE_PROBE_CONTRACTS_PASS optional_outputs_accepted_required_value_rejected'
# macOS Foundation success is not an iOS15.5/RootHide UI or kernel proof.
printf '%s\n' 'NATIVE_FOUNDATION_CASES_PASS; DEVICE_NOT_TESTED'
