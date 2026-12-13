#!/usr/bin/env bash
set -euo pipefail
[[ ${GITHUB_ACTIONS:-} == true && $(uname -s) == Darwin ]]
[[ $GITHUB_REPOSITORY == HGFdel-dav/theos-ci ]]
[[ $GITHUB_REF == refs/heads/test/keyboard-unifier-compile-20261213 ]]
: "${THEOS:?}" "${KEYBOARD_TOOLS:?}"
test -s ci-out/runtime-off.h
mkdir -p ci-out/negative
# -n never builds anything. Rejection must be our intentional gate, not missing tools.
for goal in package stage install uninstall do internal-stage internal-package; do
  if make -n -C plugin "$goal" CI_SYNTAX_ONLY=1 THEOS_PACKAGE_SCHEME=roothide > "ci-out/negative/$goal.log" 2>&1; then
    echo "ERROR: forbidden goal accepted: $goal"; exit 1
  fi
  grep -q CI_ONLY_PACKAGING_STAGING_INSTALL_FORBIDDEN "ci-out/negative/$goal.log"
done
if make -n -C plugin all CI_SYNTAX_ONLY=0 > ci-out/negative/default.log 2>&1; then exit 1; fi
grep -q LOCAL_CANDIDATE_NOT_RELEASE_READY ci-out/negative/default.log
make -C plugin all CI_SYNTAX_ONLY=1 THEOS_PACKAGE_SCHEME=roothide ARCHS=arm64e \
  TARGET=iphone:clang:15.5:15.0 FINALPACKAGE=1 DEBUG=0 messages=yes \
  THEOS_PLATFORM_SDK_ROOT="$DEVELOPER_DIR" \
  SYSROOT="$THEOS/sdks/iPhoneOS15.5.sdk" \
  ISYSROOT="$THEOS/sdks/iPhoneOS15.5.sdk" \
  TARGET_CODESIGN="$KEYBOARD_TOOLS/bin/ldid" \
  ADDITIONAL_CFLAGS="-include $GITHUB_WORKSPACE/ci-out/runtime-off.h -Werror=macro-redefined"
# This job produces build evidence only. No stage, package, DEB upload or installation.
! find plugin -type f -name '*.deb' | grep -q .
test ! -d plugin/.theos/_
for name in LocalSystemKeyboardUnifier.dylib LocalSystemKeyboardUnifierPrefs; do
  image=$(find plugin -type f -path '*/.theos/obj/*' -name "$name" -print -quit)
  test -n "$image"
  test "$(lipo -archs "$image")" = arm64e
  { file "$image"; otool -l "$image"; shasum -a 256 "$image"; } > "ci-out/$name.metadata.txt"
done
git diff --exit-code
printf '%s\n' 'PASS Theos compile/link only. Runtime disabled, DEB prohibited, no installable artifact.'
