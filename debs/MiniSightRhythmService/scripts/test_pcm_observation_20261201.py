#!/usr/bin/env python3
"""Execute current caller-owned PCM observation bodies against explicit seams.
No iOS code is executed; native AU, FFT and socket functions are controlled seams.
The parent Python process is replaced before compiling to reduce iSH memory use.
"""
from pathlib import Path
import argparse, hashlib, json, os, re, shlex, shutil, sys, tempfile

CAPTURE_FUNCTIONS = [
    'NativeUnitIsEligible', 'SnapshotNativeSource', 'DescriptionsEqual',
    'NextSourceGeneration', 'CurrentDrainHandle', 'SourceSlotIndex',
    'QuarantineSource', 'ReapQuarantine', 'FindReusableSourceSlot',
    'ResetCaptureState', 'PendingSourceStillValid', 'ContinueTransition',
    'ValidateBuffers', 'WriteCapturedSegment', 'BeginFormatChange',
    'EndFormatChange', 'FormatEpochIsCurrent', 'ReadStableFormatEpoch',
    'TryEnterFormatCommit', 'ExitFormatCommit', 'GateEnter', 'GateExit',
    'CloseGate', 'SourceForToken', 'ActiveSourceOnControlQueue',
    'DescribeBestSource', 'SourceMatchesDescription', 'BeginTransition',
    'RefreshActiveSource', 'CaptureRenderedAudio', 'DrainAudioRing',
]
ANALYZER_FUNCTIONS = ['ResetDSPState', 'SynchronizeAnalyzerFormat',
                      'AppendRollingSample', 'BuildBandWeights', 'ProduceFeatureFrame']

def digest(path):
    h = hashlib.sha256()
    with path.open('rb') as stream:
        for block in iter(lambda: stream.read(65536), b''):
            h.update(block)
    return h.hexdigest()

def function(text, name):
    match = re.search(r'^\w[\w *]*\b' + re.escape(name) + r'\([^;{]*\)\s*\{', text, re.M)
    if not match:
        raise AssertionError('missing production function: ' + name)
    start = text.index('{', match.start())
    end, depth = start + 1, 1
    while depth:
        depth += (text[end] == '{') - (text[end] == '}')
        end += 1
    return text[match.start():end] + '\n'

def changed_once(source, old, new, label):
    if source.count(old) != 1:
        raise AssertionError(label + ': mutation must change exactly one production site')
    return source.replace(old, new, 1)

def collect(service, evidence):
    prepared = json.loads((evidence / 'PREPARED.json').read_text())
    stable = all((service / path).is_file() and digest(service / path) == sha
                 for path, sha in prepared['source_sha256'].items())
    rows = []
    for item in prepared['variants']:
        row = dict(item)
        for kind in ('compile', 'run'):
            path = evidence / (item['name'] + '-' + kind + '.exit')
            row[kind + '_exit'] = int(path.read_text().strip()) if path.exists() else None
        row['passed'] = row['compile_exit'] == 0 and (
            row['run_exit'] == 0 if row['expected_valid'] else row['run_exit'] == 134)
        rows.append(row)
    log = evidence / 'production-run.log'
    output = log.read_text() if log.exists() else ''
    case_match = re.search(r'cases=(\d+)', output)
    result = dict(prepared, runs=rows, stable_source=stable,
                  lifecycle_pipeline_registry_cases=int(case_match[1]) if case_match else None,
                  copy_bounds_cases=20 if rows and rows[0]['passed'] else None,
                  passed=stable and all(row['passed'] for row in rows),
                  native_AU=False, native_FFT=False, native_socket=False,
                  native_iOS=False, tsan=False, release_allowed=False)
    (evidence / 'RESULT.json').write_text(json.dumps(result, indent=2) + '\n')
    print('production-body host checks: ' + ('PASS' if result['passed'] else 'FAIL'))
    print('not native audio, DSP, network, or device acceptance')
    return 0 if result['passed'] else 1

