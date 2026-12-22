#!/usr/bin/env bash
# Hosted Mac only. No local build or fallback project selection.
set -euo pipefail
[[ ${GITHUB_ACTIONS:-} == true && ${RUNNER_OS:-} == macOS && $(uname -s) == Darwin ]]
[[ ${RUNNER_ARCH:-} == ARM64 && $(uname -m) == arm64 ]] || { echo 'Expected Apple Silicon runner' >&2; exit 1; }
[[ -d "$DEVELOPER_DIR" ]] || { echo 'Xcode 16.4 is unavailable' >&2; exit 1; }
echo "Mac host: $RUNNER_ARCH / $(uname -m)"
python3 -B ci/pipeline.py check
# Fail closed before bootstrapping Theos. No test code is staged into the product.
xcrun --sdk macosx clang -fobjc-arc -fblocks -Wall -fno-modules -Isource ci/store_native.m -framework Foundation -o "$RUNNER_TEMP/store-check"
"$RUNNER_TEMP/store-check" | tee "$RUNNER_TEMP/store-check.log"
grep -Eq '^SYSTEMX_STORE_NATIVE_PASS checks=[1-9][0-9]+ dual-root sparse full safety rollback interrupted denied$' "$RUNNER_TEMP/store-check.log"
export HOMEBREW_NO_AUTO_UPDATE=1 GIT_TERMINAL_PROMPT=0
# Native Apple Silicon Homebrew; never unlink or remove Intel tools.
export PATH="/opt/homebrew/bin:$PATH"
[[ $(brew --prefix) == /opt/homebrew ]] || { echo 'Expected native ARM Homebrew' >&2; exit 1; }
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
# Only the four .m files and resources. No original executable is present on this runner.
make -C "$RUNNER_TEMP/panel" -j2 stage FINALPACKAGE=1 DEBUG=0 ARCHS=arm64e THEOS_PACKAGE_SCHEME=roothide TARGET=iphone:clang:15.5:15.5
python3 -B ci/pipeline.py handoff
