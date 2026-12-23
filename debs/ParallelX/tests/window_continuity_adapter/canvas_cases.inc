/* These cases use the extracted production Queue/Repair/Expansion/Verify
 * functions. Only UIKit/native drawing and dispatch time remain test doubles. */
static NSDictionary *ADLastDetail(NSString *name) {
 for(NSUInteger n=ADEvents.count;n>0;n--)
  if([ADEvents[n-1] isEqual:name]) return ADDetails[n-1];
 return nil;
}
static void ADCanvasSmall(ADFixture *f) {
 f.card.autofitsCanvas=NO;
 if(f.canvas.superview!=f.card) f.canvas.superview.frame=CGRectMake(0,0,56,121);
 f.canvas.frame=CGRectMake(0,0,56,121);
 ADFitHost(f.bridge);
}
static ADFixture *ADFilzaScene(void) {
 ADFixture *f=ADNew();UIScreen.mainScreen.bounds=CGRectMake(0,0,390,844);
 f.window.frame=UIScreen.mainScreen.bounds;
 UIView *carrier=[UIView new];carrier.frame=f.card.bounds;
 carrier.autoresizingMask=f.canvas.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
 [f.card addSubview:carrier];[carrier addSubview:f.canvas];
 f.card.frame=CGRectMake(71.7930438869,85.3897334172,307.0805687204,664.5538461538);
 carrier.frame=f.card.bounds;
 f.canvas.frame=CGRectMake(0,0,f.card.bounds.size.width,f.card.bounds.size.height);
 f.bridge.sourceSize=CGSizeMake(390,844);ADFitHost(f.bridge);
 f.bridge.bundleID=f.context.bundle=@"com.tigisoftware.Filza";
 PXWMArmContinuity(f.context,(PXWMGeometry){PXWMFromRect(f.card.frame),PXWMFromRect(f.window.bounds)},0,7,NO);
 f.context.keyKnown=YES;f.context.key=0;f.context.resolved=YES;
 return f;
}
static NSDictionary *ADMemoryRow(ADFixture *f) {
 PXWMGeometry g=f.context.continuityGeometry;
 return @{@"0":@[@(g.frame.x),@(g.frame.y),@(g.frame.width),@(g.frame.height),
                  @(g.reference.x),@(g.reference.y),@(g.reference.width),@(g.reference.height)]};
}
static void ADCanvasRepair(void) {
 ADFixture *f=ADFilzaScene();ADCanvasSmall(f);
 CGRect outer=f.card.frame;CGAffineTransform tr=f.host.transform;
 PXWMRect content,expected;double scale=0;
 CHECK(PXWMContentGeometry(f.context,&content,&expected,&scale));
 // This is the real incident: old local-content-only comparison passes.
 CHECK(PXWMRectNear(content,expected,1));CHECK(!PXWMCanvasMatchesCard(f.context));
 CHECK(content.width<57 && fabs(content.height-121)<1e-9);
 PXWMQueueContentSync(f.context);CHECK(ADJobs.count==1);ADDrain();
 CHECK(CGRectEqualToRect(f.card.frame,outer));CHECK(PXWMCanvasMatchesCard(f.context));
 CHECK(PXWMContentGeometry(f.context,&content,&expected,&scale));
 CHECK(content.width>306 && content.height>664);CHECK(!CGAffineTransformEqualToTransform(tr,f.host.transform));
 NSDictionary *done=ADLastDetail(@"content_layout_reconciled");
 CHECK([done[@"matches"] boolValue] && [done[@"canvasRepaired"] boolValue]);
 CHECK([done[@"canvasMatches"] boolValue] && ![done[@"diagIncident"] boolValue]);
 CHECK(!PXWindowMemoryStore.shared.positionSaves && !PXWindowMemoryStore.shared.geometrySaves);
 NSUInteger calls=ADLayoutCalls;PXWMQueueContentSync(f.context);CHECK(!ADJobs.count && ADLayoutCalls==calls);
}
static void ADCanvasSaveWait(void) {
 // No queue admission, no attempt charge, and no saved-size mutation while
 // pending, with and without the move anchor left over from finger-up.
 for(unsigned moving=0;moving<2;moving++) {
  ADFixture *f=ADFilzaScene();ADCanvasSmall(f);
  f.context.savePending=YES;f.context.continuityMove=(moving!=0);
  ADFrameWrites=ADLayoutRequests=ADLayoutPasses=0;
  PXWMQueueContentSync(f.context);
  CHECK(!ADJobs.count && !f.context.continuityScheduled && !f.context.continuitySyncAttempts);
  CHECK(!ADFrameWrites && !ADLayoutRequests && !ADLayoutPasses && !ADLayoutCalls);
  CHECK(!PXWindowMemoryStore.shared.geometrySaves && !PXWindowMemoryStore.shared.positionSaves);
  f.context.savePending=NO;f.context.continuityMove=NO;
  PXWMQueueContentSync(f.context);CHECK(ADJobs.count==1);ADDrain();
  CHECK(PXWMCanvasMatchesCard(f.context) && ADLayoutCalls==1);
 }
 // Layout of either layer can enter save-wait synchronously. Stop at the
 // first such boundary, do not touch the child or report successful repair.
 for(unsigned layer=0;layer<2;layer++) {
  ADFixture *f=ADFilzaScene();ADCanvasSmall(f);
  __weak PXWMContext *weak=f.context;
  UIView *v=layer ? f.canvas.superview : f.card;
  v.layoutCallback=^{ weak.savePending=YES; };
  ADFrameWrites=ADLayoutRequests=ADLayoutPasses=0;
  PXWMQueueContentSync(f.context);ADDrain();
  CHECK(f.context.savePending && !f.context.continuitySyncing && !f.context.continuityScheduled);
  CHECK(!ADLayoutCalls && !ADProbeCalls && !ADLastDetail(@"content_layout_reconciled"));
  CHECK(f.canvas.bounds.size.width==56 && ADFrameWrites==layer);
  CHECK(ADLayoutRequests==1+layer && ADLayoutPasses==1+layer);
  v.layoutCallback=nil;f.context.savePending=NO;
  PXWMQueueContentSync(f.context);ADDrain();CHECK(PXWMCanvasMatchesCard(f.context));
 }
 // Real move, release during animation, stale callback, then real SettleSave.
 ADFixture *f=ADFilzaScene();f.card.autofitsCanvas=NO;
 ADMove(f,UIGestureRecognizerStateBegan);CHECK(f.context.interacting && f.context.continuityMove);
 ADMismatch(f);ADMove(f,UIGestureRecognizerStateChanged);ADDrain();
 CHECK(ADLayoutCalls==1 && !PXWindowMemoryStore.shared.positionSaves);
 CGRect finalFrame=CGRectMake(36,90,f.card.bounds.size.width,f.card.bounds.size.height);
 f.card.frame=finalFrame;ADCanvasSmall(f);
 ADMove(f,UIGestureRecognizerStateChanged);CHECK(ADJobs.count==1);
 CALayer *preview=[CALayer new];preview.frame=CGRectOffset(finalFrame,10,0);
 f.card.layer.presentationLayer=preview;f.card.layer.animationKeys=@[@"position"];
 ADMove(f,UIGestureRecognizerStateEnded);
 CHECK(f.context.savePending && !f.context.interacting && f.context.continuityMove);
 CHECK(ADJobs.count==2 && f.context.pendingGesture!=nil);
 NSUInteger prior=f.context.continuityBudgetAttempts;
 ADFrameWrites=ADLayoutRequests=ADLayoutPasses=ADLayoutCalls=0;
 ADDrainOne();CHECK(ADJobs.count==1 && !f.context.continuityScheduled);
 CHECK(!ADFrameWrites && !ADLayoutRequests && !ADLayoutPasses && !ADLayoutCalls);
 CHECK(f.context.continuityBudgetAttempts==prior && !PXWindowMemoryStore.shared.positionSaves);
 PXWMQueueContentSync(f.context);CHECK(ADJobs.count==1 && !f.context.continuityScheduled);
 f.card.layer.presentationLayer=nil;f.card.layer.animationKeys=nil;ADDrainOne();
 CHECK(!f.context.savePending && !f.context.pendingGesture && !f.context.continuityMove);
 CHECK(PXWindowMemoryStore.shared.positionSaves==1 && !PXWindowMemoryStore.shared.geometrySaves);
 CHECK(PXWMRectNear(PXWindowMemoryStore.shared.lastSaved.frame,PXWMFromRect(finalFrame),.001));
 CHECK(ADJobs.count==1 && f.context.continuityScheduled);ADDrain();
 CHECK(PXWMCanvasMatchesCard(f.context) && ADLayoutCalls==1);
 CHECK(PXWMRectNear(PXWMFromRect(f.card.frame),PXWMFromRect(finalFrame),.001));
 CHECK(PXWindowMemoryStore.shared.positionSaves==1 && !PXWindowMemoryStore.shared.geometrySaves);
}
static void ADCanvasCancel(void) {
 ADCanvasSaveWait();
 for(unsigned reason=0;reason<12;reason++) {
  ADFixture *f=ADFilzaScene();ADCanvasSmall(f);PXWMQueueContentSync(f.context);CHECK(ADJobs.count==1);
  if(reason==0) f.context.generation++;
  if(reason==1) f.context->native.serial++;
  if(reason==2) {PXWMNativeClose(&f.context->native);objc_setAssociatedObject(f.bridge,PXWMContextKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);}
  if(reason==3) f.bridge.bundleID=@"other.app";
  if(reason==4) f.bridge.canvas=[UIView new];
  if(reason==5) { ADCard *other=[ADCard new];[f.window addSubview:other];f.context.card=other; }
  if(reason==6) f.card.transform=CGAffineTransformMakeScale(.18,.18);
  if(reason==7) f.context.interacting=YES;
  if(reason==8) {f.context.savePending=YES;f.context.continuityMove=NO;}
  if(reason==9) PXWindowMemoryStore.shared.snapshot=@{@"enabled":@NO,@"epoch":@7};
  if(reason==10) PXWindowMemoryStore.shared.snapshot=@{@"enabled":@YES,@"epoch":@8};
  if(reason==11) {UIWindow *other=[UIWindow new];other.frame=f.window.frame;other.screen=UIScreen.mainScreen;[other addSubview:f.card];f.window=other;}
  CGRect before=f.canvas.frame;ADFrameWrites=ADLayoutRequests=ADLayoutPasses=0;ADDrain();
  CHECK(CGRectEqualToRect(before,f.canvas.frame));CHECK(!ADFrameWrites && !ADLayoutCalls);
  CHECK(!ADLayoutRequests && !ADLayoutPasses);
 }
 // Reentrant native layout may close/reuse the surface during our first pass.
 for(unsigned reason=0;reason<3;reason++) {
  ADFixture *f=ADFilzaScene();ADCanvasSmall(f);__weak PXWMContext *weak=f.context;
  __weak ADBridge *bridge=f.bridge; ADCard *replacement=[ADCard new];
  f.card.layoutCallback=^{
   if(reason==0) weak.generation++;
   if(reason==1) bridge.canvas=[UIView new];
   if(reason==2) weak.card=replacement;
  };
  PXWMQueueContentSync(f.context);ADFrameWrites=0;ADDrain();
  CHECK(f.canvas.bounds.size.width==56 && !ADFrameWrites && !ADLayoutCalls);
  CHECK(!f.context.continuitySyncing);
 }
}
static void ADCanvasRefuses(void) {
 for(unsigned reason=0;reason<5;reason++) {
  ADFixture *f=ADFilzaScene();ADCanvasSmall(f);
  if(reason==0) {
   UIView *wrapper=[UIView new];wrapper.frame=f.card.bounds;[f.card addSubview:wrapper];[wrapper addSubview:f.canvas];
  }
  if(reason==1) f.canvas.transform=CGAffineTransformMakeScale(.9,.9);
  if(reason==2) f.canvas.bounds=CGRectMake(3,4,56,121);
  if(reason==3) f.canvas.frame=CGRectMake(5,7,56,121);
  if(reason==4) {
   ADStubbornCanvas *c=[ADStubbornCanvas new];c.bounds=CGRectMake(0,0,56,121);c.center=CGPointMake(28,60.5);
   [f.card addSubview:c];[c addSubview:f.host];f.canvas=c;f.context.canvas=c;f.bridge.canvas=c;ADFitHost(f.bridge);
  }
  CGRect before=f.canvas.frame;PXWMQueueContentSync(f.context);ADDrain();
  NSDictionary *r=ADLastDetail(@"content_layout_reconciled");CHECK(r!=nil);
  CHECK(![r[@"matches"] boolValue] && [r[@"diagIncident"] boolValue]);
  CHECK(CGRectEqualToRect(before,f.canvas.frame));
  PXWMVerifyRestore(f.context,PXWMFromRect(f.card.frame),0,7);ADDrain();
  CHECK(ADLastDetail(@"restore_postlayout_geometry_verified")==nil);
  CHECK(ADLastDetail(@"restore_postlayout_geometry_changed")!=nil);
 }
}
static void ADRealExpansionWithFrame(ADFixture *f, CGRect nativeFrame) {
 f.card.autofitsCanvas=NO;
 f.card.transform=CGAffineTransformMakeScale(56.0/312,56.0/312);
 NSArray *scope=PXWMBeginExpansion(f.context.bundle,f.window,NO);
 CHECK(scope.count==1 && ((PXWMExpansion *)scope.firstObject).context==f.context);
 PXWMExpansionScope=scope;
 // Native temporarily prepares a card, then makes its transform normal and
 // calls the original setFrame path; the callback is not a guessed Swift call.
 f.card.transform=CGAffineTransformIdentity;
 PXWMCardSetFrame(f.card,@selector(setFrame:),nativeFrame);
 CHECK(((PXWMExpansion *)scope.firstObject).applied);
 PXWMExpansionScope=nil;PXWMEndExpansion(scope);
 CHECK(PXWMRectNear(PXWMFromRect(f.card.frame),f.context.continuityGeometry.frame,1));
 CHECK(ADJobs.count>=2);ADDrain();
 CHECK(PXWMCanvasMatchesCard(f.context));
 CHECK([ADLastDetail(@"restore_postlayout_geometry_verified")[@"matches"] boolValue]);
}
static void ADRealExpansion(ADFixture *f) {
 ADRealExpansionWithFrame(f,CGRectMake(66,84.4,312,675.2));
}
static void ADCanvasExpansion(void) {
 ADFixture *f=ADFilzaScene();ADCanvasSmall(f);
 PXWindowMemoryStore.shared.snapshot=@{@"enabled":@YES,@"diagnostics":@YES,@"epoch":@7,
  @"apps":@{f.context.bundle:ADMemoryRow(f)}};
 ADRealExpansion(f);
 CHECK(fabs(f.card.frame.size.width-307.0805687204)<.001);
 CHECK(fabs(f.canvas.bounds.size.height-664.5538461538)<.001);
 // Repark before the queued repair: real prepare-for-park must cancel it.
 ADCanvasSmall(f);PXWMQueueContentSync(f.context);CHECK(ADJobs.count==1);
 PXWMPrepareForNativePark(f.window);CHECK(!f.context.continuityActive);
 CGRect before=f.canvas.frame;ADFrameWrites=0;NSUInteger layouts=ADLayoutCalls;ADDrain();
 CHECK(CGRectEqualToRect(before,f.canvas.frame));CHECK(!ADFrameWrites && ADLayoutCalls==layouts);
 CHECK([ADEvents containsObject:@"native_park_no_size_save"]);
 CHECK(!PXWindowMemoryStore.shared.positionSaves && !PXWindowMemoryStore.shared.geometrySaves);
}
static void ADCanvasTwoWindows(void) {
 ADFixture *a=ADFilzaScene(); a.context.bundle=a.bridge.bundleID=@"one.app";
 ADFixture *b=ADFilzaScene(); b.context.bundle=b.bridge.bundleID=@"two.app";
 [PXWMContexts addObject:a.context];
 b.card.frame=CGRectMake(40,60,160,320);b.canvas.superview.frame=b.card.bounds;
 b.canvas.frame=CGRectMake(0,0,160,320);ADFitHost(b.bridge);
 PXWMArmContinuity(b.context,(PXWMGeometry){PXWMFromRect(b.card.frame),PXWMFromRect(b.window.bounds)},0,7,NO);
 PXWindowMemoryStore.shared.snapshot=@{@"enabled":@YES,@"diagnostics":@YES,@"epoch":@7,
  @"apps":@{a.context.bundle:ADMemoryRow(a),b.context.bundle:ADMemoryRow(b)}};
 ADCanvasSmall(a);ADCanvasSmall(b);
 CGRect bBefore=b.canvas.frame;ADRealExpansion(a);CHECK(CGRectEqualToRect(b.canvas.frame,bBefore));
 CHECK(fabs(a.canvas.bounds.size.width-307.0805687204)<.001);CGRect aBefore=a.canvas.frame;
 // A waits for a save while B repairs. B's original aspect fits by height,
 // not width; the 160x320 memory must not stretch a 312x675.2 native frame.
 ADCanvasSmall(a);PXWMQueueContentSync(a.context);CHECK(ADJobs.count==1);
 a.context.savePending=YES;ADRealExpansion(b);
 CHECK(a.canvas.bounds.size.width==56 && !a.context.continuityScheduled);
 CHECK(!a.context.continuitySyncing && a.context.savePending);
 CHECK(fabs(b.canvas.bounds.size.width-312.0*320/675.2)<.001);
 CHECK(fabs(b.canvas.bounds.size.height-320)<.001 && fabs(CGRectGetMidX(b.card.frame)-120)<.001);
 CGRect bFit=b.canvas.frame;a.context.savePending=NO;
 PXWMQueueContentSync(a.context);ADDrain();
 CHECK(CGRectEqualToRect(a.canvas.frame,aBefore) && CGRectEqualToRect(b.canvas.frame,bFit));
 // The original exact 160-point target still applies at a matching aspect.
 ADCanvasSmall(b);ADRealExpansionWithFrame(b,CGRectMake(66,84.4,312,624));
 CHECK(CGRectEqualToRect(a.canvas.frame,aBefore));
 CHECK(fabs(b.canvas.bounds.size.width-160)<.001);
 CHECK(fabs(b.canvas.bounds.size.height-320)<.001);
 CHECK(!PXWindowMemoryStore.shared.positionSaves && !PXWindowMemoryStore.shared.geometrySaves);
 // The previous sequence has used A's two attempts for one geometry. Use a
 // fresh same-bundle window, not an artificial reset of its retry counters.
 a=ADFilzaScene();a.context.bundle=a.bridge.bundleID=b.context.bundle;
 [PXWMContexts addObject:b.context];
 ADCanvasSmall(a);PXWMQueueContentSync(a.context);CHECK(ADJobs.count==1);
 UIView *old=a.canvas;
 [a.card addSubview:b.canvas];a.canvas=b.canvas;a.context.canvas=b.canvas;a.bridge.canvas=b.canvas;
 ADLayoutCalls=ADFrameWrites=0;ADDrain();CHECK(!ADFrameWrites);CHECK(!ADLayoutCalls);
 CHECK(old.bounds.size.width==56);
}
static void ADCanvasVerifier(void) {
 ADFixture *f=ADFilzaScene();ADCanvasSmall(f);
 // The content is locally fitted at 56x121. Verification must reject this.
 PXWMVerifyRestore(f.context,PXWMFromRect(f.card.frame),0,7);ADDrain();
 CHECK(ADLastDetail(@"restore_postlayout_geometry_verified")==nil);
 NSDictionary *failed=ADLastDetail(@"restore_postlayout_geometry_changed");
 CHECK([failed[@"outerMatches"] boolValue] && ![failed[@"canvasMatches"] boolValue]);
 CHECK([failed[@"diagIncident"] boolValue]);
 PXWMQueueContentSync(f.context);ADDrain();
 PXWMVerifyRestore(f.context,PXWMFromRect(f.card.frame),0,7);ADDrain();
 CHECK([ADLastDetail(@"restore_postlayout_geometry_verified")[@"matches"] boolValue]);
 // Still-bad content with a correct canvas cannot pass either.
 ADMismatch(f);[ADEvents removeAllObjects];[ADDetails removeAllObjects];
 PXWMVerifyRestore(f.context,PXWMFromRect(f.card.frame),0,7);ADDrain();
 CHECK(ADLastDetail(@"restore_postlayout_geometry_verified")==nil);
 CHECK(ADLastDetail(@"restore_postlayout_geometry_changed")!=nil);
 // Invalidating the serial before the delayed verifier yields no stale pass.
 [ADEvents removeAllObjects];[ADDetails removeAllObjects];
 PXWMVerifyRestore(f.context,PXWMFromRect(f.card.frame),0,7);f.context->native.serial++;ADDrain();
 CHECK(!ADEvents.count);
}


