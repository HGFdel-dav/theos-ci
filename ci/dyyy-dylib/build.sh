#!/bin/bash
# macOS CI only. all builds/signs; no package, stage or install target.
set -euo pipefail
if [ "$(uname -s)" != Darwin ] || [ "$(uname -m)" != x86_64 ]; then
  echo 'This script requires an Intel macOS CI runner' >&2; exit 2
fi
ROOT="${GITHUB_WORKSPACE:?}"
: "${THEOS:?}" "${LDID:?}" "${GITHUB_SHA:?}" "${RUNNER_TEMP:?}"
OBJECTS="$RUNNER_TEMP/dyyy-build-data"
[ ! -e "$OBJECTS" ]
mkdir -p "$ROOT/test-evidence" "$OBJECTS"
[ ! -e "$ROOT/artifacts" ]
cd "$ROOT/source/debs/DYYY"
# Checkout is fresh; fail closed rather than cleaning tracked inputs or stale artifacts.
[ ! -e .theos/obj/dyyy-dylib-only ]
# Use normal Theos final signing; only one architecture is requested.
make all FINALPACKAGE=1 INSTALL=0 ARCHS=arm64e TARGET=iphone:clang:15.5:14.0 SCHEME=roothide THEOS_PACKAGE_SCHEME=roothide "_THEOS_LOCAL_DATA_DIR=$OBJECTS" THEOS_OBJ_DIR_NAME=obj/dyyy-dylib-only TARGET_CODESIGN="$LDID" TARGET_CODESIGN_FLAGS=-S 2>&1 | tee "$ROOT/test-evidence/build.log"
selected="$OBJECTS/obj/dyyy-dylib-only/DYYY.dylib"
if [ ! -f "$selected" ] || [ ! -s "$selected" ] || [ -L "$selected" ]; then
  echo 'Final signed dylib missing, empty or linked; refusing intermediate output' >&2
  exit 3
fi
# Validate and inspect the final output before creating the upload directory.
python3 -S "$ROOT/ci/dyyy-dylib/verify_thin.py" --image "$selected" --output "$ROOT/test-evidence/built-image"
# Verify original source again before a delivery directory is created.
python3 -S "$ROOT/ci/dyyy-dylib/check_source.py" --source "$ROOT/source" > "$ROOT/test-evidence/SOURCE-AFTER.json"
python3 -S "$ROOT/ci/dyyy-dylib/check_release.py" --image "$selected" --source "$ROOT/test-evidence/SOURCE-AFTER.json" > "$ROOT/test-evidence/RELEASE-VERSION.json"
mkdir "$ROOT/artifacts"
name="DYYY-41.1.24.dylib"
cp "$selected" "$ROOT/artifacts/$name"
cp DYYY.plist "$ROOT/artifacts/DYYY.plist"
cp -R "$ROOT/test-evidence/built-image" "$ROOT/artifacts/verification"
cd "$ROOT/artifacts"
cp "$ROOT/test-evidence/SOURCE-AFTER.json" SOURCE.json
printf 'Config commit: %s\nSource commit: %s\nNot installed or device-tested.\n' "$GITHUB_SHA" 272bfe8193db4ae20fdb2e3d9ea79ec78f524962 > BUILD-INFO.txt
# Compare copied bytes and seal all delivery files using relative paths.
cmp "$selected" "$ROOT/artifacts/$name"
python3 -S "$ROOT/ci/dyyy-dylib/seal_delivery.py" .
shasum -a 256 -c SHA256SUMS
