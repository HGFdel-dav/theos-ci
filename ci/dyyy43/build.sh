#!/bin/bash
# Authorized GitHub Apple job only; immutable source-manifest-backed copies, no install goal.
set -euo pipefail
[[ ${GITHUB_ACTIONS:-} == true && $(uname -s) == Darwin && $(uname -m) == x86_64 ]]
[[ ${GITHUB_REPOSITORY:-} == HGFdel-dav/theos-ci && ${GITHUB_EVENT_NAME:-} == push && ${GITHUB_RUN_ATTEMPT:-} == 1 ]]
[[ ${GITHUB_REF:-} == refs/heads/dyyy-deb-41.1.43-carrier-retention-20261221 ]]
: "${GITHUB_WORKSPACE:?}" "${RUNNER_TEMP:?}" "${THEOS:?}" "${LDID:?}"
ROOT="$GITHUB_WORKSPACE"
CI="$ROOT/ci/dyyy43"
umask 022
export COPYFILE_DISABLE=1
export PATH="$THEOS/bin:$PATH"
python3 -B -S -c 'import json,sys; r=json.load(open(sys.argv[1])); assert r["status"]=="APPLE_29_TARGET_AND_EXACT_27_COMPLETE_PASS"' "$ROOT/test-evidence/regressions/RESULT.json"
python3 -B -S -c 'import json,sys; r=json.load(open(sys.argv[1])); assert r["status"]=="APPLE_JOINT43_REQUIRED_PASS" and r["native_executed"] and r["source_before_after_exact"]' "$ROOT/test-evidence/joint43/RESULT.json"
python3 -B -S "$CI/identity.py" "$ROOT/source43" > "$ROOT/test-evidence/SOURCE-BEFORE-BUILD.json"
# Compile the complete enabled diagnostic helper with the pinned iOS15.5 SDK.
python3 -B -S "$CI/joint/diagnostics/test_runner.py" --source "$ROOT/source43/debs/DYYY" > "$ROOT/test-evidence/diagnostics39-protocol.log" 2>&1
python3 -B -S "$CI/joint/diagnostics/run.py" --source "$ROOT/source43/debs/DYYY" --output "$ROOT/test-evidence/diagnostics39" > "$ROOT/test-evidence/diagnostics39.log" 2>&1
# Apple-native storage/policy execution is separate from iOS target syntax.
python3 -B -S "$CI/carrier/test_runner.py" > "$ROOT/test-evidence/carrier43-protocol.log" 2>&1
python3 -B -S "$CI/carrier/run.py" --source "$ROOT/source43" --output "$ROOT/test-evidence/carrier43" > "$ROOT/test-evidence/carrier43.log" 2>&1
python3 -B -S "$CI/carrier/run.py" --check-result "$ROOT/test-evidence/carrier43/RESULT.json" --source-commit f0f846a0b7594a1f86355d1a28f760effabe900a
# Reuse the previously validated dm.pl owner adaptation, without weakening DEB checks.
DM="$RUNNER_TEMP/dyyy29-root-owner.pl"
python3 -B -S "$CI/prepare_dm.py" "$THEOS/vendor/dm.pl/dm.pl" "$DM" "$ROOT/test-evidence/DM-OWNER.json"
perl -c "$DM"
[[ ! -e "$ROOT/artifacts" ]]
for scheme in roothide rootless; do
  work="$RUNNER_TEMP/dyyy29-build-$scheme"
  [[ ! -e "$work" ]]
  mkdir -p "$work/debs" "$ROOT/test-evidence/build-$scheme"
  cp -R "$ROOT/source43/debs/DYYY" "$work/debs/DYYY"
  build="$work/debs/DYYY"
  [[ ! -e "$build/.theos" && ! -e "$build/packages" ]]
  args=( FINALPACKAGE=1 DEBUG=0 INSTALL=0 ARCHS='arm64 arm64e'
    DYYY_LIVE_PREVIEW_DIAGNOSTICS=1
    TARGET=iphone:clang:15.5:14.0 SCHEME="$scheme" THEOS_PACKAGE_SCHEME="$scheme"
    TARGET_CODESIGN="$LDID" TARGET_CODESIGN_FLAGS=-S
    _THEOS_PLATFORM_DPKG_DEB="$DM" THEOS_PLATFORM_DEB_COMPRESSION_TYPE=gzip )
  ( cd "$build" && make package "${args[@]}" ) 2>&1 | tee "$ROOT/test-evidence/build-$scheme/make.log"
  arch=iphoneos-arm64
  [[ $scheme != roothide ]] || arch=iphoneos-arm64e
  deb="$build/packages/com.huami.dyyy_41.1.43_${arch}.deb"
  [[ -s $deb && ! -L $deb ]]
  [[ $(find "$build/packages" -maxdepth 1 -type f -name '*.deb' | wc -l | tr -d ' ') == 1 ]]
  built="$work/packages/DYYY-41.1.43-$scheme.dylib"
  [[ -s $built && ! -L $built ]]
  dpkg-deb -I "$deb" > "$ROOT/test-evidence/build-$scheme/deb-info.log"
  dpkg-deb -c "$deb" > "$ROOT/test-evidence/build-$scheme/deb-contents.log"
  python3 -B -S "$CI/select_dsym.py" --root "$build/.theos" --image "$built" --source "$ROOT/source43/debs/DYYY" --output "$ROOT/test-evidence/build-$scheme/dsym.json"
  dsym=$(python3 -B -S -c 'import json,sys; print(json.load(open(sys.argv[1]))["path"])' "$ROOT/test-evidence/build-$scheme/dsym.json")
  python3 -B -S "$CI/verify_deb.py" --deb "$deb" --scheme "$scheme" --source "$ROOT/source43/debs/DYYY" --built-dylib "$built" --dsym "$dsym" --output "$ROOT/artifacts/$scheme" --collect
  DYYY43_SOURCE_ROOT="$ROOT/source43" python3 -B -S "$CI/verify_symbols.py" --image "$ROOT/artifacts/$scheme/DYYY.dylib" --output "$ROOT/test-evidence/build-$scheme/symbols"
  python3 -B -S "$ROOT/source43/ci/dyyy-regex-cache/test_image_guard.py" --image "$ROOT/artifacts/$scheme/DYYY.dylib" --output "$ROOT/test-evidence/build-$scheme/image-negatives"
  (cd "$ROOT/artifacts/$scheme" && shasum -a 256 -c SHA256SUMS)
done
python3 -B -S "$CI/identity.py" "$ROOT/source43" > "$ROOT/test-evidence/SOURCE-AFTER-BUILD.json"
cmp "$ROOT/test-evidence/SOURCE-BEFORE-BUILD.json" "$ROOT/test-evidence/SOURCE-AFTER-BUILD.json"
echo 'BOTH_SCHEMES_PACKAGED_AND_STATICALLY_VERIFIED_NO_INSTALL'
