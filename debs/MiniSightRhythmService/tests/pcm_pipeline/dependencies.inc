namespace MSHFServer {
CaptureZeroStorage gCaptureZeroStorage{};
AnalyzerZeroStorage gAnalyzerZeroStorage{};
CaptureEngineState gCapture{};
FeatureAnalyzerState gAnalyzer{};
FeatureServerState gServer{};
RuntimeState gRuntime{};
CaptureSource *active=nullptr;
CaptureSource *ActiveSourceOnControlQueue(){return active;}
std::function<void()> rhythmAction,encodeAction,sendAction;
std::atomic<unsigned> sentPackets{0},originalCalls{0};
int originalStatus=0;
using RenderCallback=OSStatus(*)(void*,AudioUnitRenderActionFlags*,const AudioTimeStamp*,UInt32,UInt32,AudioBufferList*);
unsigned adds=0,removes=0;int addStatus=0;
int AudioUnitAddRenderNotify(AudioUnit,RenderCallback,void*){++adds;return addStatus;}
int AudioUnitRemoveRenderNotify(AudioUnit,RenderCallback,void*){++removes;return 0;}
void ResetRhythmState(){gAnalyzer.rhythmClock.Break();}
void ProduceRhythmFrame(bool,bool,float,float,MSRhythmFrame*out){*out={};if(rhythmAction)rhythmAction();}
void EncodeFeaturePayload(uint8_t*,uint32_t,const FeatureFrame&){if(encodeAction)encodeAction();}
bool SendPacket(const sockaddr_in&,uint64_t,uint16_t,const uint8_t*,uint16_t){if(sendAction)sendAction();sentPackets++;return true;}
OSStatus originalSet(AudioUnit,AudioUnitPropertyID,AudioUnitScope,AudioUnitElement,const void*,UInt32){originalCalls++;return originalStatus;}
auto gOriginalAudioUnitSetProperty=originalSet;
}
