// Runs in the EXISTING fake UI/vendor host, never on a live SpringBoard.
static BOOL PXLaunchCanvasCoversScreen(UIView *canvas) {
    return canvas.window && !canvas.hidden && ![canvas.window hidden];
}
static id PXLaunchObject(id b,NSString *k) { return PXWMObject(b,k); }
static id PXCloneSendId(id o, SEL s) { return ((id(*)(id,SEL))objc_msgSend)(o,s); }
// @PRODUCTION_SCAN@ is replaced with the actual production scanner by runner.
@PRODUCTION_SCAN@
int main(int argc,const char **argv) { @autoreleasepool {
    assert(argc==2);NSString *test=[NSString stringWithUTF8String:argv[1]];
    Later=[NSMutableArray array];Events=[NSMutableArray array];Keep=[NSMutableArray array];
    PXWMContexts=[NSHashTable weakObjectsHashTable];
    PXWindowMemoryStore.shared.snapshot=@{@"diagnostics":@YES};
    Panel=[PXPanelEntry new]; Panel.docks=[NSMutableArray array];
    BOOL dock=[test hasPrefix:@"dock"];
    Current=Make(dock,@"fixture.a"); UIWindow *w=Current.card.window;
    id scene=Current.bridge.scene;UIView *canvas=Current.canvas;
    BOOL scan=[test hasPrefix:@"scan"];
    if(scan) {
        NSHashTable *seen=[NSHashTable hashTableWithOptions:NSPointerFunctionsWeakMemory | NSPointerFunctionsObjectPointerPersonality];
        [seen addObject:Current.bridge]; id unique=nil;
        PXOldSplitCounts count=PXOldSplitScan(seen,Current.bundle,&unique);
        assert(count.own==1 && !count.unknown && !count.other && unique==Current.bridge);
        if([test isEqual:@"scanChangedOwner"]) { Current.bridge.bundleID=@"fixture.b";
            count=PXOldSplitScan(seen,Current.bundle,&unique);
            assert(!count.own && !count.unknown && count.other==1 && !unique);
            assert(PXOldSplitPlan(count,0,0,0)==PXOldSplitNoShell);
            assert(PXOldSplitReleased(count,0,0));
        } else if([test isEqual:@"scanUnknownOwner"]) { Current.bridge.bundleID=nil;
            count=PXOldSplitScan(seen,Current.bundle,&unique);assert(!count.own && count.unknown==1 && !unique);
            assert(PXOldSplitPlan(count,0,0,0)==PXOldSplitWait && !PXOldSplitReleased(count,0,1));
        } else if([test isEqual:@"scanClosed"]) { w.hidden=YES;
            count=PXOldSplitScan(seen,Current.bundle,&unique);assert(!count.own && !count.unknown && !unique);
        } else if([test isEqual:@"scanTwo"]) { PXWMContext *other=Make(YES,Current.bundle);[seen addObject:other.bridge];
            count=PXOldSplitScan(seen,Current.bundle,&unique);assert(count.own==2 && !unique);
            assert(PXOldSplitPlan(count,0,0,0)==PXOldSplitWait);
        } else if([test isEqual:@"scanThrow"]) { OldThrowGetter=YES;
            count=PXOldSplitScan(seen,Current.bundle,&unique);assert(count.unknown==1 && !unique);OldThrowGetter=NO;
        } else if([test isEqual:@"scanRejectedOtherOpen"]) {
            // Merely observing an attempted different App doesn't reassign ownership.
            [seen addObject:Current.bridge];count=PXOldSplitScan(seen,@"fixture.b",&unique);
            assert(count.other==1 && !count.own && !unique);assert([Current.bridge.bundleID isEqual:Current.bundle]);
        } else if([test isEqual:@"scanWeakRelease"]) {
            __weak id weak;
            @autoreleasepool { TestBridge *temp=[TestBridge new];weak=temp;[seen addObject:temp]; }
            // Cleared weak slots are not App windows. Test object lifetime,
            // live membership AND the same allObjects scan used by production.
            assert(!weak);
            NSArray *live = seen.allObjects;
            assert(live.count==1 && live.firstObject==Current.bridge);
            count=PXOldSplitScan(seen,Current.bundle,&unique);
            assert(count.own==1 && !count.unknown && !count.other && unique==Current.bridge);
        } else assert(0);
        assert(!HostCalls && !DockCalls && !Later.count);printf("PASS %s\n",argv[1]);return 0;
    }
    if([test isEqual:@"offMain"])TestMain=NO;
    if([test isEqual:@"wrongOwner"])Current.bridge.bundleID=@"fixture.other";
    if([test isEqual:@"pending"])objc_setAssociatedObject(Current.bridge,PXWMOpenTicketKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if([test isEqual:@"gesture"])Current.interacting=YES;
    if([test isEqual:@"saving"])Current.savePending=YES;
    if([test isEqual:@"missingScene"])Current.bridge.scene=nil;
    if([test isEqual:@"wrongCanvas"])Current.bridge.canvas=[UIView new];
    if([test isEqual:@"wrongCard"])Current.card=[UIView new];
    if([test isEqual:@"nativeDeclines"])NativeDeclines=YES;
    if([test isEqual:@"nativeThrows"])NativeThrows=YES;
    if([test isEqual:@"diagnosticsOff"])PXWindowMemoryStore.shared.snapshot=@{@"diagnostics":@NO};
    PXWMContext *other=nil;UIWindow *otherWindow=nil;
    if([test isEqual:@"otherApp"]) { other=Make(YES,@"fixture.other");otherWindow=other.card.window; }
    if([test isEqual:@"dockDuplicate"])MakeShell(YES,Current.bundle);
    if([test isEqual:@"dockExpandedConflict"])MakeShell(NO,Current.bundle);
    if([test isEqual:@"newWindow"]) {other=Make(NO,Current.bundle);otherWindow=other.card.window;}
    if([test hasPrefix:@"dockMutate"])OldMutation=[[test substringFromIndex:10] intValue];
    UIWindow *observed=nil;
    unsigned kind=PXWindowMemoryCloseOldSplit(Current.bundle,Current.bridge,^BOOL{
        if([test isEqual:@"guardChangesOwner"]) { Current.bridge.bundleID=@"fixture.other";return YES; }
        if([test isEqual:@"guardChangesScene"]) { Current.bridge.scene=[NSObject new];return YES; }
        return ![test isEqual:@"cancelledRequest"];
    },&observed);
    if([@[@"offMain",@"wrongOwner",@"pending",@"gesture",@"saving",@"missingScene",@"wrongCanvas",@"wrongCard",@"cancelledRequest",@"guardChangesOwner",@"guardChangesScene"] containsObject:test] || OldMutation) {
        assert(!kind && !observed && !HostCalls && !DockCalls && !w.hidden);
    } else if([test isEqual:@"nativeThrows"]) {assert(kind==3 && observed==w && HostCalls==1 && !DockCalls);
    } else if([@[@"nativeDeclines",@"newWindow",@"dockDuplicate",@"dockExpandedConflict"] containsObject:test]) {
        assert(kind==1 && observed==w && !w.hidden && w.rootViewController && HostCalls==1 && !DockCalls);
    } else {
        assert(kind==(dock?2u:1u) && observed==w && w.hidden && !w.rootViewController);
        if(other)AssertOpen(other,otherWindow);
    }
    assert(!Current->userQuitConsumed && !SourceCalls && !ConfirmCalls && !Later.count);
    // Read-back of an old witness cannot close a freshly opened same-App shell.
    if([test isEqual:@"closeThenReopen"]) {
        PXWMContext *fresh=Make(NO,Current.bundle);UIWindow *f=fresh.card.window;
        assert(observed==w);AssertOpen(fresh,f);assert(HostCalls==1 && !DockCalls);
    }
    (void)scene;(void)canvas;printf("PASS %s\n",argv[1]);return 0;
} }
