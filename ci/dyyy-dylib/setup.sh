#!/bin/bash
# Runs only on the authorized GitHub macOS runner, never on iSH.
set -euo pipefail
if [ "$(uname -s)" != Darwin ] || [ "$(uname -m)" != x86_64 ]; then
  echo 'This script requires an Intel macOS CI runner' >&2; exit 2
fi
: "${GITHUB_WORKSPACE:?}" "${RUNNER_TEMP:?}" "${GITHUB_ENV:?}"
# xtrace is intentional: the previous one-off run exited during setup before Theos.
# Never pass credentials to this script; command traces contain only pinned public URLs.
PS4='+setup:${LINENO}: '
set -x
setup_failed() { local rc=$?; printf 'SETUP_FAILED rc=%s line=%s command=%s\n' "$rc" "${BASH_LINENO[0]:-?}" "$BASH_COMMAND" >&2; }
trap setup_failed ERR
ROOT="$GITHUB_WORKSPACE"
mkdir -p "$ROOT/test-evidence"
THEOS_COMMIT=958fea4f779943505b15b93c88bb4db8d97b346d
SDK_COMMIT=4a48e5409f8ea6ac422c44d91b86fa0f8ae010ff
LDID_SHA=d15baf446b7908b202210f3d852e8ba794c6fba4d7f83fe55f9db89b2a2ff9f6
LDID="$RUNNER_TEMP/dyyy-ldid"
THEOS="$RUNNER_TEMP/dyyy-theos"
SDKS="$RUNNER_TEMP/dyyy-sdks"
if [ -e "$LDID" ] || [ -e "$THEOS" ] || [ -e "$SDKS" ]; then
  echo 'Stale toolchain path; refusing overwrite' >&2; exit 3
fi
curl --fail --location --max-time 120 https://github.com/ProcursusTeam/ldid/releases/download/v2.1.5-procursus8/ldid_macosx_x86_64 --output "$LDID"
echo "$LDID_SHA  $LDID" | shasum -a 256 -c -
chmod 755 "$LDID"
bash "$ROOT/ci/dyyy-dylib/resolve_xcrun_tools.sh" "$ROOT/test-evidence" clang dsymutil nm dyld_info
lipo -verify_arch x86_64 "$LDID" > "$ROOT/test-evidence/ldid-lipo.log" 2>"$ROOT/test-evidence/ldid-lipo.stderr" || { echo 'LDID_ARCH_VERIFY_FAILED' >&2; cat "$ROOT/test-evidence/ldid-lipo.stderr" >&2; exit 13; }
file_info="$(file -b "$LDID" 2>"$ROOT/test-evidence/ldid-file.stderr")" || { cat "$ROOT/test-evidence/ldid-file.stderr" >&2; exit 12; }
printf 'LDID_FILE %s\n' "$file_info" | tee "$ROOT/test-evidence/ldid-file.log"
if ! otool -L "$LDID" > "$ROOT/test-evidence/ldid-dependencies.log" 2>"$ROOT/test-evidence/ldid-otool.stderr"; then
  echo 'LDID_OTOOL_FAILED' >&2; cat "$ROOT/test-evidence/ldid-otool.stderr" >&2; exit 14
fi
if grep -E '/usr/local/|/opt/homebrew/' "$ROOT/test-evidence/ldid-dependencies.log"; then
  echo 'LDID_HAS_NON_SYSTEM_DYNAMIC_DEPENDENCY' >&2; exit 15
fi

git init "$THEOS"
git -C "$THEOS" remote add origin https://github.com/roothide/theos.git
git -C "$THEOS" fetch --depth 1 origin "$THEOS_COMMIT"
git -C "$THEOS" checkout --detach FETCH_HEAD
[ "$(git -C "$THEOS" rev-parse HEAD)" = "$THEOS_COMMIT" ]
git -C "$THEOS" submodule update --init --recursive

git init "$SDKS"
git -C "$SDKS" remote add origin https://github.com/xybp888/iOS-SDKs.git
git -C "$SDKS" sparse-checkout init --cone
git -C "$SDKS" sparse-checkout set iPhoneOS15.5.sdk
git -C "$SDKS" -c protocol.version=2 fetch --depth 1 --filter=blob:none origin "$SDK_COMMIT"
git -C "$SDKS" checkout --detach FETCH_HEAD
[ "$(git -C "$SDKS" rev-parse HEAD)" = "$SDK_COMMIT" ]
[ -d "$SDKS/iPhoneOS15.5.sdk/System/Library/Frameworks/UIKit.framework" ]
mkdir -p "$THEOS/sdks"
cp -R "$SDKS/iPhoneOS15.5.sdk" "$THEOS/sdks/"
printf 'THEOS=%s\nLDID=%s\n' "$THEOS" "$LDID" >> "$GITHUB_ENV"
{
  sw_vers
  xcodebuild -version
  xcrun --sdk macosx --show-sdk-version
  git -C "$THEOS" rev-parse HEAD
  git -C "$THEOS" submodule status --recursive
  git -C "$SDKS" rev-parse HEAD
  shasum -a 256 "$LDID"
} > "$ROOT/test-evidence/toolchain.log"
