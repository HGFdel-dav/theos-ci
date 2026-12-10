#import <UIKit/UIKit.h>

/// 按播放页承载结构协调全屏、底栏与评论避让，保留来源例外；不修改 Metal 渲染视图。
@interface DYYYFullscreenCoordinator : NSObject
+ (void)captureLiveLayoutDiagnosticForController:(UIViewController *)controller source:(NSString *)source phase:(NSString *)phase;
// DYYYPlayerGeomProbe-BEGIN
+ (void)captureLivePlayerGeometryEvent:(NSString *)event view:(UIView *)view;
+ (void)captureLiveContainerGeometry:(UIView *)container media:(UIView *)media phase:(NSString *)phase orientation:(NSInteger)orientation;
+ (BOOL)isInLivePlayerHierarchy:(UIView *)view;
+ (void)capturePlayerFrameProposal:(UIView *)view proposed:(CGRect)frame;
+ (BOOL)liveProbeSetterView:(UIView *)view;
+ (void)recordLiveBlackScanSkipped;
+ (NSUInteger)beginPlayerBoundsSetter:(UIView *)view proposed:(CGRect)proposed forwarded:(CGRect)forwarded;
+ (void)endPlayerBoundsSetter:(UIView *)view ticket:(NSUInteger)ticket;
+ (NSUInteger)beginPlayerCenterSetter:(UIView *)view proposed:(CGPoint)proposed forwarded:(CGPoint)forwarded;
+ (void)endPlayerCenterSetter:(UIView *)view ticket:(NSUInteger)ticket;
// DYYYPlayerGeomProbe-END
+ (NSString *)buildIdentifier;
+ (BOOL)usesRecommendedLayoutForController:(UIViewController *)controller;
+ (BOOL)usesDetailLayoutForController:(UIViewController *)controller;
+ (BOOL)usesFullscreenLayoutForController:(UIViewController *)controller;
+ (CGRect)frameForPureModeContainer:(UIViewController *)controller proposed:(CGRect)frame;
+ (CGFloat)bottomInsetForDetail:(CGFloat)inset controller:(UIViewController *)controller;
+ (void)reconcileDetailPaging:(UIViewController *)controller;
+ (CGFloat)heightForDetailRow:(CGFloat)height table:(UITableView *)table controller:(UIViewController *)controller;
+ (BOOL)layoutNativeInteraction:(UIViewController *)controller;
+ (BOOL)isImageContentController:(UIViewController *)controller;
+ (void)registerTabBar:(UIView *)tabBar;
+ (void)invalidateGuides;
+ (CGFloat)bottomOccupiedHeightForView:(UIView *)view;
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
