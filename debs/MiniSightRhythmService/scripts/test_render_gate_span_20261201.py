#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Legacy Render-span gate: local gates MUST NOT span original AudioUnitRender.
Checks the actual current hook, kills crossing/leak/stale/RT-retry mutations,
and delegates current production lifecycle/pipeline bodies to the parent runner.
"""
from pathlib import Path
import argparse, hashlib, json, os, sys, tempfile
from check_contract import check_render_contract, function, require

p = argparse.ArgumentParser(description=__doc__)
p.add_argument('--service', type=Path, default=Path(__file__).resolve().parents[1])
p.add_argument('--evidence', type=Path)
p.add_argument('--mutations', action='store_true', help='accepted for compatibility; legacy mutations are always required')
p.add_argument('--suite', choices=['all'], default='all', help='bounds alone cannot prove Render/lifecycle admission')
p.add_argument('--prepare-only', action='store_true'); p.add_argument('--collect-only', action='store_true')
a = p.parse_args(); s = a.service.resolve()
assert not (a.prepare_only and a.collect_only), 'prepare-only and collect-only are exclusive'
assert not a.collect_only or a.evidence, 'collect-only requires existing evidence'
o = (a.evidence or Path(tempfile.mkdtemp(prefix='ms-render-span-'))).resolve(); o.mkdir(parents=True, exist_ok=True)
t = (s/'Tweak.cpp').read_text(); c = (s/'CaptureEngine.cpp').read_text()
check_render_contract(t, c)


def change(text, old, new):
    assert text.count(old) == 1, 'static mutation site changed: ' + old
    return text.replace(old, new, 1)


def hook(old, new):
    body = function(t, 'HookedAudioUnitRender')
    return change(t, body, change(body, old, new))


variants = [
    ('held-across-original', hook('const unsigned renderTicket =',
        'if (auto *held = SourceForToken(gCapture.activeSourceToken.load())) GateEnter(held);\n    const unsigned renderTicket ='), c),
    ('leaked-local-gate', hook('GateExit(source);', '/* missing local gate release */'), c),
    ('stale-native-status', hook('!eligible || status != noErr ||', '!eligible ||'), c),
    ('disabled-after-original', hook('RenderMayCopy(true, status,\n        gCapture.captureEnabled.load(std::memory_order_acquire),',
        'RenderMayCopy(true, status,\n        true,'), c),
    ('stale-active-token', hook('gCapture.activeSourceToken.load(std::memory_order_acquire) == token', 'true'), c),
    ('stale-source-generation', hook('source->sourceGeneration.load(std::memory_order_acquire) == generation', 'true'), c),
    ('same-address-stale-snapshot', hook('source->candidateGeneration == observed', 'true'), c),
    ('stale-format-epoch', hook('source->formatEpoch == epoch && FormatEpochIsCurrent(epoch)', 'true'), c),
    ('bypass-writer-serialization', hook('!gCapture.writerBusy.test_and_set(std::memory_order_acquire)', 'true'), c),
]
gate = function(c, 'GateEnter')
single = ('return source->gate.compare_exchange_strong(\n'
          '        value, value + 1, std::memory_order_acquire,\n'
          '        std::memory_order_relaxed);')
retry = ('while (!source->gate.compare_exchange_strong(value, value + 1, '
         'std::memory_order_acquire, std::memory_order_relaxed)) {} return true;')
variants.append(('retry-realtime-gate', t, change(c, gate, change(gate, single, retry))))
killed = []
for label, tweak, engine in variants:
    try:
        check_render_contract(tweak, engine)
    except AssertionError as error:
        killed.append({'name': label, 'status': 'STATIC_MUTATION_KILLED', 'diagnostic': str(error)})
    else:
        raise AssertionError('Render-span safety mutation survived: ' + label)
# Retain current real-body error, reentry, zero-demand, busy and no-query tests.
fixture = (s/'tests/pcm_observation/cases.inc').read_text()
require(fixture, 'assertOriginalOnce(2,1)', 'assertOriginalOnce(1,1)',
        'nativeRenders==0&&gCapture.descriptorWrite==0',
        'render(u)==-77&&gCapture.descriptorWrite==0',
        'gCapture.captureFaults==CaptureFaultWriterBusy&&gCapture.descriptorWrite==0',
        'render(u,128,0,1)', 'gCapture.captureEnabled=false', 'assert(threadNativeQueries==q)')
runner = s/'scripts/test_pcm_observation_20261201.py'
assert runner.is_file(), 'parent observation runner required; no PostRender or historical fallback'
argv = [sys.executable, str(runner), '--service', str(s), '--evidence', str(o), '--suite', 'all', '--mutations']
if a.prepare_only: argv.append('--prepare-only')
if a.collect_only: argv.append('--collect-only')
receipt = {'status': 'STATIC_PASS_HOST_DELEGATED', 'static_mutations': killed,
           'original_gate_proof': 'exact hook source order plus static crossing mutation; host all-suite is separate evidence',
           'source_sha256': {name: hashlib.sha256((s/name).read_bytes()).hexdigest() for name in
                            ['Tweak.cpp', 'CaptureEngine.cpp', 'tests/pcm_observation/cases.inc']},
           'host_execution_requested': not (a.prepare_only or a.collect_only),
           'host_execution_verified_by_adapter': False, 'parent_command': argv,
           'parent_receipt': str(o/('PREPARED.json' if a.prepare_only else 'RESULT.json')),
           'native_audio': False, 'release_allowed': False}
(o/'LEGACY_RENDER_SPAN.json').write_text(json.dumps(receipt, indent=2) + '\n')
print('PASS no local gate across original Render and ' + str(len(killed)) +
      ' static mutations; actual-body all-suite delegated, not native PCM evidence', flush=True)
os.execv(sys.executable, argv)
