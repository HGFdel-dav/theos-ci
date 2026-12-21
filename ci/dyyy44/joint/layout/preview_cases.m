// Synthetic geometry from the two OCR readings. No claim about real view ancestry.
// Reuse Card27 for the table, actual simulated navigation bar and responder links.
typedef struct {
 LiveCard27 f; ReplayPreviewStack *shell,*entry,*rows; UIView *bottom,*badge,*extra,*blocker;
 CGFloat end,buttonEnd,baseTag,edge; BOOL split;
} PreviewCard;
static void LPSet(UIView *v,CGRect r){
 v->_frame=r; v->_bounds=(CGRect){CGPointZero,r.size}; v->_center=CGPointMake(CGRectGetMidX(r),CGRectGetMidY(r));
}
static PreviewCard LPCard(int kind,BOOL game,BOOL split,CGFloat h,CGFloat bar){
 LiveCard27 f=Card27(h,bar,NO);
 // Replace the test foreground, retaining the sibling player and tab.
 f.page->_children=ReplayCollection();[(ReplayList*)f.page->_children addObject:f.media];
 PreviewCard p={0};p.split=split;p.end=h-(game?10.1:9.6);p.edge=h-bar;
 p.baseTag=h-(game?111.9:83.1);p.buttonEnd=h-(game?156.7:127.3);
 p.shell=[IESLiveStackView new];PAdd(p.shell,f.page,f.page.bounds);
 UIView *wrap=PAdd([UIView new],p.shell,p.shell.bounds);
 p.entry=[AWEElementStackView new];PAdd(p.entry,wrap,CGRectMake(0,h-205,390,205));
 p.rows=split?[IESLiveStackView new]:p.entry;
 if(split)PAdd(p.rows,wrap,CGRectMake(0,h-130,390,130));
 CGFloat ey=h-205,ry=h-(split?130:205);
 f.button=PAdd([AWELivePrestreamGuideView new],p.entry,CGRectMake(106,p.buttonEnd-ey-30,178,40));
 if(game)p.extra=PAdd([UIControl new],p.entry,CGRectMake(296,p.buttonEnd-ey-30,40,40));
 f.tag=PAdd([AWELiveFeedLabelTagView new],p.rows,CGRectMake(12,p.baseTag-ry,46,13));
 f.label=PAdd([UILabel new],p.rows,CGRectMake(12,p.baseTag-ry+28,160,16));
 if(game)p.badge=PAdd([UILabel new],p.rows,CGRectMake(12,p.baseTag-ry+56,168,17));
 p.bottom=PAdd([UILabel new],p.rows,CGRectMake(12,p.end-ry-16,170,16));
 switch(kind){
  case 0:p.blocker=PAdd([TTPlayerView2 new],p.shell,p.shell.bounds);break;
  case 1:p.blocker=PAdd([UIScrollView new],p.shell,CGRectMake(0,110,390,150));break;
  case 2: p.blocker=PAdd([UIView new],p.shell,CGRectMake(0,6,30,30));
      for(int k=0;k<30;k++)PAdd([UIView new],p.blocker,CGRectMake(k,2,1,1));break;
  case 3:p.blocker=PAdd([UILabel new],p.shell,CGRectMake(4,68,120,18));break;
  case 4:p.blocker=PAdd([HTSLive4LayerContainerView new],p.shell,p.shell.bounds);break;
  case 5:p.blocker=PAdd([UIView new],p.shell,p.shell.bounds);p.blocker.isAccessibilityElement=YES;break;
  case 6:p.blocker=PAdd([UIView new],p.shell,CGRectMake(0,h-5,2,8));p.blocker.isAccessibilityElement=YES;break;
  case 7:p.blocker=PAdd([UIView new],p.shell,CGRectMake(2,4,5,6));break;
 }
 f.stack=p.shell;f.inner=p.rows;p.f=f;return p;
}
static void LPFire(PreviewCard p,int order){
 if(order==0||order==2)ReplayPreviewCallback(p.shell);
 if(order==1||order==2){ReplayPreviewCallback(p.rows);ReplayPreviewCallback(p.entry);}
 if(order==1)ReplayPreviewCallback(p.shell);
 if(order==3)ReplayPreviewCallback(p.rows);
}
static BOOL LPNear(CGFloat a,CGFloat b){return fabs(a-b)<.05;}
static BOOL LPAligned(PreviewCard p,CGFloat edge){
 CGFloat lift=MAX(0,p.end-edge);
 return LPNear(PBottom(p.bottom),p.end-lift)&&LPNear(PBottom(p.f.tag),p.baseTag+13-lift)&&
        LPNear(PBottom(p.f.label),p.baseTag+44-lift)&&LPNear(PBottom(p.f.button),p.buttonEnd+10-lift)&&
        (!p.badge||LPNear(PBottom(p.badge),p.baseTag+73-lift))&&(!p.extra||LPNear(PBottom(p.extra),p.buttonEnd+10-lift));
}
static NSUInteger LPWrites(PreviewCard p){return p.shell->previewWrites+p.entry->previewWrites+(p.split?p.rows->previewWrites:0);}
static void LPPhotos(void){
 for(int kind=0;kind<7;kind++)for(int g=0;g<2;g++)for(int split=0;split<2;split++)for(int k=0;k<4;k++){
  PreviewCard p=LPCard(kind,g,split,k==2?926:844,k==2?64:k==3?49:83);
  CGRect video=p.f.media.frame,frame=p.blocker.frame; CGFloat button=PBottom(p.f.button),base=PBottom(p.bottom);
  CHECK(base>p.edge&&LPAligned(p,base),"fixture starts below the navigation edge");
  for(int i=0;i<12;i++)LPFire(p,k);
  CHECK(!LPWrites(p)&&Pending()<=2,"coalesced preview has no synchronous writes"); Drain();
  if(!k&&!split)printf("PHOTO kind=%d game=%d before=%.1f edge=%.1f last=%.1f guideBottom=%.1f->%.1f writes=%lu\n",kind,g,base,p.edge,PBottom(p.bottom),button,PBottom(p.f.button),LPWrites(p));
  CHECK(LPAligned(p,p.edge),"all live rows and entry follow the measured edge");
  CHECK(!p.shell->previewWrites&&LPWrites(p)==(split?2:1),"safe frontier moves once without its rejected parent");
  CHECK(!p.f.table->_writes&&!p.f.bar->_writes&&!p.f.media->_writes&&!p.blocker->_writes&&CGRectEqualToRect(p.f.media.frame,video)&&CGRectEqualToRect(p.blocker.frame,frame)&&PBottom(p.f.table)==p.f.w.bounds.size.height,"no feed media top overlay or navigation writes");
  CGPoint hit=[p.f.button convertPoint:CGPointMake(195,button-20-(base-p.edge)) fromView:p.f.w];
  CHECK(LPNear(hit.x,89)&&LPNear(hit.y,20),"entry center maps to original local point");
  for(int i=0;i<6;i++){LPFire(p,i%4);Drain();}
  CHECK(LPAligned(p,p.edge)&&LPWrites(p)==(split?2:1)&&!Pending(),"stable nested foreground has no restore/apply churn");
  gFS=NO;[DYYYFullscreenCoordinator layoutFeedTable:p.f.table bottomBarHeight:83];Drain();
  CHECK(LPAligned(p,base),"list only switch off restores all selected children");
 }
}

