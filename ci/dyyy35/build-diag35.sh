#!/bin/bash
set -euo pipefail
[[ ${GITHUB_ACTIONS:-} == true && $(uname -s) == Darwin && $(uname -m) == x86_64 ]]
[[ ${GITHUB_REPOSITORY:-} == HGFdel-dav/theos-ci && ${GITHUB_EVENT_NAME:-} == push && ${GITHUB_RUN_ATTEMPT:-} == 1 ]]
[[ ${GITHUB_REF:-} == refs/heads/dyyy-deb-41.1.35-live-diag-20261219 ]]
: "${GITHUB_WORKSPACE:?}" "${RUNNER_TEMP:?}" "${THEOS:?}" "${LDID:?}"
ROOT="$GITHUB_WORKSPACE"
CI34="$ROOT/ci/dyyy34"
umask 022
export COPYFILE_DISABLE=1
export PATH="$THEOS/bin:$PATH"

DM="$RUNNER_TEMP/dyyy35-root-owner.pl"
python3 -B -S "$CI34/prepare_dm.py" "$THEOS/vendor/dm.pl/dm.pl" "$DM" "$ROOT/test-evidence/DM-OWNER.json"
perl -c "$DM"

mkdir -p "$ROOT/artifacts"
for scheme in roothide rootless; do
  work="$RUNNER_TEMP/dyyy35-build-$scheme"
  mkdir -p "$work/debs" "$ROOT/test-evidence/build-$scheme" "$ROOT/artifacts/$scheme"
  cp -R "$ROOT/source35/debs/DYYY" "$work/debs/DYYY"
  build="$work/debs/DYYY"
  args=( FINALPACKAGE=1 DEBUG=0 INSTALL=0 ARCHS='arm64 arm64e'
    TARGET=iphone:clang:15.5:14.0 SCHEME="$scheme" THEOS_PACKAGE_SCHEME="$scheme"
    DYYY_LIVE_PREVIEW_DIAGNOSTICS=1
    TARGET_CODESIGN="$LDID" TARGET_CODESIGN_FLAGS=-S
    _THEOS_PLATFORM_DPKG_DEB="$DM" THEOS_PLATFORM_DEB_COMPRESSION_TYPE=gzip )
  ( cd "$build" && make package "${args[@]}" ) 2>&1 | tee "$ROOT/test-evidence/build-$scheme/make.log"

  arch=iphoneos-arm64
  label=Rootless
  [[ $scheme != roothide ]] || { arch=iphoneos-arm64e; label=RootHide; }

  deb="$build/packages/com.huami.dyyy_41.1.35_${arch}.deb"
  [[ -s $deb && ! -L $deb ]]
  built="$work/packages/DYYY-41.1.35-$scheme.dylib"
  [[ -s $built && ! -L $built ]]

  dpkg-deb -I "$deb" > "$ROOT/test-evidence/build-$scheme/deb-info.log"
  dpkg-deb -c "$deb" > "$ROOT/test-evidence/build-$scheme/deb-contents.log"
  mkdir -p "$ROOT/test-evidence/build-$scheme/deb-control"
  dpkg-deb -e "$deb" "$ROOT/test-evidence/build-$scheme/deb-control"
  lipo -info "$built" > "$ROOT/test-evidence/build-$scheme/lipo.log"
  otool -L "$built" > "$ROOT/test-evidence/build-$scheme/otool-L.log"
  strings "$built" | grep -E 'DYYY-live-preview-|41\.1\.35|live-preview-1' | sort -u > "$ROOT/test-evidence/build-$scheme/diag-strings.log"
  grep -q 'live-preview-1' "$ROOT/test-evidence/build-$scheme/diag-strings.log"
  grep -q '41\.1\.35' "$ROOT/test-evidence/build-$scheme/diag-strings.log"

  cp "$deb" "$ROOT/artifacts/$scheme/com.huami.dyyy_41.1.35_${arch}.deb"
  cp "$built" "$ROOT/artifacts/$scheme/DYYY-41.1.35-${label}.dylib"
  cp "$build/DYYY.plist" "$ROOT/artifacts/$scheme/DYYY-41.1.35-${label}.plist"
  ( cd "$ROOT/artifacts/$scheme" && shasum -a 256 "com.huami.dyyy_41.1.35_${arch}.deb" "DYYY-41.1.35-${label}.dylib" "DYYY-41.1.35-${label}.plist" > SHA256SUMS && shasum -a 256 -c SHA256SUMS )
done
echo 'DYYY_41_1_35_DIAG_BOTH_SCHEMES_VERIFIED'
