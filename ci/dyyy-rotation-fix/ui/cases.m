// All calls below are sent to extracted production methods, never a parallel model.
static void Smoke(void){
 Reset();UIWindow *w=MakeWindow(390,844);UIView *p=MakeView(w.bounds,w,w);UIView *t=MakeView(CGRectMake(0,47,390,600),p,w);
 [DYYYFullscreenCoordinator layoutFeedTable:t bottomBarHeight:83];
 CHECK(t->_writes==0,"table callback does not write");CHECK(Pending()==1,"table queues exactly one block");
 Drain();CHECK(t->_writes==1,"queued table writes once");CHECK(fabs(t.frame.size.height-797)<.01,"portrait fullscreen height");
 CHECK(![DYYYFullscreenCoordinator state:t].feedPending,"pending cleared");
}
static void Stress26(void),OverlayCases(void),EdgeCases(void),HomeCases(void),FeedAsync(void),FeedSnapshot(void),YieldCases(void),PortraitCases(void),TransitionCases(void),LiveMapping(void),LiveRejects(void),EndWithoutTable(void),LiveQueuedGuards(void),FieldCases(void);
static void Preview27(void);
int main(void){Smoke();FeedAsync();FeedSnapshot();YieldCases();PortraitCases();TransitionCases();LiveMapping();LiveRejects();EndWithoutTable();LiveQueuedGuards();FieldCases();HomeCases();EdgeCases();OverlayCases();Stress26();Preview27();printf("checks=%lu failures=%lu\n",checks,failures);return failures?1:0;}

// Feed table scheduling / snapshot / native-yield cases.
typedef struct {UIWindow *w;UIView *root,*table;UIViewController *owner;} Feed;
static Feed NewFeed(void){Reset();Feed f;f.w=MakeWindow(390,844);f.root=MakeView(f.w.bounds,f.w,f.w);f.table=[UITableView new];f.table->_frame=CGRectMake(0,47,390,600);f.table->_bounds=CGRectMake(0,0,390,600);f.table.window=f.w;f.table.superview=f.root;f.table.transform=CGAffineTransformIdentity;f.owner=MakeController(f.root);return f;}
static void FeedAsync(void){
 Feed f=NewFeed();gFS=NO;
 [DYYYFullscreenCoordinator layoutFeedTable:f.table bottomBarHeight:70];
 CHECK(f.table->_writes==0,"feed: before queue zero writes");CHECK(Pending()==1,"feed: one pending block");
 [DYYYFullscreenCoordinator layoutFeedTable:f.table bottomBarHeight:83];
 CHECK(Pending()==1,"feed: duplicate layouts coalesce");Drain();
 CHECK(f.table->_writes==1,"feed: exactly one write after queue");CHECK(fabs(f.table.frame.size.height-714)<.01,"feed: latest bottom inset wins");
 CHECK(![DYYYFullscreenCoordinator state:f.table].feedPending&&!Pending(),"feed: drained pending guard");
 [DYYYFullscreenCoordinator layoutFeedTable:f.table bottomBarHeight:83];Drain();
 CHECK(f.table->_writes==1,"feed: equal target no extra frame write");
 f=NewFeed();f.table->_reenter=YES;
 [DYYYFullscreenCoordinator layoutFeedTable:f.table bottomBarHeight:83];Drain();
 CHECK(f.table->_writes==1&&!Pending(),"feed: setter reentry cannot enqueue or recurse");
 CHECK(![DYYYFullscreenCoordinator state:f.table].applying,"feed: applying released after reentry");
 f=NewFeed();f.table->_throwWrite=YES;
 [DYYYFullscreenCoordinator layoutFeedTable:f.table bottomBarHeight:83];BOOL caught=NO;
 @try{RunNext();}@catch(id e){caught=YES;}
 DYYYFullscreenPlayerState *s=[DYYYFullscreenCoordinator state:f.table];
 CHECK(!caught,"feed: rejected frame exception does not escape async layout");CHECK(!s.applying&&!s.feedPending&&!s.hasFeedAttempt,"feed: exception clears guards and retry snapshot");
 [DYYYFullscreenCoordinator layoutFeedTable:f.table bottomBarHeight:83];Drain();
 CHECK(f.table->_writes==2&&fabs(f.table.frame.size.height-797)<.01,"feed: recovers after exception");
}
static void FeedSnapshot(void){
 for(NSUInteger mode=0;mode<9;mode++){
  Feed f=NewFeed();[DYYYFullscreenCoordinator layoutFeedTable:f.table bottomBarHeight:83];
  switch(mode){
   case 0:f.table.superview=MakeView(f.root.bounds,f.w,f.w);break;
   case 1:f.table.window=MakeWindow(390,844);break;
   case 2:f.root.bounds=CGRectMake(0,0,390,843);break;
   case 3:f.w.bounds=CGRectMake(0,0,390,843);break;
   case 4:f.w.safeAreaInsets=(UIEdgeInsets){47,0,20,0};break;
   case 5:f.table->_frame.origin.y=48;break;
   case 6:f.table.superview=nil;break;
   case 7:f.table.window=nil;break;
   case 8:gAnimation=.3;break;
  }
  Drain();CHECK(f.table->_writes==0,"feed: changed snapshot rejects queued write");
  DYYYFullscreenPlayerState *s=objc_getAssociatedObject(f.table,@selector(state:));
  CHECK(!s.feedPending&&!s.applying,"feed: rejected snapshot clears guard");
 }
 Feed f=NewFeed();[DYYYFullscreenCoordinator layoutFeedTable:f.table bottomBarHeight:83];
 UIView *replacement=MakeView(f.table.frame,f.root,f.w);Drain();
 CHECK(f.table->_writes==1&&replacement->_writes==0,"feed: weak receiver identity never redirected to lookalike");
}
static void YieldCases(void){
 Feed f=NewFeed();gAnimation=.2;
 CHECK([DYYYFullscreenCoordinator shouldYieldNativeGeometryForView:f.table controller:nil],"yield: animation in progress");
 [DYYYFullscreenCoordinator layoutFeedTable:f.table bottomBarHeight:83];CHECK(!Pending(),"yield: animation skips scheduling");
 f=NewFeed();Transition *tr=[Transition new];tr.targetTransform=CGAffineTransformIdentity;f.owner.transitionCoordinator=tr;
 CHECK([DYYYFullscreenCoordinator shouldYieldNativeGeometryForView:f.table controller:nil],"yield: identity transition still yields");
 [DYYYFullscreenCoordinator layoutFeedTable:f.table bottomBarHeight:83];CHECK(!Pending(),"yield: identity transition no queue");
 tr.targetTransform=(CGAffineTransform){0,1,-1,0,0,0};
 CHECK([DYYYFullscreenCoordinator shouldYieldNativeGeometryForView:f.table controller:nil],"yield: rotated transition yields");
 f.owner.transitionCoordinator=nil;UIViewController *parent=MakeController(MakeView(f.w.bounds,f.w,f.w));f.owner.parentViewController=parent;parent.transitionCoordinator=tr;
 CHECK([DYYYFullscreenCoordinator shouldYieldNativeGeometryForView:f.table controller:nil],"yield: ancestor controller transition");
 f=NewFeed();f.w.windowScene.interfaceOrientation=3;
 CHECK([DYYYFullscreenCoordinator shouldYieldNativeGeometryForView:f.table controller:nil],"yield: landscape orientation before dimensions change");
 f=NewFeed();f.w.bounds=CGRectMake(0,0,844,390);
 CHECK([DYYYFullscreenCoordinator shouldYieldNativeGeometryForView:f.table controller:nil],"yield: landscape window dimensions");
 f=NewFeed();f.table.transform=(CGAffineTransform){1,0,0,1,1,0};
 CHECK([DYYYFullscreenCoordinator shouldYieldNativeGeometryForView:f.table controller:nil],"yield: transformed subject");
 f=NewFeed();f.root.transform=(CGAffineTransform){0,1,-1,0,0,0};
 CHECK([DYYYFullscreenCoordinator shouldYieldNativeGeometryForView:f.table controller:nil],"yield: transformed ancestor");
 f=NewFeed();f.root.transform=(CGAffineTransform){NAN,0,0,1,0,0};
 CHECK([DYYYFullscreenCoordinator shouldYieldNativeGeometryForView:f.table controller:nil],"yield: nonfinite ancestor");
 f=NewFeed();gMain=NO;[DYYYFullscreenCoordinator layoutFeedTable:f.table bottomBarHeight:83];CHECK(!Pending(),"yield: background callback queues nothing");
}
static void PortraitCases(void){
 Feed f=NewFeed();gFS=YES;[DYYYFullscreenCoordinator layoutFeedTable:f.table bottomBarHeight:0];Drain();CHECK(f.table.frame.origin.y==47&&f.table.frame.size.height==797,"portrait: fullscreen subtracts top origin only");
 f=NewFeed();gFS=NO;[DYYYFullscreenCoordinator layoutFeedTable:f.table bottomBarHeight:83];Drain();CHECK(f.table.frame.size.height==714,"portrait: normal bottom bar occupies 83");
 for(NSUInteger mode=0;mode<5;mode++){
  f=NewFeed();gFS=NO;CGFloat inset=83;
  if(mode==0)inset=0;if(mode==1)inset=NAN;if(mode==2)inset=-1;
  if(mode==3)f.w.safeAreaInsets=(UIEdgeInsets){20,0,0,0};
  if(mode==4)f.table->_frame.size.width=300;
  CGRect before=f.table.frame;[DYYYFullscreenCoordinator layoutFeedTable:f.table bottomBarHeight:inset];Drain();CHECK(f.table->_writes==0&&CGRectEqualToRect(before,f.table.frame),"portrait: unaffected normal/invalid/narrow page unchanged");
 }
 f=NewFeed();gFS=NO;f.table->_frame.size.height=714;[DYYYFullscreenCoordinator layoutFeedTable:f.table bottomBarHeight:83];Drain();CHECK(f.table->_writes==0,"portrait: already correct native page no change");
 CHECK(![DYYYFullscreenGeometry isFiniteLayoutRect:CGRectMake(0,0,NAN,4)],"geometry: finite rejects NaN");
 CHECK(CGRectIsNull([DYYYFullscreenGeometry feedFrame:CGRectMake(0,47,200,600) inParentBounds:f.root.bounds bottomInset:0]),"geometry: feed width mismatch rejected");
}

