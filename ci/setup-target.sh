#!/bin/bash
# Ephemeral approved GitHub runner setup only. This script does not compile,
# sign, package, install, activate services or call any runtime budget action.
set -euo pipefail
[[ "${GITHUB_ACTIONS:-}" == true && "$(uname -s)" == Darwin ]] || {
  echo 'SETUP_NOT_RUN: GitHub macOS runner required' >&2; exit 2;
}
: "${RUNNER_TEMP:?Missing runner temp}"
export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1
command -v ldid >/dev/null || brew install ldid
command -v dpkg-deb >/dev/null || brew install dpkg
command -v lzma >/dev/null || brew install xz
for tool in git make xcrun ldid dpkg-deb python3 perl gzip lzma; do command -v "$tool"; done
git --version
python3 --version
command dpkg-deb --version
brew list --versions ldid dpkg || true
shasum -a 256 "$(command -v ldid)"
root="$RUNNER_TEMP/swaptune-0613-package-tools"
test ! -e "$root"
mkdir -p "$root"
# dm.pl/Archive::Tar chown("root","wheel") changes names, not uid/gid.
# Use dpkg's documented numeric-owner mode; keep Theos staging/signing gates.
cat > "$root/dpkg-deb-root" <<'SH'
#!/bin/sh
exec dpkg-deb --root-owner-group --no-uniform-compression "$@"
SH
chmod 0755 "$root/dpkg-deb-root"
"$root/dpkg-deb-root" --version
printf '_THEOS_PLATFORM_DPKG_DEB=%s\nTHEOS_PLATFORM_DEB_COMPRESSION_TYPE=xz\n' "$root/dpkg-deb-root" >> "$GITHUB_ENV"
export THEOS="$root/theos"
git init "$THEOS"
git -C "$THEOS" remote add origin https://github.com/roothide/theos.git
git -C "$THEOS" fetch --depth=1 origin 958fea4f779943505b15b93c88bb4db8d97b346d
git -C "$THEOS" checkout --detach FETCH_HEAD
test "$(git -C "$THEOS" rev-parse HEAD)" = 958fea4f779943505b15b93c88bb4db8d97b346d
git -C "$THEOS" submodule update --init --recursive --depth=1 vendor/include vendor/lib vendor/dm.pl
test "$(git -C "$THEOS/vendor/include" rev-parse HEAD)" = e1132e2bbc3ca15c50e2311bcd349cb7353409e1
test "$(git -C "$THEOS/vendor/lib" rev-parse HEAD)" = 85e9b5b8aff11bbefc59525c64c8f55149926e56
test "$(git -C "$THEOS/vendor/dm.pl" rev-parse HEAD)" = d9a3b72e274226dd2823c0a7c1d6d05099f4f51c
test -x "$THEOS/bin/dm.pl"
perl -c "$THEOS/bin/dm.pl"
"$THEOS/bin/dm.pl" --version
printf 'PINNED_DM=%s\n' "$(git -C "$THEOS/vendor/dm.pl" rev-parse HEAD)"
# Pinned public SDK mirror, not an Apple-distributed download. No SDK patches.
sdk_repo="$root/ios-sdks"
git init "$sdk_repo"
git -C "$sdk_repo" remote add origin https://github.com/xybp888/iOS-SDKs.git
git -C "$sdk_repo" config core.sparseCheckout true
git -C "$sdk_repo" sparse-checkout init --cone
git -C "$sdk_repo" sparse-checkout set iPhoneOS15.5.sdk
git -C "$sdk_repo" -c protocol.version=2 fetch --filter=blob:none --depth=1 origin 4a48e5409f8ea6ac422c44d91b86fa0f8ae010ff
git -C "$sdk_repo" checkout --detach FETCH_HEAD
test "$(git -C "$sdk_repo" rev-parse HEAD)" = 4a48e5409f8ea6ac422c44d91b86fa0f8ae010ff
test "$(git -C "$sdk_repo" rev-parse HEAD:iPhoneOS15.5.sdk)" = 9ed26fdef09a5185a8d3fb4ebb35c79c749dac6c
git -C "$sdk_repo" diff --exit-code HEAD -- iPhoneOS15.5.sdk
python3 - "$sdk_repo/iPhoneOS15.5.sdk" <<'PY'
from pathlib import Path
import re,sys
sdk=Path(sys.argv[1]);stubs=list(sdk.rglob('*.tbd'))
assert stubs,'SDK link declarations missing'
invalid=[str(p.relative_to(sdk)) for p in stubs if re.search(rb'(?m)^platform:[ \t]*\(null\)[ \t]*$',p.read_bytes())]
assert not invalid,'Invalid SDK platforms: '+repr(invalid)
for leaf in ['Frameworks/Foundation','Frameworks/CoreFoundation','Frameworks/UIKit','PrivateFrameworks/Preferences']:
    name=leaf.rsplit('/',1)[1];p=sdk/('System/Library/'+leaf+'.framework/'+name+'.tbd')
    assert re.search(rb'(?m)^platform:[ \t]*ios[ \t]*$',p.read_bytes()),str(p)
print('SDK15_5_LINK_DECLARATIONS_PASS',len(stubs),'stubs; known complete mirror, no local patch')
PY
mkdir -p "$THEOS/sdks"
cp -a "$sdk_repo/iPhoneOS15.5.sdk" "$THEOS/sdks/"
printf 'THEOS=%s\n' "$THEOS" >> "$GITHUB_ENV"
printf 'PINNED_THEOS=%s PINNED_HEADERS=%s PINNED_LIB=%s\n' \
  "$(git -C "$THEOS" rev-parse HEAD)" \
  "$(git -C "$THEOS/vendor/include" rev-parse HEAD)" \
  "$(git -C "$THEOS/vendor/lib" rev-parse HEAD)"
printf 'SDK_MIRROR_COMMIT=%s SDK_TREE=%s\n' \
  "$(git -C "$sdk_repo" rev-parse HEAD)" \
  "$(git -C "$sdk_repo" rev-parse HEAD:iPhoneOS15.5.sdk)"
shasum -a 256 "$THEOS/sdks/iPhoneOS15.5.sdk/SDKSettings.json"
python3 package/Tools/st_package.py environment --theos "$THEOS"
printf '%s\n' 'TARGET_TOOLS_READY; BUILD_REQUIRES_NEXT_EXPLICIT_WORKFLOW_STEP'
