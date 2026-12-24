#!/usr/bin/env bash
# Hosted Mac only. No local build or fallback project selection.
set -euo pipefail
[[ ${GITHUB_ACTIONS:-} == true && ${RUNNER_OS:-} == macOS && $(uname -s) == Darwin ]]
python3 -B ci/pipeline.py check
python3 -B ci/diag-test.py
python3 -B ci/filter-test.py
export HOMEBREW_NO_AUTO_UPDATE=1 GIT_TERMINAL_PROMPT=0
case "${RUNNER_ARCH:-}" in
  X64) [[ $(uname -m) == x86_64 && -d "$DEVELOPER_DIR" ]]; export PATH="/usr/local/bin:$PATH"; expected_brew=/usr/local ;;
  ARM64) [[ $(uname -m) == arm64 && -d "$DEVELOPER_DIR" ]]; export PATH="/opt/homebrew/bin:$PATH"; expected_brew=/opt/homebrew ;;
  *) echo 'Unsupported GitHub macOS runner architecture' >&2; exit 1 ;;
esac
[[ $(brew --prefix) == "$expected_brew" ]]

# Remove only the known stale openssl@1.1 executable link that blocks openssl@3.
# Never overwrite or unlink an unexpected file/link on the hosted image.
remove_stale_openssl_link() {
  local link_path="$1" expected_target="$2" current_target
  if [[ -L "$link_path" ]]; then
    current_target=$(readlink "$link_path") || return 1
    if [[ "$current_target" != "$expected_target" ]]; then
      echo 'Unexpected existing OpenSSL symlink; refusing to remove it.' >&2
      return 1
    fi
    rm "$link_path"
  elif [[ -e "$link_path" ]]; then
    echo 'Unexpected non-symlink OpenSSL executable; refusing to replace it.' >&2
    return 1
  fi
}

# Exercise the exact cleanup policy against disposable files before touching PATH.
test_openssl_link_policy() {
  local tmp expected
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/copylogx-openssl.XXXXXX") || return 1
  expected="$expected_brew/opt/openssl@1.1/bin/openssl"
  ln -s "$expected" "$tmp/openssl"
  remove_stale_openssl_link "$tmp/openssl" "$expected"
  [[ ! -e "$tmp/openssl" && ! -L "$tmp/openssl" ]] || { rm -rf "$tmp"; return 1; }
  ln -s /tmp/unexpected-openssl "$tmp/openssl"
  if remove_stale_openssl_link "$tmp/openssl" "$expected"; then rm -rf "$tmp"; return 1; fi
  [[ -L "$tmp/openssl" && $(readlink "$tmp/openssl") == /tmp/unexpected-openssl ]] || { rm -rf "$tmp"; return 1; }
  rm "$tmp/openssl"
  : > "$tmp/openssl"
  if remove_stale_openssl_link "$tmp/openssl" "$expected"; then rm -rf "$tmp"; return 1; fi
  [[ -f "$tmp/openssl" && ! -L "$tmp/openssl" ]] || { rm -rf "$tmp"; return 1; }
  rm -rf "$tmp"
}
test_openssl_link_policy
remove_stale_openssl_link "$expected_brew/bin/openssl" "$expected_brew/opt/openssl@1.1/bin/openssl"
brew install ldid xz
export THEOS="$RUNNER_TEMP/theos"
THEOS_REV=34f8cfeed8276626a5fcc55b205b10c9f0f1b7fc
git clone --no-checkout https://github.com/roothide/theos.git "$THEOS"
git -C "$THEOS" fetch --no-tags origin "$THEOS_REV"
git -C "$THEOS" checkout --detach "$THEOS_REV"
python3 -B ci/checkout_pinned_submodules.py "$THEOS" "$THEOS_REV"
git clone --filter=blob:none --sparse https://github.com/xybp888/iOS-SDKs.git "$RUNNER_TEMP/iossdks"
git -C "$RUNNER_TEMP/iossdks" checkout --detach e006ed40fc54e646622695c057bf430cc4babd57
git -C "$RUNNER_TEMP/iossdks" sparse-checkout set iPhoneOS15.5.sdk
mkdir -p "$THEOS/sdks"
test ! -e "$THEOS/sdks/iPhoneOS15.5.sdk"
cp -R "$RUNNER_TEMP/iossdks/iPhoneOS15.5.sdk" "$THEOS/sdks/"
xcodebuild -version
xcrun clang --version
python3 -B ci/pipeline.py project
xcrun --sdk macosx clang -fobjc-arc -fblocks -Wall -Werror -Isource ci/format-test.m -framework Foundation -framework CoreFoundation -o "$RUNNER_TEMP/format-test"
"$RUNNER_TEMP/format-test"
# Build the plain detail page and four read-only diagnostic targets; no original executable is compiled.
make -C "$RUNNER_TEMP/panel" -j2 stage FINALPACKAGE=1 DEBUG=0 ARCHS=arm64e THEOS_PACKAGE_SCHEME=roothide TARGET=iphone:clang:15.5:15.0
python3 -B ci/pipeline.py handoff
