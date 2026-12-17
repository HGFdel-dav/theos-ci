#import "DYYYPlaybackLayoutDiagnostic.h"
#ifndef DYYY_PLAYBACK_DIAG_TEST
#import "DYYYRotationTrace.h"
#import <objc/runtime.h>
#import <QuartzCore/QuartzCore.h>
extern void DYYYNSLog(NSString *,...);
#endif
/* Weak-only registry; emitted snapshots are value-only records. */
typedef struct { __weak UIView *view;unsigned ident;double last[9]; } D30Slot;
typedef struct { __weak UIWindow *window;unsigned ident; } D30WindowSlot;
static D30Slot gD30Slots[D30_VIEW_SLOTS];
static D30WindowSlot gD30Windows[D30_WINDOW_SLOTS];
static D30Budget gD30Budget;
static _Thread_local DYYYPlaybackDiagScope *gD30Current;
static unsigned gD30NextView,gD30NextWindow;
static uint64_t gD30Sequence;
static BOOL gD30Reading;
static double gD30GateCheck=-1;
static BOOL gD30GateEnabled;
static BOOL gD30DetailQuotaOpened;
static __weak UIView *gD30DetailInteractionView;
#ifdef DYYY_PLAYBACK_DIAG_TEST
static BOOL gD30TestEnabled=YES;
static double gD30TestTime=10;
static void (*gD30TestEnqueue)(D30Record);
static void (*gD30TestUtility)(D30Record);
static void (*gD30TestSink)(const D30Record *,const char *);
#endif
static double D30Now(void);
static BOOL D30EnabledFresh(void) {
 if(![NSThread isMainThread])return NO;
#ifdef DYYY_PLAYBACK_DIAG_TEST
 return gD30TestEnabled;
#else
 return DYYYRotationTraceEnabled();
#endif
}
static BOOL D30Enabled(void) {
 if (![NSThread isMainThread]) return NO;
 double now=D30Now();
 if(isfinite(now)&&gD30GateCheck>=0&&now>=gD30GateCheck&&now-gD30GateCheck<0.25)return gD30GateEnabled;
 gD30GateCheck=now;
#ifdef DYYY_PLAYBACK_DIAG_TEST
 gD30GateEnabled=gD30TestEnabled;
#else
 gD30GateEnabled=DYYYRotationTraceEnabled();
#endif
 return gD30GateEnabled;
}
static double D30Now(void) {
#ifdef DYYY_PLAYBACK_DIAG_TEST
 return gD30TestTime;
#else
 return CACurrentMediaTime();
#endif
}
static unsigned D30WindowID(UIWindow *window) {
 if (!window) return 0;
 for(unsigned i=0;i<D30_WINDOW_SLOTS;i++) if(gD30Windows[i].window==window) return gD30Windows[i].ident;
 for(unsigned i=0;i<D30_WINDOW_SLOTS;i++) if(!gD30Windows[i].window){gD30Windows[i].window=window;gD30Windows[i].ident=++gD30NextWindow;return gD30Windows[i].ident;}return 0;
}
static D30Rect D30CGRect(CGRect r) {return D30MakeRect(r.origin.x,r.origin.y,r.size.width,r.size.height);}
static void D30ViewClass(char *out,id view) {D30Class(out,view?class_getName(object_getClass(view)):NULL);}
static BOOL D30IsUIViewObject(id object) {
 if(!object)return NO;
 Class target=[UIView class];
 for(Class type=object_getClass(object);type;type=class_getSuperclass(type))if(type==target)return YES;
 return NO;
}
static D30View D30ReadView(UIView *view,UIWindow *window) {
 D30View r;memset(&r,0,sizeof(r));if(!view)return r;
 r.present=1;D30ViewClass(r.cls,view);
 @try {
  r.hidden=view.hidden;CGFloat alpha=view.alpha;r.alphaKnown=isfinite(alpha);r.alphaVisible=r.alphaKnown&&alpha>=0.01;
  CGAffineTransform transform=view.transform;
  if(CGAffineTransformIsIdentity(transform))r.local=D30CGRect(view.frame);
  CGRect bounds=view.bounds;r.bounds=D30CGRect(bounds);
  if(window&&view.window==window)r.window=D30CGRect([view convertRect:bounds toView:window]);
 } @catch(__unused NSException *e) {r.error=1;r.window.valid=0;}
 return r;
}
static void D30ReadOwners(D30Record *r,UIView *view,UIViewController *owner) {
 @try {
  if(!owner){
   UIResponder *node=view;
   for(unsigned i=0;node&&i<32;i++){node=node.nextResponder;if([node isKindOfClass:[UIViewController class]]){owner=(UIViewController *)node;break;}}
  }
  UIViewController *seen[D30_OWNER_MAX]={nil};unsigned count=0;
  for(;owner&&count<D30_OWNER_MAX;owner=owner.parentViewController){
   for(unsigned j=0;j<count;j++)if(seen[j]==owner){r->ownerCycle=1;return;}
   seen[count]=owner;D30ViewClass(r->owners[count],owner);count++;r->ownerCount=count;
  }r->ownerTruncated=owner!=nil;
 }@catch(__unused NSException *e){r->sourceError=1;}
}
static unsigned D30NodeKind(UIView *view,const D30View *r,UIWindow *window) {
 if(!strcmp(r->cls,"AWEFeedProgressSlider"))return 1;
 if(!strcmp(r->cls,"AWEPlayInteractionProgressContainerView")||!strcmp(r->cls,"AWEDPlayerProgressContainerView"))return 2;
 if(!strcmp(r->cls,"AWEMixVideoPanelMoreView"))return 3;
 if(r->window.valid&&window){
  CGRect w=window.bounds;
  if(r->window.y>=CGRectGetMidY(w)&&r->window.w>=w.size.width*.5&&r->window.h<=w.size.height*.25)return 5;
 }return 0;
}
/* Parent-root only: never UIWindow or a scrolling root. Candidate does not mean
   the real collection entry. Depth 0..4 means at most FIVE node levels. */
