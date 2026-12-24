#!/usr/bin/env bash
# Hosted Mac only. No local build or fallback project selection.
set -euo pipefail
[[ ${GITHUB_ACTIONS:-} == true && ${RUNNER_OS:-} == macOS && $(uname -s) == Darwin ]]
python3 -B ci/pipeline.py check
python3 -B ci/policy-test.py
export HOMEBREW_NO_AUTO_UPDATE=1 GIT_TERMINAL_PROMPT=0
BREW_PREFIX=$(brew --prefix)
if [[ "$BREW_PREFIX" == /usr/local ]]; then
  if brew list --versions openssl@1.1 >/dev/null 2>&1; then
    brew unlink openssl@1.1
  fi
  legacy_link="$BREW_PREFIX/bin/openssl"
  if [[ -e "$legacy_link" || -L "$legacy_link" ]]; then
    [[ -L "$legacy_link" ]] || { echo 'refusing non-symlink legacy openssl bin' >&2; exit 1; }
    target=$(readlink "$legacy_link")
    case "$target" in
      "$BREW_PREFIX/opt/openssl@1.1/"*|"$BREW_PREFIX/Cellar/openssl@1.1/"*) rm -- "$legacy_link" ;;
      *) echo 'refusing unexpected legacy openssl target' >&2; exit 1 ;;
    esac
  fi
fi
brew install ldid xz
export THEOS="$RUNNER_TEMP/theos"
THEOS_SHA=cf549d4962c50301aeec959766d838d191aca5e9
git clone --no-checkout https://github.com/roothide/theos.git "$THEOS"
git -C "$THEOS" fetch --no-tags origin "$THEOS_SHA"
git -C "$THEOS" checkout --detach "$THEOS_SHA"
python3 -B ci/checkout_pinned_submodules.py "$THEOS" "$THEOS_SHA"
git clone --depth 1 --filter=blob:none --sparse https://github.com/xybp888/iOS-SDKs.git "$RUNNER_TEMP/iossdks"
git -C "$RUNNER_TEMP/iossdks" sparse-checkout set iPhoneOS15.5.sdk
mkdir -p "$THEOS/sdks"
test ! -e "$THEOS/sdks/iPhoneOS15.5.sdk"
cp -R "$RUNNER_TEMP/iossdks/iPhoneOS15.5.sdk" "$THEOS/sdks/"
xcodebuild -version
xcrun clang --version
python3 -B ci/pipeline.py project
xcrun --sdk macosx clang -fobjc-arc -fblocks -Wall -Werror -Isource ci/format-test.m -framework Foundation -framework CoreFoundation -o "$RUNNER_TEMP/format-test"
"$RUNNER_TEMP/format-test"
make -C "$RUNNER_TEMP/panel" -j2 stage FINALPACKAGE=1 DEBUG=0 ARCHS=arm64e THEOS_PACKAGE_SCHEME=roothide TARGET=iphone:clang:15.5:15.0
python3 -B ci/pipeline.py handoff