static void TransitionCases(void){
 for(NSUInteger cancel=0;cancel<2;cancel++){
  Feed f=NewFeed();Transition *tr=[Transition new];tr.targetTransform=CGAffineTransformIdentity;
  NSUInteger epoch=[DYYYFullscreenCoordinator beginLiveTransition:f.owner coordinator:tr];
  CHECK(epoch!=0&&[DYYYFullscreenCoordinator isLiveTransitionActiveForController:f.owner],"transition: begin marks owner active");
  [DYYYFullscreenCoordinator layoutFeedTable:f.table bottomBarHeight:83];
  CHECK(!Pending()&&f.table->_writes==0,"transition: active native layout not overwritten");
  [DYYYFullscreenCoordinator endLiveTransition:f.owner epoch:epoch cancelled:cancel];
  CHECK(f.table->_writes==0&&f.root->_needsLayout==1,"transition: completion only requests layout, never writes");
  CHECK(Pending()==1,"transition: finish/cancel queue restoration");
  RunNext();CHECK(f.table->_writes==0&&Pending()==1,"transition: restoration schedules table outside completion");
  Drain();CHECK(f.table->_writes==1&&f.table.frame.size.height==797,"transition: ended or cancelled epoch restores portrait table");
  CHECK(![DYYYFullscreenCoordinator isLiveTransitionActiveForController:f.owner],"transition: finished state inactive");
 }
 Feed f=NewFeed();Transition *tr=[Transition new];NSUInteger old=[DYYYFullscreenCoordinator beginLiveTransition:f.owner coordinator:tr];
 [DYYYFullscreenCoordinator layoutFeedTable:f.table bottomBarHeight:83];
 NSUInteger newer=[DYYYFullscreenCoordinator beginLiveTransition:f.owner coordinator:tr];
 [DYYYFullscreenCoordinator endLiveTransition:f.owner epoch:old cancelled:YES];
 CHECK(!Pending()&&[DYYYFullscreenCoordinator isLiveTransitionActiveForController:f.owner],"transition: stale completion cannot end newer epoch");
 [DYYYFullscreenCoordinator endLiveTransition:f.owner epoch:newer cancelled:NO];
 NSUInteger newest=[DYYYFullscreenCoordinator beginLiveTransition:f.owner coordinator:tr];Drain();
 CHECK(f.table->_writes==0&&[DYYYFullscreenCoordinator isLiveTransitionActiveForController:f.owner],"transition: stale queued completion rejected after next begin");
 [DYYYFullscreenCoordinator endLiveTransition:f.owner epoch:newest cancelled:NO];[DYYYFullscreenCoordinator leaveLiveTransition:f.owner];Drain();
 CHECK(f.table->_writes==0,"transition: leave invalidates queued finish");
 f=NewFeed();old=[DYYYFullscreenCoordinator beginLiveTransition:f.owner coordinator:tr];
 [DYYYFullscreenCoordinator layoutFeedTable:f.table bottomBarHeight:83];[DYYYFullscreenCoordinator leaveLiveTransition:f.owner];
 [DYYYFullscreenCoordinator endLiveTransition:f.owner epoch:old cancelled:YES];Drain();
 DYYYFullscreenPlayerState *s=objc_getAssociatedObject(f.root,@selector(state:));
 CHECK(!s.rotationActive&&!s.livePending&&!s.pendingLiveFeedTable,"transition: leave clears active/pending/table");
 CHECK(!f.table->_writes&&!Pending(),"transition: completion after leave does nothing");
 f=NewFeed();CHECK([DYYYFullscreenCoordinator beginLiveTransition:f.owner coordinator:nil]==0,"transition: no coordinator no epoch");
 gMain=NO;CHECK([DYYYFullscreenCoordinator beginLiveTransition:f.owner coordinator:tr]==0,"transition: off-main begin refused");gMain=YES;
 s=[DYYYFullscreenCoordinator state:f.root];s.rotationEpoch=(NSUInteger)-1;
 CHECK([DYYYFullscreenCoordinator beginLiveTransition:f.owner coordinator:tr]==1,"transition: wrapped epoch never zero");
}

