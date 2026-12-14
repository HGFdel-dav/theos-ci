#!/usr/bin/env bash
set -euo pipefail
[[ ${GITHUB_ACTIONS:-} == true && $(uname -s) == Darwin && $(uname -m) == x86_64 ]]
[[ $GITHUB_REPOSITORY == HGFdel-dav/theos-ci ]]
[[ $GITHUB_REF == refs/heads/test/keyboard-unifier-package-015-ownerfix-dsym-20261214 ]]
xcodebuild -version | tee ci-out/XCODE.txt
grep -qx 'Xcode 16.4' ci-out/XCODE.txt
grep -qx 'Build version 16F6' ci-out/XCODE.txt
root="$RUNNER_TEMP/keyboard-fixed-tools"
mkdir "$root"
export KEYBOARD_TOOLS="$root"
python3 ci/ldid.py
export THEOS="$root/theos"
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=credential.helper GIT_CONFIG_VALUE_0=
git init "$THEOS"
git -C "$THEOS" remote add origin https://github.com/roothide/theos.git
git -C "$THEOS" fetch --depth=1 origin 958fea4f779943505b15b93c88bb4db8d97b346d
git -C "$THEOS" checkout --detach FETCH_HEAD
test "$(git -C "$THEOS" rev-parse HEAD)" = 958fea4f779943505b15b93c88bb4db8d97b346d
git -C "$THEOS" submodule update --init --recursive --depth=1 vendor/include vendor/lib vendor/dm.pl vendor/logos
for pair in include:e1132e2bbc3ca15c50e2311bcd349cb7353409e1 lib:85e9b5b8aff11bbefc59525c64c8f55149926e56 dm.pl:d9a3b72e274226dd2823c0a7c1d6d05099f4f51c logos:365a4e7028234e90bc2cbc724e5c87607130d3b3; do
  test "$(git -C "$THEOS/vendor/${pair%%:*}" rev-parse HEAD)" = "${pair#*:}"
done
# Prove the pinned dm.pl reproduces the non-root numeric UID/GID defect, then
# apply the auditable root-only metadata correction used for this package.
python3 ci/test_dm_owner.py "$THEOS/vendor/dm.pl/dm.pl" ci-out/dm-owner-regression.json
python3 ci/prepare_dm.py "$THEOS/vendor/dm.pl/dm.pl" "$RUNNER_TEMP/dm-owner-fixed.pl" ci-out/dm-owner-patch.json
perl -c "$RUNNER_TEMP/dm-owner-fixed.pl" > ci-out/dm-owner-perl-check.log 2>&1
mv "$RUNNER_TEMP/dm-owner-fixed.pl" "$THEOS/vendor/dm.pl/dm.pl"
chmod 755 "$THEOS/vendor/dm.pl/dm.pl"
git -C "$THEOS" submodule status --recursive > ci-out/THEOS-SUBMODULES.txt
sdk="$root/ios-sdks"
git init "$sdk"
git -C "$sdk" remote add origin https://github.com/xybp888/iOS-SDKs.git
git -C "$sdk" sparse-checkout init --cone
git -C "$sdk" sparse-checkout set iPhoneOS15.5.sdk
git -C "$sdk" -c protocol.version=2 fetch --filter=blob:none --depth=1 origin 4a48e5409f8ea6ac422c44d91b86fa0f8ae010ff
git -C "$sdk" checkout --detach FETCH_HEAD
test "$(git -C "$sdk" rev-parse HEAD)" = 4a48e5409f8ea6ac422c44d91b86fa0f8ae010ff
test "$(git -C "$sdk" rev-parse HEAD:iPhoneOS15.5.sdk)" = 9ed26fdef09a5185a8d3fb4ebb35c79c749dac6c
git -C "$sdk" diff --exit-code HEAD -- iPhoneOS15.5.sdk
python3 - "$sdk/iPhoneOS15.5.sdk" <<'PY'
import hashlib,json,pathlib,re,sys
s=pathlib.Path(sys.argv[1]); b=(s/'SDKSettings.json').read_bytes()
assert hashlib.sha256(b).hexdigest()=='59d2e694e25f37d4cd6c9d43889aae214d21b50269acd11dd6cae70a55d1333e'
assert json.loads(b)['Version']=='15.5'
for p in s.rglob('*.tbd'):
 assert not re.search(rb'(?m)^platform:[ \t]*\(null\)[ \t]*$',p.read_bytes()),str(p)
for part in ['Frameworks/Foundation','Frameworks/CoreFoundation','Frameworks/UIKit','PrivateFrameworks/Preferences']:
 p=s/('System/Library/'+part+'.framework/'+part.split('/')[-1]+'.tbd')
 assert re.search(rb'(?m)^platform:[ \t]*ios[ \t]*$',p.read_bytes()),str(p)
print('SDK15.5 commit/tree/settings digest and unpatched link declarations verified')
PY
mkdir -p "$THEOS/sdks"
cp -a "$sdk/iPhoneOS15.5.sdk" "$THEOS/sdks/"
printf 'THEOS=%s\nKEYBOARD_TOOLS=%s\n' "$THEOS" "$root" >> "$GITHUB_ENV"
printf '%s\n' "$root/bin" >> "$GITHUB_PATH"
"$root/bin/ldid" -h > ci-out/LDID-HELP.txt 2>&1 || test -s ci-out/LDID-HELP.txt
xcrun clang --version > ci-out/COMPILER.txt
