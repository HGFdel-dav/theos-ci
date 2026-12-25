// Assertions execute the imported production code, not a reimplementation.
static unsigned PXIFakeChecks, PXIFakeOriginalCalls;
static id PXIFakeOriginalSelf, PXIFakeOriginalEvent;
static SEL PXIFakeOriginalCommand;
static NSException *PXIFakeOriginalException;
#define CHECK(expr) do { PXIFakeChecks++; if (!(expr)) { \
    fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#expr); exit(2); } } while (0)

@interface PXHostCardFake : PXIFakeView @end
@interface PXIFakeRig : NSObject
@property(nonatomic,strong) PXIFakeWindow *window;
@property(nonatomic,strong) PXHostCardFake *card;
@property(nonatomic,strong) PXIFakeView *canvas;
@property(nonatomic,strong) PXIFakeView *host;
@property(nonatomic,strong) PXIFakeView *keyboard;
@property(nonatomic,strong) PXIFakeBridge *bridge;
@end
@implementation PXIFakeRig @end
@implementation PXHostCardFake @end

static void PXIFakeOriginal(id object,SEL command,id event) {
    PXIFakeOriginalCalls++;
    PXIFakeOriginalSelf=object; PXIFakeOriginalCommand=command; PXIFakeOriginalEvent=event;
    if (PXIFakeOriginalException) @throw PXIFakeOriginalException;
}
static void PXIFakeClearLogs(void) { [PXIFakeEvents removeAllObjects]; [PXIFakeDetails removeAllObjects]; }
static void PXIFakeDrain(NSArray<dispatch_block_t> *jobs) {
    for (dispatch_block_t job in jobs) job();
}
static PXIFakeRig *PXIFakeMake(NSString *bundle) {
    PXIFakeRig *r=[PXIFakeRig new];
    r.window=[PXIFakeWindow new]; r.window.bounds=CGRectMake(0,0,390,844);
    r.card=[PXHostCardFake new];r.card.bounds=CGRectMake(0,0,312,675.2);[r.window addSubview:r.card];
    r.canvas=[PXIFakeView new];r.canvas.bounds=CGRectMake(0,0,312,675.2);[r.card addSubview:r.canvas];
    r.host=[PXIFakeView new];r.host.bounds=CGRectMake(0,0,390,844);r.keyboard=[PXIFakeView new];
    [r.canvas addSubview:r.host]; [r.canvas addSubview:r.keyboard];
    r.bridge=[PXIFakeBridge new]; r.bridge.canvas=r.canvas; r.bridge.hostView=r.host;
    r.bridge.keyboardOverlay=r.keyboard; r.bridge.bundleID=bundle;
    PXIFakeScene *scene=[PXIFakeScene new]; scene.settings=[NSObject new]; scene.clientProcess=[NSObject new];
    r.bridge.scene=scene; return r;
}
static void PXIFakeBind(PXIFakeRig *r,uint64_t serial) {
    PXWindowInputDiagnosticsBind(r.bridge,r.canvas,r.bridge.bundleID,serial,PXIFakeNow-1);
}
static PXIFakeTouch *PXIFakeTouchAt(PXIFakeRig *r,PXIFakeView *view,UITouchPhase phase) {
    PXIFakeTouch *touch=[PXIFakeTouch new]; touch.window=r.window; touch.view=view;
    touch.point=CGPointMake(100,100);touch.phase=phase; return touch;
}
static PXIFakeEvent *PXIFakeEventFor(PXIFakeRig *r,PXIFakeView *view,UITouchPhase phase) {
    PXIFakeEvent *event=[PXIFakeEvent new]; event.type=UIEventTypeTouches;
    event.allTouches=[NSSet setWithObject:PXIFakeTouchAt(r,view,phase)]; return event;
}
static NSException *PXIFakeSend(id window,id event) {
    unsigned before=PXIFakeOriginalCalls;
    SEL command=sel_registerName("fixtureExactSendEvent:"); NSException *caught=nil;
    @try { PXInputSendEvent(window,command,event); }
    @catch (NSException *exception) { caught=exception; }
    CHECK(PXIFakeOriginalCalls==before+1);
    CHECK(PXIFakeOriginalSelf==window); CHECK(PXIFakeOriginalCommand==command);
    CHECK(PXIFakeOriginalEvent==event); return caught;
}
static NSDictionary *PXIFakeLastDispatch(void) {
    CHECK([PXIFakeEvents.lastObject isEqual:@"input_host_dispatch"]);
    return PXIFakeDetails.lastObject;
}
static void PXIFakeValidateLogs(void) {
    NSSet *allowed=[NSSet setWithArray:@[
        @"appHash",@"openSerial",@"inputSchema",@"elapsedMs",@"remoteReceiptKnown",@"appResponsivenessKnown",
        @"scenePresent",@"sceneSerial",@"appPID",@"surface",@"suppressSelection",@"sceneAllowsSelection",
        @"sceneForeground",@"sceneBackgrounded",@"canvasInteractive",@"hostPresent",@"hostInteractive",
        @"hostUnderCanvas",@"hostWindowMatches",@"ignoredAncestors",@"ancestorDepth",@"hierarchyTruncated",
        @"windowHidden",@"windowInteractive",@"windowKey",@"bundleMatch",@"canvasMatch",@"stage",
        @"currentBinding",@"stateSamples",@"stateSuppressed",@"eventsObserved",@"suppressed",@"observerExceptions",@"phaseMask",@"receiverMask",
        @"touchCount",@"touchesTruncated",@"diagIncident",@"dispatchReturned",@"dispatchMs",@"bindingCurrentAfter",
        @"requestedEnabled",@"nativeResult",@"hostDispatch",@"interaction",@"foreground",@"sceneUpdate",
        @"hostPhaseKnown",@"hostGateClosed",@"observationOnly",@"launchToken",@"movesSuppressed",@"receiverAfterKnown",@"receiverAfterMask",
        @"touchGeometrySchema",@"touchGeometryAfter",@"windowClass",@"windowBounds",@"cardRectInWindow",@"canvasRectInWindow",@"hostRectInWindow",@"touches",
        @"phase",@"pointWindow",@"viewClass",@"viewCategory",@"viewChain",@"viewInHost",@"viewInCanvas",@"pointInCard",@"pointInCanvas",@"pointInHost",@"valid",@"xywh",@"xy"]];
    CHECK(PXIFakeDetails.count==PXIFakeEvents.count);
    for (NSDictionary *record in PXIFakeDetails) {
        CHECK([record[@"remoteReceiptKnown"] isEqual:@NO]);
        CHECK([record[@"appResponsivenessKnown"] isEqual:@NO]);
        for (NSString *key in record) {
            CHECK([allowed containsObject:key]);
            if ([key isEqual:@"touches"]) { CHECK([record[key] isKindOfClass:NSArray.class]); continue; }
            if ([key isEqual:@"windowClass"]) { CHECK([record[key] isKindOfClass:NSString.class]); continue; }
            if ([key isEqual:@"touchGeometryAfter"]) continue; // Nested per-touch dictionary is validated below.
            if ([key isEqual:@"windowBounds"] || [key isEqual:@"cardRectInWindow"] ||
                [key isEqual:@"canvasRectInWindow"] || [key isEqual:@"hostRectInWindow"]) { CHECK([record[key] isKindOfClass:NSDictionary.class]); continue; }
            CHECK([record[key] isKindOfClass:NSNumber.class]);
        }
        NSArray *touches=record[@"touches"];
        for (NSDictionary *touch in touches) {
            CHECK([touch[@"pointWindow"] isKindOfClass:NSDictionary.class]);
            CHECK([touch[@"viewClass"] isKindOfClass:NSString.class]);
            CHECK([touch[@"viewChain"] isKindOfClass:NSArray.class]);
            for (NSString *key in touch) CHECK([allowed containsObject:key]);
        }
    }
    CHECK(PXIFakeForbiddenReads==0);
}

