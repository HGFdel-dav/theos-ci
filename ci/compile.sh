#!/usr/bin/env bash
# Invoked exclusively by the Apple job. No installation or device argument.
set -euo pipefail
[[ ${GITHUB_ACTIONS:-} == true && $(uname -s) == Darwin ]]
[[ $GITHUB_REPOSITORY == HGFdel-dav/theos-ci && $GITHUB_EVENT_NAME == push && $GITHUB_RUN_ATTEMPT == 1 ]]
[[ $GITHUB_REF == refs/heads/test/keyboard-unifier-package-015-ownerfix-dsym-20261214 ]]
: "${THEOS:?}" "${KEYBOARD_TOOLS:?}" "${GITHUB_WORKSPACE:?}"
umask 022
export COPYFILE_DISABLE=1
export PATH="$THEOS/bin:$PATH"
    test -f "$THEOS/bin/dm.pl"
    test -f "$THEOS/bin/logos.pl"
perl -c "$THEOS/bin/dm.pl"
test -s ci-out/SOURCE.json
test ! -e plugin/packages
test ! -e plugin/.theos
mkdir -p ci-out/negative
args=( LKU_PACKAGE_CANDIDATE=1 THEOS_PACKAGE_SCHEME=roothide ARCHS=arm64e
       TARGET=iphone:clang:15.5:15.0 FINALPACKAGE=1 DEBUG=0 messages=yes
       THEOS_PLATFORM_DEB_COMPRESSION_TYPE=gzip _THEOS_PLATFORM_DPKG_DEB=dm.pl
       THEOS_PLATFORM_SDK_ROOT="$DEVELOPER_DIR" SYSROOT="$THEOS/sdks/iPhoneOS15.5.sdk"
       ISYSROOT="$THEOS/sdks/iPhoneOS15.5.sdk" TARGET_CODESIGN="$KEYBOARD_TOOLS/bin/ldid" )
# Use just the guard file for negative probes: no Theos recipes, even under -n.
guard=plugin/LocalSystemKeyboardUnifierBuild.mk
for goal in install uninstall do show internal-install internal-uninstall internal-package bogus; do
  if make -n -f "$guard" "${args[@]}" "$goal" >"ci-out/negative/$goal.log" 2>&1; then exit 1; fi
  grep -q PACKAGE_CANDIDATE_INSTALL_OR_UNKNOWN_GOAL_FORBIDDEN "ci-out/negative/$goal.log"
done
if make -n -f "$guard" package >ci-out/negative/no-opt-in.log 2>&1; then exit 1; fi
grep -q PACKAGE_CANDIDATE_OPT_IN_REQUIRED ci-out/negative/no-opt-in.log
make -C plugin clean "${args[@]}"
make -C plugin package "${args[@]}"
shopt -s nullglob
packages=( plugin/packages/*.deb )
[[ ${#packages[@]} == 1 && ${packages[0]} == plugin/packages/com.local.systemkeyboardunifier_0.1.5_iphoneos-arm64e.deb ]]
deb=${packages[0]}
test -s "$deb"
python3 -B ci/verify_package.py "$deb" ci-out/package > ci-out/verification.log
python3 -B ci/inspect_build.py "$deb"
git diff --exit-code HEAD --
mkdir transfer
cp "$deb" ci-out/package/VERIFICATION.json ci-out/BUILD.json ci-out/SOURCE.json transfer/
(cd transfer && shasum -a 256 ./*.deb ./*.json > SHA256SUMS && shasum -a 256 -c SHA256SUMS)
printf '%s\n' 'PASS Apple build and static DEB checks. Awaiting independent dpkg inspection; no device test.'