// Test-only stand-in for the private live layout wrapper seen in the phone tree.
@interface IESLiveLayoutContainerView:UIView @end
@implementation IESLiveLayoutContainerView @end

static void LPRemoveSibling(UIView *parent,UIView *v){
 ReplayList *kept=ReplayCollection();
 for(UIView *child in parent.subviews)if(child!=v)[(ReplayList *)kept addObject:child];
 parent->_children=kept;
}
static PreviewCard LPCardWrappedEntry(Class wrapperClass,CGFloat height,BOOL clips){
 PreviewCard p=LPCard(0,NO,YES,844,83);
 UIView *parent=p.entry.superview;CGRect old=p.entry->_frame;
 UIView *wrapper=(UIView *)[wrapperClass new];
 PAdd(wrapper,parent,CGRectMake(0,720,390,height));wrapper.clipsToBounds=clips;
 LPRemoveSibling(parent,p.entry);p.entry->_superview=nil;
 PAdd(p.entry,wrapper,CGRectMake(old.origin.x,old.origin.y-720,old.size.width,old.size.height));
 return p;
}
static void LPZeroAncestor(void){
 PreviewCard p=LPCardWrappedEntry([IESLiveLayoutContainerView class],0,NO);
 CGFloat start=PBottom(p.bottom),button=PBottom(p.f.button);
 ReplayPreviewCallback(p.shell);Drain();
 CHECK(LPAligned(p,761)&&LPNear(PBottom(p.f.button),button-(start-761)),
       "zero-height unclipped layout wrapper allows the paired foreground lift");
 CHECK(!p.shell->previewWrites&&p.entry->previewWrites==1&&p.rows->previewWrites==1,
       "zero-height wrapper is neither moved nor counted as a foreground write");

 p=LPCardWrappedEntry([IESLiveLayoutContainerView class],0,YES);
 CGFloat base=PBottom(p.bottom);button=PBottom(p.f.button);
 ReplayPreviewCallback(p.shell);Drain();
 CHECK(!LPWrites(p)&&LPNear(PBottom(p.bottom),base)&&LPNear(PBottom(p.f.button),button),
       "zero-height clipping layout wrapper is still refused");

 p=LPCardWrappedEntry([UIView class],0,NO);
 base=PBottom(p.bottom);button=PBottom(p.f.button);
 ReplayPreviewCallback(p.shell);Drain();
 CHECK(!LPWrites(p)&&LPNear(PBottom(p.bottom),base)&&LPNear(PBottom(p.f.button),button),
       "zero-height unrelated UIView wrapper is still refused");

 p=LPCardWrappedEntry([IESLiveLayoutContainerView class],0,NO);
 p.entry.superview->_frame.size.width=0;
 p.entry.superview->_bounds.size.width=0;
 base=PBottom(p.bottom);button=PBottom(p.f.button);
 ReplayPreviewCallback(p.shell);Drain();
 CHECK(!LPWrites(p)&&LPNear(PBottom(p.bottom),base)&&LPNear(PBottom(p.f.button),button),
       "zero-width layout wrapper is still refused");

 p=LPCard(0,NO,YES,844,83);
 UIView *parent=p.rows.superview;CGRect old=p.rows->_frame;
 UIView *clip=[IESLiveLayoutContainerView new];
 PAdd(clip,parent,CGRectMake(0,720,390,124));clip.clipsToBounds=YES;
 LPRemoveSibling(parent,p.rows);p.rows->_superview=nil;
 PAdd(p.rows,clip,CGRectMake(old.origin.x,old.origin.y-720,old.size.width,old.size.height));
 base=PBottom(p.bottom);button=PBottom(p.f.button);
 ReplayPreviewCallback(p.shell);Drain();
 CHECK(!LPWrites(p)&&LPNear(PBottom(p.bottom),base)&&LPNear(PBottom(p.f.button),button),
       "positive-height clipping ancestor still blocks overflow");
}
