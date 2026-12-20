// Added cases call extracted production methods. Only host objects are synthetic.
// eligible is the frozen usesDetailLayout boundary, not product class matching.
typedef struct {UIWindow *w; UIView *parent,*view,*bar; UIViewController *c;} Detail33;
static void Reset33(void){
 Reset();gComment=NO;gBlur=NO;gTabBars=nil;gInteractions=nil;gPlayers=nil;
 gPreviewCoords=YES;gTransitionQueries=gTransitionWalks=0;
#ifndef __APPLE__
 gAssocCount=0;
#endif
}
static Detail33 NewDetail33(CGFloat parentHeight){
 Reset33();Detail33 t;
 t.w=MakeWindow(390,844);
 t.parent=MakeView(CGRectMake(0,0,390,parentHeight),t.w,t.w);
 t.view=MakeView(CGRectMake(0,0,390,333),t.parent,t.w);
 t.c=MakeController(t.view);t.c.recommended=NO;
 t.bar=MakeView(CGRectMake(0,761,390,83),t.w,t.w);
 return t;
}
static void Tab33(Detail33 t){[(ReplayList *)[DYYYFullscreenCoordinator tabBars] addObject:t.bar];}
static CGFloat Height33(Detail33 t){return [DYYYFullscreenCoordinator fallbackInteractionHeightForController:t.c frame:t.view.frame];}
static void ExpectHeight33(Detail33 t,CGFloat wanted,const char *label){
 CGRect before=t.view.frame;NSUInteger writes=t.view->_writes;
 CGFloat got=Height33(t);
 if(fabs(got-wanted)>.0001)fprintf(stderr,"DETAIL33 %s got=%.9g want=%.9g\n",label,got,wanted);
 CHECK(isfinite(got)&&fabs(got-wanted)<.0001,label);
 CHECK(t.view->_writes==writes && CGRectEqualToRect(before,t.view.frame),"fallback: computes only, no frame write");
}
static void DetailGeometry33(void){
 Detail33 t=NewDetail33(761);t.bar.hidden=YES;t.bar->_frame.origin.x=-390;Tab33(t);
 ExpectHeight33(t,761,"mix entry: excluded parent and hidden offscreen home bar retains 761");
 t=NewDetail33(761);t.c.activeBottomBar=t.bar;
 ExpectHeight33(t,761,"playlet entry: visible bar begins at parent edge, no second subtraction");
 t=NewDetail33(844);Tab33(t);ExpectHeight33(t,761,"fullscreen tab: actual 83 overlap only");
 t=NewDetail33(844);t.c.activeBottomBar=t.bar;ExpectHeight33(t,761,"fullscreen active bar: actual 83 overlap only");
 t=NewDetail33(800);t.c.activeBottomBar=t.bar;ExpectHeight33(t,761,"partly below parent: only 39 overlap, not full 83");
 t=NewDetail33(844);t.bar->_frame=CGRectMake(0,790,390,120);t.bar->_bounds.size=t.bar->_frame.size;
 t.c.activeBottomBar=t.bar;ExpectHeight33(t,790,"bar partly below window: only visible overlap");
 t=NewDetail33(844);t.bar->_frame=CGRectMake(0,600,390,50);t.bar->_bounds.size=t.bar->_frame.size;
 t.c.activeBottomBar=t.bar;ExpectHeight33(t,600,"floating panel: preserve uninterrupted viewport above panel");
 t=NewDetail33(844);t.bar->_frame.origin.y=100;t.c.activeBottomBar=t.bar;
 ExpectHeight33(t,844,"bar above viewport midpoint is not a bottom occluder");
 t=NewDetail33(844);t.view->_frame.origin.y=47;t.c.activeBottomBar=t.bar;
 ExpectHeight33(t,714,"nonzero view origin subtracts top exactly once");
 t=NewDetail33(700);t.parent->_frame=CGRectMake(19,70,390,700);
 t.parent->_bounds=CGRectMake(17,120,390,700);t.view->_frame=CGRectMake(17,160,390,333);
 t.bar->_frame=CGRectMake(19,650,390,120);t.bar->_bounds=CGRectMake(0,0,390,120);
 t.c.activeBottomBar=t.bar;ExpectHeight33(t,540,"active bar converted from window into offset parent bounds");
 t=NewDetail33(700);t.parent->_frame=CGRectMake(19,70,390,700);
 t.parent->_bounds=CGRectMake(17,120,390,700);t.view->_frame=CGRectMake(17,160,390,333);
 t.bar->_frame=CGRectMake(19,650,390,120);t.bar->_bounds=CGRectMake(0,0,390,120);Tab33(t);
 ExpectHeight33(t,540,"tab bar converted from window into offset parent bounds");
 t=NewDetail33(932);t.w->_bounds=CGRectMake(0,0,430,932);t.parent->_bounds.size.width=430;
 t.view->_frame.size.width=430;t.bar->_frame=CGRectMake(0,865,430,67);t.bar->_bounds.size=t.bar->_frame.size;
 t.c.activeBottomBar=t.bar;ExpectHeight33(t,865,"different width and 67-height bar, no device constants");
 t=NewDetail33(844);t.parent.transform=(CGAffineTransform){.a=1.1,.d=.8};
 t.bar->_frame.origin.y=640;t.c.activeBottomBar=t.bar;
 ExpectHeight33(t,800,"positive-axis scaled parent uses existing conversion adapter");
 t=NewDetail33(844);t.view->_frame=CGRectMake(200,0,190,333);
 t.bar->_frame=CGRectMake(0,761,195,83);t.bar->_bounds.size.width=195;t.c.activeBottomBar=t.bar;
 ExpectHeight33(t,844,"horizontal non-overlap inside same window is ignored");
 t=NewDetail33(844);t.view->_frame=CGRectMake(200,0,190,333);
 t.bar->_frame=CGRectMake(190,761,20,83);t.bar->_bounds.size.width=20;t.c.activeBottomBar=t.bar;
 ExpectHeight33(t,761,"partial horizontal overlap limits uninterrupted viewport");
 t=NewDetail33(844);UIViewController *ancestor=MakeController(t.parent);
 ancestor.activeBottomBar=t.bar;t.c.parentViewController=ancestor;
 ExpectHeight33(t,761,"ancestor active bar is found");
 t=NewDetail33(844);t.c.activeBottomBar=t.bar;
 UIView *tab=MakeView(CGRectMake(0,700,390,144),t.w,t.w);
 [(ReplayList *)[DYYYFullscreenCoordinator tabBars] addObject:tab];
 ExpectHeight33(t,761,"current page active bar takes priority over unrelated home tab");
 t=NewDetail33(844);Tab33(t);
 UIView *second=MakeView(CGRectMake(0,730,390,114),t.w,t.w);
 [(ReplayList *)[DYYYFullscreenCoordinator tabBars] addObject:second];
 ExpectHeight33(t,730,"multiple same-window tabs select upper actually blocking edge");
}
static void DetailVisibility33(void){
 for(NSUInteger mode=0;mode<10;mode++){
  Detail33 t=NewDetail33(844);
  if(mode==0)t.bar.hidden=YES;
  if(mode==1){UIView *p=MakeView(t.w.bounds,t.w,t.w);p.hidden=YES;t.bar.superview=p;}
  if(mode==2){t.bar->_testAlphaSet=YES;t.bar->_testAlpha=.005;}
  if(mode==3){UIView *p=MakeView(t.w.bounds,t.w,t.w);p->_testAlphaSet=YES;p->_testAlpha=.005;t.bar.superview=p;}
  if(mode==4)t.bar.window=MakeWindow(390,844);
  if(mode==5)t.bar.window=nil;
  if(mode==6)t.bar->_frame.origin.x=-390;
  if(mode==7)t.bar->_frame.origin.x=390;
  if(mode==8)t.bar->_frame.origin.y=844;
  if(mode==9){t.bar->_bounds.size.height=0;t.bar->_frame.size.height=0;}
  t.c.activeBottomBar=t.bar;ExpectHeight33(t,844,"hidden/offscreen/cross-window active bar ignored");
  t.c.activeBottomBar=nil;Tab33(t);ExpectHeight33(t,844,"hidden/offscreen/cross-window tab bar ignored");
 }
 Detail33 t=NewDetail33(844);t.c.activeBottomBar=t.bar;t.bar.hidden=YES;
 UIView *tab=MakeView(CGRectMake(0,800,390,44),t.w,t.w);
 [(ReplayList *)[DYYYFullscreenCoordinator tabBars] addObject:tab];
 ExpectHeight33(t,800,"hidden active bar falls back to visible same-window tab");
 t=NewDetail33(844);t.c.activeBottomBar=nil;ExpectHeight33(t,844,"no registered bar leaves full parent viewport");
}

