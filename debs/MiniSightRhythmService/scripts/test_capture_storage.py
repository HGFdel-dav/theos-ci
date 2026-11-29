#!/usr/bin/env python3
"""Execute current production state declarations with platform-type seams only.
No service constructor, AudioUnit, socket, PCM capture or iOS code is executed.
"""
from pathlib import Path
import argparse,re,tempfile,subprocess,shutil
p=argparse.ArgumentParser();p.add_argument('--service',type=Path,default=Path(__file__).resolve().parents[1]);s=p.parse_args().service.resolve()
h=(s/'ServerInternal.h').read_text();body=h[h.index('constexpr uint32_t kCandidateCapacity'):h.index('extern RuntimeState gRuntime;')]
prefix='''#include <algorithm>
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
#define NSEC_PER_SEC 1000000000ULL
using AudioUnit=void*;using FFTSetup=void*;using dispatch_queue_t=void*;using dispatch_source_t=void*;
struct mach_timebase_info_data_t { uint32_t numer,denom; };
struct AudioStreamBasicDescription { double mSampleRate; uint32_t mFormatID,mFormatFlags,mBytesPerPacket,mFramesPerPacket,mBytesPerFrame,mChannelsPerFrame,mBitsPerChannel,mReserved; };
namespace MSHFServer {
'''
definitions=[];checks=[]
for filename,storage,state,variable in [('CaptureEngine.cpp','CaptureZeroStorage','CaptureEngineState','gCapture'),('FeatureAnalyzer.cpp','AnalyzerZeroStorage','FeatureAnalyzerState','gAnalyzer')]:
 raw=(s/filename).read_text();storagevar=variable+'ZeroStorage'
 for line in [storage+' '+storagevar+'{};',state+' '+variable+'{};']:
  assert raw.count(line)==1;definitions.append(line)
 part=h.split('struct '+storage+' {',1)[1].split('\n};',1)[0]
 arrays=re.findall(r'(float|QuantumDescriptor|BandWeight|uint16_t) (\w+)\[([^]]+)\]\{\};',part)
 assert len(arrays)==(2 if variable=='gCapture' else 14)
 for type_,name,dimension in arrays:
  expr='v==0' if type_ in ['float','uint16_t'] else 'v.bin==0&&v.weight==0' if type_=='BandWeight' else 'v.streamEpoch==0&&v.sampleStart==0&&v.frameCount==0&&v.flags==0'
  checks += ['for(const auto &v:'+variable+'.'+name+')assert('+expr+');','assert(&'+variable+'.'+name+'[0]==&'+storagevar+'.'+name+'[0]);','static_assert(sizeof('+variable+'.'+name+')==sizeof('+type_+')*('+dimension+'));']
constants=re.findall(r'constexpr (?:uint32_t|uint64_t) (\w+)\s*=',body)
code=prefix+body+'\n'+'\n'.join(definitions)+'\n}\nint main(){using namespace MSHFServer;\n'
code+=''.join('(void)'+n+';' for n in constants)+'\n'+'\n'.join(checks)+'''
assert(reinterpret_cast<uintptr_t>(&gCapture.sampleRing[0])%64==0);
assert(gCapture.transitionBackoff.delayNs==MSHFLifecyclePolicy::kInitialBackoffNs);
assert(gAnalyzer.windowPowerGain==1 && gAnalyzer.rhythmClock.epoch==1 && gAnalyzer.rhythmClock.sequence==1);
assert(!gCapture.captureEnabled.load() && !gCapture.activeSourceToken.load());
gCapture.sampleRing[16383]=.25f;assert(gCapture.sampleRing[16383]==.25f);
gCapture.descriptorRing[255].frameCount=4096;assert(gCapture.descriptorRing[255].frameCount==4096);
gAnalyzer.rawWindow[2047]=.5f;std::memset(gAnalyzer.rawWindow,0,sizeof(gAnalyzer.rawWindow));
for(float v:gAnalyzer.rawWindow)assert(v==0);
puts("CAPTURE_STORAGE_PASS: actual 16 buffers, alias/sizeof/zero/alignment/defaults/boundary reset; no actual audio");}
'''
cc=shutil.which('clang++') or shutil.which('c++');assert cc
with tempfile.TemporaryDirectory(prefix='storage-gate-') as d:
 f=Path(d)/'states.cpp';f.write_text(code);exe=Path(d)/'states'
 r=subprocess.run([cc,'-std=c++17','-O2','-Wall','-Wextra','-Werror','-I'+str(s),'-I'+str(s/'shared'),str(f),'-o',str(exe)],capture_output=True,text=True,timeout=90)
 assert r.returncode==0,r.stdout+r.stderr
 r=subprocess.run([str(exe)],capture_output=True,text=True,timeout=15);assert r.returncode==0,r.stdout+r.stderr;print(r.stdout)
