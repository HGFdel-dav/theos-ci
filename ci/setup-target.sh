#!/bin/bash
# Ephemeral GitHub runner preparation for SYNTAX TESTS ONLY. No make, package,
# archive, signing, launchd, runtime preference mutation, push or device access.
set -euo pipefail
[[ "${GITHUB_ACTIONS:-}" == true && "$(uname -s)" == Darwin ]] || {
  echo 'SETUP_NOT_RUN: GitHub macOS runner required' >&2; exit 2;
}
: "${RUNNER_TEMP:?Missing runner temp}"
export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1
command -v ldid >/dev/null || brew install ldid
command -v dpkg-deb >/dev/null || brew install dpkg
for tool in git make xcrun ldid dpkg-deb python3; do command -v "$tool"; done
git --version
python3 --version
command dpkg-deb --version
brew list --versions ldid dpkg || true
shasum -a 256 "$(command -v ldid)"
root="$RUNNER_TEMP/swaptune-0612-target-tools"
test ! -e "$root"
mkdir -p "$root"
export THEOS="$root/theos"
git init "$THEOS"
git -C "$THEOS" remote add origin https://github.com/roothide/theos.git
git -C "$THEOS" fetch --depth=1 origin 958fea4f779943505b15b93c88bb4db8d97b346d
git -C "$THEOS" checkout --detach FETCH_HEAD
test "$(git -C "$THEOS" rev-parse HEAD)" = 958fea4f779943505b15b93c88bb4db8d97b346d
git -C "$THEOS" submodule update --init --recursive --depth=1 vendor/include vendor/lib
test "$(git -C "$THEOS/vendor/include" rev-parse HEAD)" = e1132e2bbc3ca15c50e2311bcd349cb7353409e1
test "$(git -C "$THEOS/vendor/lib" rev-parse HEAD)" = 85e9b5b8aff11bbefc59525c64c8f55149926e56
# This is a pinned public SDK mirror, not an Apple-provided download. Its real
# SDK tree is checked out verbatim; do not patch declarations or add SDK stubs.
sdk_repo="$root/ios-sdks"
git init "$sdk_repo"
git -C "$sdk_repo" remote add origin https://github.com/xybp888/iOS-SDKs.git
git -C "$sdk_repo" config core.sparseCheckout true
git -C "$sdk_repo" sparse-checkout init --cone
git -C "$sdk_repo" sparse-checkout set iPhoneOS15.5.sdk
git -C "$sdk_repo" -c protocol.version=2 fetch --filter=blob:none --depth=1 origin 31ba85f41ab7d8107c0ebeb31960b63914ade6e4
git -C "$sdk_repo" checkout --detach FETCH_HEAD
test "$(git -C "$sdk_repo" rev-parse HEAD)" = 31ba85f41ab7d8107c0ebeb31960b63914ade6e4
git -C "$sdk_repo" diff --exit-code HEAD -- iPhoneOS15.5.sdk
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
python3 diagnostic/Tools/st_package.py environment --theos "$THEOS"
printf '%s\n' 'TARGET_TOOLS_READY; SOURCE_ONLY_VALIDATION_NO_PACKAGE'