static void DetailComments33(void){
 Detail33 t=NewDetail33(844);t.c.activeBottomBar=t.bar;
 ExpectHeight33(t,761,"closed comment initial normal viewport");
 DYYYFullscreenPlayerState *s=[DYYYFullscreenCoordinator state:t.view];
 CHECK(s.owner==t.c && s.closedInteractionSize.height==761 && s.closedInteractionSize.width==390,
       "closed normal viewport stored with current owner");
 CHECK(s.closedInteractionParent==t.parent && s.normalWindow==t.w,
       "closed viewport parent and window stored");
 gComment=YES;t.bar.hidden=YES;
 ExpectHeight33(t,761,"opening comment with hidden bar retains same-window closed size");
 CHECK(s.closedInteractionSize.height==761,"active comment never overwrites saved closed size");
 gComment=NO;t.bar.hidden=NO;
 ExpectHeight33(t,761,"comment dismissed/cancelled returns to same normal height");
 gComment=YES;SeedClosed(t.view,s,700);
 ExpectHeight33(t,700,"valid saved closed size overrides recalculated visible bar");
 SeedClosed(t.view,s,900);ExpectHeight33(t,844,"saved closed size clamped to current available height");
 for(NSUInteger mode=0;mode<7;mode++){
  t=NewDetail33(844);t.c.activeBottomBar=t.bar;s=[DYYYFullscreenCoordinator state:t.view];
  SeedClosed(t.view,s,500);gComment=YES;
  if(mode==0)s.normalWindow=MakeWindow(390,844);
  if(mode==1)s.layoutWindow=MakeWindow(390,844);
  if(mode==2)s.layoutWindowSize=CGSizeMake(390,843);
  if(mode==3)s.layoutSafeArea=(UIEdgeInsets){0,0,0,0};
  if(mode==4)s.closedInteractionParent=MakeView(t.parent.bounds,t.w,t.w);
  if(mode==5)s.closedInteractionParentBounds=CGRectMake(0,1,390,844);
  if(mode==6)s.closedInteractionSize=CGSizeZero;
  ExpectHeight33(t,761,"invalid saved context cannot freeze stale comment size");
  CHECK(s.closedInteractionSize.height!=761,"active comment recalculation does not replace invalid snapshot");
 }
 t=NewDetail33(844);gComment=YES;t.bar.hidden=YES;Tab33(t);
 ExpectHeight33(t,844,"comment first seen without valid closed snapshot uses current geometry");
 s=[DYYYFullscreenCoordinator state:t.view];
 CHECK(s.closedInteractionSize.height==0,"first-seen active comment does not save enlarged closed snapshot");
 gComment=NO;t.bar.hidden=NO;
 ExpectHeight33(t,761,"after comment closed, normal snapshot is saved again");
 CHECK(s.closedInteractionSize.height==761,"closed snapshot recovered after cancelled/closed comment");
}
static void DetailPaging33(void){
 CGFloat origins[]={0,844,1688,-844},offsets[]={0,250,900,0};
 for(NSUInteger i=0;i<4;i++){
  Detail33 t=NewDetail33(844);UITableView *pager=[UITableView new];
  InitView(pager,CGRectMake(0,0,390,844),t.w,t.w);pager.bounds=CGRectMake(0,offsets[i],390,844);
  UITableViewCell *cell=[UITableViewCell new];
  InitView(cell,CGRectMake(0,origins[i],390,844),pager,t.w);
  t.parent.superview=cell;t.c.activeBottomBar=t.bar;
  ExpectHeight33(t,761,"fixed bar follows paging cell across native scroll offsets");
 }
 Detail33 t=NewDetail33(844);UICollectionView *pager=[UICollectionView new];
 InitView(pager,CGRectMake(0,0,390,844),t.w,t.w);pager.bounds=CGRectMake(0,300,390,844);
 UICollectionViewCell *cell=[UICollectionViewCell new];InitView(cell,CGRectMake(0,844,390,844),pager,t.w);
 t.parent.superview=cell;Tab33(t);ExpectHeight33(t,761,"collection paging cell shares fixed-bar following logic");
}
static void DetailGuards33(void){
 Detail33 t=NewDetail33(844);t.view.window=nil;ExpectHeight33(t,333,"detached detail returns proposed height");
 t=NewDetail33(844);t.view.superview=nil;ExpectHeight33(t,333,"no parent returns proposed detail height");
 t=NewDetail33(844);t.parent->_bounds.size.height=NAN;ExpectHeight33(t,333,"invalid parent bounds return proposal");
 t=NewDetail33(844);t.view->_frame.size.width=0;ExpectHeight33(t,333,"invalid proposal width returns proposal");
 t=NewDetail33(844);t.view->_frame.origin.y=900;ExpectHeight33(t,333,"proposal beyond parent returns proposal");
 t=NewDetail33(844);t.c.parentViewController=t.c;ExpectHeight33(t,333,"detail controller self-cycle returns proposal");
 t=NewDetail33(844);UIViewController *a=MakeController(t.parent);t.c.parentViewController=a;a.parentViewController=t.c;
 ExpectHeight33(t,333,"detail two-controller cycle returns proposal");
 for(NSUInteger count=16;count<=17;count++){
  t=NewDetail33(844);UIViewController *last=t.c;
  for(NSUInteger n=1;n<count;n++){UIViewController *p=[UIViewController new];last.parentViewController=p;last=p;}
  ExpectHeight33(t,count==16?844:333,"detail parent chain exact 16 allowed, 17 conservative");
 }
 t=NewDetail33(761);t.c.eligible=NO;t.c.activeBottomBar=t.bar;t.bar.hidden=YES;
 ExpectHeight33(t,678,"unknown controller legacy still subtracts occupied hidden bar height");
 t=NewDetail33(844);t.c.eligible=NO;Tab33(t);gComment=YES;
 ExpectHeight33(t,761,"unknown controller comment path preserves legacy occupied-height rule");
 t=NewDetail33(844);t.c.eligible=NO;t.c.activeBottomBar=t.bar;t.bar.window=MakeWindow(390,844);
 ExpectHeight33(t,844,"unknown controller legacy ignores cross-window bars");
 t=NewDetail33(844);t.c.eligible=NO;ExpectHeight33(t,844,"unknown controller legacy no-bar height unchanged");
 t=NewDetail33(844);t.c.eligible=NO;t.view->_frame.origin.y=47;t.c.activeBottomBar=t.bar;
 ExpectHeight33(t,714,"unknown controller legacy frame origin preserved");
 t=NewDetail33(844);t.c.eligible=NO;t.view->_frame.origin.y=900;
 ExpectHeight33(t,0,"unknown controller legacy clamps negative available height");
}

