/* All coordinates here are synthetic native proposals, not recovered screenshots. */
static NSUInteger checks,failures;
#define CHECK(c,label) do{checks++;if(!(c)){failures++;fprintf(stderr,"FAIL %s line=%d\n",label,__LINE__);}}while(0)
typedef struct {UIWindow *w;UIView *parent,*bar;AWEMixVideoPanelMoreView *more;} Fixture;
static Fixture NewFixture(double height,double barHeight){
 Fixture f;f.w=MakeWindow(390,height);f.parent=MakeView(CGRectMake(0,0,390,height),f.w,f.w);
 f.bar=MakeView(CGRectMake(0,height-barHeight,390,barHeight),f.w,f.w);
 f.more=[AWEMixVideoPanelMoreView new];f.more.superview=f.parent;f.more.window=f.w;
 f.more.transform=CGAffineTransformIdentity;f.more->_frame=CGRectMake(0,0,390,44);f.more->_bounds=f.more->_frame;
 gTabBars=ReplayCollection();[(NSArray *)gTabBars addObject:f.bar];
 f.more.testController=[UIViewController new];f.more.testController.viewIfLoaded=f.more;
 return f;
}
static void Proposal(Fixture f,CGRect proposal,BOOL knownOwner){
 BOOL matching=knownOwner&&!gMissingMixClass;
 CHECK([DYYYFullscreenCoordinator isMixVideoCollectionView:f.more]==(IS_CANDIDATE&&matching),"classification uses only actual owner chain");
 CGRect expected=proposal;
 BOOL nativeShift=gFS&&f.more.window&&f.more.superview&&f.bar.window==f.more.window&&f.bar.bounds.size.height>0&&
  fabs(proposal.origin.y-CGRectGetMaxY(f.more.superview.bounds))<=10;
 if(nativeShift&&!(IS_CANDIDATE&&matching))expected.origin.y-=f.bar.bounds.size.height;
 NSUInteger before=f.more->_writes;[f.more setFrame:proposal];
 CHECK(f.more->_writes==before+1,"original superclass setter called exactly once");
 CHECK(CGRectEqualToRect(f.more.frame,expected),"only collection owner avoids extra tab-height shift");
 CHECK(f.more.frame.origin.x==proposal.origin.x&&CGSizeEqualToSize(f.more.frame.size,proposal.size),"native x and size always preserved");
}
static UIViewController *Wrapped(UIViewController *tail,NSUInteger count){
 for(NSUInteger i=0;i<count;i++){UIViewController *child=[UIViewController new];child.parentViewController=tail;tail=child;}
 return tail;
}
int main(void){
 gFS=YES;gMissingMixClass=NO;
 CHECK(![DYYYFullscreenCoordinator isMixVideoCollectionView:nil],"nil view never collection");
 double heights[]={667,844,932},bars[]={34,49,83};
 for(NSUInteger h=0;h<3;h++)for(NSUInteger b=0;b<3;b++){
  Fixture f=NewFixture(heights[h],bars[b]);CGRect p=CGRectMake(7,heights[h],376,44);
  Proposal(f,p,NO);
  f.more.testController=[AWEMixVideoPanelDetailTableViewController new];Proposal(f,p,YES);
  Proposal(f,CGRectMake(7,heights[h]-bars[b],376,44),YES);
  f.more.testController=[CollectionChild new];Proposal(f,p,YES);
  f.more.testController=Wrapped([AWEMixVideoPanelDetailTableViewController new],3);Proposal(f,p,YES);
  f.more.testController=[AWELiveNewPreStreamViewController new];Proposal(f,p,NO);
  gFS=NO;f.more.testController=[AWEMixVideoPanelDetailTableViewController new];Proposal(f,p,YES);gFS=YES;
 }
 Fixture f=NewFixture(844,83);CGRect p=CGRectMake(0,844,390,44);
 f.more.testController=[AWEMixVideoPanelDetailTableViewController new];
 gMissingMixClass=YES;Proposal(f,p,YES);gMissingMixClass=NO;
 f.more.testController=nil;Proposal(f,p,NO);
 f.more.testController=[AWEMixVideoPanelDetailTableViewController new];
 f.more.window=nil;Proposal(f,p,YES);f.more.window=f.w;
 UIView *parent=f.more.superview;f.more.superview=nil;Proposal(f,p,YES);f.more.superview=parent;
 UIWindow *other=MakeWindow(390,844);f.bar.window=other;Proposal(f,p,YES);f.bar.window=f.w;
 f.bar->_bounds.size.height=0;Proposal(f,p,YES);f.bar->_bounds.size.height=83;
 f.more.testController=Wrapped([AWEMixVideoPanelDetailTableViewController new],31);Proposal(f,p,YES);
 f.more.testController=Wrapped([AWEMixVideoPanelDetailTableViewController new],32);Proposal(f,p,NO);
 UIViewController *cycle=[UIViewController new];cycle.parentViewController=cycle;f.more.testController=cycle;
 /* UIKit parent cycles are invalid; exercise only the new bounded classifier here. */
 CHECK(![DYYYFullscreenCoordinator isMixVideoCollectionView:f.more],"bounded classifier rejects a cyclic unknown chain");
 f.more.testController=[UIViewController new];Proposal(f,p,NO);
 /* A sibling collection is deliberately not in this view's chain. */
 AWEMixVideoPanelDetailTableViewController *sibling=[AWEMixVideoPanelDetailTableViewController new];sibling.viewIfLoaded=f.parent;
 Proposal(f,p,NO);
 for(NSUInteger i=0;i<12;i++){
  f.more.testController=(i%3==0)?[AWEMixVideoPanelDetailTableViewController new]:(i%3==1)?[UIViewController new]:Wrapped([CollectionChild new],1);
  Proposal(f,p,i%3!=1);
 }
 double offsets[]={-10,-9,0,9,10,10.01,-10.01,-83};
 for(NSUInteger i=0;i<8;i++){
  f.more.testController=[UIViewController new];Proposal(f,CGRectMake(0,844+offsets[i],390,44),NO);
  f.more.testController=[CollectionChild new];Proposal(f,CGRectMake(0,844+offsets[i],390,44),YES);
 }
 /* Cancellation/return does not retain a cached classification or old frame. */
 f.more.testController=Wrapped([CollectionChild new],1);Proposal(f,p,YES);
 f.more.testController=[UIViewController new];Proposal(f,p,NO);
 f.more.testController=Wrapped([CollectionChild new],2);Proposal(f,CGRectMake(0,800,390,44),YES);
 printf("MOREVIEW_REPLAY candidate=%d checks=%lu failures=%lu\n",IS_CANDIDATE,checks,failures);
 return failures?1:0;
}