// Check each new pair, not just the tail: two records from different windows
// must never satisfy one assertion. The expected end is the cumulative count.
static void PXIFakeExpectHostPair(NSUInteger end, uint64_t serial, NSString *bundle, UITouchPhase phase) {
    CHECK(end>=2);
    if (PXIFakeEvents.count!=end || PXIFakeDetails.count!=end) {
        fprintf(stderr,"pair serial=%llu expected=%lu events=%lu details=%lu\n",
                (unsigned long long)serial,(unsigned long)end,
                (unsigned long)PXIFakeEvents.count,(unsigned long)PXIFakeDetails.count);
    }
    CHECK(PXIFakeEvents.count==end); CHECK(PXIFakeDetails.count==end);
    CHECK([PXIFakeEvents[end-2] isEqual:@"input_host_arrived"]);
    CHECK([PXIFakeEvents[end-1] isEqual:@"input_host_dispatch"]);
    for (NSUInteger i=end-2; i<end; ++i) {
        NSDictionary *record=PXIFakeDetails[i];
        CHECK([record[@"openSerial"] isEqual:@(serial)]);
        CHECK([record[@"appHash"] isEqual:@(PXWMIdentifierHash(bundle.UTF8String))]);
        CHECK([record[@"inputSchema"] isEqual:@3]);
        CHECK([record[@"phaseMask"] isEqual:@(1u<<(unsigned)phase)]);
        CHECK([record[@"receiverMask"] isEqual:@2]);
        CHECK([record[@"touchCount"] isEqual:@1]);
        CHECK([record[@"touchGeometrySchema"] isEqual:@1]);
        CHECK([record[@"cardRectInWindow"][@"valid"] isEqual:@YES]);
        CHECK([record[@"canvasRectInWindow"][@"valid"] isEqual:@YES]);
        CHECK([record[@"hostRectInWindow"][@"valid"] isEqual:@YES]);
        NSDictionary *touch=record[@"touches"][0];
        CHECK([touch[@"pointInHost"] isEqual:@YES]);
        CHECK([touch[@"pointInCanvas"] isEqual:@YES]);
        CHECK([touch[@"pointInCard"] isEqual:@YES]);
        CHECK([touch[@"viewInHost"] isEqual:@YES]);
        CHECK([touch[@"viewCategory"] isEqual:@1]);
        CHECK([touch[@"viewClass"] isEqual:@"PXIFakeView"]);
        CHECK([touch[@"viewChain"] count]>=3);
        CHECK([touch[@"pointWindow"][@"xy"][0] isEqual:@100]);
    }
    CHECK(PXIFakeDetails[end-2][@"dispatchReturned"]==nil);
    NSDictionary *done=PXIFakeLastDispatch();
    CHECK([done[@"dispatchReturned"] isEqual:@YES]);
    CHECK([done[@"bindingCurrentAfter"] isEqual:@YES]);
    CHECK([done[@"receiverAfterKnown"] isEqual:@YES]);
    CHECK([done[@"receiverAfterMask"] isEqual:@2]);
}