static void D30Scan(D30Record *r,UIView *anchor,UIWindow *window) {
 @try {
  UIView *root=anchor;r->anchorPresent=root!=nil;
  if(!root||!window||root==window||root.window!=window||[root isKindOfClass:[UIWindow class]]){r->scanTruncated=root!=nil;return;}
  UIView *queue[D30_SCAN_MAX]={root};unsigned parents[D30_SCAN_MAX]={0},depths[D30_SCAN_MAX]={0};unsigned count=1;
  for(unsigned i=0;i<count&&i<D30_SCAN_MAX;i++){
   UIView *v=queue[i];r->scanned++;
   D30View row=D30ReadView(v,window);unsigned kind=D30NodeKind(v,&row,window);
   if(kind==1||kind==2)r->sliderKnown=1;
   if(kind==3)r->entryKnown=1; /* exact MoreView class only, not proven scene identity */
   if(kind==5)r->geometryOnly=1;
   if(kind){
    if(r->nodeCount<D30_NODE_MAX){row.node=i+1;row.parent=parents[i];row.depth=depths[i];row.kind=kind;r->nodes[r->nodeCount++]=row;}
    else r->scanTruncated=1;
   }
   if([v isKindOfClass:[UIScrollView class]]||strstr(row.cls,"Player")||strstr(row.cls,"Metal")){r->scanTruncated=1;continue;}
   NSArray *children=v.subviews;
   if(depths[i]>=D30_SCAN_DEPTH){if(children.count)r->scanTruncated=1;continue;}
   unsigned examined=0;
   for(UIView *child in children){
    if(++examined>D30_CHILD_MAX||count>=D30_SCAN_MAX){r->scanTruncated=1;break;}
    if(child.superview!=v){r->scanError=1;continue;}
    BOOL duplicate=NO;for(unsigned j=0;j<count;j++)if(queue[j]==child){duplicate=YES;break;}
    if(duplicate){r->scanCycle=1;continue;}
    queue[count]=child;parents[count]=i+1;depths[count]=depths[i]+1;count++;
   }
  }
 }@catch(__unused NSException *e){r->scanError=1;}
}
static BOOL D30IsDetailOwner(UIView *view,UIViewController *owner) {
 @try {
  if(!owner){UIResponder *node=view;for(unsigned i=0;node&&i<32;i++){node=node.nextResponder;if([node isKindOfClass:[UIViewController class]]){owner=(UIViewController *)node;break;}}}
  for(unsigned i=0;owner&&i<16;i++,owner=owner.parentViewController){
   const char *name=class_getName(object_getClass(owner));
   if(name&&strstr(name,"AwemeDetail"))return YES;
  }
 }@catch(__unused NSException *e){}
 return NO;
}
static BOOL D30RecordIsDetail(const D30Record *r) {
 for(unsigned i=0;i<r->ownerCount&&i<D30_OWNER_MAX;i++)if(strstr(r->owners[i],"AwemeDetail"))return YES;
 return NO;
}
/* Read-only bottom probes: three fixed points, never a geometry write. A hit
   only names a generic class; it is a candidate, not proof of the entry view. */
