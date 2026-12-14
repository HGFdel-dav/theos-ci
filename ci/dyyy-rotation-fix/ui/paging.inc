// Deterministic scheduling: advance one delayed callback per RunNext, no wall-clock assertion.
#ifdef dispatch_after
#undef dispatch_after
#endif
#define dispatch_after(when,queue,block) dispatch_async(dispatch_get_main_queue(),block)
@compatibility_alias AWEPlayInteractionViewController UIViewController;
#ifndef __APPLE__
@interface NXConstantString(HomeLength)
- (NSUInteger)length;
@end
@implementation NXConstantString(HomeLength)
- (NSUInteger)length{return strlen([self cString]);}
@end
#endif
@interface AWEFeedTableViewController:UIViewController @end
@implementation AWEFeedTableViewController @end
@interface AFDPlayRemoteFeedTableViewController:AWEFeedTableViewController @end
@implementation AFDPlayRemoteFeedTableViewController @end
@interface UITableViewCell:UIView @end
@implementation UITableViewCell @end
// Minimal paging fixture; production height and reconciliation methods are extracted intact.
@interface UIScrollView:UIView { @public CGPoint _off; CGSize _size; UIEdgeInsets _inset; NSInteger offsetWrites; BOOL _paging; BOOL _tracking, _dragging, _decelerating; }
@property CGPoint contentOffset;
@property CGSize contentSize;
@property UIEdgeInsets adjustedContentInset;
@property BOOL pagingEnabled;
- (void)setContentOffset:(CGPoint)p animated:(BOOL)animated;
@property BOOL tracking, dragging, decelerating;
@end
@implementation UIScrollView
@synthesize contentOffset=_off,contentSize=_size,adjustedContentInset=_inset,pagingEnabled=_paging;
- (void)setContentOffset:(CGPoint)p animated:(BOOL)animated{_off=p;_bounds.origin=p;offsetWrites++;}
@synthesize tracking=_tracking, dragging=_dragging, decelerating=_decelerating;
@end
#ifndef __APPLE__
@interface NSIndexPath:NSObject { @public NSInteger _i; }
@end
@implementation NSIndexPath @end
#endif
@interface NSIndexPath(TestPage)
+ (NSIndexPath *)indexPathForRow:(NSInteger)i inSection:(NSInteger)section;
- (NSInteger)row;
@end
@implementation NSIndexPath(TestPage)
+ (NSIndexPath *)indexPathForRow:(NSInteger)i inSection:(NSInteger)section {
#ifdef __APPLE__
 return [NSIndexPath indexPathWithIndex:i];
#else
 NSIndexPath *path=[NSIndexPath new];path->_i=i;return path;
#endif
}
- (NSInteger)row {
#ifdef __APPLE__
 return [self indexAtPosition:0];
#else
 return _i;
#endif
}
@end
@interface UIView(TestPage)
+ (void)performWithoutAnimation:(ReplayBlock)b;
@end
@implementation UIView(TestPage)
+ (void)performWithoutAnimation:(ReplayBlock)b {b();}
@end
@interface UITableView:UIScrollView { @public UITableViewCell *visible; BOOL changing; CGFloat cached; NSInteger updates; NSInteger page; NSInteger index; }
@property(readonly) NSInteger numberOfSections;
@property(readonly) BOOL hasUncommittedUpdates;
- (UITableViewCell *)cellForRowAtIndexPath:(NSIndexPath *)p;
- (NSIndexPath *)indexPathForRowAtPoint:(CGPoint)p;
- (NSInteger)numberOfRowsInSection:(NSInteger)section;
- (CGRect)rectForRowAtIndexPath:(NSIndexPath *)path;
- (void)beginUpdates;
- (void)endUpdates;
- (void)layoutIfNeeded;
@end
@implementation UITableView
- (BOOL)hasUncommittedUpdates{return changing;}
- (UITableViewCell *)cellForRowAtIndexPath:(NSIndexPath *)p{return p.row==index ? visible : nil;}
- (NSIndexPath *)indexPathForRowAtPoint:(CGPoint)p{return cached>0 ? [NSIndexPath indexPathForRow:(NSInteger)floor(p.y/cached) inSection:0] : nil;}
- (NSInteger)numberOfSections{return 1;}
- (NSInteger)numberOfRowsInSection:(NSInteger)section{return 5;}
- (CGRect)rectForRowAtIndexPath:(NSIndexPath *)path{return CGRectMake(0,path.row*cached,390,cached);}
- (void)beginUpdates{updates++;}
- (void)endUpdates{cached=self.bounds.size.height;}
- (void)layoutIfNeeded{}
@end
@interface UIViewController(TestPage)
- (UITableView *)tableView;
- (NSUInteger)currentVisibleCellIndex;
- (void)updateTableViewLayoutForTargetPageIndex:(NSInteger)i;
- (CGFloat)tableView:(UITableView *)table heightForRowAtIndexPath:(NSIndexPath *)path;
@end
@implementation UIViewController(TestPage)
- (UITableView *)tableView{return (UITableView *)self.contentView;}
- (NSUInteger)currentVisibleCellIndex{return self.tableView->index;}
- (void)updateTableViewLayoutForTargetPageIndex:(NSInteger)i{self.tableView->page=i;}
- (CGFloat)tableView:(UITableView *)table heightForRowAtIndexPath:(NSIndexPath *)path{return table.bounds.size.height;}
@end

