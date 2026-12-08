#!/bin/sh
# Syntax-only TARGET validation. No object generation, linking, DEB, launch or
# device operation. Invoke only in a separately approved GitHub macOS build.
set -eu
if [ "${GITHUB_ACTIONS:-}" != true ] || [ "$(uname -s)" != Darwin ]; then
    echo 'TARGET_SDK_NOT_RUN: approved GitHub macOS + fixed iPhoneOS15.5 SDK required; local/iSH refused.' >&2
    exit 2
fi
: "${THEOS:?Reviewed RootHide Theos must already be installed on the runner}"
cd "$(dirname "$0")/.."
python3 Tools/st_package.py environment --theos "$THEOS"
sdk="$THEOS/sdks/iPhoneOS15.5.sdk"
test -d "$sdk"
# Use the fixed SDK as the real sysroot and the real private-framework headers;
# no invented stubs, no newer SDK silently selected, no removed feature to pass.
xcrun --sdk iphoneos clang --version
for source in Sources/*.m; do
    xcrun --sdk iphoneos clang -target arm64e-apple-ios15.5 -isysroot "$sdk" \
        -fobjc-arc -fblocks -fsyntax-only -Wall \
        -Werror=nullability-completeness -Werror=nullability -Werror=nonnull -Werror=unused-function \
        -DTHEOS_PACKAGE_SCHEME_ROOTHIDE=1 -DAPELIN_BOOTSTRAP_ROOTHIDE=1 \
        -DST_STRIP_NSLOG=1 -include Tools/STBuildGuard.h \
        -ISources -I"$THEOS/include" -I"$THEOS/vendor/include" \
        -F"$sdk/System/Library/PrivateFrameworks" "$source"
done
for source in Sources/Prefs/*.m; do
    xcrun --sdk iphoneos clang -target arm64e-apple-ios15.5 -isysroot "$sdk" \
        -fobjc-arc -fblocks -fsyntax-only -Wall \
        -Werror=nullability-completeness -Werror=nullability -Werror=nonnull -Werror=unused-function \
        -DTHEOS_PACKAGE_SCHEME_ROOTHIDE=1 -DAPELIN_BOOTSTRAP_ROOTHIDE=1 \
        -DST_STRIP_NSLOG=1 -include Tools/STBuildGuard.h -include Tools/STPrefsSDK.h \
        -ISources -I"$THEOS/include" -I"$THEOS/vendor/include" \
        -F"$sdk/System/Library/PrivateFrameworks" "$source"
done
printf '%s\n' 'TARGET_SYNTAX_PASS iPhoneOS15.5_arm64e_REAL_SOURCES; NO_LINK_OR_DEVICE_PROOF'