typedef struct {UIWindow *w;UIView *root,*media;HTSLive4LayerContainerView *container;TTPlayerView2 *player;UIViewController *owner;} Live;
static void InitView(UIView *v,CGRect r,UIView *parent,UIWindow *w){v->_frame=r;v->_bounds=(CGRect){CGPointZero,r.size};v.superview=parent;v.window=w;v.transform=CGAffineTransformIdentity;}
static Live NewLive(BOOL landscape){
 Reset();Live l;l.w=MakeWindow(landscape?844:390,landscape?390:844);l.root=MakeView(l.w.bounds,l.w,l.w);l.owner=MakeController(l.root);
 l.container=[HTSLive4LayerContainerView new];InitView(l.container,l.w.bounds,l.root,l.w);
 l.media=MakeView(CGRectMake(0,0,390,844),l.container,l.w);l.container.mediaContainer=l.media;
 l.player=[TTPlayerView2 new];InitView(l.player,CGRectMake(0,0,390,219.375),l.media,l.w);return l;
}
static void LiveMapping(void){
 Live l=NewLive(YES);CGRect native=l.player.frame;CGFloat ratio=l.player.bounds.size.width/l.player.bounds.size.height;
 [DYYYFullscreenCoordinator observeLivePlayer:l.player];
 CHECK(l.player->_writes==0&&l.media->_writes==0&&Pending()==1,"live: observe queues with no synchronous write");
 CHECK([DYYYFullscreenCoordinator state:l.container].livePlayer==l.player,"live: maps exact same player to container");
 [DYYYFullscreenCoordinator observeLivePlayer:l.player];CHECK(Pending()==1,"live: repeated same player coalesces");Drain();
 CHECK(CGRectEqualToRect(l.media.frame,l.container.bounds),"live: mediaContainer fills landscape bounds");
 CHECK(fabs(l.player.frame.size.width/l.player.frame.size.height-ratio)<1e-9,"live: current native player aspect preserved");
 CHECK(fabs(l.player.frame.size.height-390)<.001&&fabs(l.player.frame.origin.x-75.3333333333)<.001,"live: landscape centered aspect fit");
 CHECK(l.media->_writes==1&&l.player->_writes==1,"live: one write per needed view");
 DYYYFullscreenPlayerState *s=[DYYYFullscreenCoordinator state:l.container];CHECK(s.liveAttempted&&!s.livePending&&!s.applying,"live: mapped epoch recorded and guards cleared");
 for(NSUInteger i=0;i<6;i++){[DYYYFullscreenCoordinator observeLivePlayer:l.player];[DYYYFullscreenCoordinator refreshLiveMedia:l.container];}
 CHECK(!Pending()&&l.player->_writes==1,"live: same geometry epoch never retries");
 l.player->_frame=native;l.player->_bounds.size=native.size;[DYYYFullscreenCoordinator refreshLiveMedia:l.container];
 CHECK(!Pending()&&l.player->_writes==1,"live: native reverting frame does not cause feedback loop");
 // Already native landscape is a valid one-shot observation, with no geometry mutation.
 l=NewLive(YES);InitView(l.media,l.w.bounds,l.container,l.w);InitView(l.player,l.w.bounds,l.media,l.w);
 [DYYYFullscreenCoordinator observeLivePlayer:l.player];Drain();
 CHECK(l.media->_writes==0&&l.player->_writes==0&&CGRectEqualToRect(l.player.frame,CGRectMake(0,0,844,390)),"live: native 844x390 stays unchanged");
 l=NewLive(NO);native=l.player.frame;[DYYYFullscreenCoordinator observeLivePlayer:l.player];Drain();
 CHECK(!Pending()&&!l.player->_writes&&!l.media->_writes&&CGRectEqualToRect(l.player.frame,native),"live: ordinary portrait never adapted");
 l=NewLive(YES);[DYYYFullscreenCoordinator observeLivePlayer:l.player];Drain();
 l.w.bounds=CGRectMake(0,0,390,844);l.w.windowScene.interfaceOrientation=1;l.container.bounds=l.w.bounds;
 [DYYYFullscreenCoordinator refreshLiveMedia:l.container];CHECK(Pending()==1,"live: previously mapped landscape may return portrait");Drain();
 CHECK(CGRectEqualToRect(l.media.frame,l.container.bounds)&&fabs(l.player.frame.size.width-390)<.01&&fabs(l.player.frame.size.height-219.375)<.01,"live: mapped portrait uses native aspect not stretch");
 CHECK(![DYYYFullscreenCoordinator state:l.container].livePending,"live: return-to-portrait pending cleared");
}
static void LiveRejects(void){
 for(NSUInteger mode=0;mode<14;mode++){
  Live l=NewLive(YES);
  switch(mode){
   case 0:l.container.mediaContainer=MakeView(l.media.frame,l.container,l.w);break;
   case 1:l.media.superview=l.root;break;
   case 2:l.player.superview=l.container;break;
   case 3:l.player.hidden=YES;break;
   case 4:l.media.hidden=YES;break;
   case 5:l.root.hidden=YES;break;
   case 6:l.media.transform=(CGAffineTransform){1,0,0,1,3,0};break;
   case 7:l.player.transform=(CGAffineTransform){2,0,0,2,0,0};break;
   case 8:l.container.bounds=CGRectMake(0,0,843,388);break;
   case 9:l.media->_frame.origin.x=4;break;
   case 10:l.player.window=MakeWindow(844,390);break;
   case 11:gAgreement=NO;break;
   case 12:gAnimation=.2;break;
   case 13:l.owner.transitionCoordinator=[Transition new];break;
  }
  [DYYYFullscreenCoordinator observeLivePlayer:l.player];Drain();
  CHECK(!l.media->_writes&&!l.player->_writes&&!Pending(),"live: wrong media/hierarchy/hidden/transformed/unstable rejected");
 }
 Live l=NewLive(YES);LiveSubclass *sub=[LiveSubclass new];InitView(sub,l.container.frame,l.root,l.w);sub.mediaContainer=l.media;l.media.superview=sub;
 [DYYYFullscreenCoordinator observeLivePlayer:l.player];Drain();CHECK(!l.player->_writes&&!Pending(),"live: container subclass is unknown hierarchy, exact class required");
 l=NewLive(YES);UIView *unknown=MakeView(l.player.frame,l.media,l.w);[DYYYFullscreenCoordinator observeLivePlayer:unknown];Drain();CHECK(!unknown->_writes&&!Pending(),"live: unknown player class rejected");
 l=NewLive(YES);TTPlayerSubclass *child=[TTPlayerSubclass new];InitView(child,l.player.frame,l.media,l.w);[DYYYFullscreenCoordinator observeLivePlayer:child];Drain();CHECK(child->_writes==1,"live: valid TTPlayerView2 subclass permitted");
}

static void EndWithoutTable(void){
 for(NSUInteger cancel=0;cancel<2;cancel++){
  Live l=NewLive(YES);Transition *tr=[Transition new];NSUInteger epoch=[DYYYFullscreenCoordinator beginLiveTransition:l.owner coordinator:tr];
  [DYYYFullscreenCoordinator observeLivePlayer:l.player];
  DYYYFullscreenPlayerState *rootState=objc_getAssociatedObject(l.root,@selector(state:));
  CHECK(rootState.liveContainer==l.container&&!rootState.pendingLiveFeedTable,"live finish: observes container while transition has no table");
  CHECK(!Pending()&&!l.player->_writes,"live finish: active transition owns geometry");
  [DYYYFullscreenCoordinator endLiveTransition:l.owner epoch:epoch cancelled:cancel];
  CHECK(l.player->_writes==0&&Pending()==1,"live finish: completion queues but does not modify media");
  RunNext();CHECK(Pending()==1&&!l.player->_writes,"live finish: finish block refreshes media without table");
  Drain();CHECK(l.media->_writes==1&&l.player->_writes==1,"live finish: finish/cancel adapts recorded container without table");
 }
 Live l=NewLive(YES);Transition *tr=[Transition new];NSUInteger e=[DYYYFullscreenCoordinator beginLiveTransition:l.owner coordinator:tr];
 [DYYYFullscreenCoordinator observeLivePlayer:l.player];[DYYYFullscreenCoordinator endLiveTransition:l.owner epoch:e cancelled:YES];
 [DYYYFullscreenCoordinator leaveLiveTransition:l.owner];Drain();
 CHECK(!l.player->_writes&&!l.media->_writes,"live finish: leave prevents stale container restore");
}

static UIView *gDetachAfterMediaWrite;
static void DetachLivePlayerAfterMediaWrite(UIView *v){(void)v;if(gDetachAfterMediaWrite)gDetachAfterMediaWrite.superview=nil;}
static void LiveQueuedGuards(void){
 Live l=NewLive(YES);[DYYYFullscreenCoordinator observeLivePlayer:l.player];
 CHECK(Pending()==1,"live guard: initial geometry queued");l.player->_frame.origin.y=2;RunNext();
 DYYYFullscreenPlayerState *s=[DYYYFullscreenCoordinator state:l.container];
 CHECK(!l.player->_writes&&!l.media->_writes,"live guard: player frame snapshot mismatch refuses writes");CHECK(!s.livePending&&!s.applying,"live guard: stale snapshot clears guards");
 l=NewLive(YES);[DYYYFullscreenCoordinator observeLivePlayer:l.player];l.container.bounds=CGRectMake(0,0,843,390);RunNext();
 s=[DYYYFullscreenCoordinator state:l.container];CHECK(!l.player->_writes&&!l.media->_writes&&!s.livePending,"live guard: container snapshot change clears pending");
 l=NewLive(YES);[DYYYFullscreenCoordinator observeLivePlayer:l.player];l.media.window=MakeWindow(844,390);RunNext();
 s=[DYYYFullscreenCoordinator state:l.container];CHECK(!l.player->_writes&&!s.livePending,"live guard: child window identity mismatch refuses/clears");
 l=NewLive(YES);l.media->_throwWrite=YES;[DYYYFullscreenCoordinator observeLivePlayer:l.player];RunNext();
 s=[DYYYFullscreenCoordinator state:l.container];CHECK(!l.player->_writes&&s.liveAttempted&&!s.livePending&&!s.applying,"live guard: exception becomes one consumed attempt and finally clears");
 [DYYYFullscreenCoordinator refreshLiveMedia:l.container];CHECK(!Pending(),"live guard: caught failure does not spin retry");
 l=NewLive(YES);gDetachAfterMediaWrite=l.player;gAfterFrameWrite=DetachLivePlayerAfterMediaWrite;
 [DYYYFullscreenCoordinator observeLivePlayer:l.player];RunNext();gAfterFrameWrite=NULL;gDetachAfterMediaWrite=nil;
 s=[DYYYFullscreenCoordinator state:l.container];CHECK(l.media->_writes==1&&!l.player->_writes,"live guard: reparent during first write blocks second player write");CHECK(!s.livePending&&!s.applying,"live guard: reparent return clears both guards");
 l=NewLive(YES);UIView *chain=l.root;
 for(NSUInteger i=0;i<18;i++)chain=MakeView(l.w.bounds,chain,l.w);
 l.container.superview=chain;[DYYYFullscreenCoordinator observeLivePlayer:l.player];Drain();
 CHECK(!l.media->_writes&&!l.player->_writes&&!Pending(),"live guard: unknown over-depth hierarchy never adapted");
}

