#!/bin/sh
set -eu
cd "$(dirname "$0")"

if [ "$#" -eq 0 ]; then
    set -- roothide
elif [ "$#" -eq 1 ] && [ "$1" = all ]; then
    set -- rootful rootless roothide
fi

# Validate every scheme before starting a build.
for scheme in "$@"; do
    case "$scheme" in
        rootful|rootless|roothide) ;;
        *) printf 'Unknown scheme: %s\n' "$scheme" >&2; exit 2 ;;
    esac
done

# This candidate has no ABI-verified arm64e Rust static archive. Do not enter
# Theos or silently mix the ordinary arm64 Rust target into a RootHide build.
printf '%s\n' 'BLOCKED: NativeVoice Rust staticlib target/arm64e ABI is not verified; no package build is permitted.' >&2
exit 3
