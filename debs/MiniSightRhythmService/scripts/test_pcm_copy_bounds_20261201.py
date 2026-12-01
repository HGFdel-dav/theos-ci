#!/usr/bin/env python3
"""Execute actual ValidateBuffers/WriteCapturedSegment/CaptureRenderedAudio.
Apple structs/vector operations substituted; owned arrays only. Not AU lifetime proof.
"""
from pathlib import Path
import argparse,subprocess,json,hashlib,tempfile
p=argparse.ArgumentParser();p.add_argument('--evidence',type=Path);a=p.parse_args()
s=Path(__file__).resolve().parents[1];e=(s/'CaptureEngine.cpp').read_text();h=(s/'ServerInternal.h').read_text()
o=a.evidence or Path(tempfile.mkdtemp(prefix='ms-pcm-copy-'));o.mkdir(parents=True,exist_ok=True)
if 'FormatCommitScope' in e:
    # Full production header/guards, same twenty bounds assertions and mutants.
    import sys
    raise SystemExit(subprocess.call([sys.executable,str(s/'scripts/test_pcm_pipeline_20261201.py'),'--evidence',str(o),'--suite','bounds','--mutations']))
helpers=e[e.index('bool ValidateBuffers('):e.index('\n} // namespace',e.index('bool ValidateBuffers('))]
copy=e[e.index('void CaptureRenderedAudio('):e.index('\n/// Drains complete descriptors')]
layout=h[h.index('enum class CaptureLayout'):h.index('\nstruct ',h.index('enum class CaptureLayout'))]
pre=r'''
#include <atomic>
#include <cassert>
#include <cstdint>
#include <cstring>
#include <algorithm>
#include <cstdio>
using UInt32=uint32_t;using AudioUnitRenderActionFlags=uint32_t;
constexpr unsigned kRingCapacity=16384,kDescriptorCapacity=256,kMaximumQuantum=4096;
constexpr unsigned kAudioUnitRenderAction_OutputIsSilence=16;
struct AudioBuffer{unsigned mNumberChannels,mDataByteSize;void*mData;};
struct AudioBufferList{unsigned mNumberBuffers;AudioBuffer mBuffers[2];};
'''+layout+r'''
struct CaptureSource{CaptureLayout layout;unsigned maximumFrames;uint64_t streamEpoch;};
struct QuantumDescriptor{uint64_t streamEpoch,sampleStart;uint32_t frameCount,flags;};
constexpr unsigned QuantumFlagSilence=1,CaptureFaultInvalidBuffer=4,CaptureFaultRingOverrun=1;
namespace MSHFCaptureDiagnostics{enum class Event{InvalidBuffer,RingFull,CopyAccepted};}
struct Diag{void Hit(MSHFCaptureDiagnostics::Event){}};struct{Diag diagnostics;}gRuntime;
struct{std::atomic<uint64_t>descriptorWrite{0},descriptorRead{0},sampleWrite{0},sampleRead{0};std::atomic<unsigned>captureFaults{0};std::atomic<bool>refreshRequested{false};float sampleRing[kRingCapacity]{};QuantumDescriptor descriptorRing[kDescriptorCapacity]{};}gCapture;
void vDSP_vclr(float*d,int stride,unsigned n){for(unsigned i=0;i<n;i++)d[i*stride]=0;}
void vDSP_vasm(const float*a,int sa,const float*b,int sb,const float*f,float*d,int sd,unsigned n){for(unsigned i=0;i<n;i++)d[i*sd]=(a[i*sa]+b[i*sb])*(*f);}
'''
post=r'''
void reset(){gCapture.descriptorWrite=0;gCapture.descriptorRead=0;gCapture.sampleWrite=0;gCapture.sampleRead=0;gCapture.captureFaults=0;gCapture.refreshRequested=false;std::fill_n(gCapture.sampleRing,kRingCapacity,-999.f);memset(gCapture.descriptorRing,0,sizeof(gCapture.descriptorRing));}
int main(){unsigned cases=0;float mono[8]={1,2,3,4,5,6,7,8},right[8]={3,4,5,6,7,8,9,10},stereo[16]={1,3,2,4,3,5,4,6,5,7,6,8,7,9,8,10};CaptureSource src{CaptureLayout::MonoFloat32,4096,17};AudioBufferList b{1,{{1,sizeof(mono),mono},{1,sizeof(right),right}}};
 auto run=[&](unsigned n=8,unsigned flags=0){CaptureRenderedAudio(&src,flags,n,&b);};
 auto published=[&](unsigned n,uint64_t start){assert(gCapture.descriptorWrite==1&&gCapture.sampleWrite==start+n);auto&d=gCapture.descriptorRing[0];assert(d.streamEpoch==17&&d.sampleStart==start&&d.frameCount==n);};
 reset();run();published(8,0);for(unsigned i=0;i<8;i++)assert(gCapture.sampleRing[i]==mono[i]);assert(gCapture.sampleRing[8]==-999);cases++;
 reset();src.layout=CaptureLayout::InterleavedStereoFloat32;b.mBuffers[0]={2,sizeof(stereo),stereo};run();published(8,0);for(unsigned i=0;i<8;i++)assert(gCapture.sampleRing[i]==float(i+2));cases++;
 reset();src.layout=CaptureLayout::NonInterleavedStereoFloat32;b.mNumberBuffers=2;b.mBuffers[0]={1,sizeof(mono),mono};run();published(8,0);for(unsigned i=0;i<8;i++)assert(gCapture.sampleRing[i]==float(i+2));cases++;
 reset();src.layout=CaptureLayout::MonoFloat32;b.mNumberBuffers=1;gCapture.sampleWrite=kRingCapacity-3;gCapture.sampleRead=kRingCapacity-3;run();published(8,kRingCapacity-3);for(unsigned i=0;i<8;i++)assert(gCapture.sampleRing[(kRingCapacity-3+i)%kRingCapacity]==mono[i]);cases++;
 reset();run(8,kAudioUnitRenderAction_OutputIsSilence);published(8,0);for(unsigned i=0;i<8;i++)assert(gCapture.sampleRing[i]==0);assert(gCapture.descriptorRing[0].flags==QuantumFlagSilence);cases++;
 for(int fault=0;fault<10;fault++){reset();src={CaptureLayout::MonoFloat32,4096,17};b={1,{{1,sizeof(mono),mono},{1,sizeof(right),right}}};unsigned n=8;
 switch(fault){case 0:n=0;break;case 1:n=4097;break;case 2:src.maximumFrames=7;break;case 3:b.mBuffers[0].mData=nullptr;break;case 4:b.mBuffers[0].mDataByteSize=31;break;case 5:b.mBuffers[0].mNumberChannels=2;break;case 6:b.mNumberBuffers=0;break;case 7:src.layout=CaptureLayout::Unsupported;break;case 8:src.layout=CaptureLayout::NonInterleavedStereoFloat32;b.mNumberBuffers=2;b.mBuffers[1].mData=nullptr;break;case 9:src.layout=CaptureLayout::NonInterleavedStereoFloat32;b.mNumberBuffers=2;b.mBuffers[1].mDataByteSize=31;break;}
 run(n);assert(gCapture.descriptorWrite==0&&gCapture.sampleWrite==0&&gCapture.sampleRing[0]==-999);assert(gCapture.captureFaults==CaptureFaultInvalidBuffer&&gCapture.refreshRequested);cases++;}
 reset();src={CaptureLayout::MonoFloat32,4096,17};b={1,{{1,sizeof(mono),mono},{1,sizeof(right),right}}};gCapture.descriptorWrite=kDescriptorCapacity;run();assert(gCapture.descriptorWrite==kDescriptorCapacity&&gCapture.sampleWrite==0&&gCapture.sampleRing[0]==-999&&gCapture.captureFaults==CaptureFaultRingOverrun);cases++;
 reset();gCapture.sampleWrite=kRingCapacity-4;run();assert(gCapture.descriptorWrite==0&&gCapture.sampleWrite==kRingCapacity-4&&gCapture.sampleRing[0]==-999&&gCapture.captureFaults==CaptureFaultRingOverrun);cases++;
 reset();assert(!ValidateBuffers(nullptr,8,&b)&&!ValidateBuffers(&src,8,nullptr));cases++;
 reset();gCapture.sampleWrite=kRingCapacity-8;run();assert(gCapture.sampleWrite==kRingCapacity&&gCapture.descriptorWrite==1);cases++;
 reset();gCapture.descriptorWrite=kDescriptorCapacity-1;gCapture.descriptorRead=kDescriptorCapacity-1;run();assert(gCapture.descriptorWrite==kDescriptorCapacity&&gCapture.descriptorRing[kDescriptorCapacity-1].frameCount==8);gCapture.descriptorRead=kDescriptorCapacity;run();assert(gCapture.descriptorWrite==kDescriptorCapacity+1&&gCapture.descriptorRing[0].sampleStart==8);cases++;
 printf("PASS %u actual PCM copy/bounds/ring scenarios, no borrowed AU memory\n",cases);
}
'''
variants=[('production',helpers,copy,True),('stereo-not-averaged',helpers.replace('const float half = 0.5f;','const float half = 1.0f;'),copy,False),('wrong-wrap-offset',helpers,copy.replace('WriteCapturedSegment(source, buffers, firstCount,','WriteCapturedSegment(source, buffers, 0,'),False),('ring-full-overwrite',helpers,copy.replace('descriptorWrite - descriptorRead >= kDescriptorCapacity','((void)descriptorRead, false)'),False)]
rows=[]
for name,body,tail,valid in variants:
 f=o/(name+'.cpp');f.write_text(pre+body+tail+post);exe=o/name
 c=subprocess.run(['clang++','-std=c++17','-O0','-Wall','-Wextra','-Werror',str(f),'-o',str(exe)],capture_output=True,text=True);(o/(name+'-compile.log')).write_text(c.stdout+c.stderr)
 assert c.returncode==0,(name,c.stderr)
 r=subprocess.run([str(exe)],capture_output=True,text=True);(o/(name+'-runtime.log')).write_text(r.stdout+r.stderr)
 rows.append({'name':name,'compile_exit':c.returncode,'runtime_exit':r.returncode});print(rows[-1],flush=True);assert (r.returncode==0)==valid,name
(o/'RESULT.json').write_text(json.dumps({'scope':__doc__,'source_sha256':hashlib.sha256(e.encode()).hexdigest(),'runs':rows,'native_audio':False,'release_allowed':False},indent=2))
