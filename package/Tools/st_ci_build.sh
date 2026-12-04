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
logged PORTABLE.log python3 Tools/test_local.py --output ci-out/PORTABLE.json
logged ENVIRONMENT.log python3 Tools/st_package.py environment --theos "$THEOS"
logged TARGET-SYNTAX.log sh Tools/check_target_sdk.sh
logged NATIVE-PATHS.log sh Tools/check_native.sh
logged CLEAN.log make clean THEOS_PACKAGE_SCHEME=roothide
if ! make package THEOS_PACKAGE_SCHEME=roothide PACKAGE_VERSION=0.6.13 FINALPACKAGE=1 >ci-out/build.log 2>&1; then
    cat ci-out/build.log
    exit 1
fi
cat ci-out/build.log
deb=packages/dev.pear.swaptune_0.6.13_iphoneos-arm64e.deb
logged VERIFY.json python3 Tools/st_package.py verify-deb --deb "$deb"
cp "$deb" ci-out/
# Archive exactly the clean tracked project subtree, not generated build files.
git diff --exit-code -- .
git diff --cached --exit-code -- .
prefix=$(git rev-parse --show-prefix)
if [ -n "$prefix" ]; then source_tree="HEAD:${prefix%/}"; else source_tree=HEAD; fi
git archive --format=zip --prefix=SwapTune-0.6.13/ --output="$PWD/ci-out/SwapTune-0.6.13-Source.zip" "$source_tree"
python3 -c 'from pathlib import Path; import zipfile; p=Path("ci-out/SwapTune-0.6.13-Source.zip"); z=zipfile.ZipFile(p); assert z.testzip() is None; assert not any(any(x in n.split("/") for x in [".git",".theos","packages","ci-out","__pycache__"]) or n.endswith((".deb",".ipa",".pyc")) for n in z.namelist())'
git rev-parse HEAD >ci-out/SOURCE-COMMIT
git -C "$THEOS" rev-parse HEAD >ci-out/THEOS-COMMIT
xcrun clang --version >ci-out/COMPILER.txt
find .theos -type d -name '*.dSYM' -prune -exec cp -R '{}' ci-out/ \;
# dSYM generation remains runner-dependent: absence is not a success claim.
find ci-out -type d -name '*.dSYM' >ci-out/DSYM-LIST.txt
printf '%s\n' 'SwapTune 0.6.13 manual-budget test candidate; no install/activation/budget call/restart performed.' 'Private permission, loading and actual budget/freezing effects are NOT DEVICE VALIDATED.' 'Budget reset can change its window/statistics and NAND I/O; no rollback, no automatic retries.' >ci-out/BOUNDARY.txt
python3 -c 'import hashlib,pathlib; root=pathlib.Path("ci-out"); names=["dev.pear.swaptune_0.6.13_iphoneos-arm64e.deb","SwapTune-0.6.13-Source.zip","VERIFY.json","BOUNDARY.txt","SOURCE-COMMIT"]; print("".join(hashlib.sha256((root/n).read_bytes()).hexdigest()+"  "+n+"\n" for n in names),end="")' >ci-out/SHA256SUMS
(cd ci-out && shasum -a 256 -c SHA256SUMS)
printf '%s\n' 'MANUAL_BUDGET_TEST_PACKAGE_VERIFIED 0.6.13; NOT_DEVICE_VALIDATED'