// Real incident geometry and page changes in each direction; no device/timing claims.
static void FieldCases(void){
 for(int expanded=0;expanded<2;expanded++){
  Live l=NewLive(YES);CGRect portrait=CGRectMake(0,170,390,293);
  InitView(l.player,portrait,l.media,l.w);
  if(expanded)InitView(l.media,l.w.bounds,l.container,l.w);
  [DYYYFullscreenCoordinator observeLivePlayer:l.player];Drain();
  CGRect fit=l.player.frame;
  CHECK(l.media->_writes==(expanded?0:1)&&l.player->_writes==1,"incident: correct only stale levels");
  CHECK(fabs(fit.size.height-390)<.01&&fabs(fit.size.width-390.0*390/293)<.01&&fabs(CGRectGetMidX(fit)-422)<.01,"incident: 390x293 centered and kept proportional inside 844x390");
  l.w.bounds=CGRectMake(0,0,390,844);l.w.windowScene.interfaceOrientation=1;l.container.bounds=l.w.bounds;
  if(expanded)InitView(l.media,l.w.bounds,l.container,l.w);
  [DYYYFullscreenCoordinator refreshLiveMedia:l.container];Drain();
  CHECK(CGRectEqualToRect(l.player.frame,portrait),"incident: return to previous native y, no portrait re-centering");
 }
 Live l=NewLive(YES);[DYYYFullscreenCoordinator observeLivePlayer:l.player];Drain();
 l.w.bounds=CGRectMake(0,0,390,844);l.w.windowScene.interfaceOrientation=1;l.container.bounds=l.w.bounds;
 CGRect own=CGRectMake(0,90,390,211);InitView(l.player,own,l.media,l.w);
 [DYYYFullscreenCoordinator refreshLiveMedia:l.container];Drain();
 CHECK(CGRectEqualToRect(l.player.frame,own),"fresh native portrait position wins");
 l=NewLive(YES);InitView(l.player,CGRectMake(0,0,132,90),l.media,l.w);
 [DYYYFullscreenCoordinator observeLivePlayer:l.player];Drain();CHECK(!l.player->_writes&&!l.media->_writes,"small player stays native");
 Feed f=NewFeed();UIView *sibling=MakeView(f.w.bounds,f.w,f.w);UIViewController *live=MakeController(sibling);
 [DYYYFullscreenCoordinator layoutFeedTable:f.table bottomBarHeight:83];
 NSUInteger e=[DYYYFullscreenCoordinator beginLiveTransition:live coordinator:[Transition new]];
 [DYYYFullscreenCoordinator layoutFeedTable:f.table bottomBarHeight:83];Drain();
 CHECK(!f.table->_writes,"same window: unrelated controller chain blocked during rotation");
 [DYYYFullscreenCoordinator endLiveTransition:live epoch:e cancelled:YES];Drain();
 CHECK(f.table->_needsLayout==1&&!f.table->_writes,"same window: ask sibling to recompute on cancel");
 [DYYYFullscreenCoordinator layoutFeedTable:f.table bottomBarHeight:83];Drain();
 CHECK(f.table->_writes==1&&f.table.frame.origin.y==47,"same window: home origin preserved on resume");
 f.table->_frame.size.height=600;
 for(int i=0;i<10;i++){[DYYYFullscreenCoordinator layoutFeedTable:f.table bottomBarHeight:83];Drain();}
 CHECK(f.table->_writes==1,"repeated identical native proposals do not fight UIKit");
 gFS=NO;[DYYYFullscreenCoordinator layoutFeedTable:f.table bottomBarHeight:70];Drain();
 CHECK(f.table.frame.size.height==727,"fullscreen switch invalidates old snapshot");
 f=NewFeed();UITableView *t=(UITableView *)f.table;f.owner.contentView=t;
 for(int i=0;i<3;i++){
  t.tracking=i==0;t.dragging=i==1;t.decelerating=i==2;
  [DYYYFullscreenCoordinator layoutFeedTable:t bottomBarHeight:83];Drain();
  [DYYYFullscreenCoordinator reconcileDetailPaging:f.owner];
  CHECK(!t->_writes&&!t->updates,"no write during tracking, dragging, or deceleration");
 }
 t.tracking=NO;t.dragging=NO;t.decelerating=NO;
 [DYYYFullscreenCoordinator layoutFeedTable:t bottomBarHeight:83];Drain();
 CHECK(t->_writes==1&&t.bounds.size.height==797,"stable page uses remaining feed height");
 NSInteger pages[]={0,1,2,1,0};
 for(int i=0;i<5;i++){
  t->index=pages[i];t->page=-1;t->cached=704;
  [DYYYFullscreenCoordinator reconcileDetailPaging:f.owner];
  CHECK(t->page==pages[i]&&t->updates==i+1&&t->cached==797,"page cache repair preserves current index up and down");
  [DYYYFullscreenCoordinator reconcileDetailPaging:f.owner];
  CHECK(t->updates==i+1,"page cache already aligned has no second update");
 }
 CHECK([DYYYFullscreenCoordinator heightForDetailRow:704 table:t controller:f.owner]==797,"detail row height equals viewport");
 t->cached=670;f.owner.transitionCoordinator=[Transition new];
 [DYYYFullscreenCoordinator reconcileDetailPaging:f.owner];CHECK(t->updates==5,"identity transition cannot rebuild page cache");
 f.owner.transitionCoordinator=nil;gFS=NO;
 CHECK([DYYYFullscreenCoordinator heightForDetailRow:704 table:t controller:f.owner]==704,"disabled layout returns native row height");
}

static Feed Home(void){ Feed f=NewFeed(); f.owner.referString=@"homepage_hot"; return f; }
static void LayoutHome(Feed f){[DYYYFullscreenCoordinator layoutFeedTable:f.table bottomBarHeight:83];}
static void ResetShort(UIView *v){v->_frame.size.height=600;v->_bounds.size.height=600;}
static void FollowHeight(UIView *v){UITableView *t=(UITableView *)v;t->cached=v.bounds.size.height;t.contentSize=CGSizeMake(390,5*t->cached);}
static void HomeCases(void){
 Feed f=Home();LayoutHome(f);CHECK(!f.table->_writes&&Pending()==1,"home exits layout first");
 RunNext();CHECK(f.table.frame.size.height==797,"home initial coverage");
 ResetShort(f.table);Drain();CHECK(f.table.frame.size.height==797&&f.table->_writes==2,"home rollback without callback");
 for(int i=0;i<20;i++){ResetShort(f.table);LayoutHome(f);Drain();}
 CHECK(f.table->_writes==2&&!Pending(),"home persistent rollback is bounded");
 UITableView *t=(UITableView *)f.table;
 t.tracking=YES;LayoutHome(f);RunNext();t.tracking=NO;t.dragging=YES;RunNext();
 t.dragging=NO;t.decelerating=YES;RunNext();CHECK(t->_writes==2,"home hands off while moving");
 t.decelerating=NO;Drain();CHECK(t.frame.size.height==797&&t->_writes==3,"home auto resume");
 f=Home();LayoutHome(f);f.table->_frame.origin.y=54;LayoutHome(f);CHECK(Pending()==1,"home coalesce");Drain();
 CHECK(f.table.frame.origin.y==54&&f.table.frame.size.height==790,"home newest geometry");
 f=Home();gAnimation=.25;LayoutHome(f);RunNext();gAnimation=0;Drain();CHECK(f.table->_writes==1,"home animation release");
 f=Home();t=(UITableView *)f.table;t.dragging=YES;LayoutHome(f);Drain();CHECK(!Pending()&&!t->_writes,"home bounded wait");
 for(int i=0;i<10;i++){
  f=Home();LayoutHome(f);
  switch(i){
   case 0:f.table.window=nil;break;
   case 1:f.table.superview=MakeView(f.root.bounds,f.w,f.w);break;
   case 2:f.root.testController=MakeController(f.root);break;
   case 3:f.owner.referString=@"search_result";break;
   case 4:gFS=NO;break;
   case 5:gComment=YES;break;
   case 6:f.w.windowScene.interfaceOrientation=3;break;
   case 7:f.owner.transitionCoordinator=[Transition new];break;
   case 8:f.table.hidden=YES;break;
   case 9:[DYYYFullscreenCoordinator beginLiveTransition:f.owner coordinator:[Transition new]];break;
  }
  Drain();CHECK(!f.table->_writes&&!Pending(),"home stale or unsafe request discarded");gComment=NO;
 }
 f=Home();f.owner.parentViewController=[AFDPlayRemoteFeedTableViewController new];
 CHECK(![DYYYFullscreenCoordinator isHomeFeed:f.table owner:f.owner],"home excludes remote");
 f=NewFeed();f.root.testController=[AWEFeedTableViewController new];
 CHECK([DYYYFullscreenCoordinator isHomeFeed:f.table owner:f.root.testController],"home owner fallback");
 for(int i=0;i<10;i++){
  f=Home();t=(UITableView *)f.table;t.pagingEnabled=YES;t->cached=600;t->index=i==9?3:1;
  t->visible=[UITableViewCell new];t.adjustedContentInset=(UIEdgeInsets){14,0,0,0};
  t.contentOffset=CGPointMake(2,600*t->index-14);gAfterFrameWrite=FollowHeight;
  if(i==7)t.contentOffset=CGPointMake(2,608);
  if(i==0||i==8)gAfterFrameWrite=NULL;
  LayoutHome(f);RunNext();
  if(i==0){CHECK(!t->offsetWrites,"home no early adjustment before row update");FollowHeight(t);}
  switch(i){
   case 1:t->visible=[UITableViewCell new];break;
   case 2:t.contentOffset=CGPointMake(2,712);break;
   case 3:t.tracking=YES;break;
   case 4:t->changing=YES;break;
   case 5:t->index=2;break;
   case 6:f.w.windowScene.interfaceOrientation=3;break;
  }
  Drain();
  if(i==0)CHECK(t->offsetWrites==1&&t.contentOffset.y==783&&t.contentOffset.x==2,"home aligns same cell and top inset");
  else CHECK(!t->offsetWrites,"home refuses stale, uncertain, large or moving page correction");
 }
}

