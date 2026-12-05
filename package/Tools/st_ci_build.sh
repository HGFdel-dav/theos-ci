#!/bin/sh
# FUTURE approved GitHub runner only. No download, push, install or activation.
set -eu
if [ "${GITHUB_ACTIONS:-}" != true ] || [ "$(uname -s)" != Darwin ]; then
    echo 'Refusing local/iSH build; use Python source checks instead.' >&2
    exit 2
fi
if [ "${1:-roothide}" != roothide ] || [ "$#" -gt 1 ]; then
    echo 'Only roothide arm64e is approved.' >&2
    exit 2
fi
: "${THEOS:?Runner must already have the reviewed RootHide Theos and SDK15.5}"
cd "$(dirname "$0")/.."
export PYTHONDONTWRITEBYTECODE=1
# Complete logs are retained even if a stage fails; no pipeline hides its exit.
mkdir -p ci-out
logged() {
    log=$1; shift
    if "$@" >"ci-out/$log" 2>&1; then
        cat "ci-out/$log"
    else
        result=$?
        cat "ci-out/$log"
        return "$result"
    fi
}
logged SOURCE-CHECK.log python3 Tools/st_package.py source
logged PACKAGING-TESTS.log python3 Tools/test_packaging.py
logged SOURCE-ARCHIVE-TESTS.log python3 Tools/test_source_archive.py
logged PORTABLE.log python3 Tools/test_local.py --output ci-out/PORTABLE.json
logged ENVIRONMENT.log python3 Tools/st_package.py environment --theos "$THEOS"
logged TARGET-SYNTAX.log sh Tools/check_target_sdk.sh
logged NATIVE-PATHS.log sh Tools/check_native.sh
logged CLEAN.log make clean THEOS_PACKAGE_SCHEME=roothide
if ! make package THEOS_PACKAGE_SCHEME=roothide PACKAGE_VERSION=0.6.15 FINALPACKAGE=1 >ci-out/build.log 2>&1; then
    cat ci-out/build.log
    exit 1
fi
cat ci-out/build.log
deb=packages/dev.pear.swaptune_0.6.15_iphoneos-arm64e.deb
logged VERIFY.json python3 Tools/st_package.py verify-deb --deb "$deb"
cp "$deb" ci-out/
# Archive from the repository root and verify every committed path/blob/mode.
logged SOURCE-ARCHIVE.json python3 Tools/st_source_archive.py --output "ci-out/SwapTune-0.6.15-Source.zip"
git rev-parse HEAD >ci-out/SOURCE-COMMIT
git -C "$THEOS" rev-parse HEAD >ci-out/THEOS-COMMIT
xcrun clang --version >ci-out/COMPILER.txt
find .theos -type d -name '*.dSYM' -prune -exec cp -R '{}' ci-out/ \;
# dSYM generation remains runner-dependent: absence is not a success claim.
find ci-out -type d -name '*.dSYM' >ci-out/DSYM-LIST.txt
printf '%s\n' 'SwapTune 0.6.15 incomplete smoothness candidate; no install/activation/budget call/restart performed.' 'Service wiring, capacity, private permission, device loading and performance remain UNVALIDATED.' 'Budget renewal is a separate manual command; never invoked by watch or packaging.' >ci-out/BOUNDARY.txt
python3 -c 'import hashlib,pathlib; root=pathlib.Path("ci-out"); names=["dev.pear.swaptune_0.6.15_iphoneos-arm64e.deb","SwapTune-0.6.15-Source.zip","VERIFY.json","SOURCE-ARCHIVE.json","BOUNDARY.txt","SOURCE-COMMIT"]; print("".join(hashlib.sha256((root/n).read_bytes()).hexdigest()+"  "+n+"\n" for n in names),end="")' >ci-out/SHA256SUMS
(cd ci-out && shasum -a 256 -c SHA256SUMS)
printf '%s\n' 'LOCAL_CANDIDATE_PACKAGE_STATIC_VERIFIED 0.6.15; INCOMPLETE_NOT_DEVICE_VALIDATED'
