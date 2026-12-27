static ADFixture *ADVisibleFixture(void) {
 ADFixture *f=ADNew();
 ADVisibleScene *scene=[ADVisibleScene new];scene.foreground=YES;f.bridge.scene=scene;
 ADVisibleHandle *handle=[ADVisibleHandle new];handle.scene=scene;
 SBSceneManager *manager=[SBMainDisplaySceneManager new];manager.handle=handle;manager.member=nil;
 SBMainWorkspace.sharedInstance.sceneManager=manager;
 // A half-size window card with an attached hosted surface on a full-size scene.
 f.window.frame=CGRectMake(0,0,400,800);f.window.screen=UIScreen.mainScreen;
 f.card.transform=CGAffineTransformIdentity;f.card.frame=CGRectMake(100,100,200,400);
 f.canvas.frame=CGRectMake(0,0,200,400);f.host.frame=CGRectMake(0,0,200,400);
 f.bridge.hasHostedSurface=YES;
 return f;
}
static SBSceneManager *ADVisibleManager(void) { return SBMainWorkspace.sharedInstance.sceneManager; }
static void ADSceneReveal(void) {
 ADFixture *f=ADVisibleFixture();f.context.visibilityAwaitingOpen=YES;
 PXWMVisibilityReconcile(f.context);CHECK(ADVisibleManager().adds==0);
 f.host.hidden=YES;PXWMVisibilityAfterReveal(f.context,YES);ADDrainOne();
 CHECK(!f.context.visibilityAwaitingOpen && !ADVisibleManager().adds && ADJobs.count==4);
 f.host.hidden=NO;ADDrainOne();CHECK(ADVisibleManager().adds==1);
 PXWMVisibilityReconcileWindow(f.window);ADDrain();
 CHECK(ADVisibleManager().adds==1);CHECK(f.context.visibilityOwned);
 CHECK(ADVisibleManager().member==ADVisibleManager().handle);
 CHECK(ADChecks>=4);
}
static void ADSceneLost(void) {
 ADFixture *f=ADVisibleFixture();PXWMVisibilityReconcile(f.context);
 SBSceneManager *m=ADVisibleManager();CHECK(m.adds==1&&f.context.visibilityOwned);
 m.member=nil;PXWMVisibilityReconcile(f.context);
 CHECK(m.adds==2&&f.context.visibilityOwned&&m.member==m.handle);
 CHECK(m.reads>=4);
}
static void ADSceneFailure(void) {
 ADFixture *f=ADVisibleFixture();PXWMVisibilityAfterReveal(f.context,NO);ADDrain();
 CHECK(f.context.visibilityCancelled);CHECK(ADVisibleManager().adds==0);
 CHECK(ADJobs.count==0);
}
static void ADSceneOwner(void) {
 ADFixture *f=ADVisibleFixture();SBSceneManager *m=ADVisibleManager();
 m.member=m.handle;PXWMVisibilityReconcile(f.context);
 CHECK(!f.context.visibilityOwned);CHECK(m.adds==0&&m.removes==0);
 f.bridge.fullscreenHandoff=YES;PXWMVisibilityReconcile(f.context);
 CHECK(m.member==m.handle&&m.removes==0);
}
static void ADSceneParkStable(void) {
 ADFixture *f=ADVisibleFixture();SBSceneManager *m=ADVisibleManager();
 f.context.visibilityParkPending=YES;f.context.visibilityParkSettled=NO;
 PXWMVisibilityReconcile(f.context);
 PXWMVisibilityAfterParkWindow(f.window);
 CHECK(m.adds==0);CHECK(!f.context.visibilityOwned);
 CHECK([ADDetails.lastObject[@"visibilityGate"] unsignedIntValue]==PXWMVisibilityGateParkTransition);
 // The app layer is still full-size; only the native card transform produces
 // the 56x121pt visible tile inside a full-screen window.
 f.card.transform=CGAffineTransformMakeScale(.18,.18);
 PXWMVisibilityAfterPark(f.context);ADDrain();
 CHECK(f.context.visibilityParkSettled);CHECK(f.context.visibilityOwned);
 CHECK(m.adds==1&&m.member==m.handle);
 CHECK([ADDetails.lastObject[@"visibilityGate"] unsignedIntValue]==PXWMVisibilityGateRegistered);
}
static void ADSceneParkRestore(void) {
 ADFixture *f=ADVisibleFixture();PXWMVisibilityReconcile(f.context);
 SBSceneManager *m=ADVisibleManager();CHECK(m.adds==1&&f.context.visibilityOwned);
 PXWMPrepareForNativePark(f.window);CHECK(f.context.visibilityParkPending&&!f.context.visibilityParkSettled);
 f.card.transform=CGAffineTransformMakeScale(.18,.18);
 PXWMVisibilityAfterPark(f.context);ADDrain();
 CHECK(f.context.visibilityParkSettled);CHECK(m.member==m.handle&&f.context.visibilityOwned);
 CHECK(m.adds==2&&m.removes==1);
 PXWindowMemoryStore.shared.snapshot=@{@"enabled":@NO,@"epoch":@7,@"diagnostics":@YES};
 NSArray *scope=PXWMBeginExpansion(nil,f.window,NO);
 CHECK(scope.count==1);CHECK(((PXWMExpansion *)scope[0]).visibilityOnly);
 CGRect proposed=f.card.frame,ignored=CGRectZero;PXWMExpansionScope=scope;
 CHECK(!PXWMExpansionTarget(f.context,proposed,&ignored));PXWMExpansionScope=nil;
 f.card.transform=CGAffineTransformIdentity;f.card.frame=CGRectMake(0,0,400,800);
 f.canvas.frame=CGRectMake(0,0,400,800);f.host.frame=CGRectMake(0,0,400,800);
 PXWMEndExpansion(scope);ADDrain();
 CHECK(!f.context.visibilityParkPending&&!f.context.visibilityParkSettled);
 CHECK(m.adds==2&&m.member==nil&&m.removes==2);
 CHECK(PXWindowMemoryStore.shared.geometrySaves==0&&PXWindowMemoryStore.shared.positionSaves==0);
}
static void ADSceneSurfaceGuards(void) {
 ADFixture *f=ADVisibleFixture();SBSceneManager *m=ADVisibleManager();
 f.bridge.fullscreenHandoff=YES;PXWMVisibilityReconcile(f.context);CHECK(m.adds==0);
 f.bridge.fullscreenHandoff=NO;f.context.visibilityAwaitingOpen=NO;PXWMVisibilityReconcile(f.context);
 CHECK(m.adds==1);
 f.bridge.scene=[ADVisibleScene new];((ADVisibleScene *)f.bridge.scene).foreground=NO;
 PXWMVisibilityReconcile(f.context);ADDrain();CHECK(m.member==nil);
 CHECK(!f.context.visibilityOwned&&m.removes==1);
}
static void ADSceneControlLevel(void) {
 ADFixture *f=ADVisibleFixture();ADPanelOwner *owner=[ADPanelOwner new];
 UIWindow *handle=[UIWindow new];handle.screen=UIScreen.mainScreen;handle.windowLevel=2;
 owner.handleWindow=handle;PXUQPanelOwner=owner;
 f.window.windowLevel=8;f.card.transform=CGAffineTransformMakeScale(.18,.18);
 f.context.visibilityParkPending=YES;f.context.visibilityParkSettled=YES;
 BOOL appInteraction=f.window.userInteractionEnabled,canvasInteraction=f.canvas.userInteractionEnabled;
 PXWMRefreshDockControlLevel();CHECK(handle.windowLevel==9);
 f.window.windowLevel=14;PXWMRefreshDockControlLevel();CHECK(handle.windowLevel==15);
 CHECK(f.window.userInteractionEnabled==appInteraction);
 CHECK(f.canvas.userInteractionEnabled==canvasInteraction);
 f.window.windowLevel=UIWindowLevelAlert;PXWMRefreshDockControlLevel();CHECK(handle.windowLevel==15);
 f.context.visibilityParkPending=NO;f.context.visibilityParkSettled=NO;f.card.transform=CGAffineTransformIdentity;
 PXWMRefreshDockControlLevel();CHECK(handle.windowLevel==2);
 CHECK(PXWindowMemoryStore.shared.geometrySaves==0);
}
static void ADSceneManagerResolution(void) {
    ADExistingWorkspace=nil;ADCreatingWorkspace=nil;
    ADFixture *f=ADVisibleFixture();
    SBSceneManager *base=[SBSceneManager new];base.handle=ADVisibleManager().handle;base.member=nil;
    ADVisibleScene *scene=(ADVisibleScene *)f.bridge.scene;
    SBMainWorkspace *existing=[SBMainWorkspace new];existing.sceneManager=nil;
    SBMainWorkspace *created=[SBMainWorkspace new];created.sceneManager=base;
    ADExistingWorkspace=existing;ADCreatingWorkspace=created;
    PXWMVisibilityReconcile(f.context);
    CHECK(base.adds==1&&base.member==base.handle&&f.context.visibilityOwned);
    CHECK(f.context.visibilityManagerFailure==0);
    ADExistingWorkspace=nil;ADCreatingWorkspace=nil;
    f.context.visibilityOwned=NO;f.context.visibilityHandle=nil;f.context.visibilityScene=nil;
    SBMainWorkspace *wrongWorkspace=[SBMainWorkspace new];wrongWorkspace.sceneManager=[NSObject new];
    ADExistingWorkspace=wrongWorkspace;
    PXWMVisibilityReconcile(f.context);
    CHECK(!f.context.visibilityOwned&&f.context.visibilityManagerFailure==7);
    CHECK([ADDetails.lastObject[@"visibilityGate"] unsignedIntValue]==PXWMVisibilityGateManagerMissing);
    CHECK([ADDetails.lastObject[@"managerFailure"] unsignedIntValue]==7);
    (void)scene;
    ADExistingWorkspace=nil;
}