static Feed Edge(BOOL shortRoot){
 Feed f=Home();
 if(shortRoot){f.root->_frame.size.height=761;f.root->_bounds.size.height=761;}
 f.table->_frame=f.table->_bounds=CGRectMake(0,0,390,761);
 return f;
}
static void EdgeCases(void){
 Feed f=Edge(YES);LayoutHome(f);CHECK(!f.table->_writes,"feed edge no inline resize");Drain();
 CHECK(CGRectGetMaxY(f.table.frame)==844,"feed edge covers exactly one bottom bar");
 CHECK(!f.root->_writes,"feed edge does not resize unclipped parent");
 for(int i=0;i<8;i++){LayoutHome(f);Drain();}
 CHECK(f.table->_writes==1&&!Pending(),"feed edge no repeated expansion");
 f=Edge(YES);f.root->_bounds.size.height=700;LayoutHome(f);Drain();CHECK(f.table.frame.size.height==700,"feed edge unrelated gap not bridged");
 f=Edge(YES);f.root->_frame.origin.x=390;LayoutHome(f);Drain();CHECK(!f.table->_writes,"feed edge offscreen not bridged");
 f=Edge(YES);f.w.windowScene.interfaceOrientation=3;LayoutHome(f);Drain();CHECK(!f.table->_writes,"feed edge landscape no write");
 f=Edge(YES);f.owner.referString=@"search_result";LayoutHome(f);Drain();CHECK(!f.table->_writes,"feed edge search excluded");
 f=Edge(YES);f.owner.referString=nil;f.root.testController=[AWELiveNewPreStreamViewController new];LayoutHome(f);Drain();
 CHECK(f.table.frame.size.height==844,"feed edge preview controller");
 f=Edge(NO);UITableView *t=(UITableView *)f.table;t.pagingEnabled=YES;t->index=1;t->cached=761;t->visible=[UITableViewCell new];
 t.contentOffset=CGPointMake(0,761);gAfterFrameWrite=FollowHeight;LayoutHome(f);Drain();
 CHECK(t.frame.size.height==844&&t.contentOffset.y==844,"feed edge resize and realign");
 for(int i=0;i<8;i++){
  f=Edge(NO);t=(UITableView *)f.table;t.pagingEnabled=YES;t->index=1;t->cached=844;t->visible=[UITableViewCell new];
  t->_frame.size.height=t->_bounds.size.height=844;t.contentSize=CGSizeMake(390,4220);t.contentOffset=CGPointMake(0,i==1?927:761);
  if(i==2)t.contentOffset=CGPointMake(0,700);
  if(i==3)t.dragging=YES;
  if(i==4)t->changing=YES;
  if(i==5)t.pagingEnabled=NO;
  if(i==6)t->visible=nil;
  if(i==7)t.decelerating=YES;
  LayoutHome(f);CHECK(!t->offsetWrites,"feed edge no inline scroll");
  if(i==7){RunNext();t.decelerating=NO;}
  Drain();if(i<2||i==7)CHECK(t->offsetWrites==1&&t.contentOffset.y==844&&!t->_writes,"feed edge stale bar offset after stop");
  else CHECK(!t->offsetWrites,"feed edge refuses ambiguous or moving offset");
 }

 f=Edge(YES);LayoutHome(f);Drain();gFS=NO;LayoutHome(f);Drain();CHECK(f.table.frame.size.height==761,"feed edge off subtracts only once");
 gFS=YES;LayoutHome(f);Drain();CHECK(f.table.frame.size.height==844,"feed edge on again");
 for(int i=0;i<6;i++){
  f=Edge(YES);f.owner.referString=@"other";
  UIView *list=[AWEFeedTableView new];list->_frame=list->_bounds=f.root.bounds;list.window=f.w;list.superview=f.root;list.transform=CGAffineTransformIdentity;
  UIView *anchor=MakeView(CGRectMake(0,640,300,40),list,f.w);anchor.testController=[AWELiveNewPreStreamViewController new];
  if(i==1)f.owner.parentViewController=[IESLiveAudienceViewController new];
  if(i==2)anchor.hidden=YES;
  if(i==3)gFS=NO;
  if(i==4)anchor.testController=f.owner;
  [DYYYFullscreenCoordinator layoutFeedPreview:anchor bottomBarHeight:83];
  if(i==5)anchor.superview=nil;
  Drain();if(i==0)CHECK(list.frame.size.height==844,"feed edge nested preview");
  else CHECK(!list->_writes,"feed edge room hidden detached or disabled excluded");
  CHECK(!anchor->_writes&&!anchor->_needsLayout,"feed edge controls geometry untouched");
 }

 f=Edge(YES);f.root->_subcount=1;f.root.clipsToBounds=YES;LayoutHome(f);Drain();
 CHECK(!f.root.clipsToBounds&&f.table.frame.size.height==844,"feed edge unclipped dedicated host");
 gFS=NO;LayoutHome(f);Drain();CHECK(f.root.clipsToBounds,"feed edge restore clip after switch");
 f=Edge(YES);f.root->_subcount=2;f.root.clipsToBounds=YES;LayoutHome(f);Drain();
 CHECK(f.root.clipsToBounds&&!Pending(),"feed edge shared host stays clipped");
}