static void PXIFakeCaseScope(void) {
    PXIFakeRig *wx=PXIFakeMake(@"com.tencent.xin");
    PXIFakeRig *qq=PXIFakeMake(@"com.tencent.mqq");
    PXIFakeRig *other=PXIFakeMake(@"com.crossutility.quantumult-x.beta");
    PXIFakeEvent *event=PXIFakeEventFor(wx,wx.host,UITouchPhaseBegan);
    CHECK(PXIFakeSend(wx.window,event)==nil); CHECK(PXIFakeDetails.count==0); CHECK(event.reads==0);
    PXIFakeBind(other,9); CHECK(PXIFakeJobs.count==1); CHECK(PXIFakeDetails.count==1);
    PXIFakeClearLogs();
    PXIFakeBind(wx,11); PXIFakeBind(qq,12); CHECK(PXIFakeJobs.count==3);
    CHECK(PXIFakeDetails.count==2); PXIFakeValidateLogs(); PXIFakeClearLogs();
    // The beta bundle now participates too. All three windows share this log.
    PXIFakeWrites=0;
    PXIFakeEvent *otherEvent=PXIFakeEventFor(other,other.host,UITouchPhaseBegan);
    CHECK(PXIFakeSend(other.window,otherEvent)==nil);
    PXIFakeExpectHostPair(2,9,other.bridge.bundleID,UITouchPhaseBegan);
    CHECK(otherEvent.reads>0);
    CHECK(PXIFakeSend(wx.window,event)==nil);
    PXIFakeExpectHostPair(4,11,wx.bridge.bundleID,UITouchPhaseBegan);
    CHECK([PXIFakeLastDispatch()[@"openSerial"] unsignedLongLongValue]==11);
    CHECK(PXIFakeSend(qq.window,PXIFakeEventFor(qq,qq.host,UITouchPhaseBegan))==nil);
    PXIFakeExpectHostPair(6,12,qq.bridge.bundleID,UITouchPhaseBegan);
    CHECK([PXIFakeLastDispatch()[@"openSerial"] unsignedLongLongValue]==12);
    CHECK(PXIFakeWrites==0); PXIFakeValidateLogs(); PXIFakeClearLogs();

    PXIFakeRig *qx=PXIFakeMake(@"com.crossutility.quantumult-x");
    PXIFakeWrites=0;
    PXIFakeBind(qx,13); PXIFakeBind(qx,13);
    CHECK(PXIFakeJobs.count==4); // One finite follow-up per new binding; same-generation rebind adds none.
    CHECK(([PXIFakeEvents isEqual:@[@"input_state"]]));
    CHECK([PXIFakeDetails.lastObject[@"currentBinding"] isEqual:@YES]);
    PXIFakeEvent *qxEvent=PXIFakeEventFor(qx,qx.host,UITouchPhaseBegan);
    PXIFakeStore.shared.snapshot=@{@"diagnostics":@NO};
    CHECK(PXIFakeSend(qx.window,qxEvent)==nil); CHECK(qxEvent.reads==0); CHECK(PXIFakeDetails.count==1);
    PXIFakeStore.shared.snapshot=@{@"diagnostics":@YES};
    CHECK(PXIFakeSend(qx.window,qxEvent)==nil);
    CHECK(([PXIFakeEvents isEqual:@[@"input_state",@"input_host_arrived",@"input_host_dispatch"]]));
    NSDictionary *note=PXIFakeLastDispatch();
    CHECK([note[@"openSerial"] isEqual:@13]); CHECK([note[@"dispatchReturned"] isEqual:@YES]);
    CHECK([note[@"phaseMask"] unsignedIntValue]==(1u<<UITouchPhaseBegan));
    CHECK([note[@"receiverMask"] unsignedIntValue]==2); CHECK([note[@"receiverAfterMask"] unsignedIntValue]==2);
    PXIFakeView *outside=[PXIFakeView new];outside.bounds=CGRectMake(0,0,40,40);[qx.window addSubview:outside];
    PXIFakeWrites=0;
    PXIFakeTouch *outsideTouch=PXIFakeTouchAt(qx,outside,UITouchPhaseBegan);
    outsideTouch.point=CGPointMake(100,100); // within the hosted geometry, but receiver is another sibling view
    PXIFakeEvent *outsideEvent=[PXIFakeEvent new];outsideEvent.type=UIEventTypeTouches;
    outsideEvent.allTouches=[NSSet setWithObject:outsideTouch];
    CHECK(PXIFakeSend(qx.window,outsideEvent)==nil);
    CHECK(PXIFakeEvents.count==5 && PXIFakeDetails.count==5);
    CHECK([PXIFakeEvents[3] isEqual:@"input_host_arrived"] && [PXIFakeEvents[4] isEqual:@"input_host_dispatch"]);
    CHECK([PXIFakeLastDispatch()[@"openSerial"] isEqual:@13]);
    note=PXIFakeLastDispatch();
    NSDictionary *outsideGeometry=[note[@"touches"] firstObject];
    CHECK([note[@"receiverMask"] unsignedIntValue]==16);
    CHECK([outsideGeometry[@"viewCategory"] unsignedIntValue]==4);
    CHECK([outsideGeometry[@"viewInHost"] isEqual:@NO]);
    CHECK([outsideGeometry[@"pointInCard"] isEqual:@YES]);
    CHECK([outsideGeometry[@"pointInCanvas"] isEqual:@YES]);
    CHECK([outsideGeometry[@"pointInHost"] isEqual:@YES]);
    CHECK([outsideGeometry[@"pointWindow"][@"xy"][0] isEqual:@100]);
    CHECK([note[@"receiverAfterMask"] unsignedIntValue]==16);
    CHECK(PXIFakeWrites==0); PXIFakeValidateLogs();
}

