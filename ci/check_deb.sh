#!/usr/bin/env bash
# Linux CI, independent of the Apple builder. Inspect only, never install.
set -euo pipefail
[[ ${GITHUB_ACTIONS:-} == true && $(uname -s) == Linux ]]
[[ $GITHUB_REPOSITORY == HGFdel-dav/theos-ci && $GITHUB_EVENT_NAME == push && $GITHUB_RUN_ATTEMPT == 1 ]]
[[ $GITHUB_REF == refs/heads/test/keyboard-unifier-package-015-ownerfix-dsym-20261214 ]]
deb=transfer/com.local.systemkeyboardunifier_0.1.5_iphoneos-arm64e.deb
(cd transfer && sha256sum -c SHA256SUMS)
cmp transfer/SOURCE.json ci-out/SOURCE.json
python3 -B ci/verify_package.py "$deb" ci-out/independent > ci-out/linux-audit.log
cmp transfer/VERIFICATION.json ci-out/independent/VERIFICATION.json
dpkg-deb -I "$deb" | tee ci-out/control.txt
dpkg-deb -c "$deb" | tee ci-out/contents.txt
test "$(dpkg-deb -f "$deb" Package)" = com.local.systemkeyboardunifier
test "$(dpkg-deb -f "$deb" Version)" = 0.1.5
test "$(dpkg-deb -f "$deb" Architecture)" = iphoneos-arm64e
dpkg-deb -e "$deb" ci-out/debian
dpkg-deb -x "$deb" ci-out/payload
python3 -B ci/delivery.py "$deb"
git diff --exit-code HEAD --
(cd delivery && sha256sum -- * > SHA256SUMS && sha256sum -c SHA256SUMS)
