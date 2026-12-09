#!/bin/bash
# One actual RootHide arm64e package build and strict static verification.
set -euo pipefail
[[ "${GITHUB_ACTIONS:-}" == true && "$(uname -s)" == Darwin ]] || {
  echo 'BUILD_NOT_RUN: GitHub macOS runner required' >&2; exit 2;
}
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
rm -rf ci-out packages .theos
mkdir -p ci-out
{
  make clean
  make package THEOS_PACKAGE_SCHEME=roothide PACKAGE_VERSION=0.6.37 FINALPACKAGE=1
} >ci-out/build.log 2>&1
cat ci-out/build.log
deb="packages/dev.pear.swaptune_0.6.37_iphoneos-arm64e.deb"
test -f "$deb"
python3 ci/verify_package.py "$deb" "$root" >ci-out/VERIFY.json
cp "$deb" ci-out/
git archive --format=zip --prefix=SwapTune-0.6.37-Source/ HEAD >ci-out/SwapTune-0.6.37-Source.zip
python3 ci/verify_source.py ci-out/SwapTune-0.6.37-Source.zip "$root" >ci-out/SOURCE-ARCHIVE.json
git rev-parse HEAD >ci-out/SOURCE-COMMIT
git -C "$THEOS" rev-parse HEAD >ci-out/THEOS-COMMIT
xcrun clang --version >ci-out/COMPILER.txt
find .theos -type d -name '*.dSYM' -prune -exec cp -R {} ci-out/ \;
find ci-out -type d -name '*.dSYM' >ci-out/DSYM-LIST.txt
python3 ci/verify_dsym.py ci-out DSYM-LIST.txt >ci-out/DSYM-VERIFY.json
printf '%s\n' \
  'SwapTune 0.6.37 original-rebase port; strict static package verification PASS.' \
  'No install, activation, device load, budget reset, logout or reboot.' >ci-out/BOUNDARY.txt
python3 - >ci-out/SHA256SUMS <<'PY'
import hashlib
from pathlib import Path
root=Path('ci-out')
names=['dev.pear.swaptune_0.6.37_iphoneos-arm64e.deb','SwapTune-0.6.37-Source.zip',
       'VERIFY.json','SOURCE-ARCHIVE.json','DSYM-VERIFY.json','BOUNDARY.txt','SOURCE-COMMIT']
print(''.join(hashlib.sha256((root/n).read_bytes()).hexdigest()+'  '+n+'\n' for n in names),end='')
PY
(cd ci-out && shasum -a 256 -c SHA256SUMS)
printf '%s\n' 'ACTUAL_PACKAGE_AND_SOURCE_STATIC_VERIFIED 0.6.37; NOT_DEVICE_VALIDATED'