static void PXIFakeCaseForwardExceptions(void) {
    PXIFakeRig *r=PXIFakeMake(@"com.tencent.xin"); PXIFakeBind(r,21); PXIFakeClearLogs(); PXIFakeWrites=0;
    PXIFakeEvent *event=PXIFakeEventFor(r,r.host,UITouchPhaseBegan);
    CHECK(PXIFakeSend(r.window,event)==nil);
    CHECK([PXIFakeLastDispatch()[@"dispatchReturned"] isEqual:@YES]);
    PXIFakeOriginalException=[NSException exceptionWithName:@"OriginalFailure" reason:@"identity sentinel" userInfo:nil];
    CHECK(PXIFakeSend(r.window,event)==PXIFakeOriginalException);
    CHECK([PXIFakeLastDispatch()[@"dispatchReturned"] isEqual:@NO]);
    PXIFakeValidateLogs(); PXIFakeClearLogs(); PXIFakeOriginalException=nil;
    event.throwReads=YES;
    CHECK(PXIFakeSend(r.window,event)==nil); CHECK(PXIFakeDetails.count==0);
    PXInputContext *context=objc_getAssociatedObject(r.bridge,PXInputContextKey);
    CHECK(context.exceptions==1);
    event.throwReads=NO; PXIFakeTouch *touch=event.allTouches.anyObject; touch.throwReads=YES;
    CHECK(PXIFakeSend(r.window,event)==nil); CHECK(PXIFakeDetails.count==0); CHECK(context.exceptions==2);
    touch.throwReads=NO; r.host.throwReads=YES;
    PXIFakeOriginalException=[NSException exceptionWithName:@"OriginalAndObserverFailure" reason:nil userInfo:nil];
    CHECK(PXIFakeSend(r.window,event)==PXIFakeOriginalException); CHECK(context.exceptions==3);
    // Both slots were consumed by the first two sends. Advance the fake
    // clock so that both of the following sends really reach the failing store.
    r.host.throwReads=NO; PXIFakeNow+=60.0; PXIFakeStoreThrows=YES;
    CHECK(PXIFakeStoreThrowCount==0);
    CHECK(PXIFakeSend(r.window,event)==PXIFakeOriginalException); CHECK(PXIFakeDetails.count==0);
    CHECK(PXIFakeStoreThrowCount==1); CHECK(context.exceptions==4);
    PXIFakeOriginalException=nil; CHECK(PXIFakeSend(r.window,event)==nil);
    CHECK(PXIFakeStoreThrowCount==2); CHECK(context.exceptions==5);
    CHECK(PXIFakeEvents.count==0); CHECK(PXIFakeDetails.count==0);
    PXIFakeStoreThrows=NO; CHECK(PXIFakeWrites==0); PXIFakeValidateLogs();
}

