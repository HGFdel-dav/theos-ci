#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Source/build contract; SOURCE/LIVE syntax is not native PCM release evidence.
--prepare-only retains all source assertions and explicitly defers host execution.
"""
from pathlib import Path
import argparse, hashlib, json, re, subprocess, sys
if not __debug__:
    sys.exit('REFUSED: Python assertion checks must not be disabled')


def reviewed_plugin_identity(plugin):
    """Control is authoritative; reject released/stale versions and runtime drift."""
    fields = dict(line.split(':', 1) for line in (plugin/'control').read_text().splitlines() if ':' in line)
    fields = {key: value.strip() for key, value in fields.items()}
    assert fields['Package'] == 'com.niubiprass.minisight', 'reviewed unified package identity required'
    version = fields['Version']
    assert re.fullmatch(r'(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)', version), 'canonical candidate version required'
    assert tuple(map(int, version.split('.'))) > (0, 8, 62), 'candidate must be newer than published 0.8.62'
    markers = re.findall(r'static NSString \*const kMiniSightVersion\s*=\s*@"([^"]+)";', (plugin/'Tweak.xm').read_text())
    assert markers == [version], 'runtime version marker drift'
    return fields['Package'], version


def masked(text):
    return re.sub(r'//[^\n]*|/\*[\s\S]*?\*/|"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\'',
                  lambda m: ''.join('\n' if c == '\n' else ' ' for c in m[0]), text)


def function(text, name):
    scan = masked(text)
    m = re.search(r'^[ \t]*[A-Za-z_][\w :<>*&]*\b' + re.escape(name) +
                  r'\s*\([^;{}]*\)\s*(?:const\s*)?\{', scan, re.M)
    assert m, 'missing production function: ' + name
    start = scan.index('{', m.start()); end = start + 1; depth = 1
    while depth and end < len(scan):
        depth += (scan[end] == '{') - (scan[end] == '}'); end += 1
    assert depth == 0, 'unclosed production function: ' + name
    return text[m.start():end]


def flat(text):
    return ''.join(masked(text).split())


def require(text, *fragments):
    value = flat(text)
    for fragment in fragments:
        assert ''.join(fragment.split()) in value, 'missing safety assertion: ' + fragment


def ordered(text, *fragments):
    value = flat(text); previous = -1
    for fragment in fragments:
        position = value.find(''.join(fragment.split()), previous + 1)
        assert position > previous, 'production order violated: ' + fragment
        previous = position


def no_rt_work(text):
    value = masked(text)
    assert not re.search(r'\b(?:malloc|calloc|realloc|free|dispatch_\w+|AudioUnitGetProperty|'
                         r'AudioComponentInstanceGetComponent|AudioComponentGetDescription|'
                         r'sendto|recvfrom|pthread_mutex_\w+|pthread_cond_\w+|NSLog|printf|'
                         r'usleep|nanosleep|vDSP_fft_\w+)\s*\(|\b(?:new|while|do)\b', value), \
        'allocation/wait/dispatch/native query/log/socket/FFT on RT or native cleanup path'


def check_render_contract(tweak, capture):
    render = function(tweak, 'HookedAudioUnitRender')
    require(tweak, 'MSHookFunction((void *)AudioUnitRender, (void *)&HookedAudioUnitRender,')
    assert render.count('gOriginalAudioUnitRender(unit,') == 1, 'original Render exactly once'
    before, after = render.split('const OSStatus status = gOriginalAudioUnitRender', 1)
    for forbidden in ['GateEnter(', 'writerBusy.test_and_set(', 'FormatCommitScope', 'CaptureRenderedAudio(', 'SourceForToken(']:
        assert forbidden not in before, 'local ownership held across original: ' + forbidden
    require(before, 'if (!gOriginalAudioUnitRender) return kAudioUnitErr_Uninitialized;',
            'ReadStableFormatEpoch(&epoch)', 'gObservations.readUnit(', 'before.valid')
    ordered(render, 'gRenderThreads.enter(', 'gOriginalAudioUnitRender(unit,',
            'gRenderThreads.leave(renderTicket)', 'gObservations.read(observed, &current)',
            'SourceForToken(token, &generation)', 'GateEnter(source)',
            'RenderMayCopy(true, status,', 'writerBusy.test_and_set(',
            'CaptureRenderedAudio(source,', 'writerBusy.clear(', 'GateExit(source)', 'return status;')
    require(after, '!eligible || status != noErr || !FormatEpochIsCurrent(epoch)',
            '!current.valid || current.unit != unit', 'source->sourceGeneration.load(std::memory_order_acquire) == generation',
            'source->unit == unit && source->bus == bus && source->candidateGeneration == observed',
            'source->formatEpoch == epoch && FormatEpochIsCurrent(epoch)',
            'gCapture.captureEnabled.load(std::memory_order_acquire)',
            'gCapture.activeSourceToken.load(std::memory_order_acquire) == token',
            'CaptureFaultWriterBusy', 'RenderError')
    assert render.count('GateEnter(source)') == render.count('GateExit(source)') == 1
    no_rt_work(render)
    gate = function(capture, 'GateEnter')
    require(gate, 'value & kGateClosed', '(value & kGateCountMask) == kGateCountMask',
            'return source->gate.compare_exchange_strong(')
    assert gate.count('compare_exchange_strong(') == 1, 'one-shot RT gate, not retry/spin'
    no_rt_work(gate)
    require(function(capture, 'GateExit'), 'source->gate.fetch_sub(1, std::memory_order_release)')
    require(function(capture, 'CloseGate'), 'source->gate.fetch_or(kGateClosed, std::memory_order_acq_rel)')


def check_snapshot_identity(tweak, registry, capture, header):
    # The unrelated generic RunControlSync definition may remain below hooks.
    # Only the native/render wrapper region must never call it.
    wrappers = tweak[tweak.index('MSCaptureObservation::RenderThreads gRenderThreads'):tweak.index('void InstallHooks()')]
    assert 'RunControlSync' not in masked(wrappers), 'native/render wrappers cannot synchronously wait on control'
    combined = masked(tweak + capture + header)
    for removed in ['AudioUnitAddRenderNotify', 'AudioUnitRemoveRenderNotify', 'RenderObserver',
                    'CandidateRegistry', 'struct Candidate {', 'RegisterCandidate(',
                    'DeactivateCandidate(', 'RestoreCandidate(', 'CommitCandidateDeactivation(', 'WaitForSourceDrain(']:
        assert removed not in combined, 'removed ownership API still used: ' + removed
    require(header, 'using ObservationRegistry = MSCaptureObservation::Registry<SourceDescription, kCandidateCapacity>',
            'extern ObservationRegistry gObservations;')
    require(registry, 'std::atomic<uint64_t> nextTicket_{1}', 'static constexpr uint64_t maxTicket = (UINT64_C(1) << 40) - 1',
            'std::is_trivially_copyable<Description>::value', 'std::atomic<uint64_t>::is_always_lock_free')
    reserve = function(registry, 'reserve')
    require(reserve, 'exhausted_.load(', 's.token.load(', 'uint64_t expected = 0',
            's.gate.compare_exchange_strong(expected, writer,', 'nextTicket_.fetch_add(1,',
            'if (!ticket || ticket > maxTicket)', 'exhausted_.store(true,',
            'const uint64_t token = (ticket << 6) | i')
    assert not re.search(r'nextTicket_\.(?:store|exchange)\s*\(', masked(registry)), 'token allocator must never reset/wrap'
    acquire = function(registry, 'acquire')
    require(acquire, 'if (!token || (token & 63) >= Capacity)', 'count & writer',
            'compare_exchange_strong(count, count + 1,', 's.token.load(std::memory_order_acquire) == token',
            's.gate.fetch_sub(1, std::memory_order_release)')
    no_rt_work(acquire)
    retire = function(registry, 'retire')
    require(retire, 's.unit.load(std::memory_order_acquire) != unit',
            's.token.compare_exchange_strong(expected, 0, std::memory_order_acq_rel)')
    assert 's.gate' not in masked(retire), 'native retirement cannot wait on local readers'
    ordered(function(registry, 'publish'), 'if (reserved(token)) s.description = description',
            's.token.load(std::memory_order_acquire) == token', 's.gate.store(0, std::memory_order_release)')
    ordered(function(registry, 'read'), '*description = s->description',
            's->token.load(std::memory_order_acquire) == token', 's->gate.fetch_sub(1,', 'return valid;')
    require(function(registry, 'readUnit'), 's->unit.load(std::memory_order_acquire) == unit',
            's->token.load(std::memory_order_acquire) == current', '*token = current; return true;')
    ordered(function(tweak, 'BeginObservedChange'), 'BeginFormatChange()', 'gObservations.retire(', 'gObservations.reserve(')
    finish = function(tweak, 'FinishObservedChange')
    ordered(finish, 'initialized && MayQueryNativeSource() && gObservations.reserved(token)',
            'SnapshotNativeSource(unit, &snapshot, token)', 'snapshot.candidateGeneration = token', 'gObservations.publish(token, snapshot)')
    require(finish, 'else gObservations.abandon(token)', 'EndFormatChange()')
    for name, original in [('HookedAudioUnitUninitialize', 'gOriginalAudioUnitUninitialize(unit)'),
                           ('HookedAudioComponentInstanceDispose', 'gOriginalAudioComponentInstanceDispose(instance)')]:
        body = function(tweak, name)
        ordered(body, 'BeginObservedChange(unit)', original, 'status == noErr &&',
                'gObservations.retire(', 'FinishObservedChange(unit, ticket, status != noErr && ready)')
        no_rt_work(body)
        for forbidden in ['RunControlSync(', 'WaitForSourceDrain(', 'GateEnter(', 'FormatCommitScope']:
            assert forbidden not in body, 'cleanup depends on local copy/send: ' + forbidden
    require(function(tweak, 'HookedAudioComponentInstanceNew'), 'status == noErr', 'gObservations.contains(', 'gObservations.retire(')
    require(function(tweak, 'HookedAudioUnitInitialize'), 'MayQueryNativeSource() && NativeUnitIsEligible(unit)',
            'FinishObservedChange(unit, ticket, status == noErr)')
    require(function(tweak, 'HookedAudioUnitSetProperty'), 'gObservations.pending(identity)',
            'tracked && !nested ? BeginObservedChange(unit) : 0', 'FinishObservedChange(unit, ticket, true)')


def check_epoch_chain(capture, analyzer, server, header):
    for name in ['SourceDescription', 'CaptureSource', 'QuantumDescriptor', 'FeatureFrame']:
        body = header.split('struct ' + name + ' {', 1)[1].split('\n};', 1)[0]
        require(body, 'uint64_t formatEpoch;')
    copy = function(capture, 'CaptureRenderedAudio')
    ordered(copy, 'FormatCommitScope commit(source ? source->formatEpoch : 0)',
            'if (!commit.entered())', 'ValidateBuffers(source, frames, buffers)',
            'WriteCapturedSegment(source, buffers, 0,', 'if (!FormatEpochIsCurrent(source->formatEpoch)) return',
            'descriptor.formatEpoch = source->formatEpoch', 'gCapture.descriptorWrite.store(descriptorWrite + 1, std::memory_order_release)')
    require(copy, 'descriptorWrite - descriptorRead >= kDescriptorCapacity',
            'sampleWrite - sampleRead + frames > kRingCapacity', 'CaptureFaultRingOverrun',
            'WriteCapturedSegment(source, buffers, firstCount,', 'CopyAccepted')
    no_rt_work(copy)
    drain = function(capture, 'DrainAudioRing')
    require(drain, 'ReadStableFormatEpoch(&formatEpoch)', 'descriptor.formatEpoch != formatEpoch',
            'source->formatEpoch != formatEpoch', '!FormatEpochIsCurrent(formatEpoch)',
            'descriptor.streamEpoch != gCapture.streamEpoch', 'SynchronizeAnalyzerFormat(formatEpoch)',
            'ResetDSPState(false)', 'BreakContinuity()', 'NonzeroPCM')
    produce = function(analyzer, 'ProduceFeatureFrame')
    require(produce, 'ReadStableFormatEpoch(&formatEpoch)', 'SynchronizeAnalyzerFormat(formatEpoch)',
            'frame->formatEpoch = formatEpoch', 'FormatEpochIsCurrent(formatEpoch)',
            'gAnalyzer.formatEpoch == formatEpoch', '*frame = FeatureFrame{}')
    assert flat(produce).count('returnfinish();') >= 3, 'all DSP/early rhythm completion paths need epoch fence'
    require(function(analyzer, 'ResetDSPState'), 'gAnalyzer.formatEpoch = 0', 'gAnalyzer.bandSampleRate = 0')
    require(function(analyzer, 'SynchronizeAnalyzerFormat'), 'ResetDSPState(false)', 'gAnalyzer.formatEpoch = epoch')
    ordered(function(server, 'SendFeatureFrames'), '!FormatEpochIsCurrent(frame.formatEpoch)',
            'EncodeFeaturePayload(', 'FormatCommitScope commit(frame.formatEpoch)',
            'if (!commit.entered()) return', 'SendPacket(', 'PublishOK')
    for name in ['BeginFormatChange', 'EndFormatChange', 'TryEnterFormatCommit']:
        body = function(capture, name); no_rt_work(body)
        assert 'RunControlSync(' not in body, 'format change cannot sync to copy/send queue'
        if name != 'TryEnterFormatCommit':
            assert 'formatCommitsInFlight' not in masked(body), 'native setter cannot wait for admitted copy/send'
    # All native metadata APIs in CaptureEngine are restricted to caller-side helpers.
    control = capture
    for name in ['NativeUnitIsEligible', 'SnapshotNativeSource']:
        control = control.replace(function(capture, name), '')
    assert not re.search(r'\b(?:AudioUnit\w+|AudioComponent\w+)\s*\(', masked(control + analyzer + server)), \
        'control/FFT/send path queried native AudioUnit state'
    require(function(capture, 'DescribeBestSource'), 'gObservations.read(preferred, &value)',
            'gObservations.readAt(index, &value, &token)', 'description->candidateGeneration = token',
            'description->formatEpoch = epoch')
    require(header, 'std::atomic<bool> captureEnabled{false}', 'std::atomic<uint64_t> activeSourceToken{0}')


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--service', type=Path, default=Path(__file__).resolve().parents[1])
    p.add_argument('--mode', choices=['SOURCE', 'LIVE'], default='SOURCE')
    p.add_argument('--capture', type=int, default=0); p.add_argument('--transport', type=int, default=0)
    p.add_argument('--prepare-only', action='store_true'); p.add_argument('--evidence', type=Path)
    a = p.parse_args(); s = a.service.resolve()
    expected = int(a.mode == 'LIVE')
    assert a.capture == a.transport == expected, 'partial or mismatched LIVE build forbidden'
    sys.path.append(str(s/'scripts'))
    from check_manifest import verify as verify_manifest
    digest = lambda raw: hashlib.sha256(raw).hexdigest()
    m = verify_manifest(s)
    assert digest((s/'shared/vendor/BeatDetektor/BeatDetektor.h').read_bytes()) == 'aca16316f11a8d53d75cf34bd56fece6775b7b2e1bb1ecb3b4e5e84998d84418'
    assert digest((s/'shared/vendor/BeatDetektor/BeatDetektor.cpp').read_bytes()) == 'b7c5f347941baf4e09314ae1f4ddbd380e8c5f89a36ee642aed4733a17db9d6b'
    for f in ['MiniSightRhythmFrame.h', 'MiniSightRhythmWire.h']:
        assert (s/f).read_bytes() == (s/'shared'/f).read_bytes()
    for f in ['ServerInternal.h', 'Makefile']:
        text = (s/f).read_text(); assert '../../app/' not in text and 'src/ios/MiniSightCore' not in text, f
    make = (s/'Makefile').read_text()
    for fragment in ['FINALPACKAGE = 1', 'ARCHS = arm64e', '15.5:15.5', '-fvisibility=hidden',
                     '-Wl,-S', '-Wl,-x', '-Werror=return-type',
                     'MINISIGHT_ENABLE_RHYTHM_CAPTURE=$(MINISIGHT_ENABLE_RHYTHM_CAPTURE)']:
        assert fragment in make, fragment
    warning_lines = [line for line in make.splitlines() if '-Wno-error' in line]
    assert warning_lines == [
        '$(RHYTHM_CORE)/vendor/BeatDetektor/BeatDetektor.cpp_CFLAGS = -Wno-error=reorder-ctor -Wno-error=unused-but-set-variable -Wno-error=shorten-64-to-32 -Wno-error=sign-compare',
        '$(RHYTHM_CORE)/MiniSightRhythmAnalyzer.cpp_CFLAGS = -Wno-error=reorder-ctor'], 'only exact pinned per-file warning exceptions allowed'
    assert 'GO_EASY_ON_ME' not in make and '-Wno-error ' not in make
    assert (s/'MiniSightRhythmService.plist').read_text().strip() == 'Filter = { Executables = ("mediaserverd"); };'
    tweak = (s/'Tweak.cpp').read_text(); capture = (s/'CaptureEngine.cpp').read_text()
    header = (s/'ServerInternal.h').read_text(); server = (s/'FeatureServer.cpp').read_text()
    check_render_contract(tweak, capture)
    check_snapshot_identity(tweak, (s/'CaptureObservationRegistry.h').read_text(), capture, header)
    check_epoch_chain(capture, (s/'FeatureAnalyzer.cpp').read_text(), server, header)
    assert '#if MINISIGHT_ENABLE_RHYTHM_CAPTURE' in tweak
    assert 'AppleOutputMixer' in capture and 'SelectFormat' in capture
    for fragment in ['LoopbackEndpoint', 'ScheduleIdleExpiry(maximumGrace)', 'ExpireClients(now)', 'captureEnabled.store(false']:
        assert fragment in server, fragment
    plugin = s.parent/'MiniSight'
    if plugin.is_dir():
        fields = dict(line.split(':', 1) for line in (plugin/'control').read_text().splitlines() if ':' in line)
        fields = {k: v.strip() for k, v in fields.items()}
        assert reviewed_plugin_identity(plugin) == (fields['Package'], fields['Version'])
        assert 'static NSString *const kMiniSightVersion   = @"' + fields['Version'] + '";' in (plugin/'Tweak.xm').read_text(), 'runtime version marker drift'
        assert (plugin/'MiniSight.plist').read_bytes().strip() == b'{ Filter = { Bundles = ( "com.apple.springboard" ); }; }', 'main injection scope changed'
        assert fields['Depends'] == 'mobilesubstrate, firmware (>= 15.5)'
        assert fields['Provides'] == 'com.niubiprass.minisight.rhythmservice (= 0.1.0)'
        for key in ['Conflicts', 'Replaces']: assert fields[key] == 'com.niubiprass.minisight.rhythmservice', key
        pm = (plugin/'Makefile').read_text()
        assert '../MiniSightRhythmService/build/Flags.mk' in pm
        assert 'SUBPROJECTS = ../MiniSightRhythmService' in pm and 'include $(THEOS_MAKE_PATH)/aggregate.mk' in pm
        assert 'TARGET = iphone:15.5:15.0' in pm and 'SDKVERSION = 15.5' in pm
        assert 'CaptureEngine.cpp' not in pm and 'FeatureServer.cpp' not in pm
        assert 'MINISIGHT_RHYTHM_LIVE_BUILD=$(MINISIGHT_RHYTHM_LIVE_BUILD)' in pm
        client = (plugin/'MiniSightRhythmClient.m').read_text()
        for fragment in ['count<16', 'Latest-value mailbox', 'eligibilityHandler', 'MiniSightRhythmConfigurePetWithPosition', 'MiniSightRhythmConfigurePetWithEvidence', '[self sendLease:NO]']:
            assert fragment in client, fragment
        assert 'position=pet.musicPosition' not in client and 'lyricsLine' not in client
        assert '[self mayPerformMusicMotion]' in (plugin/'MiniSightPet.m').read_text()
    diagnostics = [sys.executable, str(s/'scripts/test_capture_diagnostics.py'), '--service', str(s)]
    storage_script = Path(__file__).resolve().parent/'test_capture_storage.py'
    assert storage_script.is_file(), 'adapted storage gate must accompany contract overlay'
    storage = [sys.executable, str(storage_script), '--service', str(s)]
    deferred = []
    if a.prepare_only:
        # Validate the retained diagnostic seam, but never claim its C++ assertions ran.
        diagnostic_source = (s/'tests/DiagnosticsTests.cpp').read_text()
        for fragment in ['assert(c.values[i].load()==0)', 'assert(n.load()==UINT32_MAX)',
                         'assert(Classify(h,22)==Action::Health)', 'assert(Classify(h,22)==Action::Reject)']:
            assert fragment in diagnostic_source, 'diagnostic risk assertion removed: ' + fragment
        deferred.append({'name': 'capture-diagnostics-host', 'status': 'NOT_EXECUTED', 'command': diagnostics})
        storage += ['--prepare-only']
        deferred.append({'name': 'capture-storage-host', 'status': 'NOT_EXECUTED'})
    else:
        subprocess.run(diagnostics, check=True, timeout=120)
    if a.evidence:
        storage += ['--evidence', str(a.evidence.resolve()/'capture-storage')]
    subprocess.run(storage, check=True, timeout=120)
    result = {'status': 'PREPARED_NOT_EXECUTED' if a.prepare_only else 'PASS',
              'mode': a.mode, 'capture': a.capture, 'transport': a.transport,
              'manifest_files': m['count'], 'standalone_service': True, 'static_pass': True,
              'runtime_checks_executed': not a.prepare_only, 'deferred': deferred,
              'no_actual_audio': True, 'release_allowed': False}
    if a.evidence:
        a.evidence.mkdir(parents=True, exist_ok=True)
        (a.evidence/'RESULT.json').write_text(json.dumps(result, indent=2) + '\n')
    print(json.dumps(result, sort_keys=True))


if __name__ == '__main__':
    main()
