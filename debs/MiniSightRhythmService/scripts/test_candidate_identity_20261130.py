#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Legacy identity gate adapted to never-reused local snapshot tickets.
Static mutations guard cancellation/ABA/publication; the parent's actual-body
all-suite executes lifecycle/address-reuse/registry interleavings, not a model.
"""
from pathlib import Path
import argparse, hashlib, json, os, sys, tempfile
from check_contract import check_snapshot_identity, function, require

p = argparse.ArgumentParser(description=__doc__)
p.add_argument('--service', type=Path, default=Path(__file__).resolve().parents[1])
p.add_argument('--evidence', type=Path)
p.add_argument('--mutations', action='store_true', help='accepted for compatibility; legacy mutations are always required')
p.add_argument('--suite', choices=['all'], default='all', help='bounds alone cannot satisfy identity coverage')
p.add_argument('--prepare-only', action='store_true'); p.add_argument('--collect-only', action='store_true')
a = p.parse_args(); s = a.service.resolve()
assert not (a.prepare_only and a.collect_only), 'prepare-only and collect-only are exclusive'
assert not a.collect_only or a.evidence, 'collect-only requires existing evidence'
o = (a.evidence or Path(tempfile.mkdtemp(prefix='ms-snapshot-identity-'))).resolve()
o.mkdir(parents=True, exist_ok=True)
t = (s/'Tweak.cpp').read_text(); r = (s/'CaptureObservationRegistry.h').read_text()
c = (s/'CaptureEngine.cpp').read_text(); h = (s/'ServerInternal.h').read_text()
check_snapshot_identity(t, r, c, h)


def change(text, old, new):
    assert text.count(old) == 1, 'static mutation site changed: ' + old
    return text.replace(old, new, 1)


def within(text, name, old, new):
    body = function(text, name)
    return change(text, body, change(body, old, new))


variants = [
    ('reused-token', t, change(r, 'nextTicket_.fetch_add(1,', 'nextTicket_.fetch_add(0,')),
    ('stale-reader-ticket', t, within(r, 'acquire', 's.token.load(std::memory_order_acquire) == token', 'true')),
    ('publish-retired-owner', t, change(r, 'if (reserved(token)) s.description = description;', 's.description = description;')),
    ('reader-dependent-native-retire', t, within(r, 'retire',
        'uint64_t expected = s.token.load(std::memory_order_acquire);',
        'if (s.gate.load(std::memory_order_acquire)) continue;\n            uint64_t expected = s.token.load(std::memory_order_acquire);')),
    ('late-native-query', within(t, 'FinishObservedChange', '&& gObservations.reserved(token)', ''), r),
    ('restored-old-generation', change(t, 'snapshot.candidateGeneration = token;', 'snapshot.candidateGeneration = 1;'), r),
    ('address-reuse-without-retire', within(t, 'HookedAudioComponentInstanceNew',
        'gObservations.retire(reinterpret_cast<uintptr_t>(*instance));', '/* missing incarnation retirement */'), r),
]
for name in ['HookedAudioUnitUninitialize', 'HookedAudioComponentInstanceDispose']:
    variants.append((name + '-missing-completion-retire', within(t, name,
        'gObservations.retire(reinterpret_cast<uintptr_t>(unit));', '/* nested Initialize remains incorrectly live */'), r))
killed = []
for label, tweak, registry in variants:
    try:
        check_snapshot_identity(tweak, registry, c, h)
    except AssertionError as error:
        killed.append({'name': label, 'status': 'STATIC_MUTATION_KILLED', 'diagnostic': str(error)})
    else:
        raise AssertionError('identity safety mutation survived: ' + label)
# Fail closed if the delegated suite no longer contains its required real-body risks.
fixture = (s/'tests/pcm_observation/cases.inc').read_text()
require(fixture, 'old!=current&&!gObservations.read(old,&d)',
        'two!=one&&registry.publish(two,{2,~UINT64_C(2)})', '!registry.read(one,&d)',
        'd.token==token&&d.check==~token', 'registry.reserve(3,{})==0',
        '!gObservations.read(nestedToken,&d)', 'nativeQueries==queriesAfterNestedInit',
        'for(unsigned i=0;i<600;++i)', 'for(unsigned i=0;i<10000;i++)')
runner = s/'scripts/test_pcm_observation_20261201.py'
assert runner.is_file(), 'parent observation runner required; no historical fallback'
argv = [sys.executable, str(runner), '--service', str(s), '--evidence', str(o), '--suite', 'all', '--mutations']
if a.prepare_only: argv.append('--prepare-only')
if a.collect_only: argv.append('--collect-only')
receipt = {'status': 'STATIC_PASS_HOST_DELEGATED', 'static_mutations': killed,
           'source_sha256': {name: hashlib.sha256((s/name).read_bytes()).hexdigest() for name in
                            ['Tweak.cpp', 'CaptureObservationRegistry.h', 'CaptureEngine.cpp', 'ServerInternal.h', 'tests/pcm_observation/cases.inc']},
           'host_execution_requested': not (a.prepare_only or a.collect_only),
           'host_execution_verified_by_adapter': False, 'parent_command': argv,
           'parent_receipt': str(o/('PREPARED.json' if a.prepare_only else 'RESULT.json')),
           'native_audio': False, 'release_allowed': False}
(o/'LEGACY_IDENTITY.json').write_text(json.dumps(receipt, indent=2) + '\n')
print('PASS snapshot identity source assertions and ' + str(len(killed)) +
      ' static mutations; actual-body all-suite delegated, not native PCM evidence', flush=True)
# Do not retain a second Python interpreter during the parent's serial C++ builds.
os.execv(sys.executable, argv)