@interface AWELiveNewPreStreamViewController:UIViewController @end
@implementation AWELiveNewPreStreamViewController @end
@interface AWEFeedTableView:UITableView @end
@implementation AWEFeedTableView @end
@interface IESLiveAudienceViewController:UIViewController @end
@implementation IESLiveAudienceViewController @end

@interface UICollectionView:UIScrollView @end
@implementation UICollectionView @end
@interface UICollectionViewCell:UIView @end
@implementation UICollectionViewCell @end
static CGRect DYYYRotationTraceRect(UIView *v, NSString *op, CGRect r, NSString *why){return r;}
static CGPoint DYYYRotationTracePoint(UIView *v, CGPoint point, NSString *why){return point;}
#ifdef __APPLE__
typedef NSMutableArray ReplayList;
#else
typedef NSArray ReplayList;
@interface NSArray(CountForReplay)
- (NSUInteger)count;
@end
@implementation NSArray(CountForReplay)
- (NSUInteger)count{return _count;}
@end
#endif
@interface UIControl:UIView @end
@implementation UIControl @end
@interface UILabel:UIView @end
@implementation UILabel @end
@interface AWENormalModeTabBarGeneralButton:UIControl {NSInteger _status;}
@property NSInteger status;
@end
@implementation AWENormalModeTabBarGeneralButton
@synthesize status=_status;
@end
@interface DYYYFloatingButtonCoordinator:NSObject
+ (BOOL)isControllerVisible:(UIViewController *)c;
@end
@implementation DYYYFloatingButtonCoordinator
+ (BOOL)isControllerVisible:(UIViewController *)c{return c.viewIfLoaded.window && !c.viewIfLoaded.hidden;}
@end

// Test-only positive-axis coordinate conversion. UIKit itself is NOT linked here.
static void ReplayPreviewCallback(UIView *v);
static BOOL gPreviewCoords;
@interface UIView(PreviewAlpha)
- (CGFloat)alpha;
@end
@implementation UIView(PreviewAlpha)
- (CGFloat)alpha{return 1;}
@end
#ifndef __APPLE__
static BOOL CGPointEqualToPoint(CGPoint x,CGPoint y){return x.x==y.x && x.y==y.y;}
@interface NSHashTable:NSArray
+ (id)weakObjectsHashTable;
- (void)removeObject:(id)o;
@end
@implementation NSHashTable
+ (id)weakObjectsHashTable{return [self new];}
- (void)removeObject:(id)o{for(NSUInteger i=0;i<_count;i++)if(_items[i]==o){_items[i]=_items[--_count];return;}}
@end
#endif
@interface ReplayPreviewStack:UIView { @public NSUInteger previewWrites; }
@end
@implementation ReplayPreviewStack
- (CGPoint)center{return _center;}
- (void)setCenter:(CGPoint)p {
 previewWrites++;
 if(_throwWrite){_throwWrite=NO;@throw [NSObject new];}
 _frame.origin.x+=p.x-_center.x;_frame.origin.y+=p.y-_center.y;_center=p;
 if(_reenter)ReplayPreviewCallback(self);
}
@end
@interface AWEElementStackView:ReplayPreviewStack @end
@implementation AWEElementStackView @end
@interface IESLiveStackView:ReplayPreviewStack @end
@implementation IESLiveStackView @end
@interface AWELivePrestreamGuideView:UIControl @end
@implementation AWELivePrestreamGuideView @end
@interface AWELiveFeedLabelTagView:UIView @end
@implementation AWELiveFeedLabelTagView @end
static CGPoint PreviewPointToWindow(UIView *view,CGPoint p){
 for(NSUInteger n=0;view && view.superview && n<32;n++,view=view.superview){
  CGAffineTransform t=view.transform;
  p.x=(p.x-view.bounds.origin.x)*t.a+view.frame.origin.x;
  p.y=(p.y-view.bounds.origin.y)*t.d+view.frame.origin.y;
 }
 return p;
}
static CGPoint PreviewPointFromWindow(UIView *view,CGPoint p){
 UIView *parents[32];NSUInteger count=0;
 for(;view && view.superview && count<32;view=view.superview)parents[count++]=view;
 while(count){UIView *v=parents[--count];CGAffineTransform t=v.transform;
  p.x=(p.x-v.frame.origin.x)/t.a+v.bounds.origin.x;
  p.y=(p.y-v.frame.origin.y)/t.d+v.bounds.origin.y;
 }
 return p;
}
static CGRect PreviewConvertRect(UIView *from,CGRect r,UIView *to){
 CGPoint a=PreviewPointFromWindow(to,PreviewPointToWindow(from,r.origin));
 CGPoint b=PreviewPointFromWindow(to,PreviewPointToWindow(from,CGPointMake(CGRectGetMaxX(r),CGRectGetMaxY(r))));
 return CGRectMake(MIN(a.x,b.x),MIN(a.y,b.y),fabs(b.x-a.x),fabs(b.y-a.y));
}
@interface UIView(PreviewPoints)
- (CGPoint)convertPoint:(CGPoint)p toView:(UIView *)other;
- (CGPoint)convertPoint:(CGPoint)p fromView:(UIView *)other;
@end
@implementation UIView(PreviewPoints)
- (CGPoint)convertPoint:(CGPoint)p toView:(UIView *)other{return PreviewPointFromWindow(other,PreviewPointToWindow(self,p));}
- (CGPoint)convertPoint:(CGPoint)p fromView:(UIView *)other{return [other convertPoint:p toView:self];}
@end
static id gPreviewRoots;
