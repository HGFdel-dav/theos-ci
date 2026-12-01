#!/usr/bin/env python3
"""Execute production state declarations with platform-type seams only.
--prepare-only checks/generates the retained 16-buffer fixture without compiling;
it cannot prove C++ alias/sizeof/zero/alignment/default/boundary assertions ran.
No constructor, AudioUnit, socket, real PCM capture or iOS code is executed.
"""
from pathlib import Path
import argparse, hashlib, json, re, tempfile, subprocess, shutil
p = argparse.ArgumentParser(description=__doc__)
p.add_argument('--service', type=Path, default=Path(__file__).resolve().parents[1])
p.add_argument('--evidence', type=Path); p.add_argument('--prepare-only', action='store_true')
a = p.parse_args(); s = a.service.resolve()
o = (a.evidence or Path(tempfile.mkdtemp(prefix='storage-gate-'))).resolve(); o.mkdir(parents=True, exist_ok=True)
h = (s/'ServerInternal.h').read_text(); body = h[h.index('constexpr uint32_t kCandidateCapacity'):h.index('extern RuntimeState gRuntime;')]
prefix = '''#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <cassert>
#include <cstdio>
#include <netinet/in.h>
#include "ActiveSourceToken.h"
#include "AudioActivityGate.h"
#include "FeaturePacing.h"
#include "LifecyclePolicy.h"
#include "MSHFProtocol.h"
#include "RhythmInput.h"
#include "MiniSightRhythmWire.h"
#include "MiniSightRhythmAnalyzer.h"
#include "CaptureDiagnostics.h"
#include "CaptureObservationRegistry.h"
#define NSEC_PER_SEC 1000000000ULL
using AudioUnit=void*;using FFTSetup=void*;using dispatch_queue_t=void*;using dispatch_source_t=void*;
struct mach_timebase_info_data_t { uint32_t numer,denom; };
struct AudioStreamBasicDescription { double mSampleRate; uint32_t mFormatID,mFormatFlags,mBytesPerPacket,mFramesPerPacket,mBytesPerFrame,mChannelsPerFrame,mBitsPerChannel,mReserved; };
namespace MSHFServer {
'''
definitions = []; checks = []; arrays_checked = []
for filename, storage, state, variable in [('CaptureEngine.cpp', 'CaptureZeroStorage', 'CaptureEngineState', 'gCapture'),
                                         ('FeatureAnalyzer.cpp', 'AnalyzerZeroStorage', 'FeatureAnalyzerState', 'gAnalyzer')]:
    raw = (s/filename).read_text(); storagevar = variable + 'ZeroStorage'
    for line in [storage + ' ' + storagevar + '{};', state + ' ' + variable + '{};']:
        assert raw.count(line) == 1; definitions.append(line)
    part = h.split('struct ' + storage + ' {', 1)[1].split('\n};', 1)[0]
    arrays = re.findall(r'(float|QuantumDescriptor|BandWeight|uint16_t) (\w+)\[([^]]+)\]\{\};', part)
    assert len(arrays) == (2 if variable == 'gCapture' else 14), '16 production zero-storage buffers must remain'
    for type_, name, dimension in arrays:
        expr = ('v==0' if type_ in ['float', 'uint16_t'] else 'v.bin==0&&v.weight==0' if type_ == 'BandWeight'
                else 'v.formatEpoch==0&&v.streamEpoch==0&&v.sampleStart==0&&v.frameCount==0&&v.flags==0')
        checks += ['for(const auto &v:' + variable + '.' + name + ')assert(' + expr + ');',
                   'assert(&' + variable + '.' + name + '[0]==&' + storagevar + '.' + name + '[0]);',
                   'static_assert(sizeof(' + variable + '.' + name + ')==sizeof(' + type_ + ')*(' + dimension + '));']
        arrays_checked.append({'state': variable, 'buffer': name, 'type': type_, 'dimension': dimension})
constants = re.findall(r'constexpr (?:uint32_t|uint64_t) (\w+)\s*=', body)
code = prefix + body + '\n' + '\n'.join(definitions) + '\n}\nint main(){using namespace MSHFServer;\n'
code += ''.join('(void)' + n + ';' for n in constants) + '\n' + '\n'.join(checks) + '''
assert(reinterpret_cast<uintptr_t>(&gCapture.sampleRing[0])%64==0);
assert(gCapture.transitionBackoff.delayNs==MSHFLifecyclePolicy::kInitialBackoffNs);
assert(gAnalyzer.windowPowerGain==1 && gAnalyzer.rhythmClock.epoch==1 && gAnalyzer.rhythmClock.sequence==1);
assert(!gCapture.captureEnabled.load() && !gCapture.activeSourceToken.load());
assert(gCapture.formatEpoch.load()==1 && gCapture.formatSettersInFlight.load()==0 && gCapture.formatCommitsInFlight.load()==0);
assert(gAnalyzer.formatEpoch==0);
gCapture.sampleRing[16383]=.25f;assert(gCapture.sampleRing[16383]==.25f);
gCapture.descriptorRing[255].frameCount=4096;assert(gCapture.descriptorRing[255].frameCount==4096);
gAnalyzer.rawWindow[2047]=.5f;std::memset(gAnalyzer.rawWindow,0,sizeof(gAnalyzer.rawWindow));
for(float v:gAnalyzer.rawWindow)assert(v==0);
puts("CAPTURE_STORAGE_PASS: actual 16 buffers, alias/sizeof/zero/alignment/defaults/boundary reset; no actual audio");}
'''
f = o/'states.cpp'; f.write_text(code)
result = {'status': 'PREPARED_NOT_EXECUTED', 'buffers': arrays_checked, 'buffer_count': len(arrays_checked),
          'fixture_sha256': hashlib.sha256(code.encode()).hexdigest(),
          'source_sha256': {name: hashlib.sha256((s/name).read_bytes()).hexdigest() for name in
                           ['ServerInternal.h', 'CaptureEngine.cpp', 'FeatureAnalyzer.cpp', 'CaptureObservationRegistry.h']},
          'host_assertions_executed': False, 'native_audio': False, 'release_allowed': False}
if not a.prepare_only:
    cc = shutil.which('clang++') or shutil.which('c++'); assert cc, 'C++ compiler required; no silent storage skip'
    exe = o/'states'
    r = subprocess.run([cc, '-std=c++17', '-O2', '-Wall', '-Wextra', '-Werror',
                        '-I' + str(s), '-I' + str(s/'shared'), str(f), '-o', str(exe)],
                       capture_output=True, text=True, timeout=90)
    (o/'compile.log').write_text(r.stdout + r.stderr); result['compile_exit'] = r.returncode
    (o/'RESULT.json').write_text(json.dumps(result, indent=2) + '\n'); assert r.returncode == 0, r.stdout + r.stderr
    r = subprocess.run([str(exe)], capture_output=True, text=True, timeout=15)
    (o/'runtime.log').write_text(r.stdout + r.stderr); result['runtime_exit'] = r.returncode
    (o/'RESULT.json').write_text(json.dumps(result, indent=2) + '\n'); assert r.returncode == 0, r.stdout + r.stderr
    result.update(status='PASS', host_assertions_executed=True); print(r.stdout)
(o/'RESULT.json').write_text(json.dumps(result, indent=2) + '\n')
print(json.dumps({'status': result['status'], 'buffer_count': len(arrays_checked),
                  'host_assertions_executed': result['host_assertions_executed'], 'release_allowed': False}))
