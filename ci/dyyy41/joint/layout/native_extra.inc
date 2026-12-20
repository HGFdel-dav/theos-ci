static Detail33 NativeDetail33(void){
 Detail33 t=NewDetail33(844);UIViewController *owner=MakeController(t.parent);owner.activeBottomBar=t.bar;t.c.parentViewController=owner;return t;
}
static void NativeReceipt33(void){
 Detail33 t=NewDetail33(844);BOOL checked=YES;gTransitionQueries=0;
 BOOL done=[DYYYFullscreenCoordinator layoutNativeInteraction:t.c transitionChecked:&checked];
 CHECK(!done&&!checked&&gTransitionQueries==0,"native no bar leaves query to outer callback");
 if(!checked)[DYYYFullscreenCoordinator shouldYieldNativeGeometryForView:t.view controller:t.c];
 CHECK(gTransitionQueries==1,"no bar outer callback performs one query");
 t=NativeDetail33();checked=NO;gTransitionQueries=0;
 done=[DYYYFullscreenCoordinator layoutNativeInteraction:t.c transitionChecked:&checked];
 CHECK(done&&checked&&gTransitionQueries==1,"valid bar native computes with one query receipt");
 CHECK(t.view.frame.size.height==761,"native normal bar actual geometry unchanged");
 t=NativeDetail33();t.c.referString=@"co_play_watch";checked=NO;gTransitionQueries=0;
 done=[DYYYFullscreenCoordinator layoutNativeInteraction:t.c transitionChecked:&checked];
 CHECK(!done&&checked,"legacy co-play returns fallback with receipt");
 if(!checked)[DYYYFullscreenCoordinator shouldYieldNativeGeometryForView:t.view controller:t.c];
 CHECK(gTransitionQueries==1,"legacy outer fallback does not repeat query");
 t=NativeDetail33();t.bar->_bounds.size.width=380;t.bar->_frame.size.width=380;checked=NO;gTransitionQueries=0;
 done=[DYYYFullscreenCoordinator layoutNativeInteraction:t.c transitionChecked:&checked];
 CHECK(!done&&checked,"invalid bar shape still carries performed query receipt");
 if(!checked)[DYYYFullscreenCoordinator shouldYieldNativeGeometryForView:t.view controller:t.c];
 CHECK(gTransitionQueries==1,"invalid shape outer callback does not repeat query");
 for(NSUInteger k=0;k<3;k++){
  t=NativeDetail33();if(k==0)t.bar.hidden=YES;if(k==1)t.bar.window=MakeWindow(390,844);if(k==2)t.bar->_frame.origin.x=-390;
  checked=YES;gTransitionQueries=0;done=[DYYYFullscreenCoordinator layoutNativeInteraction:t.c transitionChecked:&checked];
  CHECK(!done&&!checked&&gTransitionQueries==0,"hidden cross-window offscreen bar leaves native geometry alone");
  if(!checked)[DYYYFullscreenCoordinator shouldYieldNativeGeometryForView:t.view controller:t.c];
  CHECK(gTransitionQueries==1,"ineligible bar outer callback still queries once");
 }
 t=NativeDetail33();Transition *tr=[Transition new];tr.targetTransform=(CGAffineTransform){0,1,-1,0,0,0};t.c.parentViewController.transitionCoordinator=tr;
 checked=NO;gTransitionQueries=0;NSUInteger writes=t.view->_writes;done=[DYYYFullscreenCoordinator layoutNativeInteraction:t.c transitionChecked:&checked];
 CHECK(done&&checked&&gTransitionQueries==1&&writes==t.view->_writes,"native transition early return blocks fallback and writes");
 t=NativeDetail33();gFS=NO;checked=NO;gTransitionQueries=0;writes=t.view->_writes;done=[DYYYFullscreenCoordinator layoutNativeInteraction:t.c transitionChecked:&checked];
 CHECK(!done&&checked&&gTransitionQueries==1&&writes==t.view->_writes,"fullscreen off restores background without writing height");
}
