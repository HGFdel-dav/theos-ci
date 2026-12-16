#!/bin/bash
# Resolve Xcode tools one at a time and retain exact error output.
set -euo pipefail
OUT="${1:?evidence directory required}"; shift
mkdir -p "$OUT"
: > "$OUT/xcrun-tools.log"
for tool in "$@"; do
  err="$OUT/xcrun-${tool}.stderr"
  if resolved="$(xcrun --find "$tool" 2>"$err")"; then
    if [ ! -x "$resolved" ]; then
      printf 'XCRUN_TOOL_NOT_EXECUTABLE name=%s path=%s\n' "$tool" "$resolved" | tee -a "$OUT/xcrun-tools.log" >&2
      exit 11
    fi
    printf 'XCRUN_TOOL_OK name=%s path=%s\n' "$tool" "$resolved" | tee -a "$OUT/xcrun-tools.log"
  else
    rc=$?
    printf 'XCRUN_TOOL_FAILED name=%s rc=%s\n' "$tool" "$rc" | tee -a "$OUT/xcrun-tools.log" >&2
    cat "$err" >&2
    exit 10
  fi
done