static void D30HitProbe(D30Record *r,UIView *view,UIWindow *window) {
 @try {
  if(!window||!view||view.window!=window)return;
  CGRect b=window.bounds;double h=b.size.height,w=b.size.width;
  if(!(h>=200&&w>=100))return;
  const double fy[3]={0.908,0.93,0.958};
  for(unsigned i=0;i<3&&r->hitCount<D30_HIT_MAX;i++){
   UIView *hit=[window hitTest:CGPointMake(b.origin.x+w*0.5,b.origin.y+h*fy[i]) withEvent:nil];
   if(!hit||hit==window)continue;
   D30View row=D30ReadView(hit,window);
   if(!row.window.valid)continue;
   BOOL duplicate=NO;
   for(unsigned j=0;j<r->hitCount;j++)if(!strcmp(r->hits[j].cls,row.cls)&&fabs(r->hits[j].window.x-row.window.x)<0.5&&fabs(r->hits[j].window.y-row.window.y)<0.5&&fabs(r->hits[j].window.w-row.window.w)<0.5&&fabs(r->hits[j].window.h-row.window.h)<0.5){duplicate=YES;break;}
   if(duplicate)continue;
   row.kind=7;row.node=r->hitCount+1;row.depth=0;
   r->hits[r->hitCount++]=row;
  }
 }@catch(__unused NSException *e){r->readError=1;}
}
static void D30Cancel(DYYYPlaybackDiagScope *s) {
 if(!s->active)return;
 /* Counts are ATTEMPT budgets, never refunded: repeated cancellation cannot
    turn the process limit into unlimited geometry reads. */
 D30Release(&gD30Budget);s->active=0;
}
void DYYYPlaybackDiagBegin(DYYYPlaybackDiagScope *s,UIView *view,UIViewController *owner,unsigned role) {
 s->previous=gD30Current;s->active=0;s->view=nil;s->window=nil;gD30Current=s->previous;
 if(![NSThread isMainThread]||gD30Reading||role<1||role>7)return;
 @try {
  if(!D30Enabled()||!view)return;
  /* One bounded refill for the detail page: the feed can exhaust both counters
     before a detail visit. Pending stays untouched and this can happen once. */
  if(!gD30DetailQuotaOpened&&D30IsDetailOwner(view,owner)){
   gD30DetailQuotaOpened=YES;gD30Budget.total=0;memset(gD30Budget.roles,0,sizeof(gD30Budget.roles));
  }
  if(gD30Budget.total>=D30_TOTAL_MAX||gD30Budget.roles[role]>=D30_ROLE_MAX)return;
  double now=D30Now();if(!isfinite(now)||now<0)return;
  unsigned slot=D30_VIEW_SLOTS;
  for(unsigned i=0;i<D30_VIEW_SLOTS;i++)if(gD30Slots[i].view==view){slot=i;break;}
  if(slot==D30_VIEW_SLOTS)for(unsigned i=0;i<D30_VIEW_SLOTS;i++)if(!gD30Slots[i].view){slot=i;gD30Slots[i].view=view;gD30Slots[i].ident=++gD30NextView;memset(gD30Slots[i].last,0,sizeof(gD30Slots[i].last));break;}
  if(slot==D30_VIEW_SLOTS||now-gD30Slots[slot].last[role]<D30_INTERVAL)return;
  if(!D30Reserve(&gD30Budget,role))return;
  s->active=1;s->slot=slot;s->view=view;gD30Slots[slot].last[role]=now;
  memset(&s->record,0,sizeof(s->record));s->record.role=role;s->record.mono=now;s->record.sequence=++gD30Sequence;s->record.viewID=gD30Slots[slot].ident;
  gD30Reading=YES;
  s->window=view.window;s->record.windowID=D30WindowID(s->window);
  s->record.before=D30ReadView(view,s->window);s->record.parent=D30ReadView(view.superview,s->window);
  D30ReadOwners(&s->record,view,owner);
  gD30Current=s;
 }@catch(__unused NSException *e){D30Cancel(s);}
 @finally{gD30Reading=NO;}
}
void DYYYPlaybackDiagBeginControllerRole(DYYYPlaybackDiagScope *s,UIViewController *owner,unsigned role) {
 UIView *view=nil;
 @try{if(!gD30Reading&&D30Enabled())view=owner.viewIfLoaded;}@catch(__unused NSException *e){}
 DYYYPlaybackDiagBegin(s,view,owner,role);
}
void DYYYPlaybackDiagBeginController(DYYYPlaybackDiagScope *s,UIViewController *owner) {
 DYYYPlaybackDiagBeginControllerRole(s,owner,D30Interaction);
}
void DYYYPlaybackDiagRoute(DYYYPlaybackDiagScope *s,unsigned route) {if(s&&s->active)s->record.route=route;}
void DYYYPlaybackDiagProposal(DYYYPlaybackDiagScope *s,CGRect frame) {if(s&&s->active)s->record.proposal=D30CGRect(frame);}
void DYYYPlaybackDiagForward(DYYYPlaybackDiagScope *s,CGRect frame) {if(s&&s->active)s->record.outgoing=D30CGRect(frame);}
void DYYYPlaybackDiagGuideReached(DYYYPlaybackDiagScope *s) {if(s&&s->active)s->record.guideReached=1;}
void DYYYPlaybackDiagCurrentRoute(unsigned route) {DYYYPlaybackDiagScope *s=gD30Current;if(s&&s->active)s->record.route=route;}
void DYYYPlaybackDiagCurrentProposal(CGRect frame) {DYYYPlaybackDiagScope *s=gD30Current;if(s&&s->active)s->record.proposal=D30CGRect(frame);}
void DYYYPlaybackDiagFlag(unsigned flag) {DYYYPlaybackDiagScope *s=gD30Current;if(s&&s->active)s->record.branchFlags|=flag;}
void DYYYPlaybackDiagSource(NSString *source) {
 DYYYPlaybackDiagScope *s=gD30Current;
 if(!s||!s->active||gD30Reading||![NSThread isMainThread]||s->record.sourceObserved)return;
 @try{
  gD30Reading=YES;s->record.sourceObserved=1;
  if(!source){s->record.source=0;return;}
  if(![source isKindOfClass:[NSString class]]){s->record.sourceError=1;return;}
  /* Only compare against fixed literals. Never UTF8-copy an unknown value. */
  NSString *const names[]={@"homepage_hot",@"mix_video",@"co_play_watch",@"search_result",@"general_search",@"search_ecommerce",@"close_friends_moment",@"offline_mode",@"challenge",@"general_search_scan",@"chat"};
  s->record.source=12;
  for(unsigned i=0;i<11;i++)if([source isEqualToString:names[i]]){s->record.source=i+1;break;}
 }@catch(__unused NSException *e){s->record.sourceError=1;}
 @finally{gD30Reading=NO;}
}
void DYYYPlaybackDiagBar(UIView *bar,unsigned rule) {
 DYYYPlaybackDiagScope *s=gD30Current;
 if(!s||!s->active||gD30Reading||![NSThread isMainThread])return;
 @try {
  gD30Reading=YES;
  if(s->record.barCount>=3){s->record.barOverflow=1;return;}
  unsigned i=s->record.barCount++;s->record.bars[i].rule=rule;s->record.bars[i].view=D30ReadView(bar,s->window);
 }@catch(__unused NSException *e){s->record.readError=1;}
 @finally{gD30Reading=NO;}
}
void DYYYPlaybackDiagNative(unsigned rule,UIView *bar) {
 DYYYPlaybackDiagScope *s=gD30Current;
 if(!s||!s->active||gD30Reading||![NSThread isMainThread])return;
 s->record.nativeRule=rule;if(bar)DYYYPlaybackDiagBar(bar,D30ActiveRect);
}
CGFloat DYYYPlaybackDiagHeight(UIView *bar,unsigned rule,CGFloat value) {
 DYYYPlaybackDiagScope *s=gD30Current;
 unsigned old=s&&s->active?s->record.barCount:3;
 DYYYPlaybackDiagBar(bar,rule);
 if(s&&s->active&&s->record.barCount>old&&old<3&&isfinite(value)){
  s->record.bars[old].valueKnown=1;s->record.bars[old].value=value;
 }
 return value; /* unchanged caller-supplied scalar; no extra return getter */
}
static void D30Output(D30Record copy) {
 @try {
  char line[D30_LINE_CAP];size_t n=D30Format(&copy,line,sizeof(line));
  if(n){
#ifdef DYYY_PLAYBACK_DIAG_TEST
   if(gD30TestSink)gD30TestSink(&copy,line);
#else
   DYYYNSLog(@"%s",line);
#endif
  }
 }@catch(__unused NSException *e){}
 @finally{D30Release(&gD30Budget);}
}
static void D30Handoff(D30Record copy) {
 BOOL handed=NO;
 @try {
  if(!D30EnabledFresh())return;
  /* This is the last UI-thread switch check. Once handed off, an in-flight
     value-only record MAY finish; no background UIKit/defaults access. */
#ifdef DYYY_PLAYBACK_DIAG_TEST
  if(gD30TestUtility)gD30TestUtility(copy);else D30Output(copy);
#else
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{D30Output(copy);});
#endif
  handed=YES;
 }@catch(__unused NSException *e){}
 @finally{if(!handed)D30Release(&gD30Budget);}
}
void DYYYPlaybackDiagFinish(DYYYPlaybackDiagScope *s) {
 gD30Current=s->previous;
 if(!s->active)return;
 BOOL handed=NO;
 @try {
  if(!D30Enabled()){D30Cancel(s);return;}
  gD30Reading=YES;UIView *view=s->view;UIWindow *window=s->window;
  s->record.windowChanged=(view.window!=window);
  s->record.after=D30ReadView(view,window);
  if(s->record.before.local.valid&&s->record.after.local.valid){
   D30Rect a=s->record.before.local,b=s->record.after.local;
   s->record.frameChanged=fabs(a.x-b.x)>0.25||fabs(a.y-b.y)>0.25||fabs(a.w-b.w)>0.25||fabs(a.h-b.h)>0.25;
  }
  if(!s->record.windowChanged&&D30RecordIsDetail(&s->record))D30HitProbe(&s->record,view,window);
  if(s->record.role==D30Interaction&&!s->record.windowChanged)D30Scan(&s->record,view,window);
  gD30Reading=NO;
  D30Record copy=s->record;
  if(copy.role==D30Interaction&&D30RecordIsDetail(&copy))gD30DetailInteractionView=view;
#ifdef DYYY_PLAYBACK_DIAG_TEST
  if(gD30TestEnqueue)gD30TestEnqueue(copy);else D30Handoff(copy);
#else
  dispatch_async(dispatch_get_main_queue(),^{D30Handoff(copy);});
#endif
  handed=YES;s->active=0;
 }@catch(__unused NSException *e){}
 @finally{gD30Reading=NO;if(s->active&&!handed)D30Cancel(s);s->active=0;}
}
void DYYYPlaybackDiagObserveOwned(UIView *view,UIViewController *owner,unsigned role) {
 DYYYPlaybackDiagScope s;
 DYYYPlaybackDiagBegin(&s,view,owner,role);
 @try{DYYYPlaybackDiagRoute(&s,D30LayoutObserved);}
 @finally{DYYYPlaybackDiagFinish(&s);}
}
void DYYYPlaybackDiagObserve(UIView *view,unsigned role) {
 DYYYPlaybackDiagObserveOwned(view,nil,role);
}
BOOL DYYYPlaybackDiagCanProbeSlider(void) {
 if(!D30Enabled())return NO;
 static double last=-1;static unsigned attempts=0;
 double now=D30Now();if(!isfinite(now)||attempts>=12||(last>=0&&now-last<1.0))return NO;
 last=now;attempts++;return YES;
}

