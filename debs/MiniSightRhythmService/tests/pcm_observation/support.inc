#include <new>
#include <pthread.h>
#include <vector>
#include <functional>
#include <condition_variable>
struct FixtureAU {
    bool alive=true, initialized=false, eligible=true;
    AudioStreamBasicDescription format{};
    UInt32 quantum=4096;
};
namespace MSHFServer {
CaptureZeroStorage gCaptureZeroStorage{};
AnalyzerZeroStorage gAnalyzerZeroStorage{};
CaptureEngineState gCapture{};
FeatureAnalyzerState gAnalyzer{};
FeatureServerState gServer{};
RuntimeState gRuntime{};
ObservationRegistry gObservations{};
unsigned polls=0,subscribers=1;
uint64_t clockNS=1;
std::atomic<unsigned> nativeQueries{0},nativeRenders{0},nativeInits{0},nativeUninits{0},nativeDisposes{0},nativeSetters{0};
int renderResult=0,initializeResult=0,uninitializeResult=0,disposeResult=0,setterResult=0;
thread_local unsigned threadNativeQueries=0;
thread_local bool controlContext=false,insideNativeRender=false; // assertion seam only, not production
std::function<void()> renderAction,initializeAction,cleanupAction,setterAction,queryAction;
std::function<void()> rhythmAction,encodeAction,sendAction;
std::atomic<unsigned> sentPackets{0};
uint64_t MonotonicNanoseconds(){return ++clockNS;}
uint32_t ClientCountOnControlQueue(){return subscribers;}
void ResetRhythmState(){gAnalyzer.rhythmClock.Break();}
void ProduceRhythmFrame(bool,bool,float,float,MSRhythmFrame*out){*out={};if(rhythmAction)rhythmAction();}
void EncodeFeaturePayload(uint8_t*,uint32_t,const FeatureFrame&){if(encodeAction)encodeAction();}
bool SendPacket(const sockaddr_in&,uint64_t,uint16_t,const uint8_t*,uint16_t){if(sendAction)sendAction();++sentPackets;return true;}
// Metadata calls must be on the native caller, not the control/analysis context,
// and never from a nested Render. This is an assertion seam, not AU emulation.
void beforeQuery(FixtureAU *unit){
    assert(unit && unit->alive && !controlContext && !insideNativeRender);++nativeQueries;++threadNativeQueries;
    if(queryAction){auto action=queryAction;queryAction={};action();}
}
AudioComponent AudioComponentInstanceGetComponent(AudioUnit raw){auto*u=(FixtureAU*)raw;beforeQuery(u);return raw;}
OSStatus AudioComponentGetDescription(AudioComponent raw, AudioComponentDescription *d){
    auto*u=(FixtureAU*)raw;beforeQuery(u);*d={MSRhythmAdmission::kMixer,u->eligible?MSRhythmAdmission::kMultiChannel:MSRhythmAdmission::FourCC('r','i','o','c'),MSRhythmAdmission::kApple};return 0;
}
OSStatus AudioUnitGetProperty(AudioUnit raw,UInt32 prop,UInt32 scope,UInt32 bus,void*out,UInt32*size){
    auto*u=(FixtureAU*)raw;beforeQuery(u);assert(bus==0);
    if(!u->alive)return -99;
    if(prop==kAudioUnitProperty_StreamFormat){assert(scope==2&&*size==sizeof(u->format));std::memcpy(out,&u->format,*size);}
    else{assert(prop==kAudioUnitProperty_MaximumFramesPerSlice&&scope==0&&*size==sizeof(UInt32));std::memcpy(out,&u->quantum,*size);}
    return 0;
}
OSStatus fakeRender(AudioUnit,AudioUnitRenderActionFlags*,const AudioTimeStamp*,UInt32,UInt32,AudioBufferList*){
    ++nativeRenders;insideNativeRender=true;if(renderAction)renderAction();insideNativeRender=false;return renderResult;
}
OSStatus fakeInit(AudioUnit raw){++nativeInits;if(initializeAction)initializeAction();if(initializeResult==0)((FixtureAU*)raw)->initialized=true;return initializeResult;}
OSStatus fakeUninit(AudioUnit raw){++nativeUninits;if(cleanupAction)cleanupAction();if(uninitializeResult==0)((FixtureAU*)raw)->initialized=false;return uninitializeResult;}
OSStatus fakeDispose(AudioComponentInstance raw){++nativeDisposes;if(cleanupAction)cleanupAction();if(disposeResult==0)((FixtureAU*)raw)->alive=false;return disposeResult;}
OSStatus fakeNew(AudioComponent,AudioComponentInstance *instance){if(instance&&*instance){auto*u=(FixtureAU*)*instance;u->alive=true;u->initialized=false;}return 0;}
OSStatus fakeSet(AudioUnit raw,AudioUnitPropertyID property,AudioUnitScope,AudioUnitElement,const void *data,UInt32 size){
    ++nativeSetters;if(setterAction)setterAction();
    if(!setterResult && property==kAudioUnitProperty_StreamFormat && data && size==sizeof(AudioStreamBasicDescription))((FixtureAU*)raw)->format=*(const AudioStreamBasicDescription*)data;
    return setterResult;
}
} // namespace MSHFServer
