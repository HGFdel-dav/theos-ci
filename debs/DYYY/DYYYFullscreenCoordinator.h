#import <UIKit/UIKit.h>

/// 按播放页承载结构协调全屏、底栏与评论避让，保留来源例外；不修改 Metal 渲染视图。
@interface DYYYFullscreenCoordinator : NSObject
+ (void)captureLiveLayoutDiagnosticForController:(UIViewController *)controller source:(NSString *)source phase:(NSString *)phase;
// DYYYPlayerGeomProbe-BEGIN
+ (void)captureLivePlayerGeometryEvent:(NSString *)event view:(UIView *)view;
+ (void)captureLiveContainerGeometry:(UIView *)container media:(UIView *)media phase:(NSString *)phase orientation:(NSInteger)orientation;
+ (BOOL)isInLivePlayerHierarchy:(UIView *)view;
+ (void)capturePlayerFrameProposal:(UIView *)view proposed:(CGRect)frame;
+ (void)capturePlayerBoundsProposal:(UIView *)view proposed:(CGRect)bounds;
+ (void)capturePlayerCenterProposal:(UIView *)view proposed:(CGPoint)center;
+ (void)captureLiveControllerCapability:(UIViewController *)controller;
// DYYYPlayerGeomProbe-END
+ (NSString *)buildIdentifier;
+ (BOOL)isMixVideoCollectionView:(UIView *)view;
// 横屏和旋转转场由原生布局负责，避免竖屏全屏规则反复改写尺寸。
+ (BOOL)shouldYieldNativeGeometryForView:(UIView *)view controller:(UIViewController *)controller;
+ (void)layoutFeedPreview:(UIView *)anchor bottomBarHeight:(CGFloat)height;
+ (void)leaveFeedPreview:(UIView *)root;
+ (void)layoutFeedTable:(UIView *)table bottomBarHeight:(CGFloat)bottomBarHeight;
// 与诊断开关无关；只接已有直播控制器、播放器及容器回调。
+ (NSUInteger)beginLiveTransition:(UIViewController *)controller coordinator:(id<UIViewControllerTransitionCoordinator>)coordinator;
+ (void)endLiveTransition:(UIViewController *)controller epoch:(NSUInteger)epoch cancelled:(BOOL)cancelled;
+ (void)leaveLiveTransition:(UIViewController *)controller;
+ (void)observeLivePlayer:(UIView *)player;
+ (void)refreshLiveMedia:(UIView *)container;
+ (BOOL)usesRecommendedLayoutForController:(UIViewController *)controller;
+ (BOOL)usesDetailLayoutForController:(UIViewController *)controller;
+ (BOOL)usesFullscreenLayoutForController:(UIViewController *)controller;
+ (CGRect)frameForPureModeContainer:(UIViewController *)controller proposed:(CGRect)frame;
+ (CGFloat)bottomInsetForDetail:(CGFloat)inset controller:(UIViewController *)controller;
+ (void)reconcileDetailPaging:(UIViewController *)controller;
+ (CGFloat)heightForDetailRow:(CGFloat)height table:(UITableView *)table controller:(UIViewController *)controller;
+ (BOOL)layoutNativeInteraction:(UIViewController *)controller;
+ (BOOL)layoutNativeInteraction:(UIViewController *)controller transitionChecked:(BOOL *)checked;
+ (BOOL)isImageContentController:(UIViewController *)controller;
+ (void)registerTabBar:(UIView *)tabBar;
+ (void)invalidateGuides;
+ (CGFloat)bottomOccupiedHeightForView:(UIView *)view;
// 仅供详情页回退计算使用，返回父视图坐标系下实际可用的互动层高度。
+ (CGFloat)fallbackInteractionHeightForController:(UIViewController *)controller frame:(CGRect)frame;
+ (void)layoutBottomInput:(UIView *)view controller:(UIViewController *)controller;
+ (void)layoutInteraction:(UIViewController *)controller;
+ (void)layoutInformationLabel:(UIView *)label;
+ (void)rememberInteractionGuide:(UIViewController *)controller;
+ (CGRect)frameForInteractionView:(UIView *)view proposed:(CGRect)frame;
+ (CGRect)boundsForMediaHost:(UIView *)view proposed:(CGRect)bounds;
+ (CGPoint)centerForMediaHost:(UIView *)view proposed:(CGPoint)center;
+ (UIColor *)backgroundForBottomView:(UIView *)view proposed:(UIColor *)color;
+ (CGRect)frameForPlayer:(UIView *)player proposed:(CGRect)frame;
+ (void)preparePlayer:(UIView *)player;
+ (void)layoutPlayerContainer:(UIViewController *)controller;
+ (void)finishPlayer:(UIView *)player;
+ (CGAffineTransform)transformForImageView:(UIView *)view proposed:(CGAffineTransform)transform;
+ (void)layoutImageView:(UIView *)view;
+ (void)beginCommentInWindow:(UIWindow *)window;
+ (BOOL)hasCommentInWindow:(UIWindow *)window;
+ (void)commentController:(UIViewController *)controller visible:(BOOL)visible;
@end