void DYYYPlaybackDiagSliderValue(id value,id owner) {
 (void)owner;
 if(![NSThread isMainThread]||!D30Enabled())return;
 static double last=-1;static unsigned attempts=0;
 double now=D30Now();if(!isfinite(now)||attempts>=24||(last>=0&&now-last<1.0))return;
 last=now;attempts++;
 if(!D30Reserve(&gD30Budget,D30Relation))return;
 D30Record r;memset(&r,0,sizeof(r));r.role=D30Relation;r.route=D30LayoutObserved;r.sequence=++gD30Sequence;r.mono=now;
 r.sliderPresent=value!=nil;
 @try {
  if(value){D30ViewClass(r.sliderClass,value);
   if(D30IsUIViewObject(value)){r.sliderIsView=1;UIView *view=(UIView *)value;UIWindow *window=view.window;r.windowID=D30WindowID(window);r.before=D30ReadView(view,window);r.after=r.before;}
  }
 }@catch(__unused NSException *e){r.readError=1;}
 dispatch_async(dispatch_get_main_queue(),^{D30Handoff(r);});
}
NSString *DYYYPlaybackDiagSourceValue(NSString *source) {DYYYPlaybackDiagSource(source);return source;}
/* Called from the UIView setFrame hook before the original call. Only a view
   already recorded as the detail interaction layer is observed; the proposal
   is copied into the value-only record, never applied or rewritten. */
void DYYYPlaybackDiagDetailSetFrame(UIView *view,CGRect frame) {
 if(!view||view!=gD30DetailInteractionView)return;
 DYYYPlaybackDiagScope s;
 DYYYPlaybackDiagBegin(&s,view,nil,D30Relation);
 if(!s.active)return;
 @try {
  DYYYPlaybackDiagRoute(&s,D30DetailSetFrame);
  DYYYPlaybackDiagProposal(&s,frame);
 } @finally {DYYYPlaybackDiagFinish(&s);}
}