static void OverlayCases(void){
 Feed f=Edge(NO);gComment=NO;gTabBars=ReplayCollection();
 UIView *bar=MakeView(CGRectMake(0,761,390,83),f.w,f.w);[(id)gTabBars addObject:bar];
 UIView *host=MakeView(f.root.bounds,f.root,f.w),*info=MakeView(CGRectMake(0,0,390,678),host,f.w);
 UIViewController *c=MakeController(info);c.referString=@"homepage_hot";
 for(int i=0;i<8;i++){
  c.image=i%2==0;CGFloat height=(i%4<2)?761:844;
  host->_frame.size.height=host->_bounds.size.height=height;
  info->_frame.size.height=info->_bounds.size.height=c.image?height-83:height;
  [DYYYFullscreenCoordinator layoutInteraction:c];
  if(c.image)CHECK(info.frame.size.height==761,"image inset already reserved or overlapping");
  else CHECK(info.frame.size.height==761,"video shares bottom guide");
  NSUInteger n=info->_writes;[DYYYFullscreenCoordinator layoutInteraction:c];
  CHECK(info->_writes==n,"image inset no redundant writes");
 }
 c.image=YES;host->_frame.size.height=host->_bounds.size.height=800;info->_frame.origin.y=47;
 [DYYYFullscreenCoordinator layoutInteraction:c];CHECK(info.frame.size.height==714,"image inset partial overlap and local origin");
 CHECK(!bar->_writes&&!bar.hidden,"image inset bar not repositioned");
 f=Edge(NO);LayoutHome(f);Drain();UITableView *t=(UITableView *)f.table;
 CHECK(!t.pagingEnabled&&t.bounds.size.height==844,"feed proposal matches observed nonpaging route");
 CGRect shortPage=CGRectMake(0,0,390,761);NSUInteger writes=t->_writes;
 for(int i=0;i<12;i++)t.frame=shortPage;
 CHECK(t.frame.size.height==844,"feed proposal retains full height across repeated requests");
 CHECK(t->_writes==writes+12&&!Pending()&&!t->offsetWrites,"feed proposal never recursively writes or shifts");
 for(int i=0;i<13;i++){
  f=Edge(NO);LayoutHome(f);Drain();t=(UITableView *)f.table;CGRect next=shortPage;
  switch(i){
   case 0:gComment=YES;break;case 1:gFS=NO;break;case 2:t.dragging=YES;break;
   case 3:t.decelerating=YES;break;case 4:f.owner.transitionCoordinator=[Transition new];break;
   case 5:f.w.windowScene.interfaceOrientation=3;break;case 6:t.hidden=YES;break;
   case 7:next.size.height=700;break;case 8:next.origin.x=20;break;
   case 9:f.owner.referString=@"search_result";break;
   case 10:f.owner.parentViewController=[IESLiveAudienceViewController new];break;
   case 11:t.window=nil;break;case 12:f.root->_frame.origin.x=390;break;
  }
  t.frame=next;CHECK(CGRectEqualToRect(t.frame,next),"feed proposal yields unsafe geometry");gComment=NO;
 }
 f=Edge(NO);f.root.testController=[AWELiveNewPreStreamViewController new];LayoutHome(f);Drain();
 f.table.frame=shortPage;CHECK(f.table.frame.size.height==844,"feed proposal preview rollback");

 CGRect b=CGRectMake(0,0,390,83),strip=CGRectMake(0,0,390,49),hair=CGRectMake(0,0,390,0.5);
 CHECK([DYYYFullscreenCoordinator barDecoration:strip bounds:b skin:YES direct:NO protected:NO],"tab skin shorter than safe-area bar");
 CHECK([DYYYFullscreenCoordinator barDecoration:b bounds:b skin:NO direct:YES protected:NO],"tab plain background");
 CHECK([DYYYFullscreenCoordinator barDecoration:hair bounds:b skin:NO direct:YES protected:NO],"tab border");
 CHECK(![DYYYFullscreenCoordinator barDecoration:b bounds:b skin:YES direct:YES protected:YES],"tab control not a background");
 CHECK(![DYYYFullscreenCoordinator barDecoration:CGRectMake(0,0,195,49) bounds:b skin:NO direct:YES protected:NO],"tab half width text column");
 CHECK(![DYYYFullscreenCoordinator barDecoration:CGRectMake(0,-90,390,83) bounds:b skin:YES direct:YES protected:NO],"tab unrelated view");
 // Replay the production homepage selection path even without a registered video controller.
 gInteractions=ReplayCollection();gHideBg=NO;gComment=NO;gFS=YES;
 AWENormalModeTabBarGeneralButton *home=[AWENormalModeTabBarGeneralButton new];
 AWENormalModeTabBarGeneralButton *mine=[AWENormalModeTabBarGeneralButton new];
 home.accessibilityLabel=@"首页";mine.accessibilityLabel=@"我";home.status=2;
 bar->_children=ReplayCollection();[(ReplayList *)bar->_children addObject:home];[(ReplayList *)bar->_children addObject:mine];
 [DYYYFullscreenCoordinator layoutRootTabBar:bar];
 CHECK([DYYYFullscreenCoordinator state:bar].bottomBarEnabled,"tab active home without video controller");
 home.status=0;mine.status=2;gComment=YES;[DYYYFullscreenCoordinator layoutRootTabBar:bar];
 CHECK([DYYYFullscreenCoordinator state:bar].bottomBarEnabled,"tab stable during comment transition");
 gComment=NO;[DYYYFullscreenCoordinator layoutRootTabBar:bar];
 CHECK(![DYYYFullscreenCoordinator state:bar].bottomBarEnabled,"tab mine restores default");
 gHideBg=YES;gFS=NO;[DYYYFullscreenCoordinator layoutRootTabBar:bar];
 CHECK([DYYYFullscreenCoordinator state:bar].bottomBarEnabled,"tab independent hide setting");
 gHideBg=NO;home.status=2;mine.status=0;[DYYYFullscreenCoordinator layoutRootTabBar:bar];
 CHECK(![DYYYFullscreenCoordinator state:bar].bottomBarEnabled,"tab fullscreen off");
 gFS=YES;home.hidden=YES;[DYYYFullscreenCoordinator layoutRootTabBar:bar];
 CHECK(![DYYYFullscreenCoordinator state:bar].bottomBarEnabled,"tab hidden home excluded");
 home.hidden=NO;[DYYYFullscreenCoordinator layoutRootTabBar:bar];
 CHECK([DYYYFullscreenCoordinator state:bar].bottomBarEnabled,"tab home returns");
 Class button=[AWENormalModeTabBarGeneralButton class];
 CHECK([DYYYFullscreenCoordinator protectedBarView:home button:button],"tab protects home");
 CHECK([DYYYFullscreenCoordinator protectedBarView:mine button:button],"tab protects mine");
 CHECK([DYYYFullscreenCoordinator protectedBarView:[UILabel new] button:button],"tab protects labels");
 CHECK([DYYYFullscreenCoordinator protectedBarView:[UIControl new] button:button],"tab protects custom controls");
 CHECK(![DYYYFullscreenCoordinator protectedBarView:[UIView new] button:button],"tab decoration still eligible");
 CHECK(!home.hidden&&!mine.hidden&&!home->_writes&&!mine->_writes,"tab button frames unchanged");
}

// Actual feed subclass, pagingEnabled==NO, full-width rows and a real visible cell.
static Feed Custom26(CGFloat h,CGFloat row,NSInteger index,CGFloat delta){
 Feed f=Edge(NO);UITableView *t=[AWEFeedTableView new];f.table=t;
 InitView(t,CGRectMake(0,0,390,h),f.root,f.w);t->cached=row;t->index=index;
 t->visible=[UITableViewCell new];InitView(t->visible,CGRectMake(0,row*index,390,row),t,f.w);
 t.contentSize=CGSizeMake(390,row*5);t.adjustedContentInset=(UIEdgeInsets){9,0,0,0};
 t.contentOffset=CGPointMake(3,row*index-9+delta);t->_bounds.origin=t.contentOffset;
 return f;
}
static void Stress26(void){
 gComment=NO;gHideBg=NO;gInteractions=ReplayCollection();gTabBars=ReplayCollection();
 Feed f=Edge(NO);UIView *bar=MakeView(CGRectMake(0,761,390,83),f.w,f.w);
 [(ReplayList *)gTabBars addObject:bar];UIView *v=MakeView(f.root.bounds,f.root,f.w);
 UIViewController *c=MakeController(v);c.referString=@"homepage_hot";
 gBarPasses=0;gPrefReads=0;
 for(int i=0;i<1000;i++){c.image=(i&1);[DYYYFullscreenCoordinator layoutInteraction:c];}
 CHECK(gBarPasses==0&&Pending()==1,"bar batch no synchronous scan");Drain();
 fprintf(stderr,"BATCH callbacks=1000 passes=%u prefs=%u writes=%lu\n",gBarPasses,gPrefReads,(unsigned long)v->_writes);
 CHECK(gBarPasses==1&&!Pending(),"bar batch coalesces one window");
 CHECK(gPrefReads<=2002,"bar batch bounded preference lookups");
 CHECK(v->_writes==1&&v.frame.size.height==761,"bar batch image video guide preserved");
 [DYYYFullscreenCoordinator state:v].applying=YES;[DYYYFullscreenCoordinator layoutInteraction:c];Drain();
 CHECK(gBarPasses==1,"bar batch no work on reentry");[DYYYFullscreenCoordinator state:v].applying=NO;
 [DYYYFullscreenCoordinator layoutInteraction:c];gFS=NO;Drain();
 CHECK(![DYYYFullscreenCoordinator state:bar].bottomBarEnabled,"bar batch reads final toggle");gFS=YES;
 [DYYYFullscreenCoordinator layoutInteraction:c];unsigned last=gBarPasses;bar.window=nil;Drain();
 CHECK(last==gBarPasses,"bar batch detached ignored");
 for(int i=0;i<16;i++){
  f=Custom26(844,844,2,i==1?83:-83);UITableView *t=(UITableView *)f.table;
  if(i==2){f.root.testController=[AWELiveNewPreStreamViewController new];}
  if(i==3){t.dragging=YES;LayoutHome(f);RunNext();t.dragging=NO;t.decelerating=YES;RunNext();t.decelerating=NO;}
  if(i==4)t.contentOffset=CGPointMake(3,1600);
  if(i==5)t->visible.hidden=YES;
  if(i==6)t->changing=YES;
  if(i==7)f.owner.referString=@"search_result";
  if(i==8)t.tracking=YES;
  LayoutHome(f);RunNext();CHECK(!t->offsetWrites,"custom page no early scroll");
  if(i==9)t->visible=[UITableViewCell new];
  if(i==10)t.dragging=YES;
  if(i==11)t.contentOffset=CGPointMake(3,1610);
  if(i==12)gComment=YES;
  if(i==13)t->cached=761;
  if(i==14)t.pagingEnabled=YES;
  if(i==15)f.w.windowScene.interfaceOrientation=3;
  Drain();gComment=NO;
  if(i<4)CHECK(t->offsetWrites==1&&t.contentOffset.y==1679&&t.contentOffset.x==3,"custom page one bar correction");
  else CHECK(!t->offsetWrites,"custom page leaves uncertain targets alone");
 }
 f=Custom26(761,761,1,0);UITableView *t=(UITableView *)f.table;gAfterFrameWrite=FollowHeight;
 LayoutHome(f);Drain();CHECK(t.frame.size.height==844&&t.contentOffset.y==835&&t->offsetWrites==1,"custom page measured cell after resize");
 f=Custom26(844,844,1,0);t=(UITableView *)f.table;int good=0;
 for(int i=0;i<300;i++){
  if(!Pending())gQueueHead=gQueueCount=0;
  t->index=1+i%3;t->visible=[UITableViewCell new];InitView(t->visible,CGRectMake(0,844*t->index,390,844),t,f.w);
  CGFloat expected=844*t->index-9;t.contentOffset=CGPointMake(3,expected+(i%2?83:-83));t->_bounds.origin=t.contentOffset;
  t.dragging=YES;LayoutHome(f);t.dragging=NO;t.decelerating=YES;RunNext();t.decelerating=NO;Drain();
  if(t.contentOffset.y==expected)good++;
  for(int k=0;k<4;k++)LayoutHome(f);Drain();
 }
 fprintf(stderr,"PAGES correct=%d/300 writes=%ld\n",good,(long)t->offsetWrites);
 CHECK(good==300&&t->offsetWrites==300&&!Pending()&&!t->_writes,"custom page sustained scrolling");

 UIView *skin=[UIView new];skin->_children=ReplayCollection();
 UIView *inner=[UIView new];inner->_children=ReplayCollection();
 [(ReplayList *)skin->_children addObject:inner];Class button=[AWENormalModeTabBarGeneralButton class];
 NSUInteger budget=24;
 CHECK([DYYYFullscreenCoordinator backgroundTreeOnly:skin button:button budget:&budget],"skin nested plain background");
 budget=1;CHECK(![DYYYFullscreenCoordinator backgroundTreeOnly:skin button:button budget:&budget],"skin budget exhausted");
 inner.isAccessibilityElement=YES;budget=24;
 CHECK(![DYYYFullscreenCoordinator backgroundTreeOnly:skin button:button budget:&budget],"skin accessibility preserved");inner.isAccessibilityElement=NO;
 inner->_gestures=ReplayCollection();[(ReplayList *)inner->_gestures addObject:[NSObject new]];budget=24;
 CHECK(![DYYYFullscreenCoordinator backgroundTreeOnly:skin button:button budget:&budget],"skin touch area preserved");inner->_gestures=nil;
 [(ReplayList *)inner->_children addObject:[UILabel new]];budget=24;
 CHECK(![DYYYFullscreenCoordinator backgroundTreeOnly:skin button:button budget:&budget],"skin nested title protected");
 inner->_children=ReplayCollection();[(ReplayList *)inner->_children addObject:[AWENormalModeTabBarGeneralButton new]];budget=24;
 CHECK(![DYYYFullscreenCoordinator backgroundTreeOnly:skin button:button budget:&budget],"skin nested button protected");
 for(int k=0;k<12;k++){
  f=Custom26(761,844,1,0);t=(UITableView *)f.table;
  if(k==1)f.root.testController=[AWELiveNewPreStreamViewController new];
  LayoutHome(f);Drain();
  CGRect proposed=CGRectMake(3,835,390,761);CGPoint pos=CGPointMake(195,380.5);
  switch(k){
   case 2:gFS=NO;break;case 3:gComment=YES;break;case 4:t.dragging=YES;break;
   case 5:f.w.windowScene.interfaceOrientation=3;break;case 6:t.hidden=YES;break;
   case 7:proposed.size.height=750;pos.y=375;break;
   case 8:f.root->_frame.origin.x=390;break;
   case 9:f.owner.parentViewController=[IESLiveAudienceViewController new];break;
   case 10:t.decelerating=YES;break;case 11:t.window=nil;break;
  }
  CGRect adjusted=[DYYYFullscreenCoordinator boundsForMediaHost:t proposed:proposed];
  CGPoint adjustedCenter=[DYYYFullscreenCoordinator centerForMediaHost:t proposed:pos];
  if(k<2){
   CHECK(adjusted.size.height==844&&adjustedCenter.y==422,"split preserves full screen or preview");
   CHECK(adjusted.origin.x==3&&adjusted.origin.y==835&&adjustedCenter.x==195,"split preserves scroll origin");
  }else CHECK(CGRectEqualToRect(adjusted,proposed)&&adjustedCenter.y==pos.y,"split yields to native geometry");
  CHECK(!Pending()&&!t->offsetWrites,"split no recursive writes");gComment=NO;
 }
}

