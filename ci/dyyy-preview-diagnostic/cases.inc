/* Direct registration isolates the real update/selection methods. The unchanged
   462-case suite separately exercises the pre-stream registration/queue paths. */
static unsigned d28BoundsReads,d28Conversions,d28ConversionReads;
@interface D28CountStack:IESLiveStackView @end
@implementation D28CountStack
- (CGRect)bounds { d28BoundsReads++;return _bounds; }
- (CGRect)convertRect:(CGRect)rect toView:(UIView *)view {
 unsigned before=d28BoundsReads;d28Conversions++;
 CGRect converted=[super convertRect:rect toView:view];
 d28ConversionReads+=d28BoundsReads-before;
 return converted;
}
@end
static void D28Register(LiveCard27 f,UIView *root){
 // Keep the table's valid registered anchor independent from the root under
 // rejection test; registration normally sets this before queuing the update.
 UIView *anchor=PAdd([AWEElementStackView new],f.page,CGRectMake(0,450,1,1));
 [DYYYFullscreenCoordinator state:f.table].previewAnchor=anchor;
 DYYYFullscreenPlayerState *batch=[DYYYFullscreenCoordinator state:f.page];
 batch.previewController=f.pre;batch.previewList=f.table;batch.previewRoots=[NSHashTable weakObjectsHashTable];
 [batch.previewRoots addObject:root];[DYYYFullscreenCoordinator state:root].previewPage=f.page;
}
static void D28AddRoot(LiveCard27 f,UIView *root){
 DYYYFullscreenPlayerState *batch=[DYYYFullscreenCoordinator state:f.page];
 [batch.previewRoots addObject:root];[DYYYFullscreenCoordinator state:root].previewPage=f.page;
}
static void D28Update(LiveCard27 f){[DYYYFullscreenCoordinator updatePreviewContent:f.page];}
static void D28Rejected(LiveCard27 f,unsigned reason){
 d28CaseCount++;D28Update(f);DYYYPreviewDiagRecord *r=D28Find(reason);
 CHECK(r!=NULL,"D28 exact first rejection captured");
 CHECK(r&&r->category==reason/100,"D28 rejection category corresponds to reason");
 CHECK(!f.stack->previewWrites&&!f.inner->previewWrites,"D28 rejected root has no new layout write");
 CHECK(!DYYYPreviewDiagCurrent()&&!gDYYYPreviewDiagBudget.pending,"D28 rejection restores scope and releases queue");
 if(!r)fprintf(stderr,"D28_EXPECTED reason=%u found=%u\n",reason,d28RecordCount?d28Records[0].reason:0);
}
static void D28RunDiagnosticCases(void){
 LiveCard27 f;DYYYFullscreenPlayerState *s;DYYYPreviewDiagRecord *r;
 // Normal content still moves and records the actual foreground/adjusted boxes.
 f=Card27(844,83,NO);D28Prepare(1);D28Register(f,f.stack);D28Update(f);d28CaseCount++;
 r=D28Find(DYYYPreviewReasonAccepted);
 CHECK(r&&r->category==0,"D28 accepted measured root recorded");
 CHECK(PBottom(f.label)==761&&f.stack->previewWrites==1,"D28 diagnostics do not inhibit normal adjustment");
 CHECK(r&&(r->mask&DYYYPreviewMaskForeground)&&(r->mask&DYYYPreviewMaskAdjusted),"D28 measured geometry marked present");
 CHECK(d28LastTimeValid&&d28LastTime==12.5&&d28LastBatch==1,"D28 actual capture clock and batch ID recorded");
 CHECK(r&&r->nodes>0&&r->nodes<=32&&r->foreground_hits>0,"D28 actual traversal counts recorded");
 CHECK(r&&!strcmp(r->root_class,"IESLiveStackView")&&!strcmp(r->parent_class,"UITableViewCell"),"D28 real class relationships sampled");
 // State gates, using real associated state rather than a separate selection model.
 for(unsigned kind=0;kind<3;kind++){
  f=Card27(844,83,NO);D28Prepare(1);D28Register(f,f.stack);s=[DYYYFullscreenCoordinator state:f.stack];
  if(kind==0)objc_setAssociatedObject(f.stack,@selector(state:),nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  if(kind==1)s.applying=YES;if(kind==2)s.previewPage=f.host;
  D28Rejected(f,kind==0?DYYYPreviewReasonStateMissing:kind==1?DYYYPreviewReasonApplying:DYYYPreviewReasonPageMismatch);
  r=d28RecordCount?&d28Records[0]:NULL;
  CHECK(r&&!(r->mask&DYYYPreviewMaskNodes)&&!(r->mask&DYYYPreviewMaskForeground),"D28 unmeasured counters not presented as measured zero");
 }
 // Root qualification and owner checks preserve original short-circuit order.
 for(unsigned kind=0;kind<10;kind++){
  f=Card27(844,83,NO);D28Prepare(1);D28Register(f,f.stack);unsigned reason=0;
  switch(kind){
   case 0:f.bar.hidden=YES;reason=DYYYPreviewReasonStrip;break;
   case 1:f.stack.superview=nil;reason=DYYYPreviewReasonParentMissing;break;
   case 2:{UIView *outer=PAdd([IESLiveStackView new],f.page,f.stack.frame);f.stack.superview=outer;reason=DYYYPreviewReasonRootMismatch;break;}
   case 3:f.stack.testController=f.owner;reason=DYYYPreviewReasonOwnerMismatch;break;
   case 4:f.stack.window=nil;reason=DYYYPreviewReasonAnchorWindow;break;
   case 5:f.stack.hidden=YES;reason=DYYYPreviewReasonHidden;break;
   case 6:f.stack.transform=(CGAffineTransform){0,0,0,1,0,0};reason=DYYYPreviewReasonScaleA;break;
   case 7:f.stack.transform=(CGAffineTransform){1,1,0,1,0,0};reason=DYYYPreviewReasonTransformB;break;
   case 8:f.stack.transform=(CGAffineTransform){1,0,0,1,NAN,0};reason=DYYYPreviewReasonTranslateX;break;
   case 9:{UIView *scroll=PAdd([UIScrollView new],f.page,f.stack.frame);f.stack.superview=scroll;reason=DYYYPreviewReasonAncestorScroll;break;}
  }
  D28Rejected(f,reason);
 }
 // The reasons observed in the actual bounded traversal, including hidden media.
 for(unsigned kind=0;kind<9;kind++){
  f=Card27(844,83,NO);D28Prepare(1);D28Register(f,f.stack);unsigned reason=0;
  switch(kind){
   case 0:PAdd([TTPlayerView2 new],f.stack,f.stack.bounds);reason=DYYYPreviewReasonPlayer;break;
   case 1:{UIView *media=PAdd([TTPlayerView2 new],f.stack,f.stack.bounds);media.hidden=YES;reason=DYYYPreviewReasonPlayer;break;}
   case 2:PAdd([HTSLive4LayerContainerView new],f.stack,f.stack.bounds);reason=DYYYPreviewReasonLive;break;
   case 3:PAdd([UIScrollView new],f.stack,f.stack.bounds);reason=DYYYPreviewReasonScroll;break;
   case 4:f.label.window=MakeWindow(390,844);reason=DYYYPreviewReasonNodeWindow;break;
   case 5:for(unsigned i=0;i<30;i++)PAdd([UIView new],f.stack,CGRectMake(0,0,1,1));reason=DYYYPreviewReasonNodeLimit;break;
   case 6:f.button.superview=f.page;reason=DYYYPreviewReasonChildParent;break;
   case 7:f.stack->_children=ReplayCollection();reason=DYYYPreviewReasonNoForegroundWidth;break;
   case 8:f.button.hidden=YES;f.inner.hidden=YES;reason=DYYYPreviewReasonNoForegroundWidth;break;
  }
  D28Rejected(f,reason);r=D28Find(reason);
  CHECK(r&&(r->mask&DYYYPreviewMaskNodes)&&r->nodes<=32&&r->queued_nodes<=32,"D28 bounded traversal statistics recorded");
 }
 // Finite union bounds are distinct from an absent/invalid measurement.
 for(unsigned kind=0;kind<5;kind++){
  f=Card27(844,83,NO);D28Prepare(1);D28Register(f,f.stack);unsigned reason=0;
  if(kind==0){f.stack->_frame.origin.x+=2000;reason=DYYYPreviewReasonOutsideWindow;}
  if(kind==1){f.stack->_frame.origin.y-=400;reason=DYYYPreviewReasonMidline;}
  if(kind==2){f.label->_frame.origin.y+=30;reason=DYYYPreviewReasonScreenBottom;}
  if(kind==3){f.stack->_center.x=NAN;reason=DYYYPreviewReasonCenterX;}
  if(kind==4){f.stack->_center.y=NAN;reason=DYYYPreviewReasonCenterY;}
  D28Rejected(f,reason);
 }
 // OFF and off-main collection cannot consume budget or read new geometry.
 for(unsigned kind=0;kind<2;kind++){
  f=Card27(844,83,NO);D28Prepare(kind?1:0);D28Register(f,f.stack);
  if(kind)gDYYYPreviewDiagTestMainThread=0;
  D28Update(f);d28CaseCount++;
  CHECK(!d28RecordCount&&!gDYYYPreviewDiagBudget.batches,"D28 disabled and off-main diagnostic never record");
  CHECK(PBottom(f.label)==761,"D28 diagnostic disabled does not disable layout");
  gDYYYPreviewDiagTestMainThread=1;
 }
 // Failures in collection are not failures in the original product logic.
 for(unsigned fault=1;fault<=8;fault*=2){
  f=Card27(844,83,NO);D28Prepare(1);D28Register(f,f.stack);gDYYYPreviewDiagTestFault=fault;
  D28Update(f);d28CaseCount++;
  CHECK(PBottom(f.label)==761&&!DYYYPreviewDiagCurrent()&&!gDYYYPreviewDiagBudget.pending,"D28 diagnostic exception cannot alter layout or leak context");
  if(fault==2){r=D28Find(DYYYPreviewReasonAccepted);CHECK(r&&(r->mask&DYYYPreviewMaskSamplingError),"D28 sampling failure explicitly marked");}
  gDYYYPreviewDiagTestFault=0;
 }
 // An original setter exception still propagates; diagnostic finally only cleans.
 f=Card27(844,83,NO);D28Prepare(1);D28Register(f,f.stack);f.stack->_throwWrite=YES;BOOL threw=NO;
 @try{D28Update(f);}@catch(NSException *e){(void)e;threw=YES;}d28CaseCount++;
 CHECK(threw&&!DYYYPreviewDiagCurrent()&&!gDYYYPreviewDiagBudget.pending,"D28 original exception preserved and context cleared");
 CHECK(![DYYYFullscreenCoordinator state:f.stack].applying,"D28 original applying finally preserved");
 D28Update(f);CHECK(PBottom(f.label)==761,"D28 next native event works after original exception");
 // Nested and disabled scopes cannot overwrite the suspended outer root record.
 f=Card27(844,83,NO);D28Prepare(1);D28Register(f,f.stack);
 DYYYPreviewDiagScope outer;DYYYPreviewDiagEnter(&outer);DYYYPreviewDiagRoot(f.stack,f.page);
 DYYYPreviewDiagMark(DYYYPreviewReasonApplying);gDYYYPreviewDiagTestEnabled=0;
 D28Update(f);d28CaseCount++;
 CHECK(DYYYPreviewDiagCurrent()==&outer&&outer.record->reason==DYYYPreviewReasonApplying,"D28 disabled nested update restores outer context");
 gDYYYPreviewDiagTestEnabled=1;D28Update(f);
 CHECK(DYYYPreviewDiagCurrent()==&outer&&outer.record->reason==DYYYPreviewReasonApplying,"D28 enabled nested update cannot replace first outer rejection");
 DYYYPreviewDiagLeave(&outer);
 CHECK(!DYYYPreviewDiagCurrent()&&!gDYYYPreviewDiagBudget.pending,"D28 nested completion releases both budgets");
 // Already queued copies are cancellable on OFF and bound to the original data.
 f=Card27(844,83,NO);D28Prepare(1);D28Register(f,f.stack);gDYYYPreviewDiagTestEnqueue=D28Enqueue;
 D28Update(f);d28CaseCount++;
 CHECK(d28QueueCount==1&&!d28RecordCount&&gDYYYPreviewDiagBudget.pending==1,"D28 queued by-value batch awaits delivery");
 double saved=d28Queued[0].records[0].geometry[DYYYPreviewGeoRootBounds][3];
 f.stack->_bounds.size.height=1;gDYYYPreviewDiagTestTime=999;D28DeliverCopies();
 CHECK(d28RecordCount==1&&d28Records[0].geometry[DYYYPreviewGeoRootBounds][3]==saved&&d28LastTime==12.5,"D28 queued copy never rereads live UIKit values");
 CHECK(!gDYYYPreviewDiagBudget.pending,"D28 completed batch releases pending quota");
 f=Card27(844,83,NO);D28Prepare(1);D28Register(f,f.stack);gDYYYPreviewDiagTestEnqueue=D28Enqueue;
 D28Update(f);gDYYYPreviewDiagTestEnabled=0;D28DeliverCopies();d28CaseCount++;
 CHECK(!d28RecordCount&&!gDYYYPreviewDiagBudget.pending,"D28 switch off cancels already queued diagnostic");
 // At most two in-flight copies; refusal must not inhibit original layout.
 f=Card27(844,83,NO);D28Prepare(1);D28Register(f,f.stack);gDYYYPreviewDiagTestEnqueue=D28Enqueue;
 D28Update(f);D28Update(f);D28Update(f);d28CaseCount++;
 CHECK(d28QueueCount==2&&gDYYYPreviewDiagBudget.pending==2&&gDYYYPreviewDiagBudget.batches==2,"D28 in-flight queue cap is enforced");
 CHECK(PBottom(f.label)==761,"D28 pending cap only stops diagnosis");D28DeliverCopies();
 // Utility work remains counted after the main-thread switch checkpoint.
 f=Card27(844,83,NO);D28Prepare(1);D28Register(f,f.stack);gDYYYPreviewDiagTestEnqueue=D28Enqueue;gDYYYPreviewDiagTestWork=D28Work;
 D28Update(f);D28Update(f);D28DeliverCopies();d28CaseCount++;
 CHECK(d28WorkCount==2&&!d28QueueCount&&!d28RecordCount&&gDYYYPreviewDiagBudget.pending==2,"D28 utility stage retains in-flight quota");
 D28Update(f);CHECK(gDYYYPreviewDiagBudget.batches==2&&!d28QueueCount,"D28 utility backlog cannot schedule unlimited main callbacks");
 gDYYYPreviewDiagTestEnabled=0;gDYYYPreviewDiagTestMainThread=0;D28OutputCopies();
 CHECK(d28RecordCount==2&&!gDYYYPreviewDiagBudget.pending,"D28 post-checkpoint immutable output finishes without UI access");
 gDYYYPreviewDiagTestMainThread=1;
 // Total process budget does not reset on another native layout, unlike test reset.
 f=Card27(844,83,NO);D28Prepare(1);D28Register(f,f.stack);
 for(unsigned i=0;i<40;i++)D28Update(f);d28CaseCount++;
 CHECK(d28RecordCount==24&&gDYYYPreviewDiagBudget.batches==24&&!gDYYYPreviewDiagBudget.pending,"D28 process budget stops exactly at 24 batches");
 CHECK(PBottom(f.label)==761&&f.stack->previewWrites==1,"D28 exhausted budget leaves original stable layout");
 // Per-batch root limit reports how many roots existed without unbounded output.
 f=Card27(844,83,NO);D28Prepare(1);D28Register(f,f.stack);[DYYYFullscreenCoordinator state:f.stack].applying=YES;
 for(unsigned i=0;i<8;i++){
  UIView *root=PAdd([IESLiveStackView new],f.page,CGRectMake(0,700,390,100));D28AddRoot(f,root);[DYYYFullscreenCoordinator state:root].applying=YES;
 }
 D28Update(f);d28CaseCount++;
 CHECK(d28RecordCount==8&&d28LastSeen==9,"D28 roots truncated at eight with seen count retained");
 // Pure C production formatter preserves missing-value markers and hard bounds.
 DYYYPreviewDiagBatch b={0};DYYYPreviewDiagRecord rec={0};char line[2048];memset(line,'Z',sizeof(line));
 b.batch_id=1;b.roots_seen=1;rec.root_index=1;DYYYPreviewDiagFirst(&rec,DYYYPreviewReasonNodeLimit);
 DYYYPreviewDiagFirst(&rec,DYYYPreviewReasonMidline);
 CHECK(rec.reason==DYYYPreviewReasonNodeLimit,"D28 first rejection cannot be overwritten");
 DYYYPreviewDiagCopyClass(rec.root_class,"Class\nwith/evil?=url\tname");
 DYYYPreviewDiagGeometry(&rec,DYYYPreviewGeoRootBounds,NAN,0,1,1);
 size_t len=DYYYPreviewDiagFormat(&b,&rec,line,sizeof(line));d28CaseCount++;
 CHECK(len<1024&&line[len]==0&&line[1024]=='Z',"D28 real formatter enforces character cap");
 CHECK(strstr(line,"rb=?")&&strstr(line,"fg=?")&&strstr(line,"tmask=0"),"D28 unavailable fields are visibly unknown");
 CHECK(!strchr(rec.root_class,'\n')&&!strchr(rec.root_class,'/')&&!strchr(rec.root_class,'?'),"D28 class text is bounded and sanitized");
 DYYYPreviewDiagGeometry(&rec,DYYYPreviewGeoRootBounds,1e300,-1e300,1e300,1e300);
 len=DYYYPreviewDiagFormat(&b,&rec,line,sizeof(line));
 CHECK(len<1024&&!strstr(line,"inf")&&!strstr(line,"nan"),"D28 extreme finite geometry cannot overrun format");
 char tiny[8];memset(tiny,'Q',sizeof(tiny));len=DYYYPreviewDiagFormat(&b,&rec,tiny,4);
 CHECK(len==3&&tiny[3]==0&&tiny[4]=='Q',"D28 small output buffer remains bounded");
 // No additional record can contain the user's text or accessibility label.
 f=Card27(844,83,NO);D28Prepare(1);D28Register(f,f.stack);
 f.label.accessibilityLabel=@"D28_PRIVATE_NICKNAME_https://private.example/token";D28Update(f);d28CaseCount++;
 BOOL leaked=NO;for(unsigned i=0;i<d28RecordCount;i++)if(strstr(d28Lines[i],"PRIVATE_")||strstr(d28Lines[i],"https://"))leaked=YES;
 CHECK(!leaked&&d28RecordCount>0,"D28 user text and URLs are not collected");
 // Reject at the original state gate: any root.bounds read is diagnostic-only.
 f=Card27(844,83,NO);D28Prepare(0);
 UIView *counted=PAdd([D28CountStack new],f.page,CGRectMake(0,700,300,100));
 D28Register(f,counted);[DYYYFullscreenCoordinator state:counted].applying=YES;
 d28BoundsReads=d28Conversions=d28ConversionReads=0;D28Update(f);d28CaseCount++;
 CHECK(!d28BoundsReads&&!d28Conversions&&!d28RecordCount,"D28 OFF performs no diagnostic geometry getter");
 gDYYYPreviewDiagTestEnabled=1;D28Update(f);
 // The host converter reads x/y for two corners. Those are not direct reads.
 CHECK(d28Conversions==1&&d28ConversionReads==4&&d28BoundsReads==d28ConversionReads+1,"D28 ON one bounds sample plus one coordinate conversion");
 CHECK(d28RecordCount==1&&D28Find(DYYYPreviewReasonApplying),"D28 ON samples bounded geometry without changing state rejection");
 CHECK(!d28CaptureErrors,"D28 bounded capture and lifecycle integrity");
 CHECK(!DYYYPreviewDiagCurrent()&&!gDYYYPreviewDiagBudget.pending&&!d28QueueCount,"D28 no outstanding context or queue at test end");
 fprintf(stderr,"D28_DIAGNOSTIC cases=%u records=%u failures=%lu\n",d28CaseCount,d28TotalRecords,(unsigned long)failures);
 gPreviewCoords=NO;
}
