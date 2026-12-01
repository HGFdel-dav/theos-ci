#include <algorithm>
#include <atomic>
#include <cassert>
#include <cmath>
#include <condition_variable>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <functional>
#include <mutex>
#include <new>
#include <thread>
#include <sched.h>
#include <unistd.h>
struct AudioTimeStamp {};
constexpr int noErr=0;
constexpr uint32_t kAudioUnitRenderAction_PreRender=4;
constexpr uint32_t kAudioUnitRenderAction_PostRender=8;
constexpr uint32_t kAudioUnitRenderAction_PostRenderError=256;
using UInt32=uint32_t; using AudioUnit=void*; using AudioUnitRenderActionFlags=uint32_t;
using AudioUnitPropertyID=uint32_t; using AudioUnitScope=uint32_t; using AudioUnitElement=uint32_t; using OSStatus=int32_t;
using dispatch_queue_t=void*; using dispatch_source_t=void*; using dispatch_block_t=void(*)();
struct mach_timebase_info_data_t {uint32_t numer=1,denom=1;};
struct AudioStreamBasicDescription {double mSampleRate=44100;uint32_t mFormatID=0x6c70636d,mFormatFlags=9,mBytesPerPacket=4,mFramesPerPacket=1,mBytesPerFrame=4,mChannelsPerFrame=1,mBitsPerChannel=32,mReserved=0;};
struct AudioBuffer {uint32_t mNumberChannels,mDataByteSize;void*mData;};
struct AudioBufferList {uint32_t mNumberBuffers;AudioBuffer mBuffers[2];};
constexpr uint64_t NSEC_PER_SEC=1000000000,NSEC_PER_MSEC=1000000;
constexpr uint32_t kAudioUnitRenderAction_OutputIsSilence=16;
constexpr uint32_t kAudioUnitProperty_StreamFormat=8,kAudioUnitProperty_SampleRate=2,kAudioUnitProperty_MaximumFramesPerSlice=14;
using FFTSetup=void*;
std::function<void()> dspAction,copyAction;
void vDSP_vclr(float*d,int,size_t n){if(copyAction)copyAction();std::fill(d,d+n,0);}
void vDSP_vasm(const float*a,int as,const float*b,int bs,const float*s,float*d,int ds,size_t n){if(copyAction)copyAction();for(size_t i=0;i<n;i++)d[i*ds]=(a[i*as]+b[i*bs])* *s;}
void vDSP_rmsqv(const float*a,int,float*d,size_t n){if(dspAction)dspAction();float s=0;for(size_t i=0;i<n;i++)s+=a[i]*a[i];*d=std::sqrt(s/n);}
void vDSP_maxmgv(const float*a,int,float*d,size_t n){*d=0;for(size_t i=0;i<n;i++)*d=std::max(*d,std::fabs(a[i]));}
void vDSP_meanv(const float*a,int,float*d,size_t n){*d=0;for(size_t i=0;i<n;i++)*d+=a[i]/n;}
void vDSP_vsadd(const float*a,int,const float*s,float*d,int,size_t n){for(size_t i=0;i<n;i++)d[i]=a[i]+*s;}
void vDSP_vmul(const float*a,int,const float*b,int,float*d,int,size_t n){for(size_t i=0;i<n;i++)d[i]=a[i]*b[i];}
namespace MSHFFeatureDSP {
struct SmoothingCoefficients {float attack,release;};
SmoothingCoefficients MakeSmoothingCoefficients(double){return {1,1};}
float Smooth(float,float target,const SmoothingCoefficients&){return target;}
void SelectCompatibilityWaveform(const float*a,size_t n,float*d,size_t m){for(size_t i=0;i<m;i++)d[i]=a[i*n/m];}
void ComputeNormalizedPower(const float*,size_t n,uint32_t,FFTSetup,float,float*,float*,float*d){std::fill(d,d+n/2+1,0.01f);}
void ShapeSpectrum(const float*,size_t n,float,float*d){std::fill(d,d+n,0.5f);}
}