static void ExpectYield33(UIView *view,UIViewController *controller,BOOL wanted,NSUInteger queries,const char *label){
 gTransitionQueries=gTransitionWalks=0;
 BOOL got=[DYYYFullscreenCoordinator shouldYieldNativeGeometryForView:view controller:controller];
 if(got!=wanted || gTransitionQueries!=queries)
  fprintf(stderr,"QUERY33 %s yield=%d want=%d calls=%lu wantCalls=%lu walks=%lu\n",
          label,got,wanted,gTransitionQueries,queries,gTransitionWalks);
 CHECK(got==wanted,label);
 CHECK(gTransitionQueries==queries,"transition getter external product calls exactly expected count");
}
static void TransitionQueries33(void){
 const NSUInteger lengths[]={1,2,8,16,17,40};
 for(NSUInteger feed=0;feed<2;feed++)for(NSUInteger target=0;target<3;target++)
 for(NSUInteger index=0;index<6;index++){
  Detail33 t=NewDetail33(844);NSUInteger length=lengths[index];
  [DYYYFullscreenCoordinator state:t.view].feedSubject=feed;
  UIViewController *last=t.c;
  for(NSUInteger n=1;n<length;n++){UIViewController *p=[UIViewController new];last.parentViewController=p;last=p;}
  if(target){Transition *tr=[Transition new];tr.targetTransform=target==1?CGAffineTransformIdentity:(CGAffineTransform){0,1,-1,0,0,0};last.transitionCoordinator=tr;}
  BOOL deep=length>16;
  BOOL expected=deep || target==2 || (feed&&target==1);
  ExpectYield33(t.view,t.c,expected,deep?0:1,"feed/nonfeed ancestor transition matrix with bounded parent depth");
  if(!deep)CHECK(gTransitionWalks==length,"single getter performs one ancestor walk, never triangular re-queries");
  printf("TRANSITION33 feed=%lu target=%lu depth=%lu yield=%d calls=%lu walks=%lu\n",feed,target,length,expected,gTransitionQueries,gTransitionWalks);
 }
 Detail33 t=NewDetail33(844);Transition *tr=[Transition new];tr.targetTransform=CGAffineTransformIdentity;
 t.c.transitionCoordinator=tr;[DYYYFullscreenCoordinator state:t.view].feedSubject=YES;
 ExpectYield33(t.view,nil,YES,1,"inferred controller feed identity transition yields with one query");
 t=NewDetail33(844);t.c.parentViewController=t.c;
 ExpectYield33(t.view,t.c,YES,0,"self-cycle controller conservatively yields before getter");
 t=NewDetail33(844);UIViewController *p=[UIViewController new];t.c.parentViewController=p;p.parentViewController=t.c;
 ExpectYield33(t.view,t.c,YES,0,"two-controller cycle conservatively yields before getter");
 t=NewDetail33(844);t.view.testController=nil;t.parent.testController=nil;
 ExpectYield33(t.view,nil,NO,0,"no available controller does not manufacture a transition");
 for(NSUInteger k=0;k<3;k++){
  Reset33();Feed f=NewFeed();UIScrollView *scroll=(UIScrollView *)f.table;
  scroll.tracking=k==0;scroll.dragging=k==1;scroll.decelerating=k==2;
  ExpectYield33(f.table,f.owner,YES,0,"tracking/dragging/decelerating feed yields before getter");
 }
 t=NewDetail33(844);gAnimation=.2;[DYYYFullscreenCoordinator state:t.view].feedSubject=YES;
 ExpectYield33(t.view,t.c,YES,0,"feed inherited animation yields early");
 [DYYYFullscreenCoordinator state:t.view].feedSubject=NO;
 ExpectYield33(t.view,t.c,NO,1,"nonfeed inherited animation alone preserves old non-yield behavior");
 t=NewDetail33(844);gMain=NO;ExpectYield33(t.view,t.c,YES,0,"off-main yields before transition query");
 t=NewDetail33(844);t.w.windowScene.interfaceOrientation=3;
 ExpectYield33(t.view,t.c,YES,0,"landscape orientation yields before getter");
 t=NewDetail33(844);t.w.bounds=CGRectMake(0,0,844,390);
 ExpectYield33(t.view,t.c,YES,0,"landscape dimensions yield before getter");
 t=NewDetail33(844);t.view.transform=(CGAffineTransform){1,0,0,1,3,0};
 ExpectYield33(t.view,t.c,YES,0,"nonidentity subject yields before getter");
 t=NewDetail33(844);t.parent.transform=(CGAffineTransform){NAN,0,0,1,0,0};
 ExpectYield33(t.view,t.c,YES,0,"nonfinite ancestor yields before getter");
 t=NewDetail33(844);t.parent.transform=(CGAffineTransform){0,1,-1,0,0,0};
 ExpectYield33(t.view,t.c,YES,0,"rotated ancestor yields before getter");
 t=NewDetail33(844);t.parent.transform=(CGAffineTransform){.a=1,.d=.8,.tx=9};
 ExpectYield33(t.view,t.c,NO,1,"positive ancestor scale/translation is retained");
 t=NewDetail33(844);UIView *last=t.parent;
 for(NSUInteger n=0;n<40;n++){UIView *v=MakeView(t.w.bounds,t.w,t.w);last.superview=v;last=v;}
 ExpectYield33(t.view,t.c,YES,0,"very deep view chain yields conservatively");
 t=NewDetail33(844);t.parent.superview=t.view;
 ExpectYield33(t.view,t.c,YES,0,"cyclic view chain yields conservatively");
 t=NewDetail33(844);t.view.window=nil;t.parent.window=nil;t.parent.superview=nil;
 ExpectYield33(t.view,t.c,NO,1,"off-window preload with valid parent preserves legal layout");
}
static void TransitionTokens33(void){
 for(NSUInteger cancel=0;cancel<2;cancel++){
  Reset33();Feed f=NewFeed();Transition *tr=[Transition new];tr.targetTransform=CGAffineTransformIdentity;
  NSUInteger epoch=[DYYYFullscreenCoordinator beginLiveTransition:f.owner coordinator:tr];
  ExpectYield33(f.table,f.owner,YES,0,"active live token yields before transition query");
  [DYYYFullscreenCoordinator endLiveTransition:f.owner epoch:epoch cancelled:cancel];
  ExpectYield33(f.table,f.owner,NO,1,"finish/cancel removes token and allows one getter query");
  Drain();
  NSUInteger newer=[DYYYFullscreenCoordinator beginLiveTransition:f.owner coordinator:tr];
  [DYYYFullscreenCoordinator endLiveTransition:f.owner epoch:epoch cancelled:cancel];
  ExpectYield33(f.table,f.owner,YES,0,"stale finish cannot unlock current live token");
  [DYYYFullscreenCoordinator endLiveTransition:f.owner epoch:newer cancelled:cancel];
  [DYYYFullscreenCoordinator leaveLiveTransition:f.owner];Drain();
  ExpectYield33(f.table,f.owner,NO,1,"leave invalidates restoration without stuck live gate");
 }
}
#include "../native_extra.inc"
#define PHASE33(fn) do{NSUInteger c=checks,f=failures;fn();printf("PHASE33 %s checks=%lu failures=%lu\n",#fn,checks-c,failures-f);}while(0)
int main(void){
 RunFrozenCases();NSUInteger before=checks,bad=failures;
 PHASE33(DetailGeometry33);PHASE33(DetailVisibility33);PHASE33(DetailComments33);
 PHASE33(DetailPaging33);PHASE33(DetailGuards33);
 PHASE33(TransitionQueries33);PHASE33(TransitionTokens33);PHASE33(NativeReceipt33);
 printf("LAYOUT33 checks=%lu failures=%lu added=%lu added_failures=%lu\n",checks,failures,checks-before,failures-bad);
 return failures?1:0;
}
