#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Bounded host/syntax gates; no iOS loading or real audio/network execution.
--prepare-only starts no compiler or make, and reports NOT_EXECUTED explicitly.
"""
from pathlib import Path
import argparse, json, shutil, subprocess, sys, time

p = argparse.ArgumentParser(description=__doc__)
p.add_argument('--service', type=Path, default=Path(__file__).resolve().parents[1])
p.add_argument('--output', required=True, type=Path)
p.add_argument('--sdk', default='/opt/theos/sdks/iPhoneOS15.5.sdk')
p.add_argument('--prepare-only', action='store_true')
a = p.parse_args(); s = a.service.resolve(); o = a.output.resolve(); o.mkdir(parents=True, exist_ok=True)
scripts = Path(__file__).resolve().parent; rows = []


def receipt():
    result = {'checks': rows, 'status': 'PREPARED_NOT_EXECUTED' if a.prepare_only else 'COMPLETE',
              'preparation_complete': all(r['pass'] for r in rows if r['status'] != 'NOT_EXECUTED'),
              'pass': not a.prepare_only and all(r['pass'] for r in rows),
              'no_actual_audio': True, 'network_executed': False, 'ios_machine_code': False,
              'release_allowed': False}
    (o/'RESULT.json').write_text(json.dumps(result, indent=2) + '\n')
    return result


def run(name, cmd, execute=None, expected=0, prepared=False):
    start = time.monotonic(); text = ''; rc = 127
    try:
        r = subprocess.run(list(map(str, cmd)), capture_output=True, text=True, timeout=300)
        text = r.stdout + r.stderr; rc = r.returncode
        if rc == 0 and execute:
            r = subprocess.run(list(map(str, execute)), capture_output=True, text=True, timeout=180)
            text += '\n' + r.stdout + r.stderr; rc = r.returncode
    except (OSError, subprocess.TimeoutExpired) as error:
        text += '\n' + str(error)
    log = o/(name + '.log'); log.write_text(text)
    rows.append({'name': name, 'command': list(map(str, cmd)),
                 'execute': list(map(str, execute)) if execute else None, 'exit': rc,
                 'expected': expected, 'pass': rc == expected,
                 'status': ('PREPARED_NOT_EXECUTED' if prepared else 'PASS') if rc == expected else 'FAIL',
                 'seconds': round(time.monotonic() - start, 2), 'log': str(log)})
    receipt(); print(name, rc, rows[-1]['status'], flush=True)


inc = ['-I' + str(s), '-I' + str(s/'shared')]
if a.prepare_only:
    # These are configuration/source assertions, not an execution of Flags.mk.
    for mode, n in [('SOURCE', 0), ('LIVE', 1)]:
        run('contract-' + mode, [sys.executable, scripts/'check_contract.py', '--service', s,
            '--mode', mode, '--capture', n, '--transport', n, '--prepare-only', '--evidence', o/('contract-' + mode)], prepared=True)
    for name, mode, capture, transport in [('half-transport', 'LIVE', 0, 1),
            ('half-capture', 'LIVE', 1, 0), ('invalid', 'SOURCE', 0, 2), ('source-not-live', 'SOURCE', 1, 1)]:
        run('reject-' + name, [sys.executable, scripts/'check_contract.py', '--service', s,
            '--mode', mode, '--capture', capture, '--transport', transport, '--prepare-only'], expected=1)
else:
    exe = o/'admission-host'
    run('host-admission', ['clang++', '-std=c++17', '-O1', '-Wall', '-Wextra', '-Werror',
        *inc, s/'tests/AdmissionTests.cpp', '-o', exe], [exe])
    for mode in ['SOURCE', 'LIVE']:
        run('contract-' + mode, ['make', '-f', s/'build/Pair.mk', 'contract', 'MINISIGHT_RHYTHM_MODE=' + mode])
    for name, flags in [('half-transport', ['MINISIGHT_RHYTHM_MODE=LIVE', 'MINISIGHT_ENABLE_RHYTHM_CAPTURE=0']),
            ('half-capture', ['MINISIGHT_RHYTHM_MODE=LIVE', 'MINISIGHT_ENABLE_RHYTHM_TRANSPORT=0']),
            ('invalid', ['MINISIGHT_ENABLE_RHYTHM_TRANSPORT=2']),
            ('source-not-live', ['MINISIGHT_ENABLE_RHYTHM_CAPTURE=1', 'MINISIGHT_ENABLE_RHYTHM_TRANSPORT=1'])]:
        run('reject-' + name, ['make', '-f', s/'build/Pair.mk', 'contract', *flags], expected=2)

# Old entry points always inspect the new ownership path; no observer fallback.
# Prepare the common runner via each adapter, then execute it once, serially.
for filename, name in [('test_candidate_identity_20261130.py', 'candidate-identity'),
                       ('test_render_gate_span_20261201.py', 'render-no-cross-original')]:
    run(name + '-prepare', [sys.executable, scripts/filename, '--service', s,
        '--evidence', o/name, '--mutations', '--prepare-only'], prepared=True)
if not a.prepare_only:
    run('pcm-observation-all', [sys.executable, s/'scripts/test_pcm_observation_20261201.py',
        '--service', s, '--evidence', o/'pcm-observation-all', '--suite', 'all', '--mutations'])
# A LIVE label/approved CI must remain blocked before any packaging build/output.
run('live-readiness-hold', [sys.executable, s/'scripts/test_live_readiness_hold.py'])

if a.prepare_only:
    for name in ['host-admission', 'capture-diagnostics-host', 'capture-storage-host',
                 'pcm-pipeline-all-host', 'Flags.mk-make-rejection', 'SDK15.5-SOURCE-LIVE-preprocess-and-syntax']:
        rows.append({'name': name, 'status': 'NOT_EXECUTED', 'pass': False,
                     'reason': 'explicit --prepare-only: compiler/make/runtime deferred to serial parent'})
else:
    if Path(a.sdk).is_dir() and shutil.which('clang++'):
        flags = ['-target', 'arm64e-apple-ios15.5', '-isysroot', a.sdk,
            '-isystem', a.sdk + '/usr/include/c++/v1', '-stdlib=libc++', '-std=c++17', '-fblocks',
            '-DNDEBUG', '-DDEVTEST_BUILD=0', '-DMINISIGHT_RHYTHM_STRIP_LOGS=1',
            '-fvisibility=hidden', '-fvisibility-inlines-hidden', '-Wall', '-Wextra', '-Wshadow',
            '-Wshorten-64-to-32', '-Wimplicit-fallthrough', '-Werror=return-type',
            '-I/opt/theos/vendor/include', '-F/opt/theos/vendor/lib', *inc, '-fsyntax-only', '-ferror-limit=5']
        for n in [0, 1]:
            pair = ['-DMINISIGHT_ENABLE_RHYTHM_CAPTURE=' + str(n),
                    '-DMINISIGHT_ENABLE_RHYTHM_TRANSPORT=' + str(n), '-DMINISIGHT_RHYTHM_LIVE_BUILD=' + str(n)]
            for f in ['Tweak.cpp', 'CaptureEngine.cpp', 'FeatureAnalyzer.cpp', 'FeatureServer.cpp',
                      'shared/MiniSightRhythmAnalyzer.cpp', 'shared/vendor/BeatDetektor/BeatDetektor.cpp']:
                run('sdk155-' + str(n) + '-' + Path(f).name, ['clang++', *flags, *pair, s/f])
            run('preprocess-' + str(n), ['clang++', *[v for v in flags if v != '-fsyntax-only'], *pair, '-E', s/'Tweak.cpp'])
            text = (o/('preprocess-' + str(n) + '.log')).read_text()
            symbols = ['static void MiniSightRhythmServiceInitialize()', 'OSStatus HookedAudioUnitRender(',
                       'OSStatus HookedAudioUnitInitialize(', 'OSStatus HookedAudioUnitUninitialize(',
                       'OSStatus HookedAudioComponentInstanceDispose(', 'void InstallHooks()']
            for symbol in symbols:
                ok = (symbol in text) == bool(n)
                rows.append({'name': 'symbol-' + str(n) + '-' + symbol, 'status': 'PASS' if ok else 'FAIL', 'pass': ok})
            ok = all(word not in text for word in ['OSStatus ObserveRenderedAudio(', 'struct RenderObserver',
                                                  'AudioUnitAddRenderNotify(unit,', 'AudioUnitRemoveRenderNotify(unit,'])
            rows.append({'name': 'removed-observer-path-' + str(n), 'status': 'PASS' if ok else 'FAIL', 'pass': ok})
        run('reject-preprocessor-half', ['clang++', '-x', 'c++', '-E',
            '-DMINISIGHT_ENABLE_RHYTHM_CAPTURE=1', s/'CaptureConfig.h'], expected=1)
    else:
        rows.append({'name': 'SDK15.5', 'status': 'BLOCKED_REQUIRED_TOOLCHAIN', 'pass': False,
                     'reason': 'required SDK/compiler absent; full local gate cannot pass'})
result = receipt()
raise SystemExit(0 if (result['preparation_complete'] if a.prepare_only else result['pass']) else 1)
