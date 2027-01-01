"""Mandatory macOS acceptance for the existing Foundation adapter, not device UIKit."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
REPO = ROOT.parents[1]
RECEIPT = ROOT / 'build-window-native.json'
VERSION = '0.1.0~alpha511+clone0.156'
DRIVER = 'tests/test_window_continuity_adapter.py'
TEST = 'WindowContinuityAdapter.test_native_foundation_behavior'
# Independent of the driver's CASES: silently truncating its loop is not a pass.
REQUIRED = ('begin', 'move_cancel', 'queue', 'content', 'reconcile_resize',
            'frame_failure', 'diagnostics', 'normal_settle', 'dock_settle',
            'expanded_settle', 'stale_settle', 'canvas_repair', 'canvas_cancel',
            'canvas_refuses', 'canvas_expansion', 'canvas_two_windows', 'canvas_verifier',
            'canvas_keyboard_restore', 'canvas_keyboard_revoked',
            'scene_reveal', 'scene_lost', 'scene_failure', 'scene_owner', 'scene_park_restore',
            'scene_surface_guards', 'scene_control_level', 'scene_park_stable',
            'scene_manager_resolution')
INPUTS = ('control', 'control.in', 'Common/PXCloneLaunch.m', 'Common/PXWindowMemoryStore.m',
          'Common/PXWindowMemory.m', 'Common/PXWindowMemory.h', 'Common/PXWindowInputDiagnostics.m',
          'Common/PXWindowCanvasPolicy.h',
          'Common/PXWindowVisibilityPolicy.h', 'Common/PXWindowContinuity.h', 'Common/PXWindowMemoryPolicy.h',
          'Common/PXWindowSourceLayout.h', 'tests/test_window_source_layout.py',
          'tests/window_source_layout_harness.c',
          'Common/PXWindowDiagnosticPolicy.h', DRIVER, 'tests/window_continuity_adapter/cases.m',
          'tests/window_continuity_adapter/canvas_cases.inc', 'tests/window_continuity_adapter/fake_uikit.h',
          'tests/window_continuity_adapter/scene_boundary.h', 'tests/window_continuity_adapter/scene_cases.inc',
          'tools/require_window_continuity.py')


def need(condition, reason):
    if not condition:
        raise ValueError(reason)


def file_hashes():
    paths = [ROOT / name for name in INPUTS] + [REPO / '.github/workflows/build-parallelx.yml']
    return {p.relative_to(REPO).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest() for p in paths}


def identity():
    need(sys.platform == 'darwin' and shutil.which('xcrun'), 'requires macOS with xcrun; NOT RUN')
    for meta in ('control', 'control.in'):
        versions = re.findall(r'^Version: (.+)$', (ROOT / meta).read_text(), re.M)
        need(versions == [VERSION], 'missing, duplicate or stale ' + meta + ' version')
    head = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=REPO, text=True).strip()
    need(re.fullmatch('[0-9a-f]{40}', head) and head == os.getenv('GITHUB_SHA'), 'wrong checkout')
    run, attempt = os.getenv('GITHUB_RUN_ID', ''), os.getenv('GITHUB_RUN_ATTEMPT', '')
    need(all(re.fullmatch('[1-9][0-9]*', v) for v in (run, attempt)), 'missing CI identity')
    inputs = file_hashes()
    subprocess.run(['git', 'ls-files', '--error-unmatch', '--', *inputs], cwd=REPO,
                   stdout=subprocess.DEVNULL, check=True)
    subprocess.run(['git', 'diff', '--quiet', 'HEAD', '--', *inputs], cwd=REPO, check=True)
    return dict(commit=head, run=run, attempt=attempt, version=VERSION, sha256=inputs)


def parse_result(rc, stdout, stderr, source_hash):
    need(type(rc) is int and rc == 0, 'Apple adapter process failed')
    need(re.findall(r'^Ran (\d+) tests? in ', stderr, re.M) == ['1'] and
         stderr.strip().splitlines()[-1] == 'OK', 'expected one successful, unskipped native test')
    lines = stdout.splitlines()
    extraction = [s for s in lines if s.startswith('adapter extraction:')]
    need(extraction == ['adapter extraction: functions=60 classes=3 source_sha256=' + source_hash],
         'wrong production extraction')
    builds = [s for s in lines if s.startswith('+ ') and ' --sdk macosx clang ' in s]
    need(len(builds) == 1 and '-framework Foundation' in builds[0] and
         '-framework CoreGraphics' in builds[0] and ' -o ' in builds[0] and
         '-fsyntax-only' not in builds[0], 'missing native executable build')
    executable = builds[0].rsplit(' -o ', 1)[1]
    need(executable.endswith('/adapter'), 'unexpected executable')
    rows = []
    for index, line in enumerate(lines):
        if line.startswith('PASS'):
            match = re.fullmatch(r'PASS ([a-z_]+) checks=([1-9][0-9]*)', line)
            need(match and index > 0 and lines[index-1] == '+ ' + executable + ' ' + match[1],
                 'invalid native case or missing invocation: ' + line)
            rows.append((match[1], int(match[2])))
    need(tuple(k for k, _ in rows) == REQUIRED, 'missing, duplicate or unexpected case')
    need([s for s in lines if s.startswith('+ ')] == builds + ['+ ' + executable + ' ' + k for k in REQUIRED],
         'wrong native commands')
    return dict(rows)


def validate(record, expected):
    need(record['identity'] == expected, 'receipt does not match this build')
    source = expected['sha256']['debs/ParallelX/Common/PXWindowMemory.m']
    rows = parse_result(record['returncode'], record['stdout'], record['stderr'], source)
    need(record['checks'] == rows, 'native counts changed')
    return rows


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--verify', action='store_true', help='recheck the same run before packaging or export')
    args = parser.parse_args()
    start = identity()
    if not args.verify:
        need(os.getenv('PXWM_REQUIRE_NATIVE') == '1', 'required native switch not set')
        need(not RECEIPT.exists(), 'refusing to reuse a previous receipt')
        proc = subprocess.run([sys.executable, '-B', DRIVER, TEST], cwd=ROOT,
                              env=dict(os.environ, PYTHON_COLORS='0', NO_COLOR='1'),
                              text=True, capture_output=True, timeout=180)
        print(proc.stdout, end='', flush=True)
        print(proc.stderr, end='', file=sys.stderr, flush=True)
        source = start['sha256']['debs/ParallelX/Common/PXWindowMemory.m']
        checks = parse_result(proc.returncode, proc.stdout, proc.stderr, source)
        record = dict(identity=start, checks=checks, returncode=proc.returncode,
                      stdout=proc.stdout, stderr=proc.stderr)
        with RECEIPT.open('x', encoding='utf-8') as f:
            json.dump(record, f, indent=2)
    rows = validate(json.loads(RECEIPT.read_text()), identity())
    print('WINDOW_FOUNDATION_VERIFIED cases=%d checks=%d' % (len(rows), sum(rows.values())))


if __name__ == '__main__':
    try:
        main()
    except (OSError, KeyError, TypeError, ValueError, subprocess.SubprocessError) as error:
        raise SystemExit('WINDOW_FOUNDATION_BLOCKED: ' + str(error))
