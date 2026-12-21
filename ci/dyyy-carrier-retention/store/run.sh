#!/bin/sh
# HOST ONLY. All compiler temporaries, executables and fixtures stay here.
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
ROOT=$(CDPATH= cd -- "$HERE/../../.." && pwd -P)
CC=
for c in /usr/bin/cc /usr/bin/gcc /usr/bin/clang /opt/homebrew/bin/clang /opt/llvm/bin/clang; do
    if [ -x "$c" ]; then CC=$c; break; fi
done
if [ -z "$CC" ]; then echo 'NOTRUN: no compiler at allowed known paths'; exit 77; fi
BUILD=$(mktemp -d "$HERE/.build.XXXXXX")
trap 'rm -rf -- "$BUILD"' EXIT HUP INT TERM
export TMPDIR="$BUILD"
mkdir "$BUILD/production" "$BUILD/testing"
SRC="$ROOT/debs/DYYY/DYYYCarrierEvidenceStore.c"
INC="$ROOT/debs/DYYY"
FLAGS='-std=c11 -O2 -Wall -Wextra -Werror -pedantic'
"$CC" $FLAGS -I"$INC" "$SRC" "$HERE/store_tests.c" -o "$BUILD/production-tests"
"$CC" $FLAGS -DDYYY_CE_STORE_TESTING -I"$INC" "$SRC" "$HERE/store_tests.c" -o "$BUILD/fault-tests"
echo "HOST compiler: $CC"
# The harness additionally has a 90-second alarm; timeout is only an outer guard.
if command -v timeout >/dev/null 2>&1; then
    timeout 120 "$BUILD/production-tests" "$BUILD/production"
    timeout 120 "$BUILD/fault-tests" "$BUILD/testing"
else
    "$BUILD/production-tests" "$BUILD/production"
    "$BUILD/fault-tests" "$BUILD/testing"
fi
# Optional second-compiler diagnostics, not counted as runtime/platform proof.
if [ -x /usr/bin/clang ] && [ "$CC" != /usr/bin/clang ]; then
    /usr/bin/clang $FLAGS -I"$INC" -c "$SRC" -o "$BUILD/clang-production.o"
    echo 'clang production strict compile: PASS (host only)'
fi
