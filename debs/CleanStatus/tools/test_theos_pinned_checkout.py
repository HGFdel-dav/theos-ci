#!/usr/bin/env python3
"""Strict source contract: CI must not fall back to a moving Theos revision."""
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
workflow=(ROOT.parents[1]/'.github/workflows/build-cleanstatus-0316.yml').read_text()
helper=(ROOT/'tools/checkout_pinned_submodules.py').read_text()
assert 'THEOS_REV=958fea4f779943505b15b93c88bb4db8d97b346d' in workflow
assert 'git -C "$HOME/theos" fetch --no-tags origin "$THEOS_REV"' in workflow
assert 'git -C "$HOME/theos" checkout --detach "$THEOS_REV"' in workflow
assert 'checkout_pinned_submodules.py' in workflow
assert 'git -C "$HOME/theos" submodule update --init --recursive --depth 1' not in workflow
assert "'ls-tree','HEAD','--',relative" in helper
assert "mode!='160000' or kind!='commit'" in helper
assert "'fetch','--no-tags','origin',sha" in helper
assert "'checkout','--detach',sha" in helper
assert 'actual!=sha' in helper
assert "not url.startswith('https://')" in helper
assert 'MAX_DEPTH=12' in helper
print('PASS Theos fixed-revision checkout guard; no CI/build executed.')