static void PXIFakeCasePhasesPrivacy(void) {
    PXIFakeRig *r=PXIFakeMake(@"com.tencent.mqq"); PXIFakeBind(r,31); PXIFakeClearLogs(); PXIFakeWrites=0;
    CHECK(PXIFakeSend(r.window,PXIFakeEventFor(r,r.host,UITouchPhaseMoved))==nil);
    CHECK([PXIFakeLastDispatch()[@"phaseMask"] unsignedIntValue]==(1u<<UITouchPhaseMoved));
    CHECK([PXIFakeLastDispatch()[@"receiverMask"] unsignedIntValue]==2);
    CHECK(PXIFakeSend(r.window,PXIFakeEventFor(r,r.keyboard,UITouchPhaseCancelled))==nil);
    CHECK([PXIFakeLastDispatch()[@"phaseMask"] unsignedIntValue]==(1u<<UITouchPhaseCancelled));
    CHECK([PXIFakeLastDispatch()[@"receiverMask"] unsignedIntValue]==8);
    PXIFakeEvent *mixed=[PXIFakeEvent new]; mixed.type=UIEventTypeTouches;
    mixed.allTouches=[NSSet setWithArray:@[PXIFakeTouchAt(r,r.host,UITouchPhaseBegan),
        PXIFakeTouchAt(r,r.host,UITouchPhaseMoved),PXIFakeTouchAt(r,r.keyboard,UITouchPhaseCancelled),
        PXIFakeTouchAt(r,r.window,UITouchPhaseStationary)]];
    CHECK(PXIFakeSend(r.window,mixed)==nil);
    CHECK([PXIFakeLastDispatch()[@"phaseMask"] unsignedIntValue]==19);
    CHECK([PXIFakeLastDispatch()[@"receiverMask"] unsignedIntValue]==10);
    NSUInteger count=PXIFakeDetails.count;
    CHECK(PXIFakeSend(r.window,PXIFakeEventFor(r,r.host,UITouchPhaseStationary))==nil);
    PXIFakeEvent *motion=PXIFakeEventFor(r,r.host,UITouchPhaseMoved); motion.type=UIEventTypeMotion;
    CHECK(PXIFakeSend(r.window,motion)==nil); CHECK(PXIFakeDetails.count==count);
    PXIFakeRig *other=PXIFakeMake(@"other"); PXIFakeWrites=0;
    CHECK(PXIFakeSend(r.window,PXIFakeEventFor(other,other.host,UITouchPhaseBegan))==nil);
    CHECK(PXIFakeDetails.count==count);
    PXIFakeSend(r.window,PXIFakeEventFor(r,r.host,UITouchPhaseCancelled));
    PXIFakeNow+=60;
    NSMutableSet *touches=[NSMutableSet new];
    for (unsigned i=0;i<9;i++) [touches addObject:PXIFakeTouchAt(r,r.host,UITouchPhaseMoved)];
    mixed.allTouches=touches; CHECK(PXIFakeSend(r.window,mixed)==nil);
    CHECK([PXIFakeLastDispatch()[@"touchCount"] unsignedIntValue]==8);
    CHECK([PXIFakeLastDispatch()[@"touchesTruncated"] boolValue]);
    CHECK(PXIFakeWrites==0); PXIFakeValidateLogs();
}

