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
