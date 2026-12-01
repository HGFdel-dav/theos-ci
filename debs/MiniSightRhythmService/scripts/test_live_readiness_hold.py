#!/usr/bin/env python3
"""Admission tests only. The fake make must never run; no native build or audio."""
from pathlib import Path
import os, subprocess, sys, tempfile, json
S = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory(prefix='ms-build-admission-') as td:
    root = Path(td); marker = root/'MAKE-WAS-CALLED'; out = root/'output'
    fake = root/'make'; fake.write_text('#!/bin/sh\ntouch "'+str(marker)+'"\nexit 91\n'); fake.chmod(0o700)
    base = dict(os.environ, PATH=str(root)+os.pathsep+os.environ.get('PATH', ''))
    for ci, approval in [('false', '1'), ('true', '0'), ('false', '0')]:
        env = dict(base, CI=ci, MINISIGHT_RHYTHM_CI_BUILD_APPROVED=approval)
        for scheme in ['roothide', 'rootless']:
            p = subprocess.run([sys.executable, str(S/'scripts/package_pair.py'), '--service', str(S),
                '--output', str(out), '--mode', 'LIVE', '--scheme', scheme, '--build'],
                env=env, capture_output=True, text=True, timeout=20)
            assert p.returncode != 0 and 'REFUSED:' in p.stderr, (scheme, p.stdout, p.stderr)
            assert not marker.exists() and not out.exists()
    env = dict(base, CI='true', MINISIGHT_RHYTHM_CI_BUILD_APPROVED='1')
    cmd = [sys.executable, str(S/'scripts/check_live_readiness.py')]
    p = subprocess.run(cmd+['--purpose', 'build', '--service', str(S)], env=env,
                       capture_output=True, text=True, timeout=20)
    r = json.loads(p.stdout)
    assert p.returncode == 0 and r['build_allowed'] and not r['release_allowed'], r
    assert not r['device_validated'] and not marker.exists() and not out.exists()
    p = subprocess.run(cmd, env=env, capture_output=True, text=True, timeout=20)
    r = json.loads(p.stdout)
    assert p.returncode == 2 and not r['release_allowed']
    p = subprocess.run(cmd+['--purpose', 'build'], env=dict(base, CI='false', MINISIGHT_RHYTHM_CI_BUILD_APPROVED='1'),
                       capture_output=True, text=True, timeout=20)
    assert p.returncode == 2 and not json.loads(p.stdout)['build_allowed']
    print('PASS unauthorized local/CI refuses before make; approved CI source admits build only; release/device acceptance remains separate')
