#!/usr/bin/env bash
# Hosted Mac only. No local build or fallback project selection.
set -euo pipefail
[[ ${GITHUB_ACTIONS:-} == true && ${RUNNER_OS:-} == macOS && $(uname -s) == Darwin ]]
python3 -B ci/pipeline.py check
export HOMEBREW_NO_AUTO_UPDATE=1 GIT_TERMINAL_PROMPT=0
[[ $RUNNER_ARCH == ARM64 && $(uname -m) == arm64 && -d "$DEVELOPER_DIR" ]]
export PATH="/opt/homebrew/bin:$PATH"
[[ $(brew --prefix) == /opt/homebrew ]]
brew install ldid xz
export THEOS="$RUNNER_TEMP/theos"
git clone --recursive https://github.com/roothide/theos.git "$THEOS"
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
# Only the three source files for the native detail page. No original executable is present on this runner.
make -C "$RUNNER_TEMP/panel" -j2 stage FINALPACKAGE=1 DEBUG=0 ARCHS=arm64e THEOS_PACKAGE_SCHEME=roothide TARGET=iphone:clang:15.5:15.0
python3 -B ci/pipeline.py handoff
