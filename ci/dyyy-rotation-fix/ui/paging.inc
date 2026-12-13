// Minimal paging fixture; production height and reconciliation methods are extracted intact.
@interface UIScrollView:UIView { BOOL _tracking, _dragging, _decelerating; }
@property BOOL tracking, dragging, decelerating;
@end
@implementation UIScrollView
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
@interface UITableView:UIScrollView { @public CGFloat cached; NSInteger updates; NSInteger page; NSInteger index; }
@property(readonly) NSInteger numberOfSections;
- (NSInteger)numberOfRowsInSection:(NSInteger)section;
- (CGRect)rectForRowAtIndexPath:(NSIndexPath *)path;
- (void)beginUpdates;
- (void)endUpdates;
- (void)layoutIfNeeded;
@end
@implementation UITableView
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