def prepare(service, evidence, suite, mutations):
    shared = service / 'tests/pcm_pipeline'
    fixture = service / 'tests/pcm_observation'
    paths = ['ServerInternal.h', 'CaptureEngine.cpp', 'FeatureAnalyzer.cpp',
             'FeatureServer.cpp', 'Tweak.cpp', 'CaptureObservationRegistry.h',
             'tests/pcm_observation/support.inc', 'tests/pcm_observation/cases.inc',
             'tests/pcm_pipeline/platform.inc', 'tests/pcm_pipeline/copy-bounds.inc']
    hashes = {path: digest(service / path) for path in paths}
    header = (service / 'ServerInternal.h').read_text()
    for name in ['Accelerate/Accelerate.h', 'AudioToolbox/AudioToolbox.h',
                 'dispatch/dispatch.h', 'mach/mach_time.h']:
        header = header.replace('#include <' + name + '>', '')
    header = header.replace('#include "FeatureDSP.h"', '')
    capture = (service / 'CaptureEngine.cpp').read_text()
    analyzer = (service / 'FeatureAnalyzer.cpp').read_text()
    tweak = (service / 'Tweak.cpp').read_text()
    server = (service / 'FeatureServer.cpp').read_text()
    assert 'WaitForSourceDrain' not in tweak + capture
    wrappers = tweak[tweak.index('MSCaptureObservation::RenderThreads gRenderThreads'):tweak.index('void InstallHooks()')]
    assert 'RunControlSync' not in wrappers, 'native lifecycle must not synchronously wait on analysis/control'
    assert 'AudioUnitAddRenderNotify' not in tweak and 'AudioUnitRemoveRenderNotify' not in tweak
    assert 'MSHookFunction((void *)AudioUnitRender' in tweak
    assert 'formatCommitMutex' not in header + capture + server
    platform = (shared / 'platform.inc').read_text()
    platform += ('\nusing AudioComponent=void*;using AudioComponentInstance=void*;\n'
                 'struct AudioComponentDescription {uint32_t componentType,componentSubType,componentManufacturer;};\n'
                 'constexpr unsigned kAudioUnitScope_Output=2,kAudioUnitScope_Global=0;'
                 'constexpr int kAudioUnitErr_Uninitialized=-10867;\n')
    body = 'namespace MSHFServer {\nvoid ContinueTransition();\nvoid ScheduleTransitionPoll(uint64_t);\n'
    body += ''.join(function(capture, name) for name in CAPTURE_FUNCTIONS)
    body += '\nvoid ScheduleTransitionPoll(uint64_t) { ++polls; }\n'
    body += ''.join(function(analyzer, name) for name in ANALYZER_FUNCTIONS)
    body += function(server, 'SendFeatureFrames')
    body += tweak[tweak.index('MSCaptureObservation::RenderThreads gRenderThreads'):tweak.index('void InstallHooks()')] + '}\n'
    cases = (fixture / 'cases.inc').read_text()
    bounds = (shared / 'copy-bounds.inc').read_text().replace(
        'CaptureSource &src=*active;',
        'CaptureSource &src=gCapture.sourceSlots[0];src.formatEpoch=gCapture.formatEpoch;')
    probe = (shared / 'gate-probe.inc').read_text().replace(
        '/* PRODUCTION_GATE */', function(capture, 'GateEnter').replace(
            'GateEnter(', 'ProbeGateEnter(').replace('CaptureSource *', 'ProbeSource *'))
    cases = cases.replace('int main(){', bounds + '\n' + probe + '\nint main(){\n gateProbeCases();', 1)
    if suite == 'bounds':
        cases = cases[:cases.index('int main(){')] + 'int main(){copyBoundsCases();}\n'
    source = platform + header + (fixture / 'support.inc').read_text() + body + cases
    variants = [('production', source, True)]
    if mutations and suite == 'all':
        for name, native in [('uninitialize-completion', 'HookedAudioUnitUninitialize'),
                             ('dispose-completion', 'HookedAudioComponentInstanceDispose')]:
            original = function(source, native)
            broken = changed_once(original,
                '        gObservations.retire(reinterpret_cast<uintptr_t>(unit));',
                '        /* successful completion retirement removed */', name)
            variants.append((name, changed_once(source, original, broken, name), False))
        retirement = 'gObservations.retire(reinterpret_cast<uintptr_t>(unit));'
        assert retirement in source
        variants.append(('missing-invalidation', source.replace(retirement, '/* no retirement */'), False))
        variants.append(('stale-copy-publication', changed_once(source,
            'if (!FormatEpochIsCurrent(source->formatEpoch)) return;',
            '/* stale copy final epoch check removed */', 'copy epoch'), False))
        variants.append(('no-source-drain', changed_once(source,
            'gCapture.drainingSource &&\n        (gCapture.drainingSource->gate.load(std::memory_order_acquire) &\n         kGateCountMask) != 0',
            'false', 'local slot lifetime'), False))
        single = ('return source->gate.compare_exchange_strong(\n'
                  '        value, value + 1, std::memory_order_acquire,\n'
                  '        std::memory_order_relaxed);')
        retry = ('while (!source->gate.compare_exchange_strong(value, value + 1, '
                 'std::memory_order_acquire, std::memory_order_relaxed)) {} return true;')
        assert source.count(single) == 2, 'actual gate and deterministic interference probe'
        variants.append(('retry-realtime-gate', source.replace(single, retry), False))
        original = function(source, 'SendFeatureFrames')
        broken = changed_once(original,
            '    if (!frame.formatEpoch || !FormatEpochIsCurrent(frame.formatEpoch)) return;\n',
            '', 'send initial epoch')
        broken = changed_once(broken, '        if (!commit.entered()) return;',
                              '        (void)commit;', 'send actual admission')
        variants.append(('stale-send', changed_once(source, original, broken, 'send function'), False))
    elif mutations:
        variants += [
            ('stereo-not-averaged', changed_once(source, 'const float half = 0.5f;',
                                               'const float half = 1.0f;', 'stereo average'), False),
            ('wrong-wrap-offset', changed_once(source,
                'WriteCapturedSegment(source, buffers, firstCount,',
                'WriteCapturedSegment(source, buffers, 0,', 'wrap offset'), False),
            ('ring-full-overwrite', changed_once(source,
                'descriptorWrite - descriptorRead >= kDescriptorCapacity',
                '((void)descriptorRead, false)', 'ring overflow'), False),
        ]
    for path in sorted((service / 'shared').glob('*.h')):
        hashes[str(path.relative_to(service))] = digest(path)
    hashes['tests/pcm_pipeline/gate-probe.inc'] = digest(shared / 'gate-probe.inc')
    hashes['scripts/test_pcm_observation_20261201.py'] = digest(Path(__file__))
    compiler = shutil.which('clang++') or shutil.which('c++')
    if not compiler:
        raise RuntimeError('C++ compiler required; no silent skip')
    prepared = {
        'suite': suite,
        'source_sha256': hashes,
        'extracted_functions': dict(CaptureEngine=CAPTURE_FUNCTIONS,
            FeatureAnalyzer=ANALYZER_FUNCTIONS, FeatureServer=['SendFeatureFrames'],
            Tweak='exact render and native lifecycle wrapper region'),
        'variants': [{'name': name, 'expected_valid': valid} for name, _, valid in variants],
        'compiler': compiler,
    }
    (evidence / 'PREPARED.json').write_text(json.dumps(prepared, indent=2) + '\n')
    collect_command = ' '.join(shlex.quote(x) for x in [sys.executable, str(Path(__file__).resolve()),
        '--service', str(service), '--evidence', str(evidence), '--collect-only'])
    shell = ['#!/bin/sh', 'ulimit -c 0', 'set +e', 'finish() { ' + collect_command + '; }']
    for name, text, valid in variants:
        cpp = evidence / (name + '.cpp')
        exe = evidence / name
        cpp.write_text(text)
        cmd = [compiler, '-std=c++17', '-O0', '-g0', '-pthread', '-Wall', '-Wextra', '-Werror',
               '-Wno-unused-const-variable', '-I' + str(service), '-I' + str(service / 'shared'),
               str(cpp), '-o', str(exe)]
        shell += [' '.join(shlex.quote(x) for x in cmd) + ' > ' + shlex.quote(str(evidence / (name + '-compile.log'))) + ' 2>&1',
            'c=$?', 'echo "$c" > ' + shlex.quote(str(evidence / (name + '-compile.exit'))),
            '[ "$c" -eq 0 ] || { finish; exit 1; }',
            shlex.quote(str(exe)) + ' > ' + shlex.quote(str(evidence / (name + '-run.log'))) + ' 2>&1',
            'r=$?', 'echo "$r" > ' + shlex.quote(str(evidence / (name + '-run.exit'))),
            'echo "' + name + ' compile=$c runtime=$r"',
            '[ "$r" -eq ' + ('0' if valid else '134') + ' ] || { finish; exit 1; }']
    shell.append('finish')
    script = evidence / 'run-host.sh'
    script.write_text('\n'.join(shell) + '\n')
    print('prepared ' + str(len(variants)) + ' exact-production variants; not yet executed', flush=True)
    return script

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--service', type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument('--evidence', type=Path)
    parser.add_argument('--mutations', action='store_true')
    parser.add_argument('--suite', choices=['all', 'bounds'], default='all')
    parser.add_argument('--prepare-only', action='store_true')
    parser.add_argument('--collect-only', action='store_true')
    args = parser.parse_args()
    service = args.service.resolve()
    evidence = args.evidence or Path(tempfile.mkdtemp(prefix='pcm-observation-'))
    evidence = evidence.resolve()
    evidence.mkdir(parents=True, exist_ok=True)
    if args.collect_only:
        return collect(service, evidence)
    script = prepare(service, evidence, args.suite, args.mutations)
    if args.prepare_only:
        return 0
    os.execv('/bin/sh', ['/bin/sh', str(script)])
    return 1

if __name__ == '__main__':
    sys.exit(main())
