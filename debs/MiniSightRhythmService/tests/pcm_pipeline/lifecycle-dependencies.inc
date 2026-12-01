using AudioComponent=void*;
using AudioComponentInstance=void*;
constexpr int kAudioUnitErr_CannotDoInCurrentContext=-10863;
namespace MSHFServer {
bool controlForbidden=false,forbidAfterDeactivate=false;
unsigned controlSyncCalls=0;
template<class F> void RunControlSync(F f){assert(!controlForbidden);++controlSyncCalls;f();}
uint64_t MonotonicNanoseconds(){static uint64_t clock=0;return clock+=300000000;}
void QuarantineSource(SourceDrainHandle){}
std::atomic<unsigned> cleanupCalls{0};
int cleanupStatus=0,initializeStatus=0,newStatus=0;
bool eligibleCandidate=true;
OSStatus originalInitialize(AudioUnit){return initializeStatus;}
OSStatus originalCleanup(AudioUnit){++cleanupCalls;return cleanupStatus;}
OSStatus originalNew(AudioComponent,AudioComponentInstance *out){if(newStatus==0&&out)*out=(void*)42;return newStatus;}
auto gOriginalAudioUnitInitialize=originalInitialize;
auto gOriginalAudioUnitUninitialize=originalCleanup;
auto gOriginalAudioComponentInstanceDispose=originalCleanup;
auto gOriginalAudioComponentInstanceNew=originalNew;
bool RegisterCandidate(AudioUnit unit,bool initialized){
 if(!eligibleCandidate)return false;
 auto &c=gCapture.candidates[0];c.used=true;c.unit=unit;c.initialized=initialized;++c.generation;
 active->candidateGeneration=c.generation;return true;
}
CandidateRollback DeactivateCandidate(AudioUnit unit){
 auto &c=gCapture.candidates[0];if(!c.used||c.unit!=unit)return {};
 CandidateRollback r{&c,c,{active,active->sourceGeneration.load()},c.generation+1};
 c.initialized=false;++c.generation;gCapture.captureEnabled=false;gCapture.activeSourceToken=0;CloseGate(active);if(forbidAfterDeactivate)controlForbidden=true;return r;
}
void RestoreCandidate(const CandidateRollback&r){
 *r.candidate=r.previous;r.candidate->generation=r.deactivatedGeneration+1;
 active->candidateGeneration=r.candidate->generation;active->gate=0;
 gCapture.captureEnabled=true;gCapture.activeSourceToken=MSHFActiveSourceToken::Encode(0,active->sourceGeneration);
}
void RestoreCandidateWithoutPublication(const CandidateRollback&r){if(r.candidate)r.candidate->initialized=false;}
void CommitCandidateDeactivation(const CandidateRollback&r,bool dispose){if(dispose&&r.candidate)r.candidate->used=false;}
}