static void PXIFakeCaseDisabled(void) {
    PXIFakeRig *r=PXIFakeMake(@"com.tencent.xin"); PXIFakeBind(r,41); PXIFakeValidateLogs(); PXIFakeClearLogs();
    PXIFakeStore.shared.snapshot=@{@"diagnostics":@NO};
    PXIFakeEvent *event=PXIFakeEventFor(r,r.host,UITouchPhaseBegan);
    NSUInteger bridgeReads=r.bridge.reads, windowReads=r.window.reads;
    CHECK(PXIFakeSend(r.window,event)==nil);
    CHECK(event.reads==0); CHECK(r.bridge.reads==bridgeReads); CHECK(r.window.reads==windowReads);
    PXWindowInputDiagnosticsObserve(r.bridge,5);
    PXIFakeDrain([PXIFakeJobs copy]); [PXIFakeJobs removeAllObjects];
    PXWindowInputDiagnosticsClose(r.bridge);
    PXIFakeBind(r,42); PXIFakeDrain([PXIFakeJobs copy]);
    CHECK(PXIFakeSend(r.window,event)==nil); CHECK(PXIFakeDetails.count==0);
    PXIFakeStore.shared.snapshot=@{@"diagnostics":@YES};
    CHECK(PXIFakeSend(r.window,event)==nil); CHECK(PXIFakeDetails.count==2);
    CHECK([PXIFakeLastDispatch()[@"openSerial"] unsignedLongLongValue]==42);
    PXIFakeValidateLogs();
}