// Geometry in points. These are synthetic stacks, not an Aweme/UIKit hierarchy dump.
static void ReplayPreviewCallback(UIView *v){[DYYYFullscreenCoordinator layoutFeedPreview:v bottomBarHeight:83];}
typedef struct {UIWindow *w;UIView *host,*page,*bar,*media,*label,*button,*tag; AWEFeedTableView *table; UIViewController *owner,*pre; ReplayPreviewStack *stack,*inner;} LiveCard27;
static UIView *PAdd(UIView *v,UIView *parent,CGRect r){
 InitView(v,r,parent,parent.window);v->_center=CGPointMake(CGRectGetMidX(r),CGRectGetMidY(r));
 if(!parent->_children)parent->_children=ReplayCollection();[(ReplayList *)parent->_children addObject:v];return v;
}
static CGFloat PBottom(UIView *v){return CGRectGetMaxY([v convertRect:v.bounds toView:v.window]);}
static LiveCard27 Card27(CGFloat h,CGFloat bar,BOOL separate){
 Reset();gComment=NO;gPreviewCoords=YES;gTabBars=ReplayCollection();gPreviewRoots=nil;
 LiveCard27 f={0};f.w=MakeWindow(390,h);f.host=PAdd([UIView new],f.w,f.w.bounds);
 f.owner=MakeController(f.host);f.owner.referString=@"other";
 f.table=[AWEFeedTableView new];PAdd(f.table,f.host,f.w.bounds);
 f.page=PAdd([UITableViewCell new],f.table,f.w.bounds);f.pre=[AWELiveNewPreStreamViewController new];
 f.pre.viewIfLoaded=f.page;f.pre.parentViewController=f.owner;f.page.testController=f.pre;
 f.media=PAdd([TTPlayerView2 new],f.page,CGRectMake(0,170,390,293));
 f.bar=PAdd([UIView new],f.w,CGRectMake(0,h-bar,390,bar));[(ReplayList *)gTabBars addObject:f.bar];
 f.stack=[IESLiveStackView new];PAdd(f.stack,f.page,CGRectMake(0,h-160,390,separate?48:152));
 f.button=PAdd([AWELivePrestreamGuideView new],f.stack,CGRectMake(100,2,190,40));
 f.inner=[AWEElementStackView new];PAdd(f.inner,separate?f.page:f.stack,CGRectMake(8,separate?h-87:73,330,79));
 f.tag=PAdd([AWELiveFeedLabelTagView new],f.inner,CGRectMake(4,0,48,19));
 f.label=PAdd([UILabel new],f.inner,CGRectMake(4,29,280,46));return f;
}
static void PLayout(LiveCard27 f){ReplayPreviewCallback(f.inner);ReplayPreviewCallback(f.stack);}
static void Preview27(void){
 for(int k=0;k<4;k++){
  BOOL separate=k%2;CGFloat h=k<2?844:926,bar=k<2?83:64;
  LiveCard27 f=Card27(h,bar,separate);CGRect screen=f.media.frame;CGFloat button=PBottom(f.button);
  for(int i=0;i<100;i++)PLayout(f);
  CHECK(!f.stack->previewWrites&&!f.inner->previewWrites&&Pending()<=2,"preview overlap merges callbacks before layout");
  Drain();
  CHECK(fabs(PBottom(f.label)-(h-bar))<.1,"preview overlap clears actual navigation edge");
  CHECK(fabs(PBottom(f.button)-(button-(bar-12)))<.1,"preview overlap keeps guide and title separated");
  CHECK(f.stack->previewWrites==1&&f.inner->previewWrites==(separate?1:0),"preview overlap nested and sibling stacks move only once");
  CHECK(!f.table->_writes&&!f.media->_writes&&!f.bar->_writes&&CGRectEqualToRect(screen,f.media.frame)&&PBottom(f.table)==h,"preview preserves full background media and tabs");
  CHECK(!f.button.hidden&&f.button.superview==f.stack&&f.button.bounds.size.height==40&&!f.button->_writes,"preview retains button and local touch size");
  CGFloat mid=PBottom(f.button)-20;
  CGPoint hit=[f.button convertPoint:CGPointMake(195,mid) fromView:f.w];
  CHECK(fabs(hit.y-20)<.1&&fabs(hit.x-95)<.1,"preview simulated button hit follows center");
  for(int i=0;i<8;i++){PLayout(f);Drain();}
  CHECK(f.stack->previewWrites==1&&fabs(PBottom(f.label)-(h-bar))<.1&&!Pending(),"preview stable callbacks do not climb");
  gFS=NO;PLayout(f);Drain();CHECK(fabs(PBottom(f.label)-(h-12))<.1&&PBottom(f.button)==button,"preview switch off restores original");
  gFS=YES;PLayout(f);Drain();CHECK(fabs(PBottom(f.label)-(h-bar))<.1,"preview switch on reapplies once");
 }
 for(int i=0;i<19;i++){
  LiveCard27 f=Card27(844,83,NO);
  switch(i){
   case 0:f.stack->_frame.origin.y-=100;f.stack->_center.y-=100;break;
   case 1:f.bar.hidden=YES;break;case 2:f.bar.window=MakeWindow(390,844);break;
   case 3:gTabBars=ReplayCollection();break;case 4:gFS=NO;break;
   case 5:f.stack.hidden=YES;break;case 6:f.table.dragging=YES;break;
   case 7:f.table.decelerating=YES;break;case 8:f.w.windowScene.interfaceOrientation=3;break;
   case 9:f.owner.parentViewController=[IESLiveAudienceViewController new];break;
   case 10:f.pre.transitionCoordinator=[Transition new];break;
   case 11:f.stack.transform=(CGAffineTransform){0,1,-1,0,0,0};break;
   case 12:PAdd([TTPlayerView2 new],f.stack,f.stack.bounds);break;
   case 13:for(int k=0;k<30;k++)PAdd([UIView new],f.stack,CGRectMake(0,0,10,10));break;
   case 14:f.page->_frame.origin.y=844;break;
   case 15:f.bar->_frame.origin.y=250;break;
   case 16:gComment=YES;break;
   case 17:f.owner.referString=@"search_result";break;
   case 18:f.label.hidden=YES;f.tag.hidden=YES;break;
  }
  PLayout(f);Drain();CHECK(!f.stack->previewWrites&&!f.inner->previewWrites&&!Pending(),"preview rejects unrelated safe moving or invalid layout");
 }
 for(int i=0;i<5;i++){
  LiveCard27 f=Card27(844,83,NO);PLayout(f);
  if(i==0)gFS=NO;if(i==1)f.page.testController=f.owner;if(i==2)f.stack.window=nil;
  if(i==3)f.table.window=MakeWindow(390,844);if(i==4)f.stack.superview=nil;
  Drain();CHECK(!f.stack->previewWrites&&!Pending(),"preview pending work cancelled on disable reuse or detach");
 }
 for(int i=0;i<3;i++){
  LiveCard27 f=Card27(844,83,NO);f.table->_frame.size.height=f.table->_bounds.size.height=761;
  if(i==0)f.host->_frame.origin.y=251;
  if(i==1)f.host->_frame.origin.x=390;
  if(i==2)f.host->_frame.origin.y=-100;
  PLayout(f);Drain();
  CHECK(!f.table->_writes&&f.table.bounds.size.height==761&&!f.stack->previewWrites,"preview viewport never extends an offset page");
  f.host->_frame.origin=CGPointZero;PLayout(f);Drain();
  CHECK(PBottom(f.table)==844&&f.table.bounds.size.height==844,"preview viewport resumes after native alignment");
  CHECK(fabs(PBottom(f.label)-761)<.1,"preview overlap settled card after return");
 }
 LiveCard27 f=Card27(844,83,NO);f.stack->_reenter=YES;PLayout(f);Drain();
 CHECK(f.stack->previewWrites==1&&!Pending(),"preview reentry bounded");
 f.bar->_frame.origin.y=791;f.bar->_bounds.size.height=f.bar->_frame.size.height=53;PLayout(f);Drain();
 CHECK(fabs(PBottom(f.label)-791)<.1,"preview remeasures actual navigation height");
 f.bar.hidden=YES;PLayout(f);Drain();CHECK(PBottom(f.label)==832,"preview native center restored when bar disappears");
 f=Card27(844,83,NO);PLayout(f);Drain();f.stack.center=CGPointMake(195,650);gFS=NO;PLayout(f);Drain();
 CHECK(f.stack.center.y==650,"preview never overwrites a newer native layout");
 f=Card27(844,83,NO);f.stack.transform=(CGAffineTransform){.9,0,0,.9,0,0};f.stack->_frame.origin.y=700;f.stack->_center.y=768.4;PLayout(f);Drain();
 CHECK(fabs(PBottom(f.label)-761)<.1&&f.stack.transform.d==.9,"preview original scaling retained");
 f=Card27(844,83,NO);f.page->_bounds.origin.y=33;f.stack->_frame.origin.y+=33;f.stack->_center.y+=33;
 f.table->_bounds.origin.y=844;f.page->_frame.origin.y=844;PLayout(f);Drain();
 CHECK(fabs(PBottom(f.label)-761)<.1,"preview nonzero scroll and local origin");
 // An independently laid out badge/title can be above the tab but still in the
 // path of the caption. A separate top overlay must not follow the lower cluster.
 f=Card27(844,83,YES);
 ReplayPreviewStack *title=[AWEElementStackView new],*upper=[IESLiveStackView new];
 PAdd(title,f.page,CGRectMake(8,730,300,22));UIView *badge=PAdd([UILabel new],title,title.bounds);
 PAdd(upper,f.page,CGRectMake(8,480,160,28));PAdd([UILabel new],upper,upper.bounds);
 ReplayPreviewCallback(upper);ReplayPreviewCallback(title);PLayout(f);Drain();
 CHECK(fabs(PBottom(badge)-681)<.1 && PBottom(f.label)==761,"preview separate row never crossed by caption");
 CHECK(!upper->previewWrites && !f.media->_writes,"preview unrelated upper overlay stays native");
 gFS=NO;ReplayPreviewCallback(f.stack);Drain();
 CHECK(PBottom(badge)==752 && PBottom(f.label)==832,"preview sibling baseline restored together");
 // The feed can become visible without a second stack layout, even if its
 // bounds and contentOffset did not change. This is not a second user gesture.
 f=Card27(844,83,NO);f.page->_frame.origin.y=844;PLayout(f);Drain();
 CHECK(!f.stack->previewWrites,"preview waits for visible page");
 f.page->_frame.origin.y=0;[DYYYFullscreenCoordinator layoutFeedTable:f.table bottomBarHeight:83];Drain();
 CHECK(PBottom(f.label)==761 && f.stack->previewWrites==1,"preview list only return realigns controls");
 gFS=NO;[DYYYFullscreenCoordinator layoutFeedTable:f.table bottomBarHeight:83];Drain();
 CHECK(PBottom(f.label)==832,"preview list only switch off restores controls");
 f=Card27(844,83,NO);f.table->_frame.size.height=f.table->_bounds.size.height=761;
 f.host->_frame.origin.y=251;[DYYYFullscreenCoordinator layoutFeedTable:f.table bottomBarHeight:83];Drain();
 CHECK(!f.table->_writes,"preview viewport never extends an offset page before anchor");
 f.host->_frame.origin.y=0;[DYYYFullscreenCoordinator layoutFeedTable:f.table bottomBarHeight:83];Drain();
 CHECK(f.table->_writes==1 && PBottom(f.table)==844,"preview declined early resize does not consume later attempt");
 f=Card27(844,83,NO);PLayout(f);Drain();f.stack.window=nil;
 [DYYYFullscreenCoordinator leaveFeedPreview:f.stack];Drain();
 CHECK(f.stack.center.y==760 && !Pending(),"preview detach restores only own center");
 f.stack.window=f.w;PLayout(f);Drain();CHECK(PBottom(f.label)==761,"preview reattached stack registered again");
 f=Card27(844,83,NO);f.stack->_throwWrite=YES;PLayout(f);Drain();
 CHECK(![DYYYFullscreenCoordinator state:f.stack].applying && !Pending(),"preview throwing setter releases lock");
 PLayout(f);Drain();CHECK(PBottom(f.label)==761,"preview next layout after rejected center");
 f=Card27(844,83,NO);f.table.dragging=YES;PLayout(f);RunNext();RunNext();
 CHECK(!f.stack->previewWrites,"preview deferred during drag");
 f.table.dragging=NO;Drain();CHECK(PBottom(f.label)==761,"preview automatic settle after dragging");
 f=Card27(844,83,NO);f.pre.transitionCoordinator=[Transition new];PLayout(f);Drain();
 f.pre.transitionCoordinator=nil;[DYYYFullscreenCoordinator layoutFeedTable:f.table bottomBarHeight:83];Drain();
 CHECK(PBottom(f.label)==761,"preview rechecks after cancelled transition");
 f=Card27(844,83,NO);PLayout(f);Drain();f.bar.hidden=YES;
 [DYYYFullscreenCoordinator checkPreviewPages:nil];Drain();CHECK(PBottom(f.label)==832,"preview bar invalidation restores the caption");
 f.bar.hidden=NO;[DYYYFullscreenCoordinator checkPreviewPages:nil];Drain();CHECK(PBottom(f.label)==761,"preview bar reappears");
 gPreviewCoords=NO;
}
