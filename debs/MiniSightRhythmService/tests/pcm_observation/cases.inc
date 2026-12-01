using namespace MSHFServer;
struct Rendezvous {std::mutex m;std::condition_variable cv;bool arrived=false,released=false;
 void stop(){std::unique_lock<std::mutex>l(m);arrived=true;cv.notify_all();cv.wait(l,[&]{return released;});}
 void wait(){std::unique_lock<std::mutex>l(m);assert(cv.wait_for(l,std::chrono::seconds(3),[&]{return arrived;}));}
 void go(){std::lock_guard<std::mutex>l(m);released=true;cv.notify_all();}};
unsigned cases=0;
void pass(const char*label){++cases;std::printf("PASS %s\n",label);std::fflush(stdout);}
void reset(){
 gCapture.~CaptureEngineState();new(&gCapture)CaptureEngineState;
 gAnalyzer.~FeatureAnalyzerState();new(&gAnalyzer)FeatureAnalyzerState;
 gObservations.~ObservationRegistry();new(&gObservations)ObservationRegistry;
 gRenderThreads.~RenderThreads();new(&gRenderThreads)MSCaptureObservation::RenderThreads;
 gCaptureZeroStorage={};gAnalyzerZeroStorage={};gServer=FeatureServerState{};
 polls=0;subscribers=1;clockNS=1;nativeQueries=0;nativeRenders=0;nativeInits=0;nativeUninits=0;nativeDisposes=0;nativeSetters=0;
 renderResult=initializeResult=uninitializeResult=disposeResult=setterResult=0;
 controlContext=insideNativeRender=false;renderAction={};initializeAction={};cleanupAction={};setterAction={};queryAction={};
 dspAction={};copyAction={};rhythmAction={};encodeAction={};sendAction={};sentPackets=0;
 gOriginalAudioUnitRender=fakeRender;gOriginalAudioUnitInitialize=fakeInit;gOriginalAudioUnitUninitialize=fakeUninit;
 gOriginalAudioComponentInstanceDispose=fakeDispose;gOriginalAudioComponentInstanceNew=fakeNew;gOriginalAudioUnitSetProperty=fakeSet;
 gServer.requestedFeatureMask=MSHFFeatureMaskWaveform|MSHFFeatureMaskSpectrum|MSHFFeatureMaskRhythm;
 for(auto &client:gServer.clients){client.used=true;client.featureRate=5;client.featureMask=MSHFFeatureMaskWaveform;}
}
void control(){auto q=threadNativeQueries;controlContext=true;RefreshActiveSource();if(gCapture.transitionScheduled)ContinueTransition();controlContext=false;assert(threadNativeQueries==q);}
void init(FixtureAU &u){assert(HookedAudioUnitInitialize(&u)==0);control();}
OSStatus render(FixtureAU &u,UInt32 n=2048,unsigned flags=0,UInt32 bus=0){
 static float samples[kMaximumQuantum*2];std::fill(samples,samples+kMaximumQuantum*2,0.25f);
 AudioBufferList b{1,{{1,n*4,samples},{0,0,nullptr}}};auto q=threadNativeQueries;
 auto result=HookedAudioUnitRender(&u,&flags,nullptr,bus,n,&b);assert(threadNativeQueries==q);return result;
}
void activePCM(FixtureAU &u){for(unsigned i=0;i<3;i++){render(u);DrainAudioRing(100+i*100);}assert(gAnalyzer.activityGate.active()&&gAnalyzer.rollingCount==kAnalysisFrames);}
SourceDescription snapshot(FixtureAU &u,uint64_t *token){SourceDescription d{};assert(gObservations.readUnit((uintptr_t)&u,&d,token));return d;}
void assertOriginalOnce(unsigned rendered,unsigned cleaned){assert(nativeRenders==rendered&&nativeUninits+nativeDisposes==cleaned);}
void cleanupInitializeReentry(bool dispose,bool originallyTracked,bool fails) {
 reset();FixtureAU u;
 uint64_t oldToken=0,nestedToken=0;
 if(originallyTracked){init(u);snapshot(u,&oldToken);}
 unsigned queriesAfterNestedInit=0;
 cleanupAction=[&]{
  assert(HookedAudioUnitInitialize(&u)==0);
  SourceDescription d=snapshot(u,&nestedToken);
  assert(d.valid&&u.initialized&&u.alive&&nestedToken!=oldToken);
  queriesAfterNestedInit=nativeQueries.load();
 };
 const OSStatus expected=fails?(dispose?-132:-131):0;
 if(dispose)disposeResult=expected;else uninitializeResult=expected;
 const OSStatus result=dispose?HookedAudioComponentInstanceDispose(&u):HookedAudioUnitUninitialize(&u);
 assert(result==expected&&nativeInits==(originallyTracked?2u:1u));
 assert(nativeUninits==(dispose?0u:1u)&&nativeDisposes==(dispose?1u:0u));
 assert(nativeQueries==queriesAfterNestedInit&&gCapture.formatSettersInFlight==0);
 SourceDescription d{};
 if(oldToken)assert(!gObservations.read(oldToken,&d));
 cleanupAction={};control();
 if(fails){
  assert(u.alive&&u.initialized&&gObservations.read(nestedToken,&d)&&d.valid);
  assert(ActiveSourceOnControlQueue());render(u);assert(gCapture.descriptorWrite==1);
 }else{
  assert(!gObservations.contains((uintptr_t)&u)&&!gObservations.read(nestedToken,&d));
  assert(!ActiveSourceOnControlQueue()&&!gCapture.captureEnabled);
  assert(dispose?!u.alive:!u.initialized);
 }
 pass(dispose?(fails?"failed Dispose preserves nested live Initialize snapshot":"successful Dispose cancels nested Initialize snapshot"):
              (fails?"failed Uninitialize preserves nested live Initialize snapshot":"successful Uninitialize cancels nested Initialize snapshot"));
}
int main(){
 for(bool dispose:{false,true})for(bool tracked:{false,true})for(bool fails:{false,true})
  cleanupInitializeReentry(dispose,tracked,fails);
 {reset();FixtureAU active,untracked;init(active);uint64_t token=0;snapshot(active,&token);const uint64_t epoch=gCapture.formatEpoch.load();
  assert(HookedAudioUnitUninitialize(&untracked)==0);assert(HookedAudioComponentInstanceDispose(&untracked)==0);
  assert(gCapture.formatEpoch==epoch&&gCapture.formatSettersInFlight==0);SourceDescription d{};assert(gObservations.read(token,&d));
  render(active);assert(gCapture.descriptorWrite==1);pass("unrelated successful untracked cleanup leaves current source and format epoch unchanged");}
 {reset();FixtureAU u;init(u);assert(ActiveSourceOnControlQueue());render(u);assert(gCapture.descriptorWrite==1);DrainAudioRing(1000);FeatureFrame f{};assert(ProduceFeatureFrame(2000,&f));SendFeatureFrames(f,true);assert(sentPackets==kClientCapacity);pass("Initialize snapshot -> actual source transition -> real copy/drain/feature/send bodies");}
 {reset();FixtureAU u;u.eligible=false;init(u);assert(!gObservations.contains((uintptr_t)&u)&&!gCapture.captureEnabled);assert(render(u)==0&&nativeRenders==1);pass("non-Apple/non-output units stay unobserved; original render always called");}
 {reset();FixtureAU u;initializeResult=-7;assert(HookedAudioUnitInitialize(&u)==-7);assert(!gObservations.contains((uintptr_t)&u));pass("Initialize failure preserves original status and publishes no source");}
 {reset();FixtureAU u;init(u);renderResult=-77;assert(render(u)==-77&&gCapture.descriptorWrite==0&&gCapture.captureFaults!=0);pass("native Render failure never publishes PCM and breaks continuity");}
 {reset();FixtureAU u;init(u);render(u,128,0,1);assert(gCapture.descriptorWrite==0&&nativeRenders==1);gCapture.captureEnabled=false;render(u);assert(gCapture.descriptorWrite==0);pass("wrong bus and zero demand never publish PCM");}
 {reset();FixtureAU u;init(u);uint64_t token=0;snapshot(u,&token);assert(render(u)==0);renderAction=[&]{assert(HookedAudioUnitUninitialize(&u)==0);};render(u);assertOriginalOnce(2,1);assert(gCapture.descriptorWrite==1&&gCapture.formatSettersInFlight==0);SourceDescription old{};assert(!gObservations.read(token,&old));control();assert(!ActiveSourceOnControlQueue());pass("Render reentry Uninitialize calls original exactly once, no self-wait, old result refused");}
 {reset();FixtureAU u;init(u);renderAction=[&]{assert(HookedAudioComponentInstanceDispose(&u)==0);};render(u);assertOriginalOnce(1,1);assert(!u.alive&&gCapture.descriptorWrite==0&&gCapture.formatSettersInFlight==0);pass("Render reentry Dispose invalidates local snapshot without querying dead AU");}
 {reset();FixtureAU u;init(u);auto fmt=u.format;fmt.mSampleRate=48000;renderAction=[&]{assert(HookedAudioUnitSetProperty(&u,kAudioUnitProperty_StreamFormat,2,0,&fmt,sizeof(fmt))==0);};render(u);assert(nativeSetters==1&&gCapture.descriptorWrite==0&&!gObservations.contains((uintptr_t)&u));pass("format setter inside render declines extra metadata work and rejects old PCM");}
 {reset();FixtureAU u;initializeAction=[&]{assert(HookedAudioComponentInstanceDispose(&u)==0);};assert(HookedAudioUnitInitialize(&u)==0);assert(!u.alive&&!gObservations.contains((uintptr_t)&u));assert(nativeQueries==2);pass("late Initialize success after nested Dispose never queries or revives old object");}
 {reset();FixtureAU u;auto fmt=u.format;fmt.mSampleRate=48000;initializeAction=[&]{assert(HookedAudioUnitSetProperty(&u,kAudioUnitProperty_StreamFormat,2,0,&fmt,sizeof(fmt))==0);};init(u);assert(ActiveSourceOnControlQueue()->format.mSampleRate==48000);render(u);assert(gCapture.descriptorWrite==1);pass("Initialize internal format setter is included in final snapshot");}
 {reset();FixtureAU u;initializeAction=[&]{queryAction=[&]{assert(HookedAudioComponentInstanceDispose(&u)==0);};};assert(HookedAudioUnitInitialize(&u)==0);assert(nativeQueries==3&&!u.alive&&!gObservations.contains((uintptr_t)&u));pass("native metadata query reentry invalidates ticket before next metadata call");}
 {reset();FixtureAU u;init(u);render(u);DrainAudioRing(1000);FeatureFrame old{};assert(ProduceFeatureFrame(2000,&old));auto fmt=u.format;fmt.mSampleRate=48000;assert(HookedAudioUnitSetProperty(&u,kAudioUnitProperty_StreamFormat,2,0,&fmt,sizeof(fmt))==0);assert(gCapture.formatCommitsInFlight==0);SendFeatureFrames(old,true);assert(sentPackets==0);control();assert(ActiveSourceOnControlQueue()->format.mSampleRate==48000);render(u);DrainAudioRing(3000);FeatureFrame fresh{};assert(ProduceFeatureFrame(4000,&fresh)&&fresh.sampleRate==48000);SendFeatureFrames(fresh,true);assert(sentPackets==kClientCapacity);pass("48k format replaces old descriptor/DSP/result provenance and recovers");}
 {reset();FixtureAU u;init(u);setterResult=-88;assert(HookedAudioUnitSetProperty(&u,kAudioUnitProperty_StreamFormat,2,0,nullptr,0)==-88);control();render(u);assert(gCapture.descriptorWrite==1&&gCapture.formatSettersInFlight==0);pass("failed native setter keeps exact error and re-snapshots rather than restoring old ticket");}
 {reset();FixtureAU u;init(u);uninitializeResult=-21;assert(HookedAudioUnitUninitialize(&u)==-21);control();assert(ActiveSourceOnControlQueue());disposeResult=-22;assert(HookedAudioComponentInstanceDispose(&u)==-22);control();render(u);assert(gCapture.descriptorWrite==1&&nativeUninits==1&&nativeDisposes==1);pass("failed cleanup preserves native state/results with a fresh snapshot");}
 {reset();FixtureAU u;init(u);uint64_t old=0;snapshot(u,&old);assert(HookedAudioComponentInstanceDispose(&u)==0);AudioComponentInstance next=&u;assert(HookedAudioComponentInstanceNew(nullptr,&next)==0);init(u);uint64_t current=0;snapshot(u,&current);SourceDescription d{};assert(old!=current&&!gObservations.read(old,&d));render(u);assert(gCapture.descriptorWrite==1);pass("same-address native New/Initialize cannot accept old generation");}
 {reset();FixtureAU u;for(unsigned i=0;i<600;++i){init(u);assert(HookedAudioUnitUninitialize(&u)==0);control();}init(u);render(u);assert(gCapture.descriptorWrite==1);pass("over 256 restarts reuse bounded slots without recycling stale identities");}
 {reset();FixtureAU u;init(u);gCapture.formatCommitsInFlight=1;auto started=std::chrono::steady_clock::now();assert(HookedAudioUnitUninitialize(&u)==0);assert(gCapture.formatCommitsInFlight==1&&nativeUninits==1);gCapture.formatCommitsInFlight=0;(void)started;pass("host cleanup never waits for already admitted feature send");}
 {reset();FixtureAU u;init(u);assert(HookedAudioUnitUninitialize(&u)==0);SourceDescription d{};assert(!DescribeBestSource(0,&d));control();assert(!ActiveSourceOnControlQueue()&&!gCapture.captureEnabled);pass("last source retired -> ring transition stops without native queries");}
 {reset();FixtureAU u;init(u);Rendezvous gate;copyAction=[&]{gate.stop();};std::thread audio([&]{render(u,128,kAudioUnitRenderAction_OutputIsSilence);});gate.wait();auto *old=ActiveSourceOnControlQueue();assert(old&&(old->gate&kGateCountMask)==1);auto fmt=u.format;fmt.mSampleRate=48000;assert(HookedAudioUnitSetProperty(&u,kAudioUnitProperty_StreamFormat,2,0,&fmt,sizeof(fmt))==0);assert(nativeSetters==1);control();assert(gCapture.transitionScheduled&&polls>0&&old->format.mSampleRate==44100);gate.go();audio.join();copyAction={};assert(gCapture.descriptorWrite==0);control();assert(ActiveSourceOnControlQueue()->format.mSampleRate==48000);render(u);assert(gCapture.descriptorWrite==1);pass("threads: setter does not wait, old local slot stays immutable until bounded copy exits");}
 {reset();FixtureAU u;init(u);render(u);DrainAudioRing(1000);FeatureFrame frame{};assert(ProduceFeatureFrame(2000,&frame));Rendezvous gate;sendAction=[&]{gate.stop();};std::thread worker([&]{SendFeatureFrames(frame,true);});gate.wait();assert(HookedAudioUnitUninitialize(&u)==0&&nativeUninits==1);gate.go();worker.join();assert(sentPackets==1);sendAction={};SendFeatureFrames(frame,true);assert(sentPackets==1);pass("threads: native cleanup progresses during previously admitted send; remaining stale fanout rejected");}
 {reset();FixtureAU u;u.format.mFormatFlags=8;init(u);assert(!ActiveSourceOnControlQueue()&&gObservations.contains((uintptr_t)&u));auto fmt=u.format;fmt.mFormatFlags=9;assert(HookedAudioUnitSetProperty(&u,kAudioUnitProperty_StreamFormat,2,0,&fmt,sizeof(fmt))==0);control();render(u);assert(gCapture.descriptorWrite==1);pass("unsupported format stays silent and recovers on later supported property change");}
 {reset();FixtureAU u;init(u);auto fmt=u.format;fmt.mSampleRate=48000;initializeAction={};setterAction=[&]{queryAction=[&]{assert(HookedAudioUnitSetProperty(&u,kAudioUnitProperty_MaximumFramesPerSlice,0,0,nullptr,0)==0);};}; // install reentry only once
 setterAction={};queryAction=[&]{assert(HookedAudioComponentInstanceDispose(&u)==0);};assert(HookedAudioUnitSetProperty(&u,kAudioUnitProperty_StreamFormat,2,0,&fmt,sizeof(fmt))==0);assert(!gObservations.contains((uintptr_t)&u));pass("query-time Dispose cancels outer property snapshot before publication");}
 {reset();FixtureAU a,b;init(a);init(b);assert(ActiveSourceOnControlQueue()->unit==&a);assert(HookedAudioComponentInstanceDispose(&a)==0);control();assert(ActiveSourceOnControlQueue()->unit==&b);render(b);assert(gCapture.descriptorWrite==1);pass("retired active unit safely falls back to another current snapshot");}
 {struct Pair{uint64_t id,complement;};MSCaptureObservation::Registry<Pair,2> registry;
  auto one=registry.reserve(1,{1,~UINT64_C(1)});assert(one&&registry.reserved(one));Pair d{};assert(!registry.read(one,&d));assert(registry.retire(1));assert(!registry.reserved(one));assert(!registry.publish(one,{1,~UINT64_C(1)}));
  auto two=registry.reserve(1,{2,~UINT64_C(2)});assert(two!=one&&registry.publish(two,{2,~UINT64_C(2)}));assert(!registry.read(one,&d));assert(registry.read(two,&d)&&d.id==2);auto three=registry.reserve(2,{3,~UINT64_C(3)});assert(three);assert(registry.reserve(3,{})==0);registry.abandon(three);assert(registry.reserve(3,{})!=0);pass("registry reservation cancellation, ABA rejection and bounded capacity");}
 {struct Pair{uint64_t token,check;};MSCaptureObservation::Registry<Pair,2> registry;std::atomic<bool>done{false};std::atomic<unsigned>reads{0};
  std::thread reader([&]{while(!done.load()){Pair d{};uint64_t token=0;for(unsigned i=0;i<2;i++)if(registry.readAt(i,&d,&token)){assert(d.token==token&&d.check==~token);++reads;}}});
  for(unsigned i=0;i<10000;i++){registry.retire(1);auto token=registry.reserve(1,{});if(token)registry.publish(token,{token,~token});}
  done=true;reader.join();pass("registry real reader/writer interleavings never expose torn or reused-generation description");}
 {MSCaptureObservation::RenderThreads rt;auto first=rt.enter(1);auto nested=rt.enter(1);assert(first==nested&&!rt.mayQuery(1)&&rt.mayQuery(2));rt.leave(nested);assert(!rt.mayQuery(1));rt.leave(first);assert(rt.mayQuery(1));std::vector<unsigned>tickets;for(uintptr_t i=1;i<=64;i++)tickets.push_back(rt.enter(i));auto overflow=rt.enter(100);assert(overflow==0&&!rt.mayQuery(200));rt.leave(overflow);assert(rt.mayQuery(200));for(auto token:tickets)rt.leave(token);pass("fixed render-thread markers handle nested calls and overflow without heap/TLS in production");}
 {reset();FixtureAU u;init(u);activePCM(u);dspAction=[&]{assert(HookedAudioUnitUninitialize(&u)==0);};FeatureFrame f{};assert(!ProduceFeatureFrame(2000,&f)&&f.formatEpoch==0&&gAnalyzer.formatEpoch==0);pass("format change during DSP rejects touched result and clears cached history");}
 {reset();FixtureAU u;init(u);render(u);DrainAudioRing(1000);FeatureFrame f{};assert(ProduceFeatureFrame(2000,&f));encodeAction=[&]{assert(HookedAudioUnitUninitialize(&u)==0);};SendFeatureFrames(f,true);assert(sentPackets==0);pass("format change during payload encoding blocks actual socket admission");}
 {reset();FixtureAU u;init(u);render(u);DrainAudioRing(1000);FeatureFrame f{};assert(ProduceFeatureFrame(2000,&f));unsigned encodes=0;encodeAction=[&]{if(++encodes==2)assert(HookedAudioUnitUninitialize(&u)==0);};SendFeatureFrames(f,true);assert(sentPackets==1);pass("format change between subscribers stops stale fanout including silence bypass");}
 {reset();FixtureAU u;init(u);gCapture.captureEnabled=false;BeginTransition(nullptr);rhythmAction=[] {BeginFormatChange();EndFormatChange();};FeatureFrame f{};assert(!ProduceFeatureFrame(2000,&f)&&f.formatEpoch==0);pass("no-source early return still rejects obsolete rhythm result");}
 {reset();FixtureAU u;init(u);render(u,128);DrainAudioRing(1000);rhythmAction=[&]{assert(HookedAudioUnitUninitialize(&u)==0);};FeatureFrame f{};assert(!ProduceFeatureFrame(2000,&f));pass("partial-window early return still checks provenance");}
 {reset();FixtureAU u;init(u);gCapture.writerBusy.test_and_set();render(u);assert(gCapture.captureFaults==CaptureFaultWriterBusy&&gCapture.descriptorWrite==0);gCapture.writerBusy.clear();DrainAudioRing(1000);render(u);assert(gCapture.descriptorWrite==1);pass("writer contention drops one quantum and then resumes without forged continuity");}
 {reset();FixtureAU u;init(u);gOriginalAudioUnitRender=nullptr;assert(render(u)==kAudioUnitErr_Uninitialized&&nativeRenders==0&&gCapture.descriptorWrite==0);pass("missing original render cannot capture or fabricate success");}
 // Existing 20 copy cases are invoked below against actual current types.
 copyBoundsCases();
 std::printf("PASS total lifecycle/pipeline/registry cases=%u plus original copy bounds\n",cases);
}