static void PXIFakeCaseCloseGeneration(void) {
    PXIFakeRig *r=PXIFakeMake(@"com.tencent.xin"); PXIFakeBind(r,51);
    CHECK(([PXIFakeDelays isEqual:@[@1]]));
    CHECK(PXIFakeOriginalCalls==0); CHECK(PXIFakeNow==100);
    PXInputContext *closed __attribute__((objc_precise_lifetime))=objc_getAssociatedObject(r.bridge,PXInputContextKey);
    NSArray *closedJobs=[PXIFakeJobs copy]; [PXIFakeJobs removeAllObjects];
    PXWindowInputDiagnosticsClose(r.bridge); CHECK(!closed.registered);
    PXIFakeValidateLogs(); PXIFakeClearLogs();
    NSUInteger oldReads=r.window.reads, bridgeReads=r.bridge.reads;
    PXIFakeDrain(closedJobs); CHECK(r.window.reads==oldReads); CHECK(r.bridge.reads==bridgeReads);
    CHECK(PXIFakeDetails.count==0);
    CHECK(PXIFakeSend(r.window,PXIFakeEventFor(r,r.host,UITouchPhaseBegan))==nil); CHECK(PXIFakeDetails.count==0);
    // Keep superseded context alive so callbacks exercise generation gates,
    // rather than passing just because their weak reference became nil.
    PXIFakeBind(r,52); PXInputContext *superseded __attribute__((objc_precise_lifetime))=objc_getAssociatedObject(r.bridge,PXInputContextKey);
    NSArray *oldJobs=[PXIFakeJobs copy]; [PXIFakeJobs removeAllObjects];
    // The production callback captures its context weakly. Keep the entire
    // current rig alive until after the delayed assertions under ARC.
    PXIFakeRig *next __attribute__((objc_precise_lifetime))=PXIFakeMake(@"com.tencent.xin");
    next.bridge=r.bridge; next.bridge.canvas=next.canvas;
    next.bridge.hostView=next.host; next.bridge.keyboardOverlay=next.keyboard;
    PXIFakeBind(next,53); CHECK(!superseded.registered); CHECK(superseded.window==r.window);
    CHECK(PXIFakeJobs.count==1); PXIFakeValidateLogs(); PXIFakeClearLogs();
    NSUInteger nextReads=next.window.reads, canvasReads=next.canvas.reads;
    bridgeReads=next.bridge.reads; oldReads=r.window.reads;
    PXIFakeDrain(oldJobs); PXIFakeDrain(closedJobs);
    CHECK(next.window.reads==nextReads); CHECK(next.canvas.reads==canvasReads);
    CHECK(next.bridge.reads==bridgeReads); CHECK(r.window.reads==oldReads); CHECK(PXIFakeDetails.count==0);
    CHECK(PXIFakeSend(r.window,PXIFakeEventFor(r,r.host,UITouchPhaseMoved))==nil); CHECK(PXIFakeDetails.count==0);
    unsigned calls=PXIFakeOriginalCalls; PXIFakeWrites=0;
    PXIFakeDrain([PXIFakeJobs copy]); CHECK(PXIFakeDetails.count==0);
    CHECK(PXIFakeOriginalCalls==calls); CHECK(PXIFakeWrites==0); CHECK(PXIFakeNow==100);
    CHECK(PXIFakeSend(next.window,PXIFakeEventFor(next,next.host,UITouchPhaseEnded))==nil);
    PXIFakeExpectHostPair(2,53,next.bridge.bundleID,UITouchPhaseEnded);
    CHECK([PXIFakeLastDispatch()[@"phaseMask"] unsignedIntValue]==8);
    CHECK(PXIFakeWrites==0); PXIFakeValidateLogs(); PXIFakeClearLogs();

    // Independent transition: let the current callback become due, with one
    // observable change. A stale job may not consume the new generation's sample.
    [PXIFakeJobs removeAllObjects];
    PXIFakeBind(next,54);
    CHECK(PXIFakeJobs.count==1);
    CHECK(([PXIFakeEvents isEqual:@[@"input_superseded",@"input_state"]]));
    CHECK(PXIFakeDetails.count==2);
    CHECK([PXIFakeDetails[0][@"openSerial"] isEqual:@53]);
    CHECK([PXIFakeDetails[1][@"openSerial"] isEqual:@54]);
    CHECK([PXIFakeDetails[1][@"windowKey"] isEqual:@0]);
    PXIFakeValidateLogs(); PXIFakeClearLogs();
    next.window.keyWindow=YES; PXIFakeNow+=1.0;
    PXIFakeDrain(oldJobs); PXIFakeDrain(closedJobs);
    CHECK(PXIFakeDetails.count==0);
    PXIFakeDrain([PXIFakeJobs copy]);
    CHECK(([PXIFakeEvents isEqual:@[@"input_state"]]));
    CHECK(PXIFakeDetails.count==1);
    NSDictionary *follow=PXIFakeDetails[0];
    CHECK([follow[@"openSerial"] isEqual:@54]);
    CHECK([follow[@"stage"] isEqual:@2]);
    CHECK([follow[@"windowKey"] isEqual:@1]);
    CHECK([follow[@"currentBinding"] isEqual:@YES]);
    CHECK(PXIFakeOriginalCalls==calls+1); CHECK(PXIFakeWrites==0);
    PXIFakeValidateLogs();
}

