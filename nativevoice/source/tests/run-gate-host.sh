#!/bin/sh
# No iOS build, network, generated model, or production-source edits.
set -u
LC_ALL=C
export LC_ALL
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd) || exit 2
root=$(CDPATH= cd -- "$here/../.." && pwd) || exit 2
header="$here/../Shared/NVGate.h"
source="$here/nv_gate_host.c"
logs="$root/checks"
build="$here/.gate-host-build-$$"
mkdir -p "$logs" "$build" || exit 2
TMPDIR="$build"
export TMPDIR
trap 'rm -rf "$build"' 0
trap 'exit 130' INT
trap 'exit 143' TERM
summary="$logs/gate-run.log"
initial=$(sha256sum "$header") || exit 2
{
    printf 'NativeVoice real-header C99 sequential host run\n'
    printf 'started_utc=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    printf 'compiler=%s\n' "$(command -v cc || printf missing)"
    printf 'header_before=%s\n' "$initial"
    sha256sum "$source" "$here/run-gate-host.sh"
} > "$summary"
overall=0
# This is intentionally sequential. Test failure does not skip O2.
for opt in O0 O2; do
    log="$logs/gate-$opt.log"
    exe="$build/gate-$opt"
    {
        printf 'optimization=-%s\n' "$opt"
        printf 'header_before=%s\n' "$(sha256sum "$header")"
        cc --version
        printf 'command: cc -std=c99 -%s -Wall -Wextra -Werror %s -o %s\n' "$opt" "$source" "$exe"
        cc -std=c99 "-$opt" -Wall -Wextra -Werror "$source" -o "$exe"
        compile_rc=$?
        printf 'compile_exit=%s\n' "$compile_rc"
        if [ "$compile_rc" -eq 0 ]; then
            "$exe"
            run_rc=$?
            printf 'run_exit=%s\n' "$run_rc"
        else
            run_rc=125
            printf 'run_exit=NOT_RUN (compile failed)\n'
        fi
        after=$(sha256sum "$header")
        printf 'header_after=%s\n' "$after"
        if [ "$after" != "$initial" ]; then
            printf 'ERROR header changed during host run; results not a stable baseline\n'
            run_rc=99
        fi
    } > "$log" 2>&1
    printf '%s compile_exit=%s run_exit=%s log=%s\n' "$opt" "$compile_rc" "$run_rc" "$log" >> "$summary"
    if [ "$compile_rc" -ne 0 ] || [ "$run_rc" -ne 0 ]; then overall=1; fi
    cat "$log"
done
printf 'header_after=%s\n' "$(sha256sum "$header")" >> "$summary"
printf 'overall_exit=%s\n' "$overall" >> "$summary"
cat "$summary"
exit "$overall"