/* A keyboard-visible card is classified as parked only during an explicit
 * dock-tap scope, and the stale canvas must match its native dock ratio. */
static void ADKeyboardParkedFixture(ADFixture *f) {
 ADCanvasSmall(f); f.card.transform=CGAffineTransformMakeScale(56.0/312,56.0/312);
 f.bridge.isHostedKeyboardVisible=YES;
 PXWindowMemoryStore.shared.snapshot=@{@"enabled":@YES,@"diagnostics":@YES,@"epoch":@7,
  @"apps":@{f.context.bundle:ADMemoryRow(f)}};
}
static void ADCanvasKeyboardRestore(void) {
 ADFixture *f=ADFilzaScene();ADKeyboardParkedFixture(f);
 CHECK(PXWMBeginExpansion(f.context.bundle,f.window,NO).count==0);
 NSArray *scope=PXWMBeginExpansion(f.context.bundle,f.window,YES);
 CHECK(scope.count==1 && ((PXWMExpansion *)scope.firstObject).keyboardWasVisible);
 PXWMExpansionScope=scope;f.card.transform=CGAffineTransformIdentity;
 PXWMCardSetFrame(f.card,@selector(setFrame:),CGRectMake(66,84.4,312,675.2));
 CHECK(((PXWMExpansion *)scope.firstObject).applied);
 PXWMExpansionScope=nil;PXWMEndExpansion(scope);ADDrain();
 CHECK(f.bridge.isHostedKeyboardVisible && PXWMCanvasMatchesCard(f.context));
 PXWMRect shown,expected;double scale=0;CHECK(PXWMContentGeometry(f.context,&shown,&expected,&scale));
 CHECK(shown.width>306 && shown.height>664);CHECK(!PXWMKeyboardExpansionAuthorized(f.context));
 CHECK(!PXWindowMemoryStore.shared.positionSaves && !PXWindowMemoryStore.shared.geometrySaves);
}
static void ADCanvasKeyboardRevoked(void) {
 ADFixture *f=ADFilzaScene();ADKeyboardParkedFixture(f);
 NSArray *scope=PXWMBeginExpansion(f.context.bundle,f.window,YES);CHECK(scope.count==1);
 PXWMExpansionScope=scope;f.card.transform=CGAffineTransformIdentity;
 PXWMCardSetFrame(f.card,@selector(setFrame:),CGRectMake(66,84.4,312,675.2));
 PXWMExpansionScope=nil;PXWMEndExpansion(scope);CHECK(PXWMKeyboardExpansionAuthorized(f.context));
 ADMove(f,UIGestureRecognizerStateBegan);CHECK(!PXWMKeyboardExpansionAuthorized(f.context));
 ADMove(f,UIGestureRecognizerStateCancelled);
 CHECK(!PXWindowMemoryStore.shared.positionSaves && !PXWindowMemoryStore.shared.geometrySaves);
}