static void PXIFakeCaseRateUnknownABI(void) {
    PXIFakeRig *r=PXIFakeMake(@"com.tencent.mqq"); PXIFakeBind(r,61);
    NSDictionary *state=PXIFakeDetails.lastObject;
    for (NSString *key in @[@"appPID",@"surface",@"suppressSelection",@"sceneAllowsSelection",@"sceneForeground",@"sceneBackgrounded"])
        CHECK([state[key] integerValue]==-1);
    CHECK([state[@"hostInteractive"] integerValue]==1); CHECK([state[@"windowHidden"] integerValue]==0);
    PXIFakeValidateLogs(); PXIFakeClearLogs();
    for (unsigned i=0;i<10;i++) CHECK(PXIFakeSend(r.window,PXIFakeEventFor(r,r.host,UITouchPhaseMoved))==nil);
    CHECK(PXIFakeDetails.count==2);
    PXInputContext *context=objc_getAssociatedObject(r.bridge,PXInputContextKey);
    CHECK(context.totalEvents==10); CHECK(context->rate.suppressed==0);
    CHECK([PXIFakeDetails.lastObject[@"movesSuppressed"] unsignedIntValue]==0);
    PXIFakeNow+=10;
    CHECK(PXIFakeSend(r.window,PXIFakeEventFor(r,r.keyboard,UITouchPhaseCancelled))==nil);
    NSDictionary *note=PXIFakeLastDispatch(); CHECK(PXIFakeDetails.count==4);
    CHECK([note[@"suppressed"] unsignedIntValue]==0); CHECK([note[@"movesSuppressed"] unsignedIntValue]==9); CHECK([note[@"eventsObserved"] unsignedIntValue]==11);
    CHECK([note[@"observationOnly"] isEqual:@YES]); CHECK([note[@"hostGateClosed"] isEqual:@NO]);
    CHECK(context->rate.suppressed==0);
    // This observed, closed host gate is not an app-thread/remote receipt proof.
    r.host.userInteractionEnabled=NO; PXIFakeWrites=0;
    CHECK(PXIFakeSend(r.window,PXIFakeEventFor(r,r.host,UITouchPhaseBegan))==nil);
    CHECK([PXIFakeLastDispatch()[@"hostGateClosed"] isEqual:@YES]); CHECK(PXIFakeWrites==0);
    PXIFakeValidateLogs(); PXIFakeClearLogs();
    PXInputOriginalSendEvent=NULL; PXInputOriginalInteraction=NULL;
    PXInputOriginalForeground=NULL; PXInputOriginalSceneUpdate=NULL;
    PXIFakeRejectABI=YES; CHECK(!PXWindowInputDiagnosticsInstall(PXIFakeBridge.class));
    CHECK(PXIFakeHookCalls==0); CHECK(PXInputOriginalSendEvent==NULL);
    CHECK(PXInputOriginalInteraction==NULL); CHECK(PXInputOriginalForeground==NULL); CHECK(PXInputOriginalSceneUpdate==NULL);
    PXIFakeValidateLogs(); PXIFakeClearLogs(); PXIFakeRejectABI=NO;
    CHECK(PXWindowInputDiagnosticsInstall(PXIFakeBridge.class)); CHECK(PXIFakeHookCalls==4);
    CHECK(PXWindowInputDiagnosticsInstall(PXIFakeBridge.class)); CHECK(PXIFakeHookCalls==4);
    PXIFakeValidateLogs();
}

int main(int argc,const char **argv) {
    @autoreleasepool {
        if (argc!=2) { fprintf(stderr,"one case required\n"); return 2; }
        PXIFakeJobs=[NSMutableArray new]; PXIFakeDelays=[NSMutableArray new];
        PXIFakeEvents=[NSMutableArray new]; PXIFakeDetails=[NSMutableArray new];
        PXIFakeStore.shared.snapshot=@{@"diagnostics":@YES};
        PXInputOriginalSendEvent=PXIFakeOriginal;
        CHECK(NSThread.isMainThread);
        if (!strcmp(argv[1],"scope")) PXIFakeCaseScope();
        else if (!strcmp(argv[1],"forward_exceptions")) { PXIFakeCaseForwardExceptions(); }
        else if (!strcmp(argv[1],"phases_privacy")) PXIFakeCasePhasesPrivacy();
        else if (!strcmp(argv[1],"disabled")) PXIFakeCaseDisabled();
        else if (!strcmp(argv[1],"close_generation")) PXIFakeCaseCloseGeneration();
        else if (!strcmp(argv[1],"rate_unknown_abi")) PXIFakeCaseRateUnknownABI();
        else { fprintf(stderr,"unknown case\n"); return 2; }
        printf("PASS %s checks=%u\n",argv[1],PXIFakeChecks); return 0;
    }
}
