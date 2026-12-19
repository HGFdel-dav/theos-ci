#import "DYYYFullscreenCoordinator.h"
#import "DYYYRotationTrace.h"
#import "DYYYFullscreenGeometry.h"
#import "DYYYConstants.h"
#import "DYYYUtils.h"
#import "DYYYFloatingButtonCoordinator.h"
#import "AwemeHeaders.h"
#import <objc/runtime.h>
#import <math.h>
#if defined(DYYY_LIVE_PREVIEW_DIAGNOSTICS) && DYYY_LIVE_PREVIEW_DIAGNOSTICS
// Private diagnostic build only. Main-thread snapshot, never a reference to a view.
#include <errno.h>
#include <string.h>
#include <unistd.h>
#import <QuartzCore/QuartzCore.h>
#import <dispatch/dispatch.h>
#define DYYY_LP_CAPTURE 1

typedef struct {
    const char *code, *kind, *parent;
    CGRect box;
    double a,b;
} DYYYLPEvent;
typedef struct {
    unsigned sequence,count,omitted,scanChecks,detailCount;
    BOOL registration;
    double captured;
    DYYYLPEvent events[48], last;
} DYYYLPBatch;
static DYYYLPBatch gDYYYLPBatch;
static unsigned gDYYYLPDepth;
static BOOL gDYYYLPActive;

// Return static literals only. Unknown classes and arbitrary strings never leave UIKit.
static const char *DYYYLPKind(UIView *view) {
    if (!view) return "none";
    static const char *const known[]={
        "AWEElementStackView","IESLiveStackView","AWELivePrestreamGuideView",
        "AWELiveFeedLabelTagView","AWELivePreStreamBottomContainer",
        "AWELivePreStreamCenterContainer","AWELivePreStream4LayerContainerView",
        "TTPlayerView2","HTSLive4LayerContainerView","AWEFeedTableView",
        "AWENormalModeTabBar","UILabel","UIControl","UIScrollView","UIView"
    };
    Class cls=object_getClass(view);
    for (unsigned d=0;cls && d<12;d++,cls=class_getSuperclass(cls)) {
        const char *name=class_getName(cls);
        for (unsigned k=0;k<sizeof(known)/sizeof(known[0]);k++)
            if (name && !strcmp(name,known[k])) return known[k];
    }
    return "other";
}
static double DYYYLPValue(double v) {
    return isfinite(v) && fabs(v)<1000000.0 ? round(v*10.0)/10.0 : -1000000.0;
}
static NSArray *DYYYLPFields(DYYYLPEvent item) {
    return @[[NSString stringWithUTF8String:item.code], [NSString stringWithUTF8String:item.kind],
             [NSString stringWithUTF8String:item.parent], @(DYYYLPValue(item.box.origin.x)),
             @(DYYYLPValue(item.box.origin.y)), @(DYYYLPValue(item.box.size.width)),
             @(DYYYLPValue(item.box.size.height)), @(DYYYLPValue(item.a)), @(DYYYLPValue(item.b))];
}
// Keep registration failures and update decisions in separate rings, even after a long feed session.
static void DYYYLPSave(DYYYLPBatch sample) {
    NSMutableArray *events=[NSMutableArray arrayWithCapacity:sample.count];
    for (unsigned i=0;i<sample.count;i++) [events addObject:DYYYLPFields(sample.events[i])];
    NSDictionary *record=@{@"schema":@"live-preview-1",@"version":DYYY_VERSION,@"pid":@(getpid()),
                           @"phase":(sample.registration ? @"registration" : @"update"),@"sequence":@(sample.sequence),
                           @"captured":@(sample.captured),
                           @"omitted":@(sample.omitted),@"events":events,@"last":DYYYLPFields(sample.last)};
    NSData *bytes=[NSJSONSerialization dataWithJSONObject:record options:0 error:NULL];
    NSString *dir=NSTemporaryDirectory();
    if (!dir.length || !bytes.length || bytes.length>12288) return;
    unsigned slot=(sample.sequence-1)%(sample.registration?4u:8u);
    NSString *leaf=[NSString stringWithFormat:@"DYYY-live-preview-%c-%u.json",sample.registration?'r':'u',slot];
    [bytes writeToFile:[dir stringByAppendingPathComponent:leaf]
                options:(NSDataWritingAtomic|NSDataWritingFileProtectionComplete) error:NULL];
}
static void DYYYLPBegin(BOOL registration) {
    if (++gDYYYLPDepth!=1) return;
    int saved=errno;
    gDYYYLPActive=NO;
    @try {
        static double next[2];
        static unsigned sequence[2];
        unsigned lane=registration?1u:0u;
        double now=CACurrentMediaTime();
        if (!isfinite(now) || now<next[lane]) return;
        next[lane]=now+(registration?1.0:0.35);
        NSUserDefaults *defaults=[NSUserDefaults standardUserDefaults];
        if (![defaults boolForKey:@"DYYYUserAgreementAccepted"] ||
            ![defaults boolForKey:@"DYYYEnableFullScreen"]) return;
        id opt=[defaults objectForKey:@"DYYYRotationDiagnosticsEnabled"];
        if (opt && ![opt boolValue]) return;
        memset(&gDYYYLPBatch,0,sizeof(gDYYYLPBatch));
        gDYYYLPBatch.registration=registration;
        gDYYYLPBatch.captured=[[NSDate date] timeIntervalSince1970];
        gDYYYLPBatch.sequence=++sequence[lane];
        gDYYYLPActive=YES;
    } @catch (__unused NSException *ignored) { gDYYYLPActive=NO; }
    @finally { errno=saved; }
}
// Limit pending writes even if storage is slow. Enqueued blocks capture plain values only.
static void DYYYLPEnd(void) {
    if (!gDYYYLPDepth || --gDYYYLPDepth || !gDYYYLPActive) return;
    gDYYYLPActive=NO;
    if (!gDYYYLPBatch.count) return;
    int saved=errno;
    @try {
        static dispatch_queue_t queue;
        static dispatch_semaphore_t slots;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            queue=dispatch_queue_create("com.dyyy.live-preview.diagnostics",DISPATCH_QUEUE_SERIAL);
            slots=dispatch_semaphore_create(3);
        });
        if (!queue || !slots || dispatch_semaphore_wait(slots,DISPATCH_TIME_NOW)!=0) return;
        DYYYLPBatch sample=gDYYYLPBatch;
        dispatch_async(queue, ^{
            @autoreleasepool {
                @try { DYYYLPSave(sample); }
                @catch (__unused NSException *ignored) {}
                @finally { dispatch_semaphore_signal(slots); }
            }
        });
    } @catch (__unused NSException *ignored) {}
    @finally { errno=saved; }
}
static void DYYYLPNote(const char *code,UIView *node,UIView *parent,CGRect box,double a,double b) {
    DYYYLPBatch *batch=&gDYYYLPBatch;
    DYYYLPEvent item={code,DYYYLPKind(node),DYYYLPKind(parent),box,a,b};
    batch->last=item;
    if (batch->count<48) batch->events[batch->count++]=item;
    else batch->omitted++;
}
// Only inspect nodes in the existing registration walk. No recursive search or new layout.
static void DYYYLPSurvey(UIView *v,NSUInteger index,UIWindow *window) {
    DYYYLPBatch *batch=&gDYYYLPBatch;
    if (batch->scanChecks>=24) { batch->omitted++;return; }
    const char *kind=DYYYLPKind(v);
    if (!strcmp(kind,"UIView") || !strcmp(kind,"other")) return;
    batch->scanChecks++;
    CGRect box=[v convertRect:v.bounds toView:window];
    if (!CGRectIsNull(box) && CGRectGetMaxY(box)>=CGRectGetMidY(window.bounds))
        DYYYLPNote("scan_lower",v,v.superview,box,index,0);
}
// Arguments, including any diagnostic-only getters, are lazy and exception isolated.
#define DYYYLPObserve(...) do { \
    if (gDYYYLPDepth==1 && gDYYYLPActive) { \
        int dyyySavedErrno=errno; gDYYYLPActive=NO; \
        @try { __VA_ARGS__; } \
        @catch (__unused NSException *dyyyIgnored) { gDYYYLPBatch.omitted++; } \
        @finally { gDYYYLPActive=YES; errno=dyyySavedErrno; } \
    } \
} while (0)
#define DYYYLPMark(...) DYYYLPObserve(DYYYLPNote(__VA_ARGS__))
#endif

@protocol DYYYLiveMediaAccess
- (UIView *)mediaContainer;
@end

@interface DYYYFullscreenPlayerState : NSObject
@property(nonatomic, weak) UIViewController *owner;
@property(nonatomic, assign) CGSize layoutWindowSize;
@property(nonatomic, assign) UIEdgeInsets layoutSafeArea;
@property(nonatomic, weak) UIWindow *layoutWindow;
@property(nonatomic, assign) CGRect nativeFrame;
@property(nonatomic, assign) CGRect lastAppliedFrame;
@property(nonatomic, assign) BOOL hasNativeFrame;
@property(nonatomic, assign) CGSize closedInteractionSize;
@property(nonatomic, weak) UIView *closedInteractionParent;
@property(nonatomic, assign) CGRect closedInteractionParentBounds;
@property(nonatomic, assign) CGRect captionWindowFrame;
@property(nonatomic, assign) BOOL hasCaptionFrame;
@property(nonatomic, assign) BOOL captionAdjusted;
@property(nonatomic, assign) CGPoint captionNativeCenter;
@property(nonatomic, assign) CGPoint captionAppliedCenter;
@property(nonatomic, assign) BOOL applying;
@property(nonatomic, weak) UIView *previewAnchor;
@property(nonatomic, weak) UIView *previewPage;
@property(nonatomic, weak) UIView *previewList;
@property(nonatomic, weak) UIView *previewParent;
@property(nonatomic, weak) UIViewController *previewController;
@property(nonatomic, strong) NSHashTable *previewRoots;
// Only an outer preview stack owns this weak set of its displaced inner stacks.
@property(nonatomic, strong) NSHashTable *previewChildren;
@property(nonatomic, weak) UIView *previewOuter;
@property(nonatomic, assign) BOOL previewShifted;
@property(nonatomic, assign) BOOL previewQueued;
@property(nonatomic, assign) BOOL previewBusy;
@property(nonatomic, assign) CGPoint previewNativeCenter;
@property(nonatomic, assign) CGPoint previewAppliedCenter;
@property(nonatomic, weak) UIView *feedClipHost;
@property(nonatomic, assign) BOOL checkingPage;
@property(nonatomic, assign) CGPoint checkedOffset;
@property(nonatomic, assign) CGFloat checkedHeight;
@property(nonatomic, weak) UIView *homeParent;
@property(nonatomic, weak) UIViewController *homeOwner;
@property(nonatomic, weak) UIWindow *homeWindow;
@property(nonatomic, assign) CGRect homeViewport;
@property(nonatomic, assign) UIEdgeInsets homeSafeArea;
@property(nonatomic, assign) NSUInteger homeGeneration;
@property(nonatomic, assign) NSUInteger homeEpoch;
@property(nonatomic, assign) NSUInteger homeWrites;
@property(nonatomic, assign) NSUInteger homeWaits;
@property(nonatomic, assign) BOOL homePending;
@property(nonatomic, assign) BOOL barQueued;
@property(nonatomic, assign) BOOL barRefreshing;
@property(nonatomic, assign) BOOL interactionBusy;
@property(nonatomic, assign) BOOL guideValid;
@property(nonatomic, assign) BOOL guideFS;
@property(nonatomic, assign) BOOL guideBlur;
@property(nonatomic, assign) CGRect guideRect;
@property(nonatomic, assign) BOOL correctedPage;
@property(nonatomic, assign) NSUInteger sampleNumber;
@property(nonatomic, assign) BOOL homeMoving;
@property(nonatomic, assign) BOOL feedPending;
@property(nonatomic, assign) BOOL feedSubject;
@property(nonatomic, assign) NSUInteger feedGeneration;
@property(nonatomic, weak) UIView *feedAttemptParent;
@property(nonatomic, weak) UIWindow *feedAttemptWindow;
@property(nonatomic, assign) CGRect feedAttemptParentBounds;
@property(nonatomic, assign) CGRect feedAttemptWindowBounds;
@property(nonatomic, assign) UIEdgeInsets feedAttemptSafeArea;
@property(nonatomic, assign) CGRect feedAttemptFrame;
@property(nonatomic, assign) BOOL feedAttemptFullscreen;
@property(nonatomic, assign) CGFloat feedAttemptBottom;
@property(nonatomic, assign) BOOL hasFeedAttempt;
@property(nonatomic, assign) BOOL livePending;
@property(nonatomic, weak) UIView *livePlayer;
@property(nonatomic, weak) UIView *liveContainer;
@property(nonatomic, weak) UIWindow *liveAppliedWindow;
@property(nonatomic, assign) CGRect liveAppliedContainerBounds;
@property(nonatomic, assign) CGSize liveAppliedWindowSize;
@property(nonatomic, assign) UIInterfaceOrientation liveAppliedOrientation;
@property(nonatomic, assign) BOOL liveAttempted;
@property(nonatomic, assign) NSUInteger rotationEpoch;
@property(nonatomic, assign) BOOL rotationActive;
@property(nonatomic, weak) UIView *rotationRoot;
@property(nonatomic, weak) UIWindow *rotationWindow;
@property(nonatomic, weak) UIView *liveMedia;
@property(nonatomic, weak) UIView *liveAppliedMedia;
@property(nonatomic, assign) CGRect liveAppliedFrame;
@property(nonatomic, assign) BOOL liveChanged;
@property(nonatomic, assign) BOOL liveMediaChanged;
@property(nonatomic, assign) CGRect liveNativeFrame;
@property(nonatomic, assign) CGSize liveNativeViewport;
@property(nonatomic, weak) UIViewController *rotationOwner;
@property(nonatomic, weak) UIView *pendingLiveFeedTable;
@property(nonatomic, assign) CGFloat pendingBottomBarHeight;
@property(nonatomic, assign) BOOL adjusted;
@property(nonatomic, assign) CGRect normalWindowFrame;
@property(nonatomic, assign) BOOL hasNormalWindowFrame;
@property(nonatomic, assign) CGSize normalRenderSize;
@property(nonatomic, weak) UIWindow *normalWindow;
@property(nonatomic, weak) UIView *normalCell;
@property(nonatomic, assign) CGRect normalCellWindowFrame;
@property(nonatomic, assign) CGAffineTransform nativeImageTransform;
@property(nonatomic, assign) CGAffineTransform closedImageTransform;
@property(nonatomic, assign) BOOL hasImageTransform;
@property(nonatomic, assign) BOOL hasClosedImageTransform;
@property(nonatomic, assign) BOOL imageAdjusted;
@property(nonatomic, weak) UIImageView *imageContent;
@property(nonatomic, assign) BOOL mediaHost;
@property(nonatomic, assign) BOOL mediaHostSuspended;
@property(nonatomic, weak) UIView *mediaHostParent;
@property(nonatomic, assign) CGRect mediaHostParentBounds;
@property(nonatomic, assign) BOOL bottomBarEnabled;
@property(nonatomic, assign) CGRect nativeHostFrame;
@property(nonatomic, weak) UIView *nativeHostParent;
@property(nonatomic, weak) UIWindow *nativeHostWindow;
@property(nonatomic, assign) CGRect nativeHostParentBounds;
@property(nonatomic, assign) BOOL hasNativeHostFrame;
@property(nonatomic, assign) CGRect fullscreenHostFrame;
@property(nonatomic, strong) NSMapTable<UIView *, NSMutableDictionary *> *bottomBackgrounds;
@property(nonatomic, weak) UIView *transparentBottomBar;
@property(nonatomic, assign) BOOL applyingBottomBackground;
@property(nonatomic, assign) BOOL updatingBottomBar;
@property(nonatomic, assign) NSUInteger liveDiagnosticSampleCount;
@property(nonatomic, assign) NSUInteger liveDiagnosticAttemptCount;
@property(nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *liveDiagnosticSignatures;
@end
@implementation DYYYFullscreenPlayerState
@end

static NSUInteger gDYYYLiveLayoutDiagnosticSamples;
static NSUInteger gDYYYLiveLayoutDiagnosticAttempts;

@interface DYYYFullscreenCoordinator ()
+ (NSHashTable<UIView *> *)previewContents;
+ (UIView *)previewContentRoot:(UIView *)anchor controller:(UIViewController *)controller;
+ (CGRect)previewContentBounds:(UIView *)root inWindow:(UIWindow *)window nativePage:(UIView *)page entry:(BOOL *)entry tag:(BOOL *)hasTag;
+ (BOOL)previewFeedFitsWindow:(UIView *)table target:(CGRect)target;
+ (CGRect)previewContentViewport:(UIView *)page table:(UIView *)table controller:(UIViewController *)controller;
+ (void)restorePreviewContent:(UIView *)root state:(DYYYFullscreenPlayerState *)s;
+ (void)layoutPreviewContent:(UIView *)page;
+ (void)updatePreviewContent:(UIView *)page;
+ (BOOL)visible:(UIView *)view;
+ (BOOL)isMixVideoCollectionView:(UIView *)view;
+ (BOOL)isHomeFeed:(UIView *)table owner:(UIViewController *)owner;
+ (NSHashTable<UIView *> *)tabBars;
+ (void)checkPreviewPages:(UIView *)table;
+ (CGRect)homeFeedFrame:(UIView *)table proposed:(CGRect)frame state:(DYYYFullscreenPlayerState *)state;
+ (void)queueRootBars:(UIWindow *)window;
+ (void)layoutRootTabBar:(UIView *)bar;
+ (void)updateInteraction:(UIViewController *)controller view:(UIView *)view state:(DYYYFullscreenPlayerState *)state;
+ (void)applyFeedTable:(UIView *)table bottomBarHeight:(CGFloat)bottomBarHeight;
+ (BOOL)hasCurrentNativeHostForView:(UIView *)view state:(DYYYFullscreenPlayerState *)state;
+ (BOOL)hasCurrentClosedInteractionForView:(UIView *)view state:(DYYYFullscreenPlayerState *)state;
+ (BOOL)isLiveTransitionActiveForController:(UIViewController *)controller;
@end

@implementation DYYYFullscreenCoordinator
+ (NSString *)buildIdentifier { return @"fullscreen-native-rotation-41.1.35"; }
+ (BOOL)isLiveTransitionActiveForController:(UIViewController *)controller {
    for (NSUInteger depth=0;controller&&depth<16;depth++,controller=controller.parentViewController) {
        UIView *root=controller.viewIfLoaded;
        DYYYFullscreenPlayerState *state=objc_getAssociatedObject(root,@selector(state:));
        if (state.rotationActive && state.rotationOwner==controller) return YES;
    }
    return NO;
}
+ (NSUInteger)beginLiveTransition:(UIViewController *)controller coordinator:(id<UIViewControllerTransitionCoordinator>)coordinator {
    if (![NSThread isMainThread] || !controller || !coordinator) return 0;
    if (!controller.viewIfLoaded) return 0;
    DYYYFullscreenPlayerState *state=[self state:controller.viewIfLoaded];
    NSUInteger epoch=state.rotationEpoch+1;
    if (!epoch) epoch=1;
    state.rotationEpoch=epoch;
    state.rotationOwner=controller;
    state.rotationActive=YES;
    UIWindow *window=controller.viewIfLoaded.window;
    state.rotationWindow=window;
    // Feed and audience may have different controller chains in the same UIWindow.
    if (window) {
        DYYYFullscreenPlayerState *gate=[self state:window];
        gate.feedGeneration++;
        gate.rotationRoot=controller.viewIfLoaded;
    }
    return epoch;
}
+ (void)endLiveTransition:(UIViewController *)controller epoch:(NSUInteger)epoch cancelled:(BOOL)cancelled {
    (void)cancelled; // Cancellation is stable too; UIKit must receive the next layout pass.
    if (![NSThread isMainThread] || !controller || !epoch) return;
    UIView *root=controller.viewIfLoaded;
    DYYYFullscreenPlayerState *state=objc_getAssociatedObject(root,@selector(state:));
    if (!state.rotationActive || state.rotationOwner!=controller || state.rotationEpoch!=epoch) return;
    state.rotationActive=NO;
    UIWindow *window=state.rotationWindow;
    DYYYFullscreenPlayerState *gate=objc_getAssociatedObject(window,@selector(state:));
    if (gate.rotationRoot==root) {gate.rotationRoot=nil;gate.feedGeneration++;}
    // Request a layout only; no changes to frames in the completion callback.
    if (root) [root setNeedsLayout];
    UIView *table=state.pendingLiveFeedTable;
    CGFloat bottom=state.pendingBottomBarHeight;
    state.pendingLiveFeedTable=nil;
    __weak UIViewController *weakController=controller;
    __weak UIView *weakTable=table;
    __weak UIView *weakRoot=root;
    __weak UIWindow *weakWindow=window;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIViewController *owner=weakController;UIView *currentTable=weakTable;
        UIView *currentRoot=owner.viewIfLoaded;
        if (!owner||!currentRoot||currentRoot!=weakRoot||!weakWindow||currentRoot.window!=weakWindow||
            [UIView inheritedAnimationDuration]>0) return;
        DYYYFullscreenPlayerState *live=objc_getAssociatedObject(currentRoot,@selector(state:));
        if (live.rotationEpoch!=epoch||live.rotationActive||live.rotationOwner!=owner) return;
        [currentRoot setNeedsLayout];
        if (currentTable.window==currentRoot.window && currentTable) {
            DYYYFullscreenPlayerState *feed=objc_getAssociatedObject(currentTable,@selector(state:));
            feed.hasFeedAttempt=NO;
            if ([currentTable isDescendantOfView:currentRoot])
                [self layoutFeedTable:currentTable bottomBarHeight:bottom];
            else [currentTable setNeedsLayout]; // A sibling page must supply its own fresh inputs.
        }
        if (live.liveContainer.window==currentRoot.window && [live.liveContainer isDescendantOfView:currentRoot])
            [self refreshLiveMedia:live.liveContainer];
    });
}
+ (void)leaveLiveTransition:(UIViewController *)controller {
    if (![NSThread isMainThread] || !controller) return;
    DYYYFullscreenPlayerState *state=objc_getAssociatedObject(controller.viewIfLoaded,@selector(state:));
    if (state && state.rotationOwner==controller) {
        DYYYFullscreenPlayerState *gate=objc_getAssociatedObject(state.rotationWindow,@selector(state:));
        if (gate) gate.feedGeneration++;
        if (gate.rotationRoot==controller.viewIfLoaded) gate.rotationRoot=nil;
        state.rotationEpoch++;state.rotationActive=NO;state.rotationWindow=nil;
        state.pendingLiveFeedTable=nil;state.liveContainer=nil;
    }
}
+ (BOOL)shouldYieldNativeGeometryForView:(UIView *)view controller:(UIViewController *)controller {
    if (![NSThread isMainThread] || !view || !view.superview) return YES;
    DYYYFullscreenPlayerState *request=objc_getAssociatedObject(view,@selector(state:));
    BOOL feed=request.feedSubject || [view isKindOfClass:[UITableView class]];
    if (feed && [UIView inheritedAnimationDuration]>0) return YES;
    UIWindow *window = view.window;
    if (feed && [view isKindOfClass:[UIScrollView class]]) {
        UIScrollView *scroll=(UIScrollView *)view;
        if (scroll.tracking || scroll.dragging || scroll.decelerating) return YES;
    }
    if (feed && window) {
        if (!window.windowScene.interfaceOrientation || window.bounds.size.width>=window.bounds.size.height) return YES;
        DYYYFullscreenPlayerState *gate=objc_getAssociatedObject(window,@selector(state:));
        DYYYFullscreenPlayerState *rotation=objc_getAssociatedObject(gate.rotationRoot,@selector(state:));
        if (rotation.rotationActive && rotation.rotationWindow==window && rotation.rotationOwner) return YES;
    }
    // 离屏预加载仍可按合法父容器排版；不能把离窗本身当作永久禁用。
    CGSize size = window ? window.bounds.size : view.superview.bounds.size;
    if (!isfinite(size.width) || !isfinite(size.height) || size.width <= 0 || size.height <= 0 || size.width > size.height) return YES;
    if (@available(iOS 13.0, *)) {
        if (UIInterfaceOrientationIsLandscape(window.windowScene.interfaceOrientation)) return YES;
    }
    // 不读取正在旋转的 frame；任一祖先存在变换时，让原生 bounds/center 更新先完成。
    UIView *ancestor = view;
    for (NSUInteger depth = 0; ancestor && depth < 32; depth++, ancestor = ancestor.superview) {
        CGAffineTransform transform = ancestor.transform;
        if (!isfinite(transform.a) || !isfinite(transform.b) || !isfinite(transform.c) || !isfinite(transform.d) ||
            !isfinite(transform.tx) || !isfinite(transform.ty)) return YES;
        if (ancestor == view ? !CGAffineTransformIsIdentity(transform) :
            (fabs(transform.b) > 0.000001 || fabs(transform.c) > 0.000001 || transform.a <= 0 || transform.d <= 0)) return YES;
        if (ancestor == window) break;
    }
    if (window ? ancestor != window : ancestor != nil) return YES;
    if (!controller) controller = [DYYYUtils firstAvailableViewControllerFromView:view];
    if ([self isLiveTransitionActiveForController:controller]) return YES;
    // UIKit 的 getter 已向祖先查找；只保留有界父链校验，不逐层重复查询。
    UIViewController *ancestorController = controller;
    for (NSUInteger depth = 0; ancestorController && depth < 16; depth++)
        ancestorController = ancestorController.parentViewController;
    if (ancestorController) return YES;
    id<UIViewControllerTransitionCoordinator> transition = controller.transitionCoordinator;
    // 横屏目标尚未反映到 window.bounds 的早期阶段，也不能先套用竖屏规则。
    if (transition && (feed || !CGAffineTransformIsIdentity(transition.targetTransform))) return YES;
    return NO;
}
// The background can fill the screen; the caption and entry controls cannot use
// the navigation strip. Track only actual pre-stream stacks, never a feed cell.
+ (NSHashTable<UIView *> *)previewContents {
    static NSHashTable *tables;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ tables=[NSHashTable weakObjectsHashTable]; });
    return tables;
}
+ (UIView *)previewContentRoot:(UIView *)anchor controller:(UIViewController *)controller {
    Class pre=NSClassFromString(@"AWELiveNewPreStreamViewController");
    Class a=NSClassFromString(@"AWEElementStackView"), b=NSClassFromString(@"IESLiveStackView");
    if (!pre || ![controller isKindOfClass:pre] || !anchor.window ||
#if defined(DYYY_LP_CAPTURE)
        !((a && [anchor isKindOfClass:a]) || (b && [anchor isKindOfClass:b]))) { DYYYLPMark("anchor_rejected",anchor,nil,CGRectZero,0,0); return nil; }
#else
        !((a && [anchor isKindOfClass:a]) || (b && [anchor isKindOfClass:b]))) return nil;
#endif
    UIView *page=controller.viewIfLoaded,*root=nil;
#if defined(DYYY_LP_CAPTURE)
    if (!page || page.window!=anchor.window) { DYYYLPMark("page_window",anchor,page,CGRectZero,0,0); return nil; }
#else
    if (!page || page.window!=anchor.window) return nil;
#endif
    UIView *v=anchor;
    for (NSUInteger i=0;v && i<24;i++,v=v.superview) {
#if defined(DYYY_LP_CAPTURE)
        if (v.window!=anchor.window || v.hidden || v.alpha<0.01) { DYYYLPMark("ancestor_hidden_or_window",v,anchor,CGRectZero,i,0); return nil; }
#else
        if (v.window!=anchor.window || v.hidden || v.alpha<0.01) return nil;
#endif
        if (v==page) return root;
        CGAffineTransform t=v.transform;
        if (!isfinite(t.a)||!isfinite(t.d)||t.a<=0||t.d<=0||t.b!=0||t.c!=0||
#if defined(DYYY_LP_CAPTURE)
            !isfinite(t.tx)||!isfinite(t.ty)||[v isKindOfClass:[UIScrollView class]]) { DYYYLPMark("ancestor_transform_or_scroll",v,anchor,CGRectZero,i,0); return nil; }
#else
            !isfinite(t.tx)||!isfinite(t.ty)||[v isKindOfClass:[UIScrollView class]]) return nil;
#endif
        if ((a && [v isKindOfClass:a]) || (b && [v isKindOfClass:b])) root=v;
    }
#if defined(DYYY_LP_CAPTURE)
    DYYYLPMark("ancestor_page_not_reached",anchor,v,CGRectZero,0,0);
#endif
    return nil;
}
// The outer stack may have transparent padding. Only count visible foreground
// controls; reject a mixed media host or an incomplete traversal.
+ (CGRect)previewContentBounds:(UIView *)root inWindow:(UIWindow *)window nativePage:(UIView *)page entry:(BOOL *)entry tag:(BOOL *)hasTag {
    Class guide=NSClassFromString(@"AWELivePrestreamGuideView");
    Class tag=NSClassFromString(@"AWELiveFeedLabelTagView");
    Class player=NSClassFromString(@"TTPlayerView2"), live=NSClassFromString(@"HTSLive4LayerContainerView");
    // Recover only offsets that still belong to this page. A previously moved
    // child affects its own descendants, never the rest of its parent's union.
    CGFloat delta[32]={0};
    if (page) {
        UIView *p=root.superview;
        for (NSUInteger depth=0;p && p!=page && depth<24;depth++,p=p.superview) {
            DYYYFullscreenPlayerState *s=objc_getAssociatedObject(p,@selector(state:));
            if (s.previewShifted && s.previewPage==page && s.previewParent==p.superview &&
                CGPointEqualToPoint(p.center,s.previewAppliedCenter)) {
                delta[0]+=[p.superview convertPoint:s.previewNativeCenter toView:window].y-
                          [p.superview convertPoint:p.center toView:window].y;
            }
        }
#if defined(DYYY_LP_CAPTURE)
        if (p!=page) { DYYYLPMark("lost_page",root,p,CGRectZero,0,0); return CGRectNull; }
#else
        if (p!=page) return CGRectNull;
#endif
    }
    UIView *queue[32]={root}; NSUInteger count=1;
    CGFloat left=INFINITY,top=INFINITY,right=-INFINITY,bottom=-INFINITY;
    for (NSUInteger i=0;i<count;i++) {
        UIView *v=queue[i];
        CGFloat dy=delta[i];
        if ((player && [v isKindOfClass:player]) || (live && [v isKindOfClass:live]) ||
#if defined(DYYY_LP_CAPTURE)
            [v isKindOfClass:[UIScrollView class]] || v.window!=window) {
            DYYYLPMark((player && [v isKindOfClass:player]) ? "player" :
                       (live && [v isKindOfClass:live]) ? "live_layer" :
                       [v isKindOfClass:[UIScrollView class]] ? "scroll" : "other_window",
                       v,root,CGRectZero,i,count);
            return CGRectNull;
        }
#else
            [v isKindOfClass:[UIScrollView class]] || v.window!=window) return CGRectNull;
#endif
        if (page) {
            DYYYFullscreenPlayerState *s=objc_getAssociatedObject(v,@selector(state:));
            if (s.previewShifted && s.previewPage==page && s.previewParent==v.superview &&
                CGPointEqualToPoint(v.center,s.previewAppliedCenter)) {
                dy+=[v.superview convertPoint:s.previewNativeCenter toView:window].y-
                    [v.superview convertPoint:v.center toView:window].y;
            }
#if defined(DYYY_LP_CAPTURE)
            if (!isfinite(dy)) { DYYYLPMark("invalid_offset",v,root,CGRectZero,i,0); return CGRectNull; }
#else
            if (!isfinite(dy)) return CGRectNull;
#endif
        }
        if (v.hidden || v.alpha<0.01) continue;
        if (v!=root && ([v isKindOfClass:[UILabel class]] || [v isKindOfClass:[UIControl class]] ||
            (guide && [v isKindOfClass:guide]) || (tag && [v isKindOfClass:tag]) || v.isAccessibilityElement)) {
            CGRect r=[v convertRect:v.bounds toView:window];
            r.origin.y+=dy;
            if ([DYYYFullscreenGeometry isFiniteLayoutRect:r]) {
                if (entry && guide && [v isKindOfClass:guide]) *entry=YES;
                if (hasTag && tag && [v isKindOfClass:tag]) *hasTag=YES;
#if defined(DYYY_LP_CAPTURE)
                DYYYLPObserve(if (gDYYYLPBatch.detailCount++<16) {
                    DYYYLPNote("foreground",v,v.superview,r,i,dy);
                } else { gDYYYLPBatch.omitted++; });
#endif
                left=MIN(left,r.origin.x);top=MIN(top,r.origin.y);
                right=MAX(right,CGRectGetMaxX(r));bottom=MAX(bottom,CGRectGetMaxY(r));
            }
        }
        for (UIView *child in v.subviews) {
#if defined(DYYY_LP_CAPTURE)
            if (count==32 || child.superview!=v) {
                DYYYLPMark(count==32 ? "measure_limit" : "child_changed",v,root,CGRectZero,i,count);
                return CGRectNull;
            }
#else
            if (count==32 || child.superview!=v) return CGRectNull;
#endif
            delta[count]=dy;
            queue[count++]=child;
        }
    }
#if defined(DYYY_LP_CAPTURE)
    if (right<=left || bottom<=top) { DYYYLPMark("no_foreground",root,nil,CGRectZero,count,0); return CGRectNull; }
#else
    if (right<=left || bottom<=top) return CGRectNull;
#endif
    return CGRectMake(left,top,right-left,bottom-top);
}
+ (BOOL)previewFeedFitsWindow:(UIView *)table target:(CGRect)target {
    // Parent bounds and window bounds can be equal while the parent is sliding
    // into view. Check the proposed *window* rect, also before anchor discovery.
    UIWindow *w=table.window;UIView *p=table.superview;
    if (!w || !p || p.window!=w || ![DYYYFullscreenGeometry isFiniteLayoutRect:target]) return NO;
    CGRect r=[p convertRect:target toView:w], limit=w.bounds;
    return [DYYYFullscreenGeometry isFiniteLayoutRect:r] && fabs(r.origin.x-limit.origin.x)<=1 &&
        fabs(r.size.width-limit.size.width)<=1 && fabs(r.size.height-target.size.height)<=1 &&
        r.origin.y>=limit.origin.y-1 && fabs(CGRectGetMaxY(r)-CGRectGetMaxY(limit))<=1;
}
+ (CGRect)previewContentViewport:(UIView *)page table:(UIView *)table controller:(UIViewController *)controller {
    UIWindow *w=table.window;
    if (!w || page.window!=w || page!=controller.viewIfLoaded || ![page isDescendantOfView:table] ||
        ![self previewFeedFitsWindow:table target:table.frame] || ![self visible:page] ||
        ![self isHomeFeed:table owner:controller] ||
#if defined(DYYY_LP_CAPTURE)
        ![self isHomeFeed:table owner:[DYYYUtils firstAvailableViewControllerFromView:table]]) { DYYYLPMark("viewport_owner_or_table",page,table,CGRectZero,0,0); return CGRectNull; }
#else
        ![self isHomeFeed:table owner:[DYYYUtils firstAvailableViewControllerFromView:table]]) return CGRectNull;
#endif
    CGRect limit=w.bounds, r=[page convertRect:page.bounds toView:w];
#if defined(DYYY_LP_CAPTURE)
    DYYYLPMark("page_bounds",page,table,r,0,0);
#endif
    if (![DYYYFullscreenGeometry isFiniteLayoutRect:r] || fabs(r.origin.x-limit.origin.x)>1 ||
        fabs(r.size.width-limit.size.width)>1 || r.origin.y<limit.origin.y-1 ||
        r.origin.y>limit.origin.y+w.safeAreaInsets.top+1 || CGRectGetMaxY(r)>CGRectGetMaxY(limit)+1 ||
#if defined(DYYY_LP_CAPTURE)
        CGRectGetMaxY(r)<CGRectGetMidY(limit)) { DYYYLPMark("page_range",page,table,r,0,0); return CGRectNull; }
#else
        CGRectGetMaxY(r)<CGRectGetMidY(limit)) return CGRectNull;
#endif
    CGRect guide=limit;
    for (UIView *bar in [self tabBars].allObjects) {
        if (bar.window!=w || ![self visible:bar] || [bar isDescendantOfView:page]) continue;
        CGRect panel=[bar convertRect:bar.bounds toView:w];
        if (![DYYYFullscreenGeometry isFiniteLayoutRect:panel] || fabs(panel.origin.x-limit.origin.x)>1 ||
            fabs(panel.size.width-limit.size.width)>1 || panel.size.height>limit.size.height*.25 ||
            panel.origin.y<limit.origin.y+limit.size.height*.75 ||
            CGRectGetMaxY(panel)<CGRectGetMaxY(limit)-w.safeAreaInsets.bottom-1 ||
            CGRectGetMaxY(panel)>CGRectGetMaxY(limit)+1) continue;
        guide=[DYYYFullscreenGeometry unoccludedViewport:guide top:limit.origin.y panel:panel gap:0];
#if defined(DYYY_LP_CAPTURE)
        DYYYLPMark("tab_bar",bar,nil,panel,CGRectGetMaxY(guide),0);
#endif
    }
    return guide;
}
+ (void)restorePreviewContent:(UIView *)root state:(DYYYFullscreenPlayerState *)s {
    if (!s.applying && s.previewShifted) {
        BOOL ours=root.superview && s.previewParent==root.superview &&
            CGPointEqualToPoint(root.center,s.previewAppliedCenter);
        s.previewShifted=NO;
        if (ours) {
            s.applying=YES;
            @try { root.center=s.previewNativeCenter; }
            @catch (__unused NSException *exception) { s.previewShifted=YES; }
            @finally { s.applying=NO; }
        }
    }
    if (s.previewChildren) {
        for (UIView *child in s.previewChildren.allObjects) {
            DYYYFullscreenPlayerState *cs=objc_getAssociatedObject(child,@selector(state:));
            if (cs.previewPage==s.previewPage || !cs.previewPage)
                [self restorePreviewContent:child state:cs];
        }
        s.previewChildren=nil;
    }
}
+ (void)leaveFeedPreview:(UIView *)root {
    if (![NSThread isMainThread] || !root) return;
    DYYYFullscreenPlayerState *s=objc_getAssociatedObject(root,@selector(state:));
    if (!s.previewPage || s.applying) return;
    UIView *page=s.previewPage;
    DYYYFullscreenPlayerState *batch=objc_getAssociatedObject(page,@selector(state:));
    if (s.previewOuter && s.previewOuter!=root) {
        DYYYFullscreenPlayerState *outer=objc_getAssociatedObject(s.previewOuter,@selector(state:));
        [outer.previewChildren removeObject:root];
    }
    if (s.previewChildren) {
        for (UIView *child in s.previewChildren.allObjects) {
            DYYYFullscreenPlayerState *cs=objc_getAssociatedObject(child,@selector(state:));
            if (cs.previewOuter==root) cs.previewOuter=nil;
            if (cs.previewPage==page) { [batch.previewRoots removeObject:child]; cs.previewPage=nil; }
            [self restorePreviewContent:child state:cs];
        }
        s.previewChildren=nil;
    }
    s.previewOuter=nil;
    [batch.previewRoots removeObject:root];
    s.previewPage=nil;
    [self restorePreviewContent:root state:s];
    if (batch.previewRoots.count==0) [[self previewContents] removeObject:page];
    else [self layoutPreviewContent:page];
}
+ (void)layoutPreviewContent:(UIView *)page {
    DYYYFullscreenPlayerState *batch=objc_getAssociatedObject(page,@selector(state:));
    if (!page || !batch.previewRoots || batch.previewQueued || batch.previewBusy) return;
    batch.previewQueued=YES;
    __weak UIView *weakPage=page;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView *active=weakPage;
        if (!active) return;
        DYYYFullscreenPlayerState *current=objc_getAssociatedObject(active,@selector(state:));
        current.previewQueued=NO;
        if (current.previewBusy) return;
        current.previewBusy=YES;
#if defined(DYYY_LP_CAPTURE)
        DYYYLPBegin(NO);
#endif
        @try { [self updatePreviewContent:active]; }
#if defined(DYYY_LP_CAPTURE)
        @catch (__unused NSException *exception) { DYYYLPMark("layout_exception",active,nil,CGRectZero,0,0); }
#else
        @catch (__unused NSException *exception) { /* Wait for another native event. */ }
#endif
        @finally { current.previewBusy=NO; }
#if defined(DYYY_LP_CAPTURE)
        DYYYLPEnd();
#endif
    });
}
+ (void)updatePreviewContent:(UIView *)page {
    DYYYFullscreenPlayerState *batch=objc_getAssociatedObject(page,@selector(state:));
    UIViewController *owner=batch.previewController;
    UIView *table=batch.previewList;
    UIWindow *w=page.window;
    NSArray *roots=batch.previewRoots.allObjects;
#if defined(DYYY_LP_CAPTURE)
    DYYYLPMark("update",page,table,CGRectZero,roots.count,0);
#endif
#if defined(DYYY_LP_CAPTURE)
    if (!roots.count) { DYYYLPMark("no_roots",page,nil,CGRectZero,0,0); return; }
#else
    if (!roots.count) return;
#endif
    if (!DYYYGetBool(@"DYYYEnableFullScreen") || !w || !owner || owner.viewIfLoaded!=page ||
        table.window!=w || [DYYYUtils firstAvailableViewControllerFromView:page]!=owner) {
#if defined(DYYY_LP_CAPTURE)
            DYYYLPMark("page_gate",page,table,CGRectZero,0,0);
#endif
        for (UIView *root in roots) [self restorePreviewContent:root state:objc_getAssociatedObject(root,@selector(state:))];
        return;
    }
#if defined(DYYY_LP_CAPTURE)
    if ([self shouldYieldNativeGeometryForView:table controller:owner]) { DYYYLPMark("native_yield",page,table,CGRectZero,0,0); return; }
    if ([self hasCommentInWindow:w]) { DYYYLPMark("comment",page,table,CGRectZero,0,0); return; }
#else
    if ([self shouldYieldNativeGeometryForView:table controller:owner] || [self hasCommentInWindow:w]) return;
#endif
    CGRect guide=[self previewContentViewport:page table:table controller:owner];
#if defined(DYYY_LP_CAPTURE)
    if (CGRectIsNull(guide)) { DYYYLPMark("viewport_rejected",page,table,CGRectZero,0,0); return; }
#else
    if (CGRectIsNull(guide)) return;
#endif
    CGFloat edge=CGRectGetMaxY(guide), bottom=CGRectGetMaxY(w.bounds);
    CGFloat strip=bottom-edge;
#if defined(DYYY_LP_CAPTURE)
    DYYYLPMark("usable_rect",page,table,guide,edge,strip);
#endif
    // Sort registered stacks from outer to inner so a valid parent wins over
    // its children, and a rejected parent falls through to safe nested stacks.
    UIView *ordered[32];NSUInteger orderedCount=0;
    for (UIView *root in roots) {
#if defined(DYYY_LP_CAPTURE)
        if (orderedCount==32) { DYYYLPMark("too_many_roots",root,nil,CGRectZero,roots.count,0); return; }
#else
        if (orderedCount==32) return;
#endif
        NSUInteger depth=0;for (UIView *v=root;v&&v!=page&&depth<24;v=v.superview) depth++;
        NSUInteger j=orderedCount;
        while (j>0) {
            UIView *prev=ordered[j-1];
            NSUInteger pd=0;for (UIView *v=prev;v&&v!=page&&pd<24;v=v.superview) pd++;
            if (pd<=depth) break;
            ordered[j]=prev;j--;
        }
        ordered[j]=root;orderedCount++;
    }
    // Reconstruct the native position mathematically. Do not move a view back and
    // forth to measure it. An updated native center always wins over our snapshot.
    UIView *group[8]; CGRect boxes[8]; CGPoint native[8],target[8]; BOOL guides[8],tags[8],entries[8];
    UIView *rejectedParents[8]; NSUInteger n=0,rejectedCount=0; CGFloat overlap=0;
    for (NSUInteger idx=0;idx<orderedCount;idx++) {
        UIView *root=ordered[idx];
        DYYYFullscreenPlayerState *s=objc_getAssociatedObject(root,@selector(state:));
        UIView *parent=root.superview;
#if defined(DYYY_LP_CAPTURE)
        DYYYLPMark("candidate",root,parent,CGRectZero,idx,s.previewOuter!=nil);
#endif
#if defined(DYYY_LP_CAPTURE)
        if (!s || s.applying || s.previewPage!=page) { DYYYLPMark("candidate_state",root,parent,CGRectZero,idx,0); continue; }
#else
        if (!s || s.applying || s.previewPage!=page) continue;
#endif
        BOOL covered=NO;
        for (NSUInteger i=0;i<n;i++) if ([root isDescendantOfView:group[i]]) { covered=YES;break; }
#if defined(DYYY_LP_CAPTURE)
        if (covered) { DYYYLPMark("covered",root,parent,CGRectZero,idx,0); continue; }
#else
        if (covered) continue;
#endif
        BOOL validRoot=NO;
        if (strip>0 && parent && [DYYYUtils firstAvailableViewControllerFromView:root]==owner) {
#if defined(DYYY_LP_CAPTURE)
            DYYYLPMark("owner_ok",root,parent,CGRectZero,idx,0);
#endif
            if (!s.previewOuter) validRoot=[self previewContentRoot:root controller:owner]==root;
            else {
                // Only preserve a child stack when its ancestor path up to page is valid.
                Class a=NSClassFromString(@"AWEElementStackView"), b=NSClassFromString(@"IESLiveStackView");
                if ((a && [root isKindOfClass:a]) || (b && [root isKindOfClass:b])) {
                    UIView *v=root;
                    for (NSUInteger depth=0;v && v!=page && depth<24;v=v.superview,depth++) {
                        CGAffineTransform t=v.transform;
                        if (v.window!=w || v.hidden || v.alpha<0.01 || [v isKindOfClass:[UIScrollView class]] ||
#if defined(DYYY_LP_CAPTURE)
                            !isfinite(t.a)||!isfinite(t.d)||t.a<=0||t.d<=0||t.b!=0||t.c!=0||!isfinite(t.tx)||!isfinite(t.ty)) { DYYYLPMark("child_path",v,root,CGRectZero,idx,depth); break; }
#else
                            !isfinite(t.a)||!isfinite(t.d)||t.a<=0||t.d<=0||t.b!=0||t.c!=0||!isfinite(t.tx)||!isfinite(t.ty)) break;
#endif
                    }
                    validRoot=(v==page);
                }
            }
        }
        if (!validRoot) {
#if defined(DYYY_LP_CAPTURE)
            DYYYLPMark(strip<=0 ? "no_bar_space" : (!parent ? "no_parent" : "owner_or_path"),root,parent,CGRectZero,idx,strip);
#endif
            [self restorePreviewContent:root state:s];continue;
        }
#if defined(DYYY_LP_CAPTURE)
        if (n==8) { DYYYLPMark("group_limit",root,parent,CGRectZero,n,0); return; }
#else
        if (n==8) return;
#endif
        CGPoint c=root.center;
#if defined(DYYY_LP_CAPTURE)
        if (!isfinite(c.x)||!isfinite(c.y)) { DYYYLPMark("invalid_center",root,parent,CGRectZero,0,0); return; }
#else
        if (!isfinite(c.x)||!isfinite(c.y)) return;
#endif
        if (s.previewShifted && (s.previewParent!=parent || !CGPointEqualToPoint(c,s.previewAppliedCenter)))
#if defined(DYYY_LP_CAPTURE)
            {
                DYYYLPMark(s.previewParent==parent ? "center_changed" : "reparented",root,parent,CGRectZero,s.previewAppliedCenter.y,c.y);
                s.previewShifted=NO;
            }
#else
            s.previewShifted=NO;
#endif
        CGPoint original=s.previewShifted?s.previewNativeCenter:c;
        BOOL entry=NO,hasTag=NO;
        CGRect rect=[self previewContentBounds:root inWindow:w nativePage:page entry:&entry tag:&hasTag];
        if (![DYYYFullscreenGeometry isFiniteLayoutRect:rect] || !CGRectIntersectsRect(w.bounds,rect) ||
            rect.origin.y<CGRectGetMidY(w.bounds) || CGRectGetMaxY(rect)>bottom+1) {
            BOOL hasChild=NO;
            for (NSUInteger k=idx+1;k<orderedCount;k++)
                if ([ordered[k] isDescendantOfView:root]) { hasChild=YES;break; }
#if defined(DYYY_LP_CAPTURE)
                DYYYLPMark(CGRectIsNull(rect) ? "measure_rejected" :
                       ![DYYYFullscreenGeometry isFiniteLayoutRect:rect] ? "invalid_rect" :
                       !CGRectIntersectsRect(w.bounds,rect) ? "outside_window" :
                       rect.origin.y<CGRectGetMidY(w.bounds) ? "above_middle" : "below_window",
                       root,parent,rect,idx,hasChild);
#endif
            if (hasChild) {
#if defined(DYYY_LP_CAPTURE)
                if (rejectedCount==8) { DYYYLPMark("rejected_parent_limit",root,nil,CGRectZero,0,0); return; }
#else
                if (rejectedCount==8) return;
#endif
                rejectedParents[rejectedCount++]=root;
                continue;
            }
            [self restorePreviewContent:root state:s];continue;
        }
        group[n]=root;boxes[n]=rect;native[n]=original;guides[n]=entry;tags[n]=hasTag;entries[n]=entry;
        overlap=MAX(overlap,CGRectGetMaxY(rect)-edge);
#if defined(DYYY_LP_CAPTURE)
        DYYYLPMark("accepted",root,parent,rect,n,(entry?1:0)+(hasTag?2:0));
#endif
        n++;
    }
#if defined(DYYY_LP_CAPTURE)
    DYYYLPMark("groups",page,table,guide,n,overlap);
#endif
#if defined(DYYY_LP_CAPTURE)
    if (!isfinite(overlap) || overlap>strip+1) { DYYYLPMark("lift_out_of_range",page,table,guide,overlap,strip); return; }
#else
    if (!isfinite(overlap) || overlap>strip+1) return;
#endif
    // Mark the entry and the rows touching the navigation. If a separate title
    // lies in a moving row's path, carry it too. Only the small, measured
    // foreground group participates. The order of weak-set enumeration is arbitrary.
    for (NSUInteger i=0;i<n;i++) guides[i]=guides[i] || CGRectGetMaxY(boxes[i])>edge;
    for (NSUInteger pass=0;pass<n && overlap>.25;pass++) {
        BOOL added=NO;
        for (NSUInteger i=0;i<n;i++) if (guides[i]) {
            CGRect path=boxes[i];path.origin.y-=overlap;path.size.height+=overlap;
            for (NSUInteger j=0;j<n;j++) if (!guides[j] && CGRectIntersectsRect(path,boxes[j])) {
                guides[j]=YES;added=YES;
            }
        }
        if (!added) break;
    }
    // Keep foreground text and the enter-room guide moving together so rows do
    // not slide into a stationary entry button when their outer wrapper failed.
    if (overlap>.25) {
        BOOL rowMoved=NO,guideMoved=NO;
        for (NSUInteger i=0;i<n;i++) if (guides[i]) {
            if (tags[i] || CGRectGetMaxY(boxes[i])>edge) rowMoved=YES;
            if (entries[i]) guideMoved=YES;
        }
#if defined(DYYY_LP_CAPTURE)
        DYYYLPMark(rowMoved && !guideMoved ? "hold_pair" : "pair_ok",page,table,guide,overlap,n);
#endif
        if (rowMoved && !guideMoved) return;
    }
    for (NSUInteger i=0;i<n;i++) {
        UIView *parent=group[i].superview;
        CGFloat lift=guides[i] ? overlap : 0;
#if defined(DYYY_LP_CAPTURE)
        DYYYLPMark("plan",group[i],parent,boxes[i],i,lift);
#endif
        CGPoint p=[parent convertPoint:native[i] toView:w];
        p.y-=lift;
        CGPoint local=[parent convertPoint:p fromView:w];
#if defined(DYYY_LP_CAPTURE)
        if (!isfinite(local.y) || !isfinite(local.x) || fabs(local.x-native[i].x)>.25) { DYYYLPMark("conversion_failed",group[i],parent,boxes[i],i,lift); return; }
#else
        if (!isfinite(local.y) || !isfinite(local.x) || fabs(local.x-native[i].x)>.25) return;
#endif
        target[i]=CGPointMake(native[i].x,local.y);
        // A drawn control outside a small ancestor may no longer accept touches.
        // Never solve this by disabling clipping or changing hit-testing.
        if (lift>.25) {
            CGRect moved=boxes[i];moved.origin.y-=lift;
            for (UIView *v=parent;v && v!=table;v=v.superview) {
                CGRect host=[v convertRect:v.bounds toView:w];
                if (![DYYYFullscreenGeometry isFiniteLayoutRect:host] ||
#if defined(DYYY_LP_CAPTURE)
                    moved.origin.y<host.origin.y-1 || CGRectGetMaxY(moved)>CGRectGetMaxY(host)+1) { DYYYLPMark("ancestor_capacity",group[i],v,host,moved.origin.y,CGRectGetMaxY(moved)); return; }
#else
                    moved.origin.y<host.origin.y-1 || CGRectGetMaxY(moved)>CGRectGetMaxY(host)+1) return;
#endif
            }
        }
    }
    for (NSUInteger i=0;i<rejectedCount;i++) {
        DYYYFullscreenPlayerState *os=objc_getAssociatedObject(rejectedParents[i],@selector(state:));
        if (os.applying || !os.previewShifted) continue;
        BOOL own=rejectedParents[i].superview && os.previewParent==rejectedParents[i].superview &&
            CGPointEqualToPoint(rejectedParents[i].center,os.previewAppliedCenter);
        os.previewShifted=NO;
        if (!own) continue;
        os.applying=YES;
        @try { rejectedParents[i].center=os.previewNativeCenter; }
        @catch (__unused NSException *exception) { os.previewShifted=YES; }
        @finally { os.applying=NO; }
#if defined(DYYY_LP_CAPTURE)
        DYYYLPMark("restore_outer",rejectedParents[i],nil,CGRectZero,i,os.previewShifted);
#endif
    }
    for (NSUInteger i=0;i<n;i++) {
        UIView *root=group[i];
        DYYYFullscreenPlayerState *s=objc_getAssociatedObject(root,@selector(state:));
        // When an outer parent replaces its previously displaced children,
        // settle the children back to native center before applying the parent.
        if (s.previewChildren) {
            for (UIView *child in s.previewChildren.allObjects)
                if (child!=root) [self restorePreviewContent:child state:objc_getAssociatedObject(child,@selector(state:))];
            s.previewChildren=nil;
        }
#if defined(DYYY_LP_CAPTURE)
        if (s.previewPage!=page || root.window!=w || s.applying || !root.superview) { DYYYLPMark("before_write_changed",root,nil,boxes[i],i,0); continue; }
#else
        if (s.previewPage!=page || root.window!=w || s.applying || !root.superview) continue;
#endif
#if defined(DYYY_LP_CAPTURE)
        if (fabs(target[i].y-native[i].y)<=.25) {
            DYYYLPMark("no_shift",root,nil,boxes[i],i,s.previewShifted);
            [self restorePreviewContent:root state:s];continue;
        }
#else
        if (fabs(target[i].y-native[i].y)<=.25) { [self restorePreviewContent:root state:s];continue; }
#endif
#if defined(DYYY_LP_CAPTURE)
        if (s.previewShifted && fabs(root.center.y-target[i].y)<=.25) { DYYYLPMark("already_applied",root,nil,boxes[i],i,target[i].y); continue; }
#else
        if (s.previewShifted && fabs(root.center.y-target[i].y)<=.25) continue;
#endif
        s.applying=YES;
#if defined(DYYY_LP_CAPTURE)
        DYYYLPMark("write_intent",root,nil,boxes[i],native[i].y,target[i].y);
#endif
        @try {
            root.center=target[i];
            if (CGPointEqualToPoint(root.center,target[i])) {
                s.previewParent=root.superview;s.previewNativeCenter=native[i];
                s.previewAppliedCenter=target[i];s.previewShifted=YES;
#if defined(DYYY_LP_CAPTURE)
                DYYYLPMark("applied",root,nil,boxes[i],i,target[i].y);
#endif
                if (s.previewOuter && s.previewOuter!=root) {
                    DYYYFullscreenPlayerState *outer=objc_getAssociatedObject(s.previewOuter,@selector(state:));
                    if (!outer.previewChildren) outer.previewChildren=[NSHashTable weakObjectsHashTable];
                    [outer.previewChildren addObject:root];
                }
            }
#if defined(DYYY_LP_CAPTURE)
            else {
                DYYYLPMark("readback_mismatch",root,nil,boxes[i],i,target[i].y);
            }
#endif
        } @finally { s.applying=NO; }
    }
#if defined(DYYY_LP_CAPTURE)
    DYYYLPMark(n==0 ? "no_groups" : (overlap>.25 ? "finished" : "no_overlap"),page,table,guide,n,overlap);
#endif
#if defined(__ENVIRONMENT_IPHONE_OS_VERSION_MIN_REQUIRED__)
    static unsigned samples[2];
    unsigned changed=overlap>.25 ? 1 : 0;
    if (samples[changed]<8 && DYYYRotationTraceEnabled()) {
        samples[changed]++;
        CGFloat before=0,after=0;
        for (NSUInteger i=0;i<n;i++) {
            before=MAX(before,CGRectGetMaxY(boxes[i]));
            CGRect measured=[self previewContentBounds:group[i] inWindow:w nativePage:NULL entry:NULL tag:NULL];
            if (!CGRectIsNull(measured)) after=MAX(after,CGRectGetMaxY(measured));
        }
        unsigned long instance=(unsigned long)[self state:table].sampleNumber;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0), ^{
            @try { DYYYNSLog(@"[DYYYPreview] v=%@ listID=%lu groups=%lu edge=%.1f before=%.1f overlap=%.1f after=%.1f",DYYY_VERSION,instance,(unsigned long)n,edge,before,overlap,after); }
            @catch (__unused NSException *exception) {}
        });
    }
#endif
}
// Shared by settled feed and bar changes. The registry holds no page alive.
+ (void)checkPreviewPages:(UIView *)table {
    for (UIView *page in [self previewContents].allObjects) {
        DYYYFullscreenPlayerState *batch=objc_getAssociatedObject(page,@selector(state:));
        if (page.window && (!table || batch.previewList==table)) [self layoutPreviewContent:page];
    }
}
// A preview may live under a feed controller with a different referString.
// Use the actual pre-stream subtree, never infer it from a live video aspect ratio.
+ (void)layoutFeedPreview:(UIView *)anchor bottomBarHeight:(CGFloat)height {
    if (![NSThread isMainThread] || !anchor) return;
    DYYYFullscreenPlayerState *last=objc_getAssociatedObject(anchor,@selector(state:));
    if (last.applying) return;
    if (!anchor.window || anchor.hidden || !DYYYGetBool(@"DYYYEnableFullScreen")) {
        if (last.previewPage) [self layoutPreviewContent:last.previewPage];
        return;
    }
    UIViewController *owner=[DYYYUtils firstAvailableViewControllerFromView:anchor];
    Class preview=NSClassFromString(@"AWELiveNewPreStreamViewController");
    if (!preview || ![owner isKindOfClass:preview]) return;
#if defined(DYYY_LP_CAPTURE)
    DYYYLPBegin(YES);
    @try {
        DYYYLPMark("hook",anchor,nil,CGRectZero,height,0);
#endif
    Class feed=NSClassFromString(@"AWEFeedTableView");
    UIView *v=anchor;
    for (NSUInteger i=0;v && i<24;i++,v=v.superview) {
#if defined(DYYY_LP_CAPTURE)
        if (v.hidden || v.window!=anchor.window) { DYYYLPMark("feed_ancestor",v,anchor,CGRectZero,i,0); return; }
#else
        if (v.hidden || v.window!=anchor.window) return;
#endif
        if (!feed || ![v isKindOfClass:feed] || ![v isKindOfClass:[UIScrollView class]]) continue;
        DYYYFullscreenPlayerState *s=[self state:v];
        s.previewAnchor=anchor;
#if defined(DYYY_LP_CAPTURE)
        DYYYLPMark("feed",v,anchor,CGRectZero,i,height);
#endif
        if (!s.applying && !s.homePending) [self layoutFeedTable:v bottomBarHeight:height];
        UIView *root=[self previewContentRoot:anchor controller:owner];
#if defined(DYYY_LP_CAPTURE)
        if (!root) { DYYYLPMark("missing_root",anchor,v,CGRectZero,0,0); return; }
#else
        if (!root) return;
#endif
        UIView *page=owner.viewIfLoaded;
        DYYYFullscreenPlayerState *batch=[self state:page];
        DYYYFullscreenPlayerState *r=[self state:root];
#if defined(DYYY_LP_CAPTURE)
        if (batch.previewBusy || r.applying) { DYYYLPMark("busy",root,page,CGRectZero,0,0); return; }
#else
        if (batch.previewBusy || r.applying) return;
#endif
        if (r.previewPage && r.previewPage!=page) [self leaveFeedPreview:root];
        if (!batch.previewRoots) batch.previewRoots=[NSHashTable weakObjectsHashTable];
        batch.previewController=owner;batch.previewList=v;
        if (r.previewPage!=page) {
            r.previewPage=page;r.previewOuter=nil;
            [batch.previewRoots addObject:root];
            [[self previewContents] addObject:page];
        }
#if defined(DYYY_LP_CAPTURE)
        DYYYLPMark("outer",root,root.superview,[root convertRect:root.bounds toView:page.window],0,0);
#endif
        // Register known nested stacks in a bounded walk so a failed outer
        // wrapper cannot mask a safe inner foreground or entry stack.
        Class a=NSClassFromString(@"AWEElementStackView"), b=NSClassFromString(@"IESLiveStackView");
        if (a || b) {
            UIView *queue[64]={root};NSUInteger count=1;
            for (NSUInteger q=0;q<count;q++) {
                UIView *node=queue[q];
                if (node.window!=page.window || node.hidden || node.alpha<0.01) continue;
#if defined(DYYY_LP_CAPTURE)
                DYYYLPObserve(DYYYLPSurvey(node,q,page.window));
#endif
                if (node!=root && ((a && [node isKindOfClass:a]) || (b && [node isKindOfClass:b]))) {
                    BOOL valid=YES;UIView *p=node;
                    for (NSUInteger depth=0;p && p!=page && depth<24;p=p.superview,depth++) {
                        CGAffineTransform t=p.transform;
                        if (p.window!=page.window || p.hidden || p.alpha<0.01 || [p isKindOfClass:[UIScrollView class]] ||
                            !isfinite(t.a)||!isfinite(t.d)||t.a<=0||t.d<=0||t.b!=0||t.c!=0||!isfinite(t.tx)||!isfinite(t.ty)) {valid=NO;break;}
                    }
                    if (p!=page) valid=NO;
#if defined(DYYY_LP_CAPTURE)
                    if (!valid) { DYYYLPMark("nested_path",node,p,CGRectZero,q,0); }
#endif
                    if (valid) {
                        DYYYFullscreenPlayerState *ns=[self state:node];
                        if (ns.previewPage && ns.previewPage!=page) [self leaveFeedPreview:node];
                        ns.previewPage=page;ns.previewOuter=root;
                        [batch.previewRoots addObject:node];
#if defined(DYYY_LP_CAPTURE)
                        DYYYLPMark("nested",node,root,CGRectZero,q,0);
#endif
                    }
                }
                for (UIView *child in node.subviews) {
                    if (count==64) break;
                    if (child.superview==node) queue[count++]=child;
                }
#if defined(DYYY_LP_CAPTURE)
                if (count==64) { DYYYLPMark("scan_limit",node,root,CGRectZero,q,count); break; }
#else
                if (count==64) break;
#endif
            }
        }
#if defined(DYYY_LP_CAPTURE)
        DYYYLPMark("registered",root,page,CGRectZero,batch.previewRoots.count,batch.previewQueued);
#endif
        [self layoutPreviewContent:page];
        return;
    }
#if defined(DYYY_LP_CAPTURE)
    DYYYLPMark("missing_feed",anchor,nil,CGRectZero,0,0);
    } @finally { DYYYLPEnd(); }
#endif
}
+ (BOOL)hasPreviewInFeed:(UIView *)table {
    UIView *a=((DYYYFullscreenPlayerState *)objc_getAssociatedObject(table,@selector(state:))).previewAnchor;
    if (!a || a.window!=table.window) return NO;
    Class cls=NSClassFromString(@"AWELiveNewPreStreamViewController");
    if (!cls || ![[DYYYUtils firstAvailableViewControllerFromView:a] isKindOfClass:cls]) return NO;
    for (NSUInteger i=0;a && i<24;i++,a=a.superview) {
        if (a.hidden) return NO;
        if (a==table) return YES;
    }
    return NO;
}
// Only bridge an exact measured tab-bar gap at the bottom of a portrait window.
// Never write into a navigation controller, the window, or a sibling's geometry.
+ (CGRect)feedViewport:(UIView *)table bar:(CGFloat)bar {
    UIView *p=table.superview;
    CGRect bounds=p.bounds;
    UIWindow *w=table.window;
    if (!w || !p || !isfinite(bar) || bar<=0 || bar>w.bounds.size.height*.2 ||
        w.bounds.size.height<=w.bounds.size.width || !CGAffineTransformIsIdentity(p.transform)) return bounds;
    if (CGRectEqualToRect(bounds,w.bounds)) return bounds;
    CGRect rect=[p convertRect:bounds toView:w];
    CGFloat gap=CGRectGetMaxY(w.bounds)-CGRectGetMaxY(rect);
    if (![DYYYFullscreenGeometry isFiniteLayoutRect:rect] || fabs(gap-bar)>1 ||
        fabs(rect.origin.x-w.bounds.origin.x)>1 || fabs(rect.size.width-w.bounds.size.width)>1 ||
        fabs(rect.size.height-bounds.size.height)>1 || rect.origin.y<w.bounds.origin.y-1 ||
        rect.origin.y>w.bounds.origin.y+w.safeAreaInsets.top+1) return bounds;
    bounds.size.height+=gap;
    return bounds;
}
// Never change clipping on a shared, scrolling or custom container.
+ (void)restoreFeedClip:(DYYYFullscreenPlayerState *)state {
    UIView *host=state.feedClipHost;
    state.feedClipHost=nil;
    if (host && !host.clipsToBounds) host.clipsToBounds=YES;
}
+ (void)updateFeedClip:(UIView *)table state:(DYYYFullscreenPlayerState *)state {
    UIView *p=table.superview;
    BOOL single=p && [p class]==[UIView class] && p.subviews.count==1 && !p.hidden;
    BOOL extends=single && table.window && !table.hidden &&
        CGRectGetMaxY(table.frame)>CGRectGetMaxY(p.bounds)+1 &&
        [self feedViewport:table bar:state.pendingBottomBarHeight].size.height>p.bounds.size.height+1;
    if (!extends || (state.feedClipHost && state.feedClipHost!=p)) [self restoreFeedClip:state];
    if (extends && p.clipsToBounds) {
        state.feedClipHost=p;
        p.clipsToBounds=NO;
    }
}
+ (CGRect)homeTarget:(UIView *)table bar:(CGFloat)bar {
    CGRect viewport=[self feedViewport:table bar:bar];
    CGRect target=[DYYYFullscreenGeometry feedFrame:table.frame inParentBounds:viewport bottomInset:0];
    if ([self hasPreviewInFeed:table] && ![self previewFeedFitsWindow:table target:target]) return CGRectNull;
    return target;
}
+ (BOOL)isMixVideoCollectionView:(UIView *)view {
    if (!view) return NO;
    Class mixPanel=NSClassFromString(@"AWEMixVideoPanelDetailTableViewController");
    if (!mixPanel) return NO;
    UIViewController *owner=[DYYYUtils firstAvailableViewControllerFromView:view];
    for (NSUInteger depth=0;owner&&depth<32;depth++,owner=owner.parentViewController)
        if ([owner isKindOfClass:mixPanel]) return YES;
    // Only a confirmed collection owner matches; unknown chains keep old behavior.
    return NO;
}
+ (BOOL)isHomeFeed:(UIView *)table owner:(UIViewController *)owner {
    if (!owner || ![table isKindOfClass:[UIScrollView class]]) return NO;
    BOOL home=NO,preview=NO;
    Class pre=NSClassFromString(@"AWELiveNewPreStreamViewController");
    Class feed=NSClassFromString(@"AWEFeedTableViewController");
    Class detail=NSClassFromString(@"AWEAwemeDetailTableViewController");
    Class remote=NSClassFromString(@"AFDPlayRemoteFeedTableViewController");
    Class live=NSClassFromString(@"IESLiveAudienceViewController");
    UIViewController *node=owner;
    for (NSUInteger depth=0;node && depth<16;depth++,node=node.parentViewController) {
        if ((detail && [node isKindOfClass:detail]) || (remote && [node isKindOfClass:remote]) ||
            (live && [node isKindOfClass:live])) return NO;
        if (feed && [node isKindOfClass:feed]) home=YES;
        if (pre && [node isKindOfClass:pre]) preview=YES;
    }
    if (node) return NO;
    NSString *source=[self contentSourceForController:owner];
    if ([source isEqualToString:@"search_result"] || [source isEqualToString:@"general_search"]) return NO;
    if (preview || [self hasPreviewInFeed:table]) return YES;
    return source ? [source isEqualToString:@"homepage_hot"] : home;
}
// A horizontal carousel or arbitrary non-paging table must never be snapped.
+ (BOOL)customFeedPage:(UIScrollView *)scroll {
    if (scroll.pagingEnabled || ![scroll isKindOfClass:[UITableView class]]) return NO;
    Class feed=NSClassFromString(@"AWEFeedTableView");
    return feed && [scroll isKindOfClass:feed];
}
// Do not infer a video from round(offset / height). Only follow an actual settled cell.
+ (void)resizeHomeFeed:(UIScrollView *)scroll state:(DYYYFullscreenPlayerState *)state {
    UITableView *table=[scroll isKindOfClass:[UITableView class]] ? (UITableView *)scroll : nil;
    CGFloat height=scroll.bounds.size.height;
    CGPoint old=scroll.contentOffset;
    CGFloat top=scroll.adjustedContentInset.top;
    NSIndexPath *path=nil;
    UITableViewCell *cell=nil;
    NSInteger count=0;
    BOOL custom=[self customFeedPage:scroll];
    CGFloat bar=state.pendingBottomBarHeight;
    if (table && (table.pagingEnabled || custom) && !table.hasUncommittedUpdates && table.numberOfSections==1 &&
        isfinite(height) && height>0 && isfinite(old.x) && isfinite(old.y) && isfinite(top)) {
        count=[table numberOfRowsInSection:0];
        path=[table indexPathForRowAtPoint:CGPointMake(CGRectGetMidX(table.bounds),old.y+top+height*0.5)];
        if (path && path.row>=0 && path.row<count) {
            CGRect row=[table rectForRowAtIndexPath:path];
            BOOL matches=fabs(row.size.height-height)<=0.5;
            if (custom && !matches && bar>0 && fabs(row.size.height-height-bar)<=1 &&
                fabs(row.size.height-[self homeTarget:scroll bar:bar].size.height)<=0.5) matches=YES;
            if ([DYYYFullscreenGeometry isFiniteLayoutRect:row] && matches &&
                (fabs(row.origin.y-old.y-top)<=0.5 ||
                 (state.pendingBottomBarHeight>0 && state.pendingBottomBarHeight<height*.25 &&
                  fabs(fabs(row.origin.y-old.y-top)-state.pendingBottomBarHeight)<=1))) cell=[table cellForRowAtIndexPath:path];
        }
    }
    if (custom && (!cell || cell.hidden || cell.window!=table.window || ![cell isDescendantOfView:table] ||
        !isfinite(bar) || bar<=0 || bar>=height*.25 || state.correctedPage ||
        fabs(cell.bounds.size.width-scroll.bounds.size.width)>1 ||
        fabs(scroll.contentSize.width-scroll.bounds.size.width)>1)) cell=nil;
    UIView *parent=scroll.superview;
    UIWindow *window=scroll.window;
    UIViewController *owner=[DYYYUtils firstAvailableViewControllerFromView:scroll];
    NSUInteger epoch=state.homeEpoch;
    [self applyFeedTable:scroll bottomBarHeight:state.pendingBottomBarHeight];
    if (window && scroll.window==window && parent==scroll.superview && state.homeEpoch==epoch &&
        DYYYGetBool(@"DYYYEnableFullScreen")) [self updateFeedClip:scroll state:state];
    if (!cell || !window || !parent || epoch!=state.homeEpoch || !DYYYGetBool(@"DYYYEnableFullScreen")) return;
    // Give the native row layout time to settle. Never force layout or reload data here.
    __weak UITableView *weakTable=table;
    __weak UIView *weakParent=parent;
    __weak UIWindow *weakWindow=window;
    __weak UIViewController *weakOwner=owner;
    __weak UITableViewCell *weakCell=cell;
    CGRect viewport=[self feedViewport:table bar:state.pendingBottomBarHeight], frame=table.frame;
    NSUInteger generation=state.homeGeneration;
    void (^align)(void)=^{
        UITableView *t=weakTable;
        UITableViewCell *same=weakCell;
        UIWindow *w=weakWindow;
        UIViewController *controller=weakOwner;
        DYYYFullscreenPlayerState *current=objc_getAssociatedObject(t,@selector(state:));
        if (!t || !same || !controller || !w || !weakParent || t.superview!=weakParent || t.window!=w ||
            !current || current.applying || current.homeEpoch!=epoch || [self state:w].feedGeneration!=generation ||
            t.hidden || (custom ? ![self customFeedPage:t] : !t.pagingEnabled) || !DYYYGetBool(@"DYYYEnableFullScreen") ||
            [DYYYUtils firstAvailableViewControllerFromView:t]!=controller || ![self isHomeFeed:t owner:controller] ||
            [self shouldYieldNativeGeometryForView:t controller:controller] || [self hasCommentInWindow:w] ||
            !CGRectEqualToRect([self feedViewport:t bar:current.pendingBottomBarHeight],viewport) || !CGRectEqualToRect(t.frame,frame) ||
            t.hasUncommittedUpdates || t.numberOfSections!=1 || [t numberOfRowsInSection:0]!=count ||
            [t cellForRowAtIndexPath:path]!=same || t.adjustedContentInset.top!=top ||
            t.contentOffset.y!=old.y || t.contentOffset.x!=old.x) return;
        CGRect row=[t rectForRowAtIndexPath:path];
        CGFloat y=row.origin.y-top, h=t.bounds.size.height;
        CGFloat end=t.contentSize.height+t.adjustedContentInset.bottom-h;
        if (![DYYYFullscreenGeometry isFiniteLayoutRect:row] || !isfinite(h) || h<=0 ||
            !isfinite(end) || !isfinite(y) || y < -top || y>end+0.5 || fabs(h-row.size.height)>0.5 ||
            fabs(CGRectGetMaxY(frame)-CGRectGetMaxY(viewport))>0.5 || fabs(y-old.y)<=0.5 ||
            fabs(y-old.y)>=h*0.5) return;
        if (custom) {
            // Correct just the measured bar discrepancy. Never guess after a reload or page jump.
            if (current.correctedPage || same.hidden || same.window!=w || ![same isDescendantOfView:t] ||
                current.pendingBottomBarHeight!=bar || fabs(fabs(y-old.y)-bar)>1 ||
                fabs(row.size.width-t.bounds.size.width)>1 || fabs(t.contentSize.width-t.bounds.size.width)>1 ||
                fabs(t.bounds.origin.y-old.y)>0.5 || !CGAffineTransformIsIdentity(same.transform)) return;
            current.correctedPage=YES;
        }
        current.applying=YES;
        @try { [t setContentOffset:CGPointMake(old.x,y) animated:NO]; }
        @catch (__unused NSException *exception) { return; }
        @finally { current.applying=NO; }
    };
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 34 * NSEC_PER_MSEC),dispatch_get_main_queue(),align);
}
// One coalesced check, never a frame setter inside the table's layout stack.
+ (void)queueHomeFeed:(UIScrollView *)table state:(DYYYFullscreenPlayerState *)state delay:(BOOL)delay {
    if (state.homePending) return;
    state.homePending=YES;
    __weak UIScrollView *weakTable=table;
    NSUInteger epoch=state.homeEpoch;
    void (^check)(void)=^{
        UIScrollView *t=weakTable;
        DYYYFullscreenPlayerState *s=objc_getAssociatedObject(t,@selector(state:));
        if (!s || s.homeEpoch!=epoch) return;
        s.homePending=NO;
        UIWindow *window=t.window;
        UIViewController *owner=s.homeOwner;
        if (!window || window!=s.homeWindow || !t.superview || t.superview!=s.homeParent ||
            !owner || [DYYYUtils firstAvailableViewControllerFromView:t]!=owner || t.hidden || s.applying ||
            [self state:window].feedGeneration!=s.homeGeneration || !DYYYGetBool(@"DYYYEnableFullScreen") ||
            ![self isHomeFeed:t owner:owner] || [self hasCommentInWindow:window]) return;
        BOOL moving=t.tracking || t.dragging || t.decelerating;
        if ([self shouldYieldNativeGeometryForView:t controller:owner]) {
            if (moving) { s.homeMoving=YES;s.homeWrites=0;s.checkingPage=NO;s.correctedPage=NO; }
            if (s.homeWaits>0 && window.bounds.size.width<window.bounds.size.height &&
                !UIInterfaceOrientationIsLandscape(window.windowScene.interfaceOrientation)) {
                s.homeWaits--;
                [self queueHomeFeed:t state:s delay:YES];
            }
            return;
        }
        s.homeMoving=NO;
        // Recompute from today's geometry instead of discarding a newer proposal.
        CGRect target=[self homeTarget:t bar:s.pendingBottomBarHeight];
        if (CGRectIsNull(target)) return;
        BOOL resize=fabs(target.size.height-t.frame.size.height)>0.5;
        if (resize && s.homeWrites>=2) return;
        if (resize) s.homeWrites++;
        s.checkedOffset=t.contentOffset;s.checkedHeight=target.size.height;s.checkingPage=YES;
        @try { [self resizeHomeFeed:t state:s]; }
        @catch (__unused NSException *exception) { return; }
        if (s.previewAnchor) [self checkPreviewPages:t];
        // One independent verification covers a native rollback even without a second callback.
#if defined(__ENVIRONMENT_IPHONE_OS_VERSION_MIN_REQUIRED__)
        static unsigned verified[2];
        unsigned route=[self hasPreviewInFeed:t] ? 1 : 0;
        if (verified[route]<8 && s.homeEpoch==epoch && t.window==window && DYYYRotationTraceEnabled()) {
            verified[route]++;
            unsigned long instance=(unsigned long)s.sampleNumber;
            CGFloat want=target.size.height, actual=t.bounds.size.height;
            CGFloat bottom=CGRectGetMaxY([t convertRect:t.bounds toView:window]);
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0), ^{
                @try { DYYYNSLog(@"[DYYYFeed] v=%@ phase=after listID=%lu preview=%u resize=%d target=%.1f list=%.1f bottom=%.1f",DYYY_VERSION,instance,route,resize,want,actual,bottom); }
                @catch (__unused NSException *exception) {}
            });
        }
#endif
        if (resize && s.homeEpoch==epoch && s.homeWrites<2) [self queueHomeFeed:t state:s delay:YES];
    };
    if (delay) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 80 * NSEC_PER_MSEC),dispatch_get_main_queue(),check);
    else dispatch_async(dispatch_get_main_queue(),check);
}
+ (void)requestHomeFeed:(UIScrollView *)table owner:(UIViewController *)owner state:(DYYYFullscreenPlayerState *)state {
    UIWindow *window=table.window;
    NSUInteger generation=[self state:window].feedGeneration;
    if (state.homeOwner!=owner || state.homeParent!=table.superview || state.homeWindow!=window ||
        state.homeGeneration!=generation || !CGRectEqualToRect(state.homeViewport,window.bounds) ||
        !UIEdgeInsetsEqualToEdgeInsets(state.homeSafeArea,window.safeAreaInsets)) {
        state.correctedPage=NO;state.checkingPage=NO;state.homeEpoch++;state.homePending=NO;state.homeWrites=0;state.homeMoving=NO;
        state.homeOwner=owner;state.homeParent=table.superview;state.homeWindow=window;
        state.homeViewport=window.bounds;state.homeSafeArea=window.safeAreaInsets;state.homeGeneration=generation;
    }
    BOOL moving=table.tracking || table.dragging || table.decelerating;
    if (moving && !state.homeMoving) {
        state.correctedPage=NO;state.checkingPage=NO;state.homeEpoch++;state.homePending=NO;state.homeMoving=YES;state.homeWrites=0;
    }
    if (state.homePending || table.hidden) return;
    BOOL defer=[self shouldYieldNativeGeometryForView:table controller:owner];
    if (!defer) {
        state.homeMoving=NO;
        CGRect target=[self homeTarget:table bar:state.pendingBottomBarHeight];
        if (CGRectIsNull(target)) return;
        if (fabs(target.size.height-table.frame.size.height)<=0.5) {
            if (!(table.superview.clipsToBounds && CGRectGetMaxY(target)>CGRectGetMaxY(table.superview.bounds)+1) &&
                ((!table.pagingEnabled && (state.correctedPage || ![self customFeedPage:table])) || (state.checkingPage && state.checkedHeight==target.size.height &&
                state.checkedOffset.y==table.contentOffset.y))) return;
        } else if (state.homeWrites>=2) return;
    }
    state.homeWaits=12;
    [self queueHomeFeed:table state:state delay:defer || state.homeWrites>0];
}
+ (void)layoutFeedTable:(UIView *)table bottomBarHeight:(CGFloat)bottomBarHeight {
    if (![NSThread isMainThread] || !table) return;
    DYYYFullscreenPlayerState *state=[self state:table];
    if (state.feedClipHost && (state.feedClipHost!=table.superview || !table.window || table.hidden ||
        table.window.bounds.size.width>=table.window.bounds.size.height ||
        state.feedClipHost.subviews.count!=1 || CGRectGetMaxY(table.frame)<=CGRectGetMaxY(table.superview.bounds)+1))
        [self restoreFeedClip:state];
    if (!table.window || !table.superview) return;
    if (state.applying) return;
    state.feedSubject=YES;
    state.pendingBottomBarHeight=bottomBarHeight;
    DYYYFullscreenPlayerState *gate=objc_getAssociatedObject(table.window,@selector(state:));
    DYYYFullscreenPlayerState *active=objc_getAssociatedObject(gate.rotationRoot,@selector(state:));
    if (active.rotationActive && active.rotationOwner && active.rotationWindow==table.window) {
        state.hasFeedAttempt=NO;active.pendingLiveFeedTable=table;
        active.pendingBottomBarHeight=bottomBarHeight;return;
    }
    UIViewController *owner=[DYYYUtils firstAvailableViewControllerFromView:table];
    UIViewController *controller=owner;
    for (NSUInteger depth=0;controller&&depth<16;depth++,controller=controller.parentViewController) {
        UIView *root=controller.viewIfLoaded;
        DYYYFullscreenPlayerState *rotation=objc_getAssociatedObject(root,@selector(state:));
        if (rotation.rotationActive && rotation.rotationOwner==controller) {
            rotation.pendingLiveFeedTable=table;
            rotation.pendingBottomBarHeight=bottomBarHeight;
            return;
        }
    }
    BOOL fullscreen=DYYYGetBool(@"DYYYEnableFullScreen");
    BOOL home=fullscreen && [self isHomeFeed:table owner:owner];
#if defined(__ENVIRONMENT_IPHONE_OS_VERSION_MIN_REQUIRED__)
    // Bounded structural samples only; no labels, URLs, content or object addresses.
    static unsigned samples[3];
    unsigned kind=home ? (state.previewAnchor ? 2 : 1) : 0;
    if (fullscreen && samples[kind]<12 && DYYYRotationTraceEnabled() &&
        ![self shouldYieldNativeGeometryForView:table controller:owner]) {
        samples[kind]++;
        static NSUInteger nextNumber;
        if (!state.sampleNumber) state.sampleNumber=++nextNumber;
        unsigned long instance=(unsigned long)state.sampleNumber;
        CGFloat wh=table.window.bounds.size.height, ph=table.superview.bounds.size.height;
        CGFloat th=table.bounds.size.height, edge=CGRectGetMaxY([table convertRect:table.bounds toView:table.window]);
        BOOL clip=table.superview.clipsToBounds;
        UIScrollView *scroll=[table isKindOfClass:[UIScrollView class]] ? (UIScrollView *)table : nil;
        BOOL paging=scroll.pagingEnabled;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0), ^{
            @try { DYYYNSLog(@"[DYYYFeed] v=%@ listID=%lu route=%u window=%.1f parent=%.1f list=%.1f bottom=%.1f bar=%.1f clip=%d paging=%d",DYYY_VERSION,instance,kind,wh,ph,th,edge,bottomBarHeight,clip,paging); }
            @catch (__unused NSException *exception) {}
        });
    }
#endif
    if (home) {
        state.hasFeedAttempt=NO;
        [self requestHomeFeed:(UIScrollView *)table owner:owner state:state];
        // A page may have returned from offscreen even when the table has no
        // resize or offset work. Do not wait for another stack layout.
        if (state.previewAnchor && !state.homePending) [self checkPreviewPages:table];
        return;
    }
    if (!fullscreen && state.previewAnchor) [self checkPreviewPages:table];
    if (state.feedClipHost) [self restoreFeedClip:state];
    if (state.homeWindow || state.homePending) {
        state.correctedPage=NO;state.checkingPage=NO;state.homeEpoch++;state.homePending=NO;state.homeWindow=nil;
    }
    if ([UIView inheritedAnimationDuration]>0 || [self shouldYieldNativeGeometryForView:table controller:nil]) {
        state.hasFeedAttempt=NO;return;
    }
    if (state.feedPending) return;
    // Avoid scheduling no-op assignments, including the native pass following our write.
    CGFloat inset=fullscreen?0:bottomBarHeight;
    if (!fullscreen && [self isHomeFeed:table owner:owner] &&
        [self feedViewport:table bar:bottomBarHeight].size.height>table.superview.bounds.size.height) inset=0;
    CGRect target=[DYYYFullscreenGeometry feedFrame:table.frame inParentBounds:table.superview.bounds bottomInset:inset];
    if (CGRectIsNull(target)||fabs(target.size.height-table.frame.size.height)<=0.5) return;
    if (state.hasFeedAttempt && state.feedAttemptParent==table.superview && state.feedAttemptWindow==table.window &&
        CGRectEqualToRect(state.feedAttemptParentBounds,table.superview.bounds) &&
        CGRectEqualToRect(state.feedAttemptWindowBounds,table.window.bounds) &&
        UIEdgeInsetsEqualToEdgeInsets(state.feedAttemptSafeArea,table.window.safeAreaInsets) &&
        CGRectEqualToRect(state.feedAttemptFrame,table.frame) &&
        state.feedAttemptFullscreen==fullscreen && state.feedAttemptBottom==bottomBarHeight) return;
    state.feedPending=YES;
    __weak UIView *weakTable=table;
    __weak UIView *weakParent=table.superview;
    __weak UIViewController *weakFeedOwner=[DYYYUtils firstAvailableViewControllerFromView:table];
    NSUInteger generation=gate.feedGeneration;
    __weak UIWindow *weakWindow=table.window;
    CGRect parentBounds=table.superview.bounds,windowBounds=table.window.bounds,current=table.frame;
    UIEdgeInsets safe=table.window.safeAreaInsets;
    // Exit UIKit's table-layout stack. No timer, retry loop or second layoutIfNeeded.
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView *currentTable=weakTable,*parent=weakParent;
        UIWindow *window=weakWindow;
        DYYYFullscreenPlayerState *pending=objc_getAssociatedObject(currentTable,@selector(state:));
        if (!pending) return;
        @try {
            DYYYFullscreenPlayerState *currentGate=objc_getAssociatedObject(window,@selector(state:));
            if ((DYYYGetBool(@"DYYYEnableFullScreen") && [self isHomeFeed:currentTable owner:weakFeedOwner]) ||
                !parent || !window || currentTable.window!=window || currentTable.superview!=parent ||
                generation!=currentGate.feedGeneration || [DYYYUtils firstAvailableViewControllerFromView:currentTable]!=weakFeedOwner ||
                !CGRectEqualToRect(parent.bounds,parentBounds) || !CGRectEqualToRect(window.bounds,windowBounds) ||
                !UIEdgeInsetsEqualToEdgeInsets(window.safeAreaInsets,safe) || !CGRectEqualToRect(currentTable.frame,current) ||
                [UIView inheritedAnimationDuration]>0 || [self shouldYieldNativeGeometryForView:currentTable controller:nil]) return;
            if (pending.hasFeedAttempt && pending.feedAttemptParent==parent && pending.feedAttemptWindow==window &&
                CGRectEqualToRect(pending.feedAttemptParentBounds,parentBounds) &&
                CGRectEqualToRect(pending.feedAttemptWindowBounds,windowBounds) &&
                UIEdgeInsetsEqualToEdgeInsets(pending.feedAttemptSafeArea,safe) &&
                CGRectEqualToRect(pending.feedAttemptFrame,current) &&
                pending.feedAttemptFullscreen==DYYYGetBool(@"DYYYEnableFullScreen") &&
                pending.feedAttemptBottom==pending.pendingBottomBarHeight) return;
            pending.feedAttemptParent=parent;pending.feedAttemptWindow=window;
            pending.feedAttemptParentBounds=parentBounds;pending.feedAttemptWindowBounds=windowBounds;
            pending.feedAttemptSafeArea=safe;pending.feedAttemptFrame=current;
            pending.feedAttemptFullscreen=DYYYGetBool(@"DYYYEnableFullScreen");
            pending.feedAttemptBottom=pending.pendingBottomBarHeight;pending.hasFeedAttempt=YES;
            [self applyFeedTable:currentTable bottomBarHeight:pending.pendingBottomBarHeight];
        } @catch (__unused NSException *exception) {
            // A thrown frame mutation was not applied; allow one later native layout to retry.
            pending.hasFeedAttempt=NO;
        } @finally { pending.feedPending=NO; }
    });
}
+ (void)applyFeedTable:(UIView *)table bottomBarHeight:(CGFloat)bottomBarHeight {
    if ([self shouldYieldNativeGeometryForView:table controller:nil]) return;
    DYYYFullscreenPlayerState *state = objc_getAssociatedObject(table, @selector(state:));
    if (state.applying) return;
    BOOL fullscreen = DYYYGetBool(@"DYYYEnableFullScreen");
    CGFloat inset = 0;
    if (!fullscreen) {
        if (!isfinite(bottomBarHeight) || bottomBarHeight <= 0 || (table.window && table.window.safeAreaInsets.bottom == 0)) return;
        inset = bottomBarHeight;
        if ([self isHomeFeed:table owner:[DYYYUtils firstAvailableViewControllerFromView:table]] &&
            [self feedViewport:table bar:bottomBarHeight].size.height>table.superview.bounds.size.height) inset=0;
    }
    CGRect current = table.frame;
    CGRect target = fullscreen && state.homeWindow==table.window && state.homeWindow ?
        [self homeTarget:table bar:bottomBarHeight] :
        [DYYYFullscreenGeometry feedFrame:current inParentBounds:table.superview.bounds bottomInset:inset];
    if (CGRectIsNull(target) || fabs(target.size.height - current.size.height) <= 0.5) return;
    if (fullscreen && table.window && target.size.height>current.size.height &&
        [table isKindOfClass:NSClassFromString(@"AWEFeedTableView")] &&
        CGRectEqualToRect(table.superview.bounds,table.window.bounds) &&
        ![self previewFeedFitsWindow:table target:target]) {
        // The parent can land without its local bounds changing. A skipped
        // enlargement is not a write, so keep the next native callback eligible.
        state.hasFeedAttempt=NO;
        return;
    }
    state = [self state:table];
    state.applying = YES;
    @try {
        table.frame = target;
    } @finally {
        state.applying = NO;
    }
}
+ (BOOL)liveMediaIsStable:(UIView *)container player:(UIView *)player {
    if (![NSThread isMainThread] || !DYYYGetBool(@"DYYYEnableFullScreen") ||
        !DYYYGetBool(@"DYYYUserAgreementAccepted") || [UIView inheritedAnimationDuration]>0) return NO;
    Class live=NSClassFromString(@"HTSLive4LayerContainerView");
    Class playback=NSClassFromString(@"TTPlayerView2");
    if (!live||!playback||[container class]!=live||![player isKindOfClass:playback]) return NO;
    UIView *media=player.superview;UIWindow *window=container.window;
    if (!media||media.superview!=container||!window||media.window!=window||player.window!=window||
        ![container respondsToSelector:@selector(mediaContainer)]||[(id<DYYYLiveMediaAccess>)container mediaContainer]!=media) return NO;
    if (![DYYYFullscreenGeometry isFiniteLayoutRect:container.bounds] ||
        fabs(container.bounds.size.width-window.bounds.size.width)>1 ||
        fabs(container.bounds.size.height-window.bounds.size.height)>1) return NO;
    CGRect onWindow=[container convertRect:container.bounds toView:window];
    if (![DYYYFullscreenGeometry isFiniteLayoutRect:onWindow] ||
        fabs(onWindow.origin.x-window.bounds.origin.x)>1 || fabs(onWindow.origin.y-window.bounds.origin.y)>1) return NO;
    UIView *ancestor=player;
    for (NSUInteger depth=0;ancestor&&depth<16;depth++,ancestor=ancestor.superview) {
        if (!CGAffineTransformIsIdentity(ancestor.transform)||ancestor.hidden) return NO;
        if (ancestor==window) break;
    }
    if (ancestor!=window) return NO;
    UIViewController *controller=[DYYYUtils firstAvailableViewControllerFromView:container];
    if ([self isLiveTransitionActiveForController:controller]) return NO;
    for (NSUInteger depth=0;controller&&depth<16;depth++,controller=controller.parentViewController)
        if (controller.transitionCoordinator) return NO;
    return controller==nil;
}
+ (void)observeLivePlayer:(UIView *)player {
    if (![NSThread isMainThread] || !player.window) return;
    UIView *media=player.superview,*container=media.superview;
    Class live=NSClassFromString(@"HTSLive4LayerContainerView");
    if (!live||[container class]!=live||!DYYYGetBool(@"DYYYEnableFullScreen")||
        ![container respondsToSelector:@selector(mediaContainer)]||[(id<DYYYLiveMediaAccess>)container mediaContainer]!=media) return;
    DYYYFullscreenPlayerState *state=[self state:container];
    if (state.livePlayer!=player || state.liveMedia!=media) {
        state.liveAttempted=NO;state.liveChanged=NO;state.liveMediaChanged=NO;
        state.livePlayer=player;state.liveMedia=media;
    }
    UIViewController *controller=[DYYYUtils firstAvailableViewControllerFromView:container];
    for (NSUInteger depth=0;controller&&depth<16;depth++,controller=controller.parentViewController) {
        UIView *root=controller.viewIfLoaded;
        DYYYFullscreenPlayerState *ownerState=objc_getAssociatedObject(root,@selector(state:));
        if (ownerState.rotationOwner==controller) { ownerState.liveContainer=container;break; }
    }
    [self refreshLiveMedia:container];
}
+ (void)refreshLiveMedia:(UIView *)container {
    if (![NSThread isMainThread] || !container) return;
    DYYYFullscreenPlayerState *state=objc_getAssociatedObject(container,@selector(state:));
    UIView *player=state.livePlayer;
    if (!player||state.livePending||state.applying||![self liveMediaIsStable:container player:player]) return;
    UIWindow *window=container.window;
    UIInterfaceOrientation orientation=window.windowScene.interfaceOrientation;
    BOOL landscape=UIInterfaceOrientationIsLandscape(orientation);
    CGSize size=window.bounds.size;
    if (!orientation || ![DYYYFullscreenGeometry isFiniteLayoutRect:window.bounds] ||
        (landscape ? size.width<=size.height : size.width>=size.height)) return;
    UIView *media=player.superview;
    if (!media || state.liveMedia!=media) return;
    if (!landscape) {
        if (!state.liveAttempted || state.liveAppliedWindow!=window || state.liveAppliedMedia!=media ||
            !UIInterfaceOrientationIsLandscape(state.liveAppliedOrientation)) return;
        // If UIKit already restored either view, it owns that view again.
        if (!state.liveChanged && !state.liveMediaChanged) {state.liveAttempted=NO;return;}
    }
    if (state.liveAttempted&&state.liveAppliedWindow==window&&
        CGSizeEqualToSize(state.liveAppliedWindowSize,window.bounds.size)&&
        CGRectEqualToRect(state.liveAppliedContainerBounds,container.bounds)&&state.liveAppliedOrientation==orientation) return;
    if (![DYYYFullscreenGeometry isFiniteLayoutRect:player.bounds] ||
        ![DYYYFullscreenGeometry isFiniteLayoutRect:player.frame] ||
        ![DYYYFullscreenGeometry isFiniteLayoutRect:media.bounds] ||
        ![DYYYFullscreenGeometry isFiniteLayoutRect:media.frame] ||
        fabs(media.frame.origin.x-container.bounds.origin.x)>1||fabs(media.frame.origin.y-container.bounds.origin.y)>1) return;
    BOOL changeMedia=NO,changePlayer=NO;
    if (landscape) {
        BOOL full=CGSizeEqualToSize(media.bounds.size,size);
        BOOL swapped=fabs(media.bounds.size.width-size.height)<=1 && fabs(media.bounds.size.height-size.width)<=1;
        if (!full && !swapped) return; // Reject mini windows, split or cropped hosts.
        changeMedia=swapped;
        changePlayer=fabs(player.bounds.size.width-size.height)<=1 &&
            player.bounds.size.height<size.height && fabs(player.frame.origin.x-media.bounds.origin.x)<=1;
        if (!changePlayer) return;
    } else {
        changeMedia=state.liveMediaChanged && CGRectEqualToRect(media.frame,state.liveAppliedContainerBounds);
        changePlayer=state.liveChanged && CGRectEqualToRect(player.frame,state.liveAppliedFrame);
        if (!changeMedia && !changePlayer) {state.liveAttempted=NO;return;}
        if (!changeMedia && !CGSizeEqualToSize(media.bounds.size,size)) return;
    }
    // Preserve the current native player aspect. No render/Metal view is changed.
    CGSize nativeAspect=player.bounds.size;
    CGRect mediaBounds=media.bounds, playerBounds=player.bounds;
    UIViewController *owner=[DYYYUtils firstAvailableViewControllerFromView:container];
    __weak UIViewController *weakOwner=owner;
    DYYYFullscreenPlayerState *ownerState=objc_getAssociatedObject(owner.viewIfLoaded,@selector(state:));
    NSUInteger ownerEpoch=ownerState.rotationEpoch;
    CGRect snapshot=container.bounds,windowBounds=window.bounds,playerFrame=player.frame,mediaFrame=media.frame;
    __weak UIView *weakContainer=container;
    __weak UIView *weakMedia=media;
    __weak UIView *weakPlayer=player;
    __weak UIWindow *weakWindow=window;
    state.livePending=YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView *currentContainer=weakContainer,*currentMedia=weakMedia,*currentPlayer=weakPlayer;
        UIWindow *currentWindow=weakWindow;
        DYYYFullscreenPlayerState *pending=objc_getAssociatedObject(currentContainer,@selector(state:));
        if (!pending) return;
        @try {
            UIViewController *currentOwner=[DYYYUtils firstAvailableViewControllerFromView:currentContainer];
            DYYYFullscreenPlayerState *page=objc_getAssociatedObject(currentOwner.viewIfLoaded,@selector(state:));
            if (!currentOwner||currentOwner!=weakOwner||page.rotationEpoch!=ownerEpoch||
                !currentWindow||currentContainer.window!=currentWindow||pending.livePlayer!=currentPlayer||
                pending.liveMedia!=currentMedia||!CGRectEqualToRect(currentMedia.bounds,mediaBounds)||
                !CGRectEqualToRect(currentPlayer.bounds,playerBounds)||
                currentPlayer.superview!=currentMedia||currentMedia.superview!=currentContainer||
                !CGRectEqualToRect(currentContainer.bounds,snapshot)||!CGRectEqualToRect(currentWindow.bounds,windowBounds)||
                !CGRectEqualToRect(currentPlayer.frame,playerFrame)||!CGRectEqualToRect(currentMedia.frame,mediaFrame)||
                currentWindow.windowScene.interfaceOrientation!=orientation||
                ![self liveMediaIsStable:currentContainer player:currentPlayer]) return;
            CGRect fit=[DYYYFullscreenGeometry aspectFit:nativeAspect inRect:(CGRect){currentMedia.bounds.origin,snapshot.size}];
            if (!landscape && CGSizeEqualToSize(pending.liveNativeViewport,snapshot.size)) fit=pending.liveNativeFrame;
            if (![DYYYFullscreenGeometry isFiniteLayoutRect:fit]) return;
            if (landscape) {
                pending.liveNativeFrame=playerFrame;
                pending.liveNativeViewport=CGSizeMake(snapshot.size.height,snapshot.size.width);
            }
            pending.liveAttempted=YES;pending.liveAppliedWindow=currentWindow;
            pending.liveAppliedMedia=currentMedia;
            pending.liveChanged=NO;pending.liveMediaChanged=NO;
            pending.liveAppliedWindowSize=currentWindow.bounds.size;
            pending.liveAppliedContainerBounds=snapshot;pending.liveAppliedOrientation=orientation;
            pending.applying=YES;
            // At most one attempt per geometry epoch, even if UIKit later changes it back.
            if (changeMedia && !CGRectEqualToRect(currentMedia.frame,snapshot)) {
                currentMedia.frame=snapshot;
                pending.liveMediaChanged=landscape && CGRectEqualToRect(currentMedia.frame,snapshot);
            }
            // A native callback may have reparented/replaced the player while updating media.
            if (currentPlayer.superview!=currentMedia||currentMedia.superview!=currentContainer||
                pending.livePlayer!=currentPlayer||currentPlayer.window!=currentWindow||
                !CGSizeEqualToSize(currentMedia.bounds.size,snapshot.size)) return;
            if (!changePlayer || !CGRectEqualToRect(currentPlayer.frame,playerFrame) ||
                !CGRectEqualToRect(currentPlayer.bounds,playerBounds) ||
                !CGRectEqualToRect(currentWindow.bounds,windowBounds) ||
                ![self liveMediaIsStable:currentContainer player:currentPlayer]) return;
            if (!CGRectEqualToRect(currentPlayer.frame,fit)) {
                currentPlayer.frame=fit;
                pending.liveAppliedFrame=fit;
                pending.liveChanged=landscape && CGRectEqualToRect(currentPlayer.frame,fit);
            }
        } @catch (__unused NSException *exception) {
            // Only a new, optional correction failed. Never repeat this geometry epoch.
        } @finally { pending.applying=NO;pending.livePending=NO; }
    });
}
+ (NSString *)contentSourceForController:(UIViewController *)controller {
    // 以当前内容来源为准，不能仅凭它仍挂在首页导航栈中判断。
    for (NSUInteger depth = 0; controller && depth < 8; depth++, controller = controller.parentViewController) {
        if (![controller respondsToSelector:@selector(referString)]) continue;
        NSString *refer = [(AWEPlayInteractionViewController *)controller referString];
        if (refer.length > 0) return refer;
    }
    return nil;
}
+ (BOOL)usesRecommendedLayoutForController:(UIViewController *)controller {
    return [[self contentSourceForController:controller] isEqualToString:@"homepage_hot"];
}
+ (BOOL)usesDetailLayoutForController:(UIViewController *)controller {
    Class detailClass = NSClassFromString(@"AWEAwemeDetailTableViewController");
    Class remoteClass = NSClassFromString(@"AFDPlayRemoteFeedTableViewController");
    BOOL detail = NO;
    for (NSUInteger depth = 0; controller && depth < 8; depth++, controller = controller.parentViewController) {
        if (remoteClass && [controller isKindOfClass:remoteClass]) return NO;
        if ([controller isKindOfClass:detailClass]) detail = YES;
    }
    return detail;
}
+ (UIScrollView *)pagingViewForCell:(UIView *)cell {
    for (UIView *view = cell.superview; view; view = view.superview) {
        if ([view isKindOfClass:[UITableView class]] || [view isKindOfClass:[UICollectionView class]]) return (UIScrollView *)view;
    }
    return nil;
}
+ (BOOL)view:(UIView *)view spansWidthOf:(UIView *)container {
    return view && container && container.bounds.size.width > 0 && fabs(view.bounds.size.width - container.bounds.size.width) <= 1;
}
+ (BOOL)usesFullscreenLayoutForController:(UIViewController *)controller {
    Class remoteClass = NSClassFromString(@"AFDPlayRemoteFeedTableViewController");
    BOOL pureMode = NO;
    for (UIViewController *parent = controller; parent; parent = parent.parentViewController) {
        if (remoteClass && [parent isKindOfClass:remoteClass]) return NO;
        if ([parent respondsToSelector:@selector(getPureModeContainerFrame)]) pureMode = YES;
    }
    if (pureMode || [self usesRecommendedLayoutForController:controller] || [self usesDetailLayoutForController:controller]) return YES;
    UIView *view = controller.viewIfLoaded;
    if (!view.window) return NO;
    UIView *cell = [self cellForPlayer:view owner:controller];
    if (![cell isKindOfClass:[UITableViewCell class]] && ![cell isKindOfClass:[UICollectionViewCell class]]) return NO;
    UIScrollView *pager = [self pagingViewForCell:cell];
    if (![self view:cell spansWidthOf:pager] || pager.bounds.size.height <= 0) return NO;
    // 分页能力和实际容器决定是否适配，窗口大小、设备型号不参与分类。
    if (pager.pagingEnabled) return YES;
    for (UIViewController *parent = controller; parent; parent = parent.parentViewController) {
        if ([parent respondsToSelector:@selector(currentVisibleCellIndex)]) return YES;
    }
    return NO;
}
+ (CGRect)frameForPureModeContainer:(UIViewController *)controller proposed:(CGRect)frame {
    if (![NSThread isMainThread] || !DYYYGetBool(@"DYYYEnableFullScreen")) return frame;
    UIView *view = controller.viewIfLoaded;
    if (!view) return frame;
    if (CGRectIsEmpty(frame) || CGRectIsNull(frame) || CGRectIsInfinite(frame) || fabs(frame.size.width - view.bounds.size.width) > 1) return frame;
    CGFloat height = CGRectGetMaxY(view.bounds) - frame.origin.y;
    // 交给原生列表同步计算行高和分页，媒体可延伸到底部清屏控制栏下方。
    if (height > 0) frame.size.height = height;
    return frame;
}
+ (CGFloat)bottomInsetForDetail:(CGFloat)inset controller:(UIViewController *)controller {
    if (![NSThread isMainThread] || !DYYYGetBool(@"DYYYEnableFullScreen") || ![self usesDetailLayoutForController:controller]) return inset;
    UIView *view = controller.viewIfLoaded;
    if (!view.window || CGRectIsEmpty(view.bounds)) return inset;
    // 行高只以本页原生视口为准；未加载时保留原生值，显示后统一修正缓存。
    return inset > 0 ? 0 : inset;
}
+ (CGFloat)heightForDetailRow:(CGFloat)height table:(UITableView *)table controller:(UIViewController *)controller {
    if (![NSThread isMainThread] || !DYYYGetBool(@"DYYYEnableFullScreen") || ![self usesDetailLayoutForController:controller]) return height;
    // 行高与 UITableView 分页视口使用同一尺寸，预加载时也不扣第二次底栏。
    return height > 0 && table.bounds.size.height > 0 ? table.bounds.size.height : height;
}
+ (void)reconcileDetailPaging:(UIViewController *)controller {
    if (![NSThread isMainThread] || !DYYYGetBool(@"DYYYEnableFullScreen") || ![self usesDetailLayoutForController:controller]) return;
    if (![controller respondsToSelector:@selector(tableView)] || ![controller respondsToSelector:@selector(currentVisibleCellIndex)] ||
        ![controller respondsToSelector:@selector(updateTableViewLayoutForTargetPageIndex:)]) return;
    AWEAwemeDetailTableViewController *detail = (AWEAwemeDetailTableViewController *)controller;
    UITableView *table = [detail tableView];
    CGFloat height = table.bounds.size.height;
    if (!table.window) return;
    [self state:table].feedSubject=YES;
    if ([self shouldYieldNativeGeometryForView:table controller:controller]) return;
    if (height <= 0 || table.bounds.size.width <= 0 || [self hasCommentInWindow:table.window] ||
        table.tracking || table.dragging || table.decelerating || table.numberOfSections != 1) return;
    DYYYFullscreenPlayerState *state = objc_getAssociatedObject(table, @selector(state:));
    if (state.applying) return;
    NSInteger count = [table numberOfRowsInSection:0];
    NSUInteger index = [detail currentVisibleCellIndex];
    if (count <= 0 || index >= (NSUInteger)count) return;
    NSIndexPath *firstIndex = [NSIndexPath indexPathForRow:0 inSection:0];
    NSIndexPath *lastIndex = [NSIndexPath indexPathForRow:count - 1 inSection:0];
    CGRect first = [table rectForRowAtIndexPath:firstIndex];
    CGRect last = [table rectForRowAtIndexPath:lastIndex];
    if (fabs(first.size.height - height) < 0.5 && fabs(last.size.height - height) < 0.5 &&
        fabs(CGRectGetMinY(last) - CGRectGetMinY(first) - (count - 1) * height) < 0.5) return;
    if (![detail respondsToSelector:@selector(tableView:heightForRowAtIndexPath:)] ||
        fabs([detail tableView:table heightForRowAtIndexPath:firstIndex] - height) > 0.5 ||
        fabs([detail tableView:table heightForRowAtIndexPath:lastIndex] - height) > 0.5) return;
    state = [self state:table];
    state.applying = YES;
    @try {
        // 早期数据源可能已缓存带输入栏占位的行高；只改视口不会清除这些缓存。
        // 批量更新重新询问原生行高，随后按同一个视频索引恢复原生分页偏移。
        [UIView performWithoutAnimation:^{
            [table beginUpdates];
            [table endUpdates];
            [detail updateTableViewLayoutForTargetPageIndex:(NSInteger)index];
            [table layoutIfNeeded];
        }];
    } @finally {
        state.applying = NO;
    }
}
// The skin may cover only the 49pt button strip; the safe area is a separate surface.
+ (BOOL)barDecoration:(CGRect)r bounds:(CGRect)b skin:(BOOL)skin direct:(BOOL)direct protected:(BOOL)protectedView {
    if (protectedView || ![DYYYFullscreenGeometry isFiniteLayoutRect:r] ||
        ![DYYYFullscreenGeometry isFiniteLayoutRect:b] || fabs(r.origin.x-b.origin.x)>1 ||
        fabs(r.size.width-b.size.width)>1 || !CGRectIntersectsRect(r,b)) return NO;
    if (skin) return YES;
    return direct && ((r.size.height<=1 && fabs(r.origin.y-b.origin.y)<=1) ||
        (fabs(r.origin.y-b.origin.y)<=1 && fabs(r.size.height-b.size.height)<=1));
}
// Skip the entire control subtree, including its title and touch surface.
+ (BOOL)protectedBarView:(UIView *)view button:(Class)button {
    return [view isKindOfClass:[UIControl class]] || [view isKindOfClass:[UILabel class]] ||
        (button && [view isKindOfClass:button]);
}
+ (BOOL)backgroundTreeOnly:(UIView *)root button:(Class)button budget:(NSUInteger *)budget {
    if (!root || !*budget) return NO;
    --*budget;
    if ([self protectedBarView:root button:button] || root.gestureRecognizers.count || root.isAccessibilityElement) return NO;
    for (UIView *child in root.subviews) {
        if (![self backgroundTreeOnly:child button:button budget:budget]) return NO;
    }
    return YES;
}
+ (void)layoutBottomBar:(UIView *)bar controller:(UIViewController *)controller enabled:(BOOL)enabled {
    DYYYFullscreenPlayerState *state = [self state:bar];
    if (state.updatingBottomBar) return;
    state.updatingBottomBar = YES;
    @try {
        enabled = enabled && !CGRectIsEmpty(bar.bounds);
        state.owner = controller;
        state.bottomBarEnabled = enabled;
        if (!enabled) {
            for (UIView *view in state.bottomBackgrounds.keyEnumerator.allObjects) {
                NSDictionary *saved = [state.bottomBackgrounds objectForKey:view];
                DYYYFullscreenPlayerState *target = [self state:view];
                target.applyingBottomBackground = YES;
                view.backgroundColor = saved[@"color"] == [NSNull null] ? nil : saved[@"color"];
                view.opaque = [saved[@"opaque"] boolValue];
                if (view != bar && saved[@"hidden"] && view.hidden != [saved[@"hidden"] boolValue]) view.hidden = [saved[@"hidden"] boolValue];
                if ([view isKindOfClass:[UIVisualEffectView class]]) ((UIVisualEffectView *)view).effect = saved[@"effect"] == [NSNull null] ? nil : saved[@"effect"];
                target.transparentBottomBar = nil;
                target.applyingBottomBackground = NO;
            }
            state.bottomBackgrounds = nil;
            return;
        }
        if (!state.bottomBackgrounds) state.bottomBackgrounds = [NSMapTable weakToStrongObjectsMapTable];
        UIView *skin = !controller && [bar respondsToSelector:@selector(skinContainerView)] ? [(AWENormalModeTabBar *)bar skinContainerView] : nil;
        Class button = NSClassFromString(@"AWENormalModeTabBarGeneralButton");
        Class chrome = NSClassFromString(@"_UIBarBackground");
        NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:bar];
        for (NSUInteger i = 0; i < queue.count && i < 32; i++) {
            UIView *view = queue[i];
            if (!controller && view!=bar && [self protectedBarView:view button:button]) continue;
            BOOL dedicated=!controller && view!=bar && (view==skin || (chrome && [view isKindOfClass:chrome]));
            CGRect rect = [view convertRect:view.bounds toView:bar];
            BOOL coversBar = rect.size.width >= bar.bounds.size.width - 1 && rect.size.height >= bar.bounds.size.height - 1;
            BOOL decoration = ![view isKindOfClass:[UIControl class]] && ![view isKindOfClass:[UILabel class]];
            BOOL surface = !controller && view!=bar && [self barDecoration:rect bounds:bar.bounds skin:dedicated
                direct:view.superview==bar && [view class]==[UIView class] protected:!decoration];
            BOOL background = surface || view == bar || [view isKindOfClass:[UIVisualEffectView class]] ||
                [NSStringFromClass(view.class) containsString:@"Background"] || (decoration && coversBar);
            if (background) {
                BOOL backgroundOnly = view != bar && (surface || (coversBar && ([NSStringFromClass(view.class) containsString:@"Background"] || [view isKindOfClass:[UIImageView class]])));
                // Never hide a container that may own text, buttons or touch targets.
                if (!controller && backgroundOnly) {
                    NSUInteger budget=24;
                    backgroundOnly=(dedicated || !view.subviews.count) &&
                        [self backgroundTreeOnly:view button:button budget:&budget];
                }
                if (![state.bottomBackgrounds objectForKey:view]) {
                    UIVisualEffect *effect = [view isKindOfClass:[UIVisualEffectView class]] ? ((UIVisualEffectView *)view).effect : nil;
                    NSMutableDictionary *saved = [@{@"color": view.backgroundColor ?: [NSNull null], @"opaque": @(view.opaque), @"effect": effect ?: [NSNull null]} mutableCopy];
                    if (backgroundOnly) saved[@"hidden"] = @(view.hidden);
                    [state.bottomBackgrounds setObject:saved forKey:view];
                }
                NSMutableDictionary *entry = [state.bottomBackgrounds objectForKey:view];
                if (backgroundOnly && !entry[@"hidden"]) entry[@"hidden"] = @(view.hidden);
                if (!backgroundOnly && entry[@"hidden"]) {
                    view.hidden = [entry[@"hidden"] boolValue];
                    [entry removeObjectForKey:@"hidden"];
                }
                DYYYFullscreenPlayerState *target = [self state:view];
                target.transparentBottomBar = bar;
                target.applyingBottomBackground = YES;
                if (view.backgroundColor && CGColorGetAlpha(view.backgroundColor.CGColor) > 0) view.backgroundColor = UIColor.clearColor;
                if (view.opaque) view.opaque = NO;
                if (backgroundOnly && !view.hidden) view.hidden = YES;
                if ([view isKindOfClass:[UIVisualEffectView class]] && ((UIVisualEffectView *)view).effect) ((UIVisualEffectView *)view).effect = nil;
                target.applyingBottomBackground = NO;
            }
            if (queue.count < 32 && ![view isKindOfClass:[UIControl class]] && !(dedicated && view.hidden)) {
                for (UIView *child in view.subviews) {
                    if (queue.count>=32) break;
                    [queue addObject:child];
                }
            }
        }
    } @finally {
        state.updatingBottomBar = NO;
    }

}
+ (UIColor *)backgroundForBottomView:(UIView *)view proposed:(UIColor *)color {
    DYYYFullscreenPlayerState *target = objc_getAssociatedObject(view, @selector(state:));
    UIView *bar = target.transparentBottomBar;
    if (!bar || target.applyingBottomBackground) return color;
    DYYYFullscreenPlayerState *state = objc_getAssociatedObject(bar, @selector(state:));
    NSMutableDictionary *saved = [state.bottomBackgrounds objectForKey:view];
    if (!saved) return color;
    id proposed=color ?: [NSNull null];
    if (saved[@"color"]!=proposed) saved[@"color"]=proposed;
    return state.bottomBarEnabled && bar.window ? UIColor.clearColor : color;
}
+ (void)layoutBottomInput:(UIView *)view controller:(UIViewController *)controller {
    if (![NSThread isMainThread]) return;
    [self layoutBottomBar:view controller:controller enabled:DYYYGetBool(@"DYYYEnableFullScreen") && [self usesDetailLayoutForController:controller]];
}
+ (CGFloat)bottomOccupiedHeightForView:(UIView *)view {
    UIWindow *window = view.window;
    if (!window) return 0;
    UIViewController *controller = [DYYYUtils firstAvailableViewControllerFromView:view];
    UIViewController *owner = controller;
    for (NSUInteger depth = 0; owner && depth < 16; depth++, owner = owner.parentViewController) {
        if (![owner respondsToSelector:@selector(activeBottomBar)]) continue;
        UIView *bar = [(AWEAwemeDetailTableViewController *)owner activeBottomBar];
        if (bar.window == window && bar.bounds.size.height > 0) return bar.bounds.size.height;
    }
    if (owner) return 0; // 异常父链不无限查找，也不借用别的页面底栏。
    // 评论会隐藏底栏，尺寸仍以同一窗口中的真实栏为准。
    for (UIView *bar in [self tabBars].allObjects) if (bar.window == window && bar.bounds.size.height > 0) return bar.bounds.size.height;
    return 0;
}
+ (CGFloat)fallbackInteractionHeightForController:(UIViewController *)controller frame:(CGRect)frame {
    UIView *view = controller.viewIfLoaded;
    UIView *parent = view.superview;
    CGFloat height = MAX(0, CGRectGetMaxY(parent.bounds) - frame.origin.y);
    if (![self usesDetailLayoutForController:controller])
        return MAX(0, height - [self bottomOccupiedHeightForView:view]);
    // 详情父容器可能已排除底栏。只减实际相交部分，不再减某个栏的整段高度。
    if (!view.window || !parent || ![DYYYFullscreenGeometry isFiniteLayoutRect:parent.bounds] ||
        ![DYYYFullscreenGeometry isFiniteLayoutRect:frame] || height <= 0) return frame.size.height;
    DYYYFullscreenPlayerState *state = [self state:view];
    state.owner = controller;
    BOOL activeComment = [self hasCommentInWindow:view.window];
    if (activeComment && [self hasCurrentClosedInteractionForView:view state:state])
        return MIN(height, state.closedInteractionSize.height);
    CGRect viewport = CGRectMake(frame.origin.x, frame.origin.y, frame.size.width, height);
    // activeBottomBar 优先。没有当前页面底栏时才看同窗首页栏；离屏/隐藏栏不占新空间。
    UIView *activeBar = nil;
    UIViewController *owner = controller;
    for (NSUInteger depth = 0; owner && depth < 16; depth++, owner = owner.parentViewController) {
        if (![owner respondsToSelector:@selector(activeBottomBar)]) continue;
        UIView *bar = [(AWEAwemeDetailTableViewController *)owner activeBottomBar];
        if ([bar isKindOfClass:[UIView class]] && bar.window == view.window && [self visible:bar]) {
            activeBar = bar;
            break;
        }
    }
    if (owner && !activeBar) return frame.size.height; // 超长/循环父链不写入。
    if (activeBar) {
        CGRect rect = [self bottomBarRect:activeBar followingView:view controller:controller];
        rect = [parent convertRect:rect fromView:view.window];
        if ([DYYYFullscreenGeometry isFiniteLayoutRect:rect] && CGRectGetMinY(rect) >= CGRectGetMidY(viewport)) {
            CGRect available = [DYYYFullscreenGeometry unoccludedViewport:viewport top:CGRectGetMinY(viewport) panel:rect gap:0];
            if (!CGRectIsNull(available)) viewport = available;
        }
    } else {
        for (UIView *bar in [self tabBars].allObjects) {
            if (bar.window != view.window || ![self visible:bar]) continue;
            CGRect rect = [self bottomBarRect:bar followingView:view controller:controller];
            rect = [parent convertRect:rect fromView:view.window];
            if (![DYYYFullscreenGeometry isFiniteLayoutRect:rect] || CGRectGetMinY(rect) < CGRectGetMidY(viewport)) continue;
            CGRect available = [DYYYFullscreenGeometry unoccludedViewport:viewport top:CGRectGetMinY(viewport) panel:rect gap:0];
            if (!CGRectIsNull(available)) viewport = available;
        }
    }
    if (!activeComment) {
        state.closedInteractionSize = viewport.size;
        state.closedInteractionParent = parent;
        state.closedInteractionParentBounds = parent.bounds;
        state.normalWindow = view.window;
    }
    return viewport.size.height;
}
+ (CGRect)rect:(CGRect)rect followingView:(UIView *)view controller:(UIViewController *)controller anchor:(UIView *)anchor {
    UIWindow *window = view.window;
    UIView *cell = [self cellForPlayer:view owner:controller];
    UIScrollView *pager = [self pagingViewForCell:cell];
    if (window && pager.window == window && [self view:cell spansWidthOf:pager] && ![anchor isDescendantOfView:cell]) {
        // 固定底栏先跟随各自的分页 cell，再换算到文案容器；预加载、复用和
        // 翻页都使用同一个视口基准，不能让屏幕坐标改变每页的文案区域高度。
        CGRect cellRect = [cell convertRect:cell.bounds toView:window];
        CGRect viewport = [pager convertRect:pager.bounds toView:window];
        rect.origin.y += CGRectGetMinY(cellRect) - CGRectGetMinY(viewport);
    }
    return rect;
}
+ (CGRect)bottomBarRect:(UIView *)bar followingView:(UIView *)view controller:(UIViewController *)controller {
    if (!view.window || bar.window != view.window) return CGRectNull;
    return [self rect:[bar convertRect:bar.bounds toView:view.window] followingView:view controller:controller anchor:bar];
}
+ (BOOL)layoutNativeInteraction:(UIViewController *)controller {
    return [self layoutNativeInteraction:controller transitionChecked:NULL];
}
+ (BOOL)layoutNativeInteraction:(UIViewController *)controller transitionChecked:(BOOL *)checked {
    if (checked) *checked = NO;
    if (![NSThread isMainThread]) return NO;
    UIView *view = controller.viewIfLoaded;
    DYYYFullscreenPlayerState *guard=objc_getAssociatedObject(view,@selector(state:));
    if (guard.applying || guard.interactionBusy) return YES;
    UIView *parent = view.superview;
    if (view.window) [[self interactions] addObject:controller];
    if (!view.window || ![self view:view spansWidthOf:parent]) return NO;
    BOOL checkedTransition = NO;
    BOOL enabled = DYYYGetBool(@"DYYYEnableFullScreen");
    BOOL legacy = [[self contentSourceForController:controller] isEqualToString:@"co_play_watch"];
    UIViewController *owner = controller;
    for (NSUInteger depth = 0; owner && depth < 16; depth++, owner = owner.parentViewController) {
        if (![owner respondsToSelector:@selector(activeBottomBar)]) continue;
        UIView *bar = [(AWEAwemeDetailTableViewController *)owner activeBottomBar];
        if (![bar isKindOfClass:[UIView class]]) continue;
        if (!checkedTransition && (!enabled || (bar.window == view.window && [self visible:bar]))) {
            if (checked) *checked = YES;
            if ([self shouldYieldNativeGeometryForView:view controller:controller]) return YES;
            checkedTransition = YES;
        }
        if (!enabled) { [self layoutBottomBar:bar controller:controller enabled:NO]; continue; }
        if (bar.window != view.window || ![self visible:bar]) continue;
        CGRect barRect = [bar convertRect:bar.bounds toView:view.window];
        UIView *root = owner.viewIfLoaded;
        CGRect rootRect = [root convertRect:root.bounds toView:view.window];
        if (!root || barRect.size.height <= 0 || barRect.size.height >= rootRect.size.height ||
            fabs(barRect.size.width - rootRect.size.width) > 1 || fabs(CGRectGetMaxY(barRect) - CGRectGetMaxY(rootRect)) > 1) continue;
        [self layoutBottomBar:bar controller:controller enabled:YES];
        if (legacy) return NO;
        CGRect frame = view.frame;
        barRect = [self bottomBarRect:bar followingView:view controller:controller];
        CGFloat bottom = CGRectGetMinY([parent convertRect:barRect fromView:view.window]);
        CGFloat height = MIN(CGRectGetMaxY(parent.bounds), bottom) - frame.origin.y;
        if (height <= 0 || !isfinite(height)) return NO;
        DYYYFullscreenPlayerState *state = [self state:view];
        if (state.applying) return YES;
        state.owner = controller;
        BOOL activeComment = [self hasCommentInWindow:view.window];
        if (activeComment && [self usesRecommendedLayoutForController:controller] &&
            [self hasCurrentClosedInteractionForView:view state:state]) height = state.closedInteractionSize.height;
        if (!activeComment) {
            state.closedInteractionSize = CGSizeMake(frame.size.width, height);
            state.closedInteractionParent = parent;
            state.closedInteractionParentBounds = parent.bounds;
            state.normalWindow = view.window;
        }
        if (fabs(frame.size.height - height) > 0.25) {
            frame.size.height = height;
            state.applying = YES;
            @try { view.frame = frame; }
            @finally { state.applying = NO; }
        }
        return YES;
    }
    // 没有普通底栏时，保留原有 referString 规则；合集、一起看等例外继续有效。
    return NO;
}
// Live 图文也含 TTPlayerView 和有效视频尺寸，不能用播放器存在与否区分。
+ (BOOL)isImageContentController:(UIViewController *)controller {
    for (NSUInteger depth = 0; controller && depth < 5; depth++, controller = controller.parentViewController) {
        if (![controller respondsToSelector:@selector(model)]) continue;
        AWEAwemeModel *model = [(AWEPlayInteractionViewController *)controller model];
        if (![model isKindOfClass:NSClassFromString(@"AWEAwemeModel")]) continue;
        if ([model respondsToSelector:@selector(awemeType)] && model.awemeType == 68) return YES;
        if ([model respondsToSelector:@selector(albumImages)] && model.albumImages.count > 0) return YES;
        if ([model respondsToSelector:@selector(isLivePhoto)] && model.isLivePhoto) return YES;
        if ([model respondsToSelector:@selector(animatedImageVideoInfo)] && model.animatedImageVideoInfo) return YES;
        return NO;
    }
    return NO;
}
+ (NSHashTable<UIView *> *)players {
    static NSHashTable *players;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ players = [NSHashTable weakObjectsHashTable]; });
    return players;
}
+ (NSHashTable<UIView *> *)images {
    static NSHashTable *images;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ images = [NSHashTable weakObjectsHashTable]; });
    return images;
}
+ (NSHashTable<UIView *> *)tabBars {
    static NSHashTable *views;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ views = [NSHashTable weakObjectsHashTable]; });
    return views;
}
+ (NSHashTable<UIViewController *> *)interactions {
    static NSHashTable *controllers;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ controllers = [NSHashTable weakObjectsHashTable]; });
    return controllers;
}
+ (void)invalidateGuides {
    static BOOL scheduled = NO;
    if (scheduled) return;
    scheduled = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        scheduled = NO;
        for (UIViewController *controller in [self interactions].allObjects) [controller.viewIfLoaded setNeedsLayout];
        for (UIView *player in [self players].allObjects) if (player.window) [player setNeedsLayout];
        for (UIView *image in [self images].allObjects) if (image.window) [image setNeedsLayout];
        [self checkPreviewPages:nil];
    });
}
+ (void)queueRootBars:(UIWindow *)window {
    if (!window || ![NSThread isMainThread]) return;
    DYYYFullscreenPlayerState *gate=[self state:window];
    if (gate.barQueued || gate.barRefreshing) return;
    gate.barQueued=YES;
    __weak UIWindow *weakWindow=window;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindow *w=weakWindow;
        if (!w) return;
        DYYYFullscreenPlayerState *batch=[self state:w];
        batch.barQueued=NO;
        if (batch.barRefreshing) return;
        batch.barRefreshing=YES;
        @try {
            for (UIView *bar in [self tabBars].allObjects) if (bar.window==w) [self layoutRootTabBar:bar];
        } @finally { batch.barRefreshing=NO; }
    });
}
+ (void)layoutRootTabBar:(UIView *)bar {
    if (!bar || ![NSThread isMainThread]) return;
    DYYYFullscreenPlayerState *state=[self state:bar];
    if (state.updatingBottomBar) return;
    BOOL enabled=DYYYGetBool(@"DYYYHideBottomBg");
    if (!enabled && bar.window && DYYYGetBool(@"DYYYEnableFullScreen")) {
        enabled=state.bottomBarEnabled && [self hasCommentInWindow:bar.window];
        Class type=NSClassFromString(@"AWENormalModeTabBarGeneralButton");
        if (!enabled && type) for (UIView *child in bar.subviews) {
            if (child.hidden || ![child isKindOfClass:type] || ![child respondsToSelector:@selector(status)]) continue;
            if ([(AWENormalModeTabBarGeneralButton *)child status]==2 && [child.accessibilityLabel isEqualToString:@"首页"]) {
                enabled=YES;break;
            }
        }
        if (!enabled) for (UIViewController *controller in [self interactions].allObjects) {
            if (controller.viewIfLoaded.window!=bar.window || ![self usesFullscreenLayoutForController:controller] ||
                ![DYYYFloatingButtonCoordinator isControllerVisible:controller]) continue;
            enabled=YES;break;
        }
    }
    [self layoutBottomBar:bar controller:nil enabled:enabled];
}
+ (void)registerTabBar:(UIView *)tabBar {
    if (![NSThread isMainThread]) return;
    [[self tabBars] addObject:tabBar];
    if (tabBar.window) [self queueRootBars:tabBar.window];
    else [self layoutBottomBar:tabBar controller:nil enabled:NO];
    CGRect rect = tabBar.window ? [tabBar convertRect:tabBar.bounds toView:tabBar.window] : CGRectNull;
    NSString *signature = [NSString stringWithFormat:@"%p/%@/%d", tabBar.window, NSStringFromCGRect(rect), [self visible:tabBar]];
    NSString *previous = objc_getAssociatedObject(tabBar, @selector(registerTabBar:));
    if (![signature isEqualToString:previous]) {
        objc_setAssociatedObject(tabBar, @selector(registerTabBar:), signature, OBJC_ASSOCIATION_COPY_NONATOMIC);
        [self invalidateGuides];
    }
}
+ (void)layoutInteraction:(UIViewController *)controller {
    if (![NSThread isMainThread]) return;
    UIView *view=controller.viewIfLoaded;
    if (!view.window) return;
    DYYYFullscreenPlayerState *state=[self state:view];
    if (state.applying || state.interactionBusy || ![self usesRecommendedLayoutForController:controller]) return;
    state.interactionBusy=YES;
    @try {
        [self updateInteraction:controller view:view state:state];
    } @finally { state.interactionBusy=NO; }
}
+ (void)updateInteraction:(UIViewController *)controller view:(UIView *)view state:(DYYYFullscreenPlayerState *)state {
    if ([self shouldYieldNativeGeometryForView:view controller:controller]) return;
    UIView *parent = view.superview;
    if (!view.window || ![self view:view spansWidthOf:parent]) return;
    [[self interactions] addObject:controller];
    [self queueRootBars:view.window];
    // Image captions and video controls share the same per-cell bar edge.
    // Preserve the original image layout while comments own the viewport.
    if ([self isImageContentController:controller] && [self hasCommentInWindow:view.window]) return;
    BOOL fullscreen=DYYYGetBool(@"DYYYEnableFullScreen");
    state.owner = controller;
    CGRect current = view.frame;
    if (!state.hasNativeFrame || !CGRectEqualToRect(current, state.lastAppliedFrame)) state.nativeFrame = current;
    state.hasNativeFrame = YES;
    CGRect target = state.nativeFrame;
    target.size.height = MIN(target.size.height, MAX(0, CGRectGetMaxY(parent.bounds) - target.origin.y));
    if (fullscreen) {
        target.size.height = MAX(0, CGRectGetMaxY(parent.bounds) - target.origin.y);
        CGRect guide = [parent convertRect:target toView:view.window];
        for (UIView *tabBar in [self tabBars].allObjects) {
            // 清屏只隐藏底栏，不释放其占位；信息区沿用同一边界，退出时无需
            // 等待底栏的显隐动画恢复，也不会把文案按全屏高度重新锚到底部。
            if (tabBar.window != view.window || CGRectIsEmpty(tabBar.bounds)) continue;
            CGRect tabRect = [self bottomBarRect:tabBar followingView:view controller:controller];
            if (CGRectIsNull(tabRect)) continue;
            if (CGRectGetMinY(tabRect) < CGRectGetMidY(guide)) continue;
            CGRect available = [DYYYFullscreenGeometry unoccludedViewport:guide top:CGRectGetMinY(guide) panel:tabRect gap:0];
            if (!CGRectIsNull(available)) guide = available;
        }
        target = [parent convertRect:guide fromView:view.window];
    }
    BOOL activeComment = [self hasCommentInWindow:view.window];
    if (fullscreen) {
        if (activeComment && [self hasCurrentClosedInteractionForView:view state:state]) {
            // 评论隐藏 Tab 并不代表信息区可扩高，否则原生底部约束会下跳一个 Tab 高度。
            target.size.height = state.closedInteractionSize.height;
        } else if (!activeComment) {
            state.closedInteractionSize = target.size;
            state.closedInteractionParent = parent;
            state.closedInteractionParentBounds = parent.bounds;
            state.normalWindow = view.window;
        }
    } else {
        state.closedInteractionSize = CGSizeZero;
    }
    state.lastAppliedFrame = target;
    if (fabs(current.size.height - target.size.height) > 0.25 || fabs(current.origin.y - target.origin.y) > 0.25) {
        state.applying = YES;
        @try { view.frame = target; }
        @finally { state.applying = NO; }
    }
    BOOL blur=DYYYGetBool(@"DYYYEnableCommentBlur");
    if (!state.guideValid || state.guideFS!=fullscreen || state.guideBlur!=blur || !CGRectEqualToRect(state.guideRect,target)) {
        state.guideValid=YES;state.guideFS=fullscreen;state.guideBlur=blur;state.guideRect=target;
        // 仅几何输入变化时更新播放器，不能每次 layout 都再次标记自身。
        for (UIView *player in [self players].allObjects) if (player.window == view.window) [player setNeedsLayout];
    }
}
+ (NSHashTable<UIView *> *)informationLabels {
    static NSHashTable *labels;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ labels = [NSHashTable weakObjectsHashTable]; });
    return labels;
}
+ (void)layoutInformationLabel:(UIView *)label {
    if (![NSThread isMainThread] || !label.window || !label.superview) return;
    UIViewController *owner = [DYYYUtils firstAvailableViewControllerFromView:label];
    if (![self usesRecommendedLayoutForController:owner]) return;
    DYYYFullscreenPlayerState *state = [self state:label];
    [[self informationLabels] addObject:label];
    BOOL active = DYYYGetBool(@"DYYYEnableFullScreen") && [self hasCommentInWindow:label.window];
    if (!active) {
        if (state.captionAdjusted && CGPointEqualToPoint(label.center, state.captionAppliedCenter)) label.center = state.captionNativeCenter;
        state.captionAdjusted = NO;
        state.captionWindowFrame = [label convertRect:label.bounds toView:label.window];
        state.hasCaptionFrame = DYYYGetBool(@"DYYYEnableFullScreen");
        state.normalWindow = label.window;
        return;
    }
    if (!state.hasCaptionFrame || state.normalWindow != label.window) return;
    CGRect current = [label convertRect:label.bounds toView:label.window];
    CGFloat shift = CGRectGetMaxY(current) - CGRectGetMaxY(state.captionWindowFrame);
    if (shift > 0.25) {
        if (!state.captionAdjusted || !CGPointEqualToPoint(label.center, state.captionAppliedCenter)) state.captionNativeCenter = label.center;
        // 只拦截越过关闭态底边的下移，保留普通评论合法的向上平移和缩放。
        CGRect target = current;
        target.origin.y -= shift;
        CGPoint center = label.center;
        center.y += CGRectGetMidY([label.superview convertRect:target fromView:label.window]) - CGRectGetMidY(label.frame);
        state.captionAppliedCenter = center;
        state.captionAdjusted = YES;
        label.center = center;
    }
}
+ (void)rememberInteractionGuide:(UIViewController *)controller {
    UIView *view = controller.viewIfLoaded;
    if (![NSThread isMainThread] || ![self usesRecommendedLayoutForController:controller] || !view.window || !DYYYGetBool(@"DYYYEnableFullScreen") || [self hasCommentInWindow:view.window]) return;
    DYYYFullscreenPlayerState *state = [self state:view];
    state.owner = controller;
    state.closedInteractionSize = view.frame.size;
    state.closedInteractionParent = view.superview;
    state.closedInteractionParentBounds = view.superview.bounds;
    state.normalWindow = view.window;
}
+ (void)captureLiveLayoutDiagnosticForController:(UIViewController *)controller source:(NSString *)source phase:(NSString *)phase {
#if defined(DYYY_DISABLE_DIAGNOSTICS) && DYYY_DISABLE_DIAGNOSTICS
    return;
#else
    @try {
        if (![NSThread isMainThread] || !controller) return;
        Class liveClass = NSClassFromString(@"IESLiveAudienceViewController");
        if (!liveClass || ![controller isKindOfClass:liveClass]) return;
        if (![source isEqualToString:@"audience-controller-layout"] ||
            (![phase isEqualToString:@"before"] && ![phase isEqualToString:@"after"])) return;
        if (!DYYYGetBool(@"DYYYEnableFullScreen") || !DYYYGetBool(@"DYYYUserAgreementAccepted")) return;
        if (gDYYYLiveLayoutDiagnosticSamples >= 12 || gDYYYLiveLayoutDiagnosticAttempts >= 24) return;
        UIView *root = controller.viewIfLoaded;
        UIWindow *window = root.window;
        if (!root || !window) return;

        DYYYFullscreenPlayerState *state = objc_getAssociatedObject(controller, @selector(captureLiveLayoutDiagnosticForController:source:phase:));
        if (!state) {
            state = [DYYYFullscreenPlayerState new];
            objc_setAssociatedObject(controller, @selector(captureLiveLayoutDiagnosticForController:source:phase:), state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (state.liveDiagnosticSampleCount >= 8 || state.liveDiagnosticAttemptCount >= 8) return;
        UIInterfaceOrientation orientation = UIInterfaceOrientationUnknown;
        if (@available(iOS 13.0, *)) orientation = window.windowScene.interfaceOrientation;
        BOOL wide = root.bounds.size.width > root.bounds.size.height;
        NSString *slot = [NSString stringWithFormat:@"%ld-%d-%@", (long)orientation, (int)wide, phase];
        if (!state.liveDiagnosticSignatures) state.liveDiagnosticSignatures = [NSMutableDictionary dictionary];
        if (state.liveDiagnosticSignatures[slot]) return;
        // Reserve before traversal, including failed samples, so repeated layouts do no further work.
        state.liveDiagnosticSignatures[slot] = @"reserved";
        state.liveDiagnosticAttemptCount++;
        gDYYYLiveLayoutDiagnosticAttempts++;

        NSMutableArray<UIView *> *views = [NSMutableArray arrayWithObject:root];
        NSMutableArray<NSNumber *> *parents = [NSMutableArray arrayWithObject:@(-1)];
        NSMutableArray<NSNumber *> *depths = [NSMutableArray arrayWithObject:@0];
        NSMutableArray<NSDictionary *> *nodes = [NSMutableArray array];
        const NSUInteger nodeLimit = 16;
        BOOL truncated = NO;
        for (NSUInteger index = 0; index < views.count && index < nodeLimit; index++) {
            UIView *view = views[index];
            NSUInteger depth = depths[index].unsignedIntegerValue;
            NSString *className = NSStringFromClass(view.class) ?: @"unknown";
            if (className.length > 128) className = [className substringToIndex:128];
            NSArray<UIView *> *children = view.subviews;
            [nodes addObject:@{@"index":@(index), @"parent":parents[index], @"depth":@(depth), @"class":className,
                @"frame":NSStringFromCGRect(view.frame), @"bounds":NSStringFromCGRect(view.bounds),
                @"transform":NSStringFromCGAffineTransform(view.transform), @"hidden":@(view.hidden),
                @"alpha":@(view.alpha), @"subviews":@(children.count)}];
            if (depth >= 4) { if (children.count) truncated = YES; continue; }
            for (UIView *child in children) {
                if (views.count >= nodeLimit) { truncated = YES; break; }
                [views addObject:child];
                [parents addObject:@(index)];
                [depths addObject:@(depth + 1)];
            }
        }

        NSString *controllerClass = NSStringFromClass(controller.class) ?: @"unknown";
        if (controllerClass.length > 128) controllerClass = [controllerClass substringToIndex:128];
        NSMutableDictionary *record = [@{@"version":DYYY_VERSION, @"controllerClass":controllerClass,
            @"source":@"audience-controller-layout", @"phase":phase, @"orientation":@(orientation),
            @"rootFrame":NSStringFromCGRect(root.frame), @"rootBounds":NSStringFromCGRect(root.bounds),
            @"windowBounds":NSStringFromCGRect(window.bounds), @"safeArea":NSStringFromUIEdgeInsets(window.safeAreaInsets),
            @"nodes":nodes, @"truncated":@(truncated), @"sample":@(gDYYYLiveLayoutDiagnosticSamples + 1)} mutableCopy];
        NSData *recordData = nil;
        // Keep the root and its ancestors' indices valid when trimming the breadth-first tail.
        for (NSUInteger pass = 0; pass <= nodeLimit; pass++) {
            NSError *error = nil;
            recordData = [NSJSONSerialization dataWithJSONObject:record options:NSJSONWritingSortedKeys error:&error];
            if (!recordData || error) return;
            if (recordData.length <= 4096) break;
            if (nodes.count <= 1) return;
            [nodes removeLastObject];
            record[@"truncated"] = @YES;
        }
        if (recordData.length > 4096) return;
        NSString *line = [[NSString alloc] initWithData:recordData encoding:NSUTF8StringEncoding];
        if (!line) return;
        state.liveDiagnosticSampleCount++;
        gDYYYLiveLayoutDiagnosticSamples++;
        // Keep before/after order; only bounded, reference-free text reaches the logger.
        static dispatch_queue_t diagnosticQueue;
        static dispatch_once_t diagnosticQueueOnce;
        dispatch_once(&diagnosticQueueOnce, ^{
            diagnosticQueue = dispatch_queue_create("com.dyyy.live-layout-diagnostic", DISPATCH_QUEUE_SERIAL);
        });
        dispatch_async(diagnosticQueue, ^{
            @try {
                DYYYNSLog(@"[DYYYLiveLayoutProbe] %@", line);
            } @catch (__unused NSException *exception) {
                // Suppress logger exceptions on the diagnostics queue.
            }
        });
    } @catch (__unused NSException *exception) {
        // Diagnostic failure must not prevent the original layout call or expose exception contents.
    }
#endif
}
+ (BOOL)keepsMediaHostFullscreen:(UIView *)view state:(DYYYFullscreenPlayerState *)state {
    UIViewController *owner = state.owner;
    UIView *root = owner.viewIfLoaded;
    BOOL currentHost = view == root || ([owner respondsToSelector:@selector(contentView)] &&
        view == [(AWEDPlayerViewController_Merge *)owner contentView]);
    return currentHost && view.window && view.superview && state.mediaHost && !state.mediaHostSuspended && !state.applying && state.normalWindow == view.window &&
        state.mediaHostParent == view.superview &&
        CGRectEqualToRect(state.mediaHostParentBounds, view.superview.bounds) &&
        DYYYGetBool(@"DYYYEnableFullScreen") && [self usesFullscreenLayoutForController:state.owner] &&
        state.owner.viewIfLoaded.window == view.window &&
        (view == state.owner.viewIfLoaded || [view isDescendantOfView:state.owner.viewIfLoaded]) &&
        ![self shouldYieldNativeGeometryForView:view controller:state.owner];
}
+ (BOOL)hasCurrentNativeHostForView:(UIView *)view state:(DYYYFullscreenPlayerState *)state {
    return view.window && view.superview && state.hasNativeHostFrame &&
        state.nativeHostParent == view.superview && state.nativeHostWindow == view.window &&
        CGRectEqualToRect(state.nativeHostParentBounds, view.superview.bounds) &&
        CGAffineTransformIsIdentity(view.transform) &&
        [DYYYFullscreenGeometry isFiniteLayoutRect:state.nativeHostFrame];
}
// A split update may arrive in either order. Only keep an already full, stationary
// list at its current size. Never use a scroll view's bounds origin as its frame.
+ (BOOL)keepFullFeed:(UIView *)view state:(DYYYFullscreenPlayerState *)state size:(CGSize)size center:(CGPoint)center {
    if (!state.homeWindow || state.mediaHost || state.applying || ![NSThread isMainThread] ||
        !isfinite(center.x) || !isfinite(center.y) || !isfinite(size.width) || !isfinite(size.height) ||
        size.height<=0 || size.width<=0 || !isfinite(state.pendingBottomBarHeight) ||
        fabs(view.bounds.size.height-size.height-state.pendingBottomBarHeight)>1 ||
        fabs(view.bounds.size.width-size.width)>1 ||
        [self shouldYieldNativeGeometryForView:view controller:state.homeOwner]) return NO;
    CGRect current=view.frame;
    if (![DYYYFullscreenGeometry isFiniteLayoutRect:current] ||
        fabs(current.origin.x-view.superview.bounds.origin.x)>0.5 ||
        fabs(current.origin.y-view.superview.bounds.origin.y)>0.5 ||
        fabs(CGRectGetMaxY(current)-CGRectGetMaxY(view.superview.bounds))>0.5) return NO;
    CGRect proposed=CGRectMake(center.x-size.width*.5,center.y-size.height*.5,size.width,size.height);
    CGRect full=[self homeFeedFrame:view proposed:proposed state:state];
    return fabs(full.size.height-current.size.height)<=0.5 && fabs(full.origin.y-current.origin.y)<=0.5;
}
+ (CGRect)boundsForMediaHost:(UIView *)view proposed:(CGRect)bounds {
    DYYYFullscreenPlayerState *state = objc_getAssociatedObject(view, @selector(state:));
    if (state.feedSubject && !state.applying && [NSThread isMainThread] && state.homeWindow &&
        bounds.size.height!=view.bounds.size.height && [DYYYFullscreenGeometry isFiniteLayoutRect:bounds]) {
        CGRect parent=view.superview.bounds;
        CGPoint shortCenter=CGPointMake(CGRectGetMidX(parent),parent.origin.y+bounds.size.height*.5);
        if ([self keepFullFeed:view state:state size:bounds.size center:shortCenter]) {
            bounds.size.height=view.bounds.size.height;
            return DYYYRotationTraceRect(view,@"bounds",bounds,@"feed-size");
        }
    }
    if (!state.mediaHost || state.applying || ![NSThread isMainThread]) return DYYYRotationTraceRect(view,@"bounds",bounds,@"unregistered-or-applying");
    if (![DYYYFullscreenGeometry isFiniteLayoutRect:bounds] || [self shouldYieldNativeGeometryForView:view controller:state.owner]) {
        state.mediaHostSuspended = YES;
        state.hasNativeHostFrame = NO;
        return DYYYRotationTraceRect(view,@"bounds",bounds,@"yield-or-invalid");
    }
    // 单个 bounds/center 不能把旧方向的另一半几何认证为新快照。
    if ([self hasCurrentNativeHostForView:view state:state]) {
        CGRect native = state.nativeHostFrame;
        CGPoint center = CGPointMake(CGRectGetMidX(native), CGRectGetMidY(native));
        native.size = bounds.size;
        native.origin = CGPointMake(center.x - bounds.size.width * 0.5, center.y - bounds.size.height * 0.5);
        state.nativeHostFrame = native;
    } else {
        state.hasNativeHostFrame = NO;
    }
    if (![self keepsMediaHostFullscreen:view state:state]) return DYYYRotationTraceRect(view,@"bounds",bounds,@"native-host");
    return DYYYRotationTraceRect(view,@"bounds",((CGRect){CGPointZero, state.fullscreenHostFrame.size}),@"fullscreen-host");
}
+ (CGPoint)centerForMediaHost:(UIView *)view proposed:(CGPoint)center {
    DYYYFullscreenPlayerState *state = objc_getAssociatedObject(view, @selector(state:));
    if (state.feedSubject && !state.applying && [NSThread isMainThread] && state.homeWindow) {
        CGSize shortSize=view.bounds.size;
        shortSize.height-=state.pendingBottomBarHeight;
        if (fabs(center.y-view.center.y)>1 && [self keepFullFeed:view state:state size:shortSize center:center]) {
            center.y=CGRectGetMidY(view.frame);
            return DYYYRotationTracePoint(view,center,@"feed-center");
        }
    }
    if (!state.mediaHost || state.applying || ![NSThread isMainThread]) return DYYYRotationTracePoint(view,center,@"unregistered-or-applying");
    if (!isfinite(center.x) || !isfinite(center.y) || [self shouldYieldNativeGeometryForView:view controller:state.owner]) {
        state.mediaHostSuspended = YES;
        state.hasNativeHostFrame = NO;
        return DYYYRotationTracePoint(view,center,@"yield-or-invalid");
    }
    if ([self hasCurrentNativeHostForView:view state:state]) {
        CGRect native = state.nativeHostFrame;
        native.origin = CGPointMake(center.x - native.size.width * 0.5, center.y - native.size.height * 0.5);
        state.nativeHostFrame = native;
    } else {
        state.hasNativeHostFrame = NO;
    }
    if (![self keepsMediaHostFullscreen:view state:state]) return DYYYRotationTracePoint(view,center,@"native-host");
    return DYYYRotationTracePoint(view,CGPointMake(CGRectGetMidX(state.fullscreenHostFrame), CGRectGetMidY(state.fullscreenHostFrame)),@"fullscreen-host");
}
// Only normalize the incoming frame. No nested setter, scrolling, or layout requests.
+ (CGRect)homeFeedFrame:(UIView *)table proposed:(CGRect)frame state:(DYYYFullscreenPlayerState *)s {
    UIWindow *w=table.window;
    UIView *p=table.superview;
    CGFloat h=s.pendingBottomBarHeight;
    UIViewController *owner=s.homeOwner;
    if (!w || !p || !owner || s.mediaHost || table.hidden || p.hidden ||
        w!=s.homeWindow || p!=s.homeParent || !CGRectEqualToRect(w.bounds,s.homeViewport) ||
        !UIEdgeInsetsEqualToEdgeInsets(w.safeAreaInsets,s.homeSafeArea) ||
        !isfinite(h) || h<=0 || h>=w.bounds.size.height*.2 ||
        fabs(CGRectGetMaxY(p.bounds)-CGRectGetMaxY(frame)-h)>1 ||
        fabs(frame.origin.y-p.bounds.origin.y)>1 || fabs(frame.origin.x-p.bounds.origin.x)>1 ||
        fabs(frame.size.width-p.bounds.size.width)>1 || !CGAffineTransformIsIdentity(p.transform) ||
        !DYYYGetBool(@"DYYYEnableFullScreen") || [self hasCommentInWindow:w] ||
        [self state:w].feedGeneration!=s.homeGeneration ||
        [DYYYUtils firstAvailableViewControllerFromView:table]!=owner || ![self isHomeFeed:table owner:owner]) return frame;
    CGRect screen=[p convertRect:p.bounds toView:w];
    if (![DYYYFullscreenGeometry isFiniteLayoutRect:screen] ||
        fabs(screen.origin.x-w.bounds.origin.x)>1 || fabs(screen.origin.y-w.bounds.origin.y)>1 ||
        fabs(screen.size.width-w.bounds.size.width)>1 || fabs(screen.size.height-w.bounds.size.height)>1 ||
        fabs(screen.size.height-p.bounds.size.height)>1) return frame;
    frame.size.height=CGRectGetMaxY(p.bounds)-frame.origin.y;
    return frame;
}
+ (CGRect)frameForInteractionView:(UIView *)view proposed:(CGRect)frame {
    // 普通视图直接放行；已注册视图先使窗口快照失效，再决定是否冻结。
    DYYYFullscreenPlayerState *state = objc_getAssociatedObject(view, @selector(state:));
    if (!state || state.applying || ![NSThread isMainThread]) return DYYYRotationTraceRect(view,@"frame",frame,@"unregistered-or-applying");
    state = [self state:view];
    if (![DYYYFullscreenGeometry isFiniteLayoutRect:frame] || [self shouldYieldNativeGeometryForView:view controller:state.owner]) {
        if (state.mediaHost) state.mediaHostSuspended = YES;
        state.hasNativeHostFrame = NO;
        state.closedInteractionSize = CGSizeZero;
        state.closedInteractionParent = nil;
        return DYYYRotationTraceRect(view,@"frame",frame,@"yield-or-invalid");
    }
    if (state.feedSubject && state.homeWindow && !state.mediaHost) {
        CGRect adjusted=[self homeFeedFrame:view proposed:frame state:state];
        return DYYYRotationTraceRect(view,@"frame",adjusted,CGRectEqualToRect(frame,adjusted)?@"feed-native":@"feed-extend");
    }
    if (state.mediaHost && view.superview && view.window && CGAffineTransformIsIdentity(view.transform)) {
        state.nativeHostFrame = frame;
        state.nativeHostParent = view.superview;
        state.nativeHostWindow = view.window;
        state.nativeHostParentBounds = view.superview.bounds;
        state.hasNativeHostFrame = YES;
    }
    if ([self keepsMediaHostFullscreen:view state:state]) return DYYYRotationTraceRect(view,@"frame",state.fullscreenHostFrame,@"fullscreen-host");
    BOOL closedSnapshotValid = [self hasCurrentClosedInteractionForView:view state:state];
    if (closedSnapshotValid && [self usesRecommendedLayoutForController:state.owner] &&
        fabs(frame.size.width - state.closedInteractionSize.width) <= 1 &&
        DYYYGetBool(@"DYYYEnableFullScreen") && [self hasCommentInWindow:view.window]) {
        frame.size.height = state.closedInteractionSize.height;
    }
    return DYYYRotationTraceRect(view,@"frame",frame,closedSnapshotValid ? @"closed-snapshot-eligible" : @"native-host");
}
+ (NSHashTable<UIViewController *> *)comments {
    static NSHashTable *comments;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ comments = [NSHashTable weakObjectsHashTable]; });
    return comments;
}
+ (NSMapTable<UIWindow *, NSNumber *> *)pendingComments {
    static NSMapTable *windows;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ windows = [NSMapTable weakToStrongObjectsMapTable]; });
    return windows;
}
+ (NSMapTable<UIViewController *, UIWindow *> *)commentWindows {
    static NSMapTable *windows;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ windows = [NSMapTable weakToWeakObjectsMapTable]; });
    return windows;
}
+ (void)beginCommentInWindow:(UIWindow *)window {
    if (![NSThread isMainThread] || !window || !DYYYGetBool(@"DYYYEnableFullScreen")) return;
    if (![self hasCommentInWindow:window]) {
        for (UIView *label in [self informationLabels].allObjects) {
            if (label.window != window || ![self visible:label]) continue;
            [self layoutInformationLabel:label];
        }
    }
    // 先冻结关闭态，再执行原生打开动作。动画开始早于 viewDidLayoutSubviews。
    // 未成功显示的面板自动在 5 秒后失效，不留下持续的 UI 工作。
    [[self pendingComments] setObject:@(CACurrentMediaTime() + 5) forKey:window];
}
+ (DYYYFullscreenPlayerState *)state:(UIView *)player {
    DYYYFullscreenPlayerState *state = objc_getAssociatedObject(player, @selector(state:));
    if (!state) {
        state = [DYYYFullscreenPlayerState new];
        objc_setAssociatedObject(player, @selector(state:), state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UIWindow *window = player.window;
    if (state.layoutWindow != window || !CGSizeEqualToSize(state.layoutWindowSize, window.bounds.size) ||
        !UIEdgeInsetsEqualToEdgeInsets(state.layoutSafeArea, window.safeAreaInsets)) {
        state.layoutWindow = window;
        state.layoutWindowSize = window.bounds.size;
        state.layoutSafeArea = window.safeAreaInsets;
        state.hasNativeFrame = NO;
        state.guideValid=NO;
        state.hasNormalWindowFrame = NO;
        state.normalRenderSize = CGSizeZero;
        state.hasClosedImageTransform = NO;
        state.imageAdjusted = NO;
        state.closedInteractionSize = CGSizeZero;
        state.closedInteractionParent = nil;
        state.hasCaptionFrame = NO;
        state.captionAdjusted = NO;
    }
    if (state.closedInteractionSize.height > 0 &&
        (state.closedInteractionParent != player.superview ||
         !CGRectEqualToRect(state.closedInteractionParentBounds, player.superview.bounds))) {
        state.closedInteractionSize = CGSizeZero;
        state.closedInteractionParent = nil;
        state.hasNativeFrame = NO;
    }
    return state;
}
+ (BOOL)hasCurrentClosedInteractionForView:(UIView *)view state:(DYYYFullscreenPlayerState *)state {
    return view.window && view.superview && state.closedInteractionSize.height > 0 &&
        state.normalWindow == view.window && state.layoutWindow == view.window &&
        CGSizeEqualToSize(state.layoutWindowSize, view.window.bounds.size) &&
        UIEdgeInsetsEqualToEdgeInsets(state.layoutSafeArea, view.window.safeAreaInsets) &&
        state.closedInteractionParent == view.superview &&
        CGRectEqualToRect(state.closedInteractionParentBounds, view.superview.bounds);
}
+ (BOOL)visible:(UIView *)view {
    if (!view.window) return NO;
    CGFloat alpha = 1;
    for (UIView *v = view; v; v = v.superview) {
        alpha *= v.alpha;
        if (v.hidden || alpha < 0.01) return NO;
    }
    return CGRectIntersectsRect([view convertRect:view.bounds toView:view.window], view.window.bounds);
}
+ (UIViewController *)owner:(UIView *)player state:(DYYYFullscreenPlayerState *)state {
    if (state.owner && state.owner.viewIfLoaded.window == player.window && [player isDescendantOfView:state.owner.viewIfLoaded]) return state.owner;
    UIResponder *responder = player;
    for (NSUInteger i = 0; responder && i < 16; i++, responder = responder.nextResponder) {
        if ([responder isKindOfClass:[UIViewController class]]) {
            NSString *name = NSStringFromClass(responder.class);
            if ([name containsString:@"PlayVideoViewController"] || [self isImageContentController:(UIViewController *)responder]) {
                state.owner = (UIViewController *)responder;
                return state.owner;
            }
        }
    }
    return nil;
}
+ (UIView *)cellForPlayer:(UIView *)player owner:(UIViewController *)owner {
    UIView *cell = nil;
    for (UIView *view = player.superview; view && ![view isKindOfClass:[UIWindow class]]; view = view.superview) {
        if (([view isKindOfClass:[UITableViewCell class]] || [view isKindOfClass:[UICollectionViewCell class]]) &&
            [self view:view spansWidthOf:[self pagingViewForCell:view]]) cell = view;
    }
    return cell ?: owner.parentViewController.viewIfLoaded.superview ?: owner.viewIfLoaded.superview;
}
+ (CGRect)panelInWindow:(UIWindow *)window viewport:(CGRect)viewport {
    CGRect result = CGRectNull;
    for (UIViewController *controller in [self comments].allObjects) {
        UIView *view = controller.viewIfLoaded;
        if (view.window != window || ![self visible:view]) continue;
        CGRect rect = [view convertRect:view.bounds toView:window];
        // 过滤全屏宿主；使用真正的半屏评论根视图，避免取到整页容器。
        if (rect.size.height < window.bounds.size.height * 0.25 || CGRectGetMinY(rect) <= CGRectGetMinY(viewport) + 1) continue;
        if (CGRectIntersectsRect(rect, viewport) && (CGRectIsNull(result) || CGRectGetMinY(rect) < CGRectGetMinY(result))) result = rect;
    }
    return result;
}
+ (BOOL)hasCommentInWindow:(UIWindow *)window {
    if (!window) return NO;
    NSNumber *deadline = [[self pendingComments] objectForKey:window];
    if (deadline.doubleValue > CACurrentMediaTime()) return YES;
    if (deadline) [[self pendingComments] removeObjectForKey:window];
    for (UIViewController *controller in [self comments].allObjects) {
        if (controller.viewIfLoaded.window == window) return YES;
    }
    return NO;
}
+ (CGRect)targetForPlayer:(UIView *)player native:(CGRect)native state:(DYYYFullscreenPlayerState *)state {
    if (!DYYYGetBool(@"DYYYEnableFullScreen") || ![self visible:player]) return native;
    UIWindow *window = player.window;
    UIViewController *owner = [self owner:player state:state];
    if ([self shouldYieldNativeGeometryForView:player controller:owner]) {
        state.hasNormalWindowFrame = NO;
        state.normalRenderSize = CGSizeZero;
        return native;
    }
    BOOL recommended = [self usesRecommendedLayoutForController:owner];
    if (![self usesFullscreenLayoutForController:owner]) return native;
    if ([self isImageContentController:owner]) {
        state.hasNormalWindowFrame = NO;
        state.normalRenderSize = CGSizeZero;
        return native;
    }
    BOOL activeComment = [self hasCommentInWindow:window];
    UIView *cell = [self cellForPlayer:player owner:owner];
    if (recommended && DYYYGetBool(@"DYYYEnableCommentBlur") && activeComment && state.hasNormalWindowFrame && state.normalWindow == window &&
        state.normalCell == cell && cell.window == window && player.superview) {
        // 预加载下一页时记录的窗口 y 不能直接用于已滚到屏幕中心的页面。
        CGRect reference = [cell convertRect:cell.bounds toView:window];
        CGRect normal = [DYYYFullscreenGeometry translateRect:state.normalWindowFrame fromReference:state.normalCellWindowFrame toReference:reference];
        if (!CGRectIsNull(normal)) return [player.superview convertRect:normal fromView:window];
    }
    if (!owner || !cell || cell.window != window || !player.superview) return native;
    CGRect viewport = CGRectIntersection([cell convertRect:cell.bounds toView:window], window.bounds);
    if (CGRectIsNull(viewport) || CGRectIsEmpty(viewport)) return native;
    CGSize media = CGSizeZero;
    if ([owner respondsToSelector:@selector(getPlayerVideoSize)]) media = [(AWEPlayVideoViewController *)owner getPlayerVideoSize];
    if (media.width <= 0 || media.height <= 0) {
        // 复用播放器切到图文时，不能沿用上一条视频的毛玻璃关闭态。
        state.hasNormalWindowFrame = NO;
        state.normalRenderSize = CGSizeZero;
        return native;
    }
    CGRect panel = DYYYGetBool(@"DYYYEnableCommentBlur") ? CGRectNull : [self panelInWindow:window viewport:viewport];
    if (!CGRectIsNull(panel)) {
        // 用满状态栏下沿到评论区顶部的空间，等比缩放时不额外预留导航栏或间距。
        CGFloat top = MAX(CGRectGetMinY(viewport), CGRectGetMinY(window.bounds) + window.safeAreaInsets.top);
        CGRect available = [DYYYFullscreenGeometry unoccludedViewport:viewport top:top panel:panel gap:0];
        // 原生“铺满”可能让 Metal 按屏幕比例裁剪；按实际渲染比例适配，
        // 不能只按视频源尺寸缩小容器，否则 Metal 仍会溢出评论可用区。
        CGSize rendered = state.normalRenderSize;
        if (state.hasNormalWindowFrame && state.normalWindow == window && rendered.width > 0 && rendered.height > 0) media = rendered;
        CGRect fit = [DYYYFullscreenGeometry aspectFit:media inRect:available];
        return CGRectIsNull(fit) ? native : [player.superview convertRect:fit fromView:window];
    }
    if (!recommended) {
        // 原生详情页只共用不透明评论下的避让计算，关闭态保留原有播放器布局。
        if (!activeComment) {
            state.normalWindowFrame = [player.superview convertRect:native toView:window];
            state.normalCell = cell;
            state.normalCellWindowFrame = [cell convertRect:cell.bounds toView:window];
            state.hasNormalWindowFrame = YES;
            state.normalWindow = window;
        }
        return native;
    }
    if (media.width > media.height) {
        // 横屏视频沿用原生信息层的布局高度；背景仍由全高 Feed 承载。
        for (UIViewController *controller in [self interactions].allObjects) {
            UIView *interaction = controller.viewIfLoaded;
            if (interaction.window != window || ![interaction isDescendantOfView:cell]) continue;
            CGRect guide = [interaction convertRect:interaction.bounds toView:window];
            if (guide.size.height > viewport.size.height * 0.6 && guide.size.height <= viewport.size.height) native.size.height = guide.size.height;
            break;
        }
        if (!activeComment) {
            state.normalWindowFrame = [player.superview convertRect:native toView:window];
            state.normalCell = cell;
            state.normalCellWindowFrame = [cell convertRect:cell.bounds toView:window];
            state.hasNormalWindowFrame = YES;
            state.normalWindow = window;
        }
        return native;
    }
    // 竖屏媒体扩展到本页底部；不影响宽度缩小的原生面板/小窗布局。
    if (fabs(native.size.width - viewport.size.width) < 1 && fabs(native.origin.x) < 1) native.size.height = MAX(native.size.height, viewport.size.height);
    if (!activeComment) {
        state.normalWindowFrame = [player.superview convertRect:native toView:window];
        state.normalCell = cell;
        state.normalCellWindowFrame = [cell convertRect:cell.bounds toView:window];
        state.hasNormalWindowFrame = YES;
        state.normalWindow = window;
    }
    return native;
}
+ (CGRect)frameForPlayer:(UIView *)player proposed:(CGRect)frame {
    if (![NSThread isMainThread]) return frame;
    DYYYFullscreenPlayerState *state = [self state:player];
    if (state.applying) return frame;
    state.nativeFrame = frame;
    state.hasNativeFrame = YES;
    return [self targetForPlayer:player native:frame state:state];
}
+ (void)preparePlayer:(UIView *)player {
    if (![NSThread isMainThread]) return;
    DYYYFullscreenPlayerState *state = [self state:player];
    if (state.applying) return;
    [[self players] addObject:player];
    UIViewController *owner = [self owner:player state:state];
    if ([self shouldYieldNativeGeometryForView:player controller:owner]) {
        state.hasNativeFrame = NO;
        state.hasNormalWindowFrame = NO;
        state.normalRenderSize = CGSizeZero;
        return;
    }
    [self layoutPlayerContainer:owner.parentViewController];
    if ([self isImageContentController:owner]) {
        state.hasNormalWindowFrame = NO;
        state.normalRenderSize = CGSizeZero;
        return;
    }
    if (!state.hasNativeFrame) { state.nativeFrame = player.frame; state.hasNativeFrame = YES; }
    CGRect target = [self targetForPlayer:player native:state.nativeFrame state:state];
    state.adjusted = !CGRectEqualToRect(target, state.nativeFrame);
    CGRect current = player.frame;
    if (fabs(current.origin.x - target.origin.x) + fabs(current.origin.y - target.origin.y) + fabs(current.size.width - target.size.width) + fabs(current.size.height - target.size.height) > 0.25) {
        state.applying = YES;
        player.frame = target;
        state.applying = NO;
    }
}
+ (UIView *)renderView:(UIView *)player {
    for (UIView *view in player.subviews) {
        NSString *name = NSStringFromClass(view.class);
        if ([name hasPrefix:@"TTMetal"] || [name containsString:@"RenderView"]) return view;
    }
    return nil;
}
#pragma mark - 媒体容器

+ (void)layoutPlayerContainer:(UIViewController *)controller {
    Class pureListClass = NSClassFromString(@"AFDPureModePageListViewController");
    BOOL pureModeList = pureListClass && [controller isKindOfClass:pureListClass];
    if (![NSThread isMainThread] || (!pureModeList && ![controller respondsToSelector:@selector(contentView)])) return;
    UIView *view = controller.viewIfLoaded;
    if (!view) return;
    BOOL enabled = DYYYGetBool(@"DYYYEnableFullScreen") && [self usesFullscreenLayoutForController:controller];
    UIView *content = pureModeList ? nil : [(AWEDPlayerViewController_Merge *)controller contentView];
    if (![content isKindOfClass:[UIView class]]) content = nil;
    for (UIView *host in content && content != view ? @[view, content] : @[view]) {
        DYYYFullscreenPlayerState *state = objc_getAssociatedObject(host, @selector(state:));
        if (state.applying) continue;
        BOOL yielding = [self shouldYieldNativeGeometryForView:host controller:controller];
        if (!enabled) {
            BOOL restore = !yielding && !state.mediaHostSuspended && state.mediaHost && state.hasNativeHostFrame &&
                state.nativeHostParent == host.superview && state.nativeHostWindow == host.window &&
                CGRectEqualToRect(state.nativeHostParentBounds, host.superview.bounds) &&
                CGAffineTransformIsIdentity(host.transform) && CGRectEqualToRect(host.frame, state.fullscreenHostFrame);
            state.mediaHost = NO;
            state.mediaHostSuspended = NO;
            state.mediaHostParent = nil;
            if (restore) {
                state.applying = YES;
                @try { host.frame = state.nativeHostFrame; }
                @finally { state.applying = NO; }
            }
            state.hasNativeHostFrame = NO;
            continue;
        }
        UIView *parent = host.superview;
        if (yielding || !host.window || !parent || CGRectIsEmpty(parent.bounds)) {
            if (state.mediaHost) state.mediaHostSuspended = YES;
            state.hasNativeHostFrame = NO;
            continue;
        }
        // 暂停后必须收到当前坐标系中的完整原生提案；不把受控的当前外框冒充原生。
        if (state.mediaHost && (state.mediaHostParent != parent || state.normalWindow != host.window ||
            !CGRectEqualToRect(state.mediaHostParentBounds, parent.bounds))) state.mediaHostSuspended = YES;
        if (state.mediaHostSuspended && (![self hasCurrentNativeHostForView:host state:state] || ![self view:host spansWidthOf:parent])) continue;
        if (!state.mediaHost && ![self view:host spansWidthOf:parent]) continue;
        CGRect current = host.frame;
        state = [self state:host];
        if (!state.mediaHost) {
            state.nativeHostFrame = current;
            state.nativeHostParent = parent;
            state.nativeHostWindow = host.window;
            state.nativeHostParentBounds = parent.bounds;
            state.hasNativeHostFrame = YES;
        }
        CGRect target = parent.bounds;
        state.mediaHost = YES;
        state.mediaHostSuspended = NO;
        state.mediaHostParent = parent;
        state.mediaHostParentBounds = parent.bounds;
        state.owner = controller;
        state.normalWindow = view.window;
        state.fullscreenHostFrame = target;
        if (!CGRectEqualToRect(current, target)) {
            state.applying = YES;
            @try { host.frame = target; }
            @finally { state.applying = NO; }
        }
    }
}

// 渲染布局完成后记录画面尺寸，供评论避让使用。
+ (void)finishPlayer:(UIView *)player {
    if (![NSThread isMainThread]) return;
    DYYYFullscreenPlayerState *state = [self state:player];
    UIViewController *owner = [self owner:player state:state];
    [self layoutPlayerContainer:owner.parentViewController];
    BOOL recommended = [self usesRecommendedLayoutForController:owner];
    if (![self usesFullscreenLayoutForController:owner] || [self isImageContentController:owner]) return;
    if (recommended && DYYYGetBool(@"DYYYEnableFullScreen") && DYYYGetBool(@"DYYYEnableCommentBlur") && [self hasCommentInWindow:player.window]) [self preparePlayer:player];
    UIView *render = [self renderView:player];
    if (DYYYGetBool(@"DYYYEnableFullScreen") && ![self hasCommentInWindow:player.window] &&
        state.hasNormalWindowFrame && render.bounds.size.width > 0 && render.bounds.size.height > 0) {
        state.normalRenderSize = render.bounds.size;
    }
}
+ (CGRect)contentRectForImageView:(UIView *)view state:(DYYYFullscreenPlayerState *)state {
    UIImageView *image = state.imageContent;
    if (!image || ![image isDescendantOfView:view]) {
        NSMutableArray<UIView *> *queue = [view.subviews mutableCopy];
        for (NSUInteger i = 0; i < queue.count && i < 64; i++) {
            UIView *candidate = queue[i];
            if (candidate.hidden || candidate.alpha < 0.01) continue;
            if ([candidate isKindOfClass:[UIImageView class]] && ((UIImageView *)candidate).image &&
                candidate.bounds.size.width > 0 && candidate.bounds.size.height > 0) {
                image = (UIImageView *)candidate;
                state.imageContent = image;
                break;
            }
            if (queue.count < 64) [queue addObjectsFromArray:candidate.subviews];
        }
    }
    if (!image || !image.image) return view.bounds;
    CGRect content = image.bounds;
    if (image.contentMode == UIViewContentModeScaleAspectFit) content = [DYYYFullscreenGeometry aspectFit:image.image.size inRect:content];
    return CGRectIsNull(content) ? view.bounds : [image convertRect:content toView:view];
}
+ (CGAffineTransform)targetForImageView:(UIView *)view native:(CGAffineTransform)native state:(DYYYFullscreenPlayerState *)state {
    if (!DYYYGetBool(@"DYYYEnableFullScreen") || DYYYGetBool(@"DYYYEnableCommentBlur") || !view.window || !view.superview) {
        return state.imageAdjusted && state.hasClosedImageTransform ? state.closedImageTransform : native;
    }
    UIViewController *owner = [DYYYUtils firstAvailableViewControllerFromView:view];
    if (![self usesFullscreenLayoutForController:owner]) return native;
    UIWindow *window = view.window;
    UIView *cell = [self cellForPlayer:view owner:owner];
    if (!cell || cell.window != window) return native;
    CGRect viewport = CGRectIntersection([cell convertRect:cell.bounds toView:window], window.bounds);
    CGRect panel = [self panelInWindow:window viewport:viewport];
    if (CGRectIsNull(panel)) {
        return ![self hasCommentInWindow:window] && state.imageAdjusted && state.hasClosedImageTransform ? state.closedImageTransform : native;
    }
    CGFloat top = MAX(CGRectGetMinY(viewport), CGRectGetMinY(window.bounds) + window.safeAreaInsets.top);
    CGRect available = [DYYYFullscreenGeometry unoccludedViewport:viewport top:top panel:panel gap:0];
    if (CGRectIsNull(available) || view.bounds.size.width <= 0 || view.bounds.size.height <= 0) return native;
    CGRect local = [view.superview convertRect:available fromView:window];
    return [DYYYFullscreenGeometry aspectFitTransformForBounds:view.bounds contentRect:[self contentRectForImageView:view state:state] center:view.center inRect:local];
}
+ (CGAffineTransform)transformForImageView:(UIView *)view proposed:(CGAffineTransform)transform {
    if (![NSThread isMainThread]) return transform;
    DYYYFullscreenPlayerState *state = [self state:view];
    if (state.applying) return transform;
    [[self images] addObject:view];
    // 保留毛玻璃模式的原有冻结行为，并恢复本协调器曾缩小的图片。
    if (DYYYGetBool(@"DYYYEnableCommentBlur")) {
        return state.imageAdjusted && state.hasClosedImageTransform ? state.closedImageTransform : view.transform;
    }
    state.nativeImageTransform = transform;
    state.hasImageTransform = YES;
    if (![self hasCommentInWindow:view.window]) {
        state.closedImageTransform = transform;
        state.hasClosedImageTransform = YES;
    }
    CGAffineTransform target = [self targetForImageView:view native:transform state:state];
    state.imageAdjusted = !CGAffineTransformEqualToTransform(target, transform);
    return target;
}
+ (void)layoutImageView:(UIView *)view {
    if (![NSThread isMainThread] || !view.window) return;
    DYYYFullscreenPlayerState *state = [self state:view];
    if (state.applying) return;
    [[self images] addObject:view];
    if (!state.hasImageTransform) {
        state.nativeImageTransform = view.transform;
        state.hasImageTransform = YES;
        if (![self hasCommentInWindow:view.window]) {
            state.closedImageTransform = view.transform;
            state.hasClosedImageTransform = YES;
        }
    }
    CGAffineTransform target = [self targetForImageView:view native:state.nativeImageTransform state:state];
    if (!CGAffineTransformEqualToTransform(view.transform, target)) {
        state.applying = YES;
        view.transform = target;
        state.applying = NO;
    }
    state.imageAdjusted = !CGAffineTransformEqualToTransform(target, state.nativeImageTransform);
}
+ (void)commentController:(UIViewController *)controller visible:(BOOL)visible {
    if (![NSThread isMainThread]) {
        __weak UIViewController *weakController = controller;
        dispatch_async(dispatch_get_main_queue(), ^{ if (weakController) [self commentController:weakController visible:visible]; });
        return;
    }
    UIView *view = controller.viewIfLoaded;
    CGRect rect = visible && view.window ? [view convertRect:view.bounds toView:view.window] : CGRectNull;
    NSString *signature = [NSString stringWithFormat:@"%p/%@/%d/%d/%d", view.window, NSStringFromCGRect(rect), visible,
                           DYYYGetBool(@"DYYYEnableFullScreen"), DYYYGetBool(@"DYYYEnableCommentBlur")];
    NSString *previous = objc_getAssociatedObject(controller, @selector(commentController:visible:));
    if ([signature isEqualToString:previous]) return;
    objc_setAssociatedObject(controller, @selector(commentController:visible:), signature, OBJC_ASSOCIATION_COPY_NONATOMIC);
    if (visible) {
        [[self comments] addObject:controller];
        if (view.window) [[self commentWindows] setObject:view.window forKey:controller];
    } else {
        UIWindow *window = [[self commentWindows] objectForKey:controller] ?: view.window;
        [[self comments] removeObject:controller];
        [[self commentWindows] removeObjectForKey:controller];
        BOOL remaining = NO;
        for (UIViewController *other in [self comments].allObjects) if (other.viewIfLoaded.window == window) { remaining = YES; break; }
        if (window && !remaining) [[self pendingComments] removeObjectForKey:window];
    }
    // 同一轮布局只安排一次；不在评论回调里递归触发布局。
    static BOOL scheduled = NO;
    if (scheduled) return;
    scheduled = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        scheduled = NO;
        for (UIView *player in [self players].allObjects) if (player.window) [player setNeedsLayout];
        for (UIView *image in [self images].allObjects) if (image.window) [image setNeedsLayout];
    });
}
// DYYYPlayerGeomProbe-BEGIN
// 只读几何采样：仅在主线程、直播层级、明确开关与配额内记录，不做任何几何或生命周期决策。
static NSUInteger gDYYYPlayerGeomSamples;
static NSUInteger gDYYYPlayerGeomAttempts;
static NSTimeInterval gDYYYPlayerGeomLastAccepted;
static NSString *gDYYYPlayerGeomLastEvent;
static CGRect gDYYYPlayerGeomLastFrame;
static CGRect gDYYYPlayerGeomLastBounds;

static NSString *DYYYPlayerGeomClassName(UIView *view) {
    if (!view) return @"-";
    NSString *name = NSStringFromClass(view.class);
    if (!name.length) return @"?";
    return name.length > 56 ? [name substringToIndex:56] : name;
}
static NSString *DYYYPlayerGeomRect(CGRect rect) {
    return [NSString stringWithFormat:@"%.0f,%.0f,%.0f,%.0f", rect.origin.x, rect.origin.y, rect.size.width, rect.size.height];
}
static BOOL DYYYPlayerGeomInLiveHierarchy(UIView *view) {
    static Class containerClass;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ containerClass = NSClassFromString(@"HTSLive4LayerContainerView"); });
    if (!containerClass) return NO;
    UIView *current = view;
    for (NSUInteger depth = 0; depth < 10 && current; depth++) {
        if ([current class] == containerClass) return YES;
        current = current.superview;
    }
    return NO;
}
static void DYYYPlayerGeomEmit(NSString *line) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("com.dyyy.live-geometry-probe", DISPATCH_QUEUE_SERIAL); });
    dispatch_async(queue, ^{
        @try {
            DYYYNSLog(@"[DYYYPlayerGeomProbe] %@", line);
        } @catch (__unused NSException *exception) {
        }
    });
}
+ (BOOL)dyyy_playerGeomGate {
    if (gDYYYPlayerGeomAttempts >= 128 || gDYYYPlayerGeomSamples >= 96) return NO;
    if (![NSThread isMainThread]) return NO;
    return DYYYGetBool(@"DYYYEnableFullScreen") && DYYYGetBool(@"DYYYUserAgreementAccepted");
}
+ (void)captureLivePlayerGeometryEvent:(NSString *)event view:(UIView *)view {
#if defined(DYYY_DISABLE_DIAGNOSTICS) && DYYY_DISABLE_DIAGNOSTICS
    return;
#else
    @try {
        if (!event || !view || !view.window) return;
        if (gDYYYPlayerGeomAttempts >= 128 || gDYYYPlayerGeomSamples >= 96) return;
        if (![NSThread isMainThread]) return;
        if (!DYYYPlayerGeomInLiveHierarchy(view)) return;
        if (![self dyyy_playerGeomGate]) return;
        CGRect frame = view.frame, bounds = view.bounds;
        NSTimeInterval now = CACurrentMediaTime();
        if (gDYYYPlayerGeomLastEvent == event && CGRectEqualToRect(frame, gDYYYPlayerGeomLastFrame) &&
            CGRectEqualToRect(bounds, gDYYYPlayerGeomLastBounds) && now - gDYYYPlayerGeomLastAccepted < 0.20) return;
        gDYYYPlayerGeomAttempts++;
        gDYYYPlayerGeomLastEvent = event;
        gDYYYPlayerGeomLastFrame = frame;
        gDYYYPlayerGeomLastBounds = bounds;
        gDYYYPlayerGeomLastAccepted = now;
        UIView *superview = view.superview, *grandSuperview = superview.superview;
        UIInterfaceOrientation orientation = UIInterfaceOrientationUnknown;
        if (@available(iOS 13.0, *)) orientation = view.window.windowScene.interfaceOrientation;
        NSString *line = [NSString stringWithFormat:
            @"v=%@ ev=%@ cls=%@ f=%@ b=%@ sup=%@ sf=%@ sup2=%@ sf2=%@ win=%.0fx%.0f ori=%ld",
            DYYY_VERSION, event, DYYYPlayerGeomClassName(view),
            DYYYPlayerGeomRect(frame), DYYYPlayerGeomRect(bounds),
            DYYYPlayerGeomClassName(superview), DYYYPlayerGeomRect(superview.frame),
            DYYYPlayerGeomClassName(grandSuperview), DYYYPlayerGeomRect(grandSuperview.frame),
            view.window.bounds.size.width, view.window.bounds.size.height, (long)orientation];
        if (line.length > 240) line = [line substringToIndex:240];
        gDYYYPlayerGeomSamples++;
        DYYYPlayerGeomEmit(line);
    } @catch (__unused NSException *exception) {
    }
#endif
}
+ (void)captureLiveContainerGeometry:(UIView *)container media:(UIView *)media phase:(NSString *)phase orientation:(NSInteger)orientation {
#if defined(DYYY_DISABLE_DIAGNOSTICS) && DYYY_DISABLE_DIAGNOSTICS
    return;
#else
    @try {
        if (!container || !container.window || !phase) return;
        if (gDYYYPlayerGeomAttempts >= 128 || gDYYYPlayerGeomSamples >= 96) return;
        if (![NSThread isMainThread]) return;
        if (!DYYYPlayerGeomInLiveHierarchy(container)) return;
        if (![self dyyy_playerGeomGate]) return;
        gDYYYPlayerGeomAttempts++;
        NSString *line = [NSString stringWithFormat:
            @"v=%@ ev=%@ ori=%ld cont=%@ cf=%@ cb=%@ media=%@ mf=%@ mb=%@ win=%.0fx%.0f",
            DYYY_VERSION, phase, (long)orientation, DYYYPlayerGeomClassName(container),
            DYYYPlayerGeomRect(container.frame), DYYYPlayerGeomRect(container.bounds),
            DYYYPlayerGeomClassName(media), DYYYPlayerGeomRect(media.frame), DYYYPlayerGeomRect(media.bounds),
            container.window.bounds.size.width, container.window.bounds.size.height];
        if (line.length > 240) line = [line substringToIndex:240];
        gDYYYPlayerGeomSamples++;
        DYYYPlayerGeomEmit(line);
    } @catch (__unused NSException *exception) {
    }
#endif
}
static NSUInteger gDYYYPlayerGeomProbeProposals;
+ (BOOL)isInLivePlayerHierarchy:(UIView *)view {
    return view ? DYYYPlayerGeomInLiveHierarchy(view) : NO;
}
+ (void)capturePlayerFrameProposal:(UIView *)view proposed:(CGRect)frame {
#if defined(DYYY_DISABLE_DIAGNOSTICS) && DYYY_DISABLE_DIAGNOSTICS
    return;
#else
    @try {
        if (gDYYYPlayerGeomProbeProposals >= 32 || ![NSThread isMainThread] || !view) return;
        static Class playerClass;
        static dispatch_once_t once;
        dispatch_once(&once, ^{ playerClass = NSClassFromString(@"TTPlayerView2"); });
        if (!playerClass || [view class] != playerClass) return;
        if (!view.window) return;
        if (!DYYYGetBool(@"DYYYEnableFullScreen")) return;
        if (!DYYYPlayerGeomInLiveHierarchy(view)) return;
        static CGRect lastFrame;
        static NSTimeInterval lastTime;
        NSTimeInterval now = CACurrentMediaTime();
        if (CGRectEqualToRect(frame, lastFrame) && now - lastTime < 0.10) return;
        lastFrame = frame;
        lastTime = now;
        gDYYYPlayerGeomProbeProposals++;
        UIInterfaceOrientation orientation = UIInterfaceOrientationUnknown;
        if (@available(iOS 13.0, *)) orientation = view.window.windowScene.interfaceOrientation;
        NSString *line = [NSString stringWithFormat:@"v=%@ ev=setFrame cls=%@ f=%@ win=%.0fx%.0f ori=%ld",
            DYYY_VERSION, DYYYPlayerGeomClassName(view), DYYYPlayerGeomRect(frame),
            view.window.bounds.size.width, view.window.bounds.size.height, (long)orientation];
        if (line.length > 240) line = [line substringToIndex:240];
        DYYYPlayerGeomEmit(line);
    } @catch (__unused NSException *exception) {
    }
#endif
}
+ (void)capturePlayerBoundsProposal:(UIView *)view proposed:(CGRect)bounds {
#if defined(DYYY_DISABLE_DIAGNOSTICS) && DYYY_DISABLE_DIAGNOSTICS
    return;
#else
    @try {
        if (gDYYYPlayerGeomProbeProposals >= 32 || ![NSThread isMainThread] || !view) return;
        static Class playerClass;
        static dispatch_once_t once;
        dispatch_once(&once, ^{ playerClass = NSClassFromString(@"TTPlayerView2"); });
        if (!playerClass || [view class] != playerClass) return;
        if (!view.window) return;
        if (!DYYYGetBool(@"DYYYEnableFullScreen") || !DYYYGetBool(@"DYYYUserAgreementAccepted")) return;
        if (!DYYYPlayerGeomInLiveHierarchy(view) || gDYYYPlayerGeomSamples >= 96) return;
        gDYYYPlayerGeomProbeProposals++;
        UIInterfaceOrientation orientation = UIInterfaceOrientationUnknown;
        if (@available(iOS 13.0, *)) orientation = view.window.windowScene.interfaceOrientation;
        NSString *line = [NSString stringWithFormat:@"v=%@ ev=setBounds cls=%@ b=%@ f=%@ win=%.0fx%.0f ori=%ld",
            DYYY_VERSION, DYYYPlayerGeomClassName(view), DYYYPlayerGeomRect(bounds), DYYYPlayerGeomRect(view.frame),
            view.window.bounds.size.width, view.window.bounds.size.height, (long)orientation];
        if (line.length > 240) line = [line substringToIndex:240];
        DYYYPlayerGeomEmit(line);
    } @catch (__unused NSException *exception) {
    }
#endif
}

+ (void)capturePlayerCenterProposal:(UIView *)view proposed:(CGPoint)center {
#if defined(DYYY_DISABLE_DIAGNOSTICS) && DYYY_DISABLE_DIAGNOSTICS
    return;
#else
    @try {
        if (gDYYYPlayerGeomProbeProposals >= 32 || ![NSThread isMainThread] || !view) return;
        static Class playerClass;
        static dispatch_once_t once;
        dispatch_once(&once, ^{ playerClass = NSClassFromString(@"TTPlayerView2"); });
        if (!playerClass || [view class] != playerClass) return;
        if (!view.window) return;
        if (!DYYYGetBool(@"DYYYEnableFullScreen") || !DYYYGetBool(@"DYYYUserAgreementAccepted")) return;
        if (!DYYYPlayerGeomInLiveHierarchy(view) || gDYYYPlayerGeomSamples >= 96) return;
        gDYYYPlayerGeomProbeProposals++;
        UIInterfaceOrientation orientation = UIInterfaceOrientationUnknown;
        if (@available(iOS 13.0, *)) orientation = view.window.windowScene.interfaceOrientation;
        NSString *line = [NSString stringWithFormat:@"v=%@ ev=setCenter cls=%@ c=%.1f,%.1f f=%@ win=%.0fx%.0f ori=%ld",
            DYYY_VERSION, DYYYPlayerGeomClassName(view), center.x, center.y, DYYYPlayerGeomRect(view.frame),
            view.window.bounds.size.width, view.window.bounds.size.height, (long)orientation];
        if (line.length > 240) line = [line substringToIndex:240];
        DYYYPlayerGeomEmit(line);
    } @catch (__unused NSException *exception) {
    }
#endif
}
+ (void)captureLiveControllerCapability:(UIViewController *)controller {
#if defined(DYYY_DISABLE_DIAGNOSTICS) && DYYY_DISABLE_DIAGNOSTICS
    return;
#else
    @try {
        if (!controller) return;
        if (gDYYYPlayerGeomSamples >= 96) return;
        if (![NSThread isMainThread]) return;
        if (!DYYYGetBool(@"DYYYEnableFullScreen") || !DYYYGetBool(@"DYYYUserAgreementAccepted")) return;
        static NSTimeInterval lastEmit;
        NSTimeInterval now = CACurrentMediaTime();
        if (now - lastEmit < 0.20) return;
        lastEmit = now;
        BOOL hasContentView = [controller respondsToSelector:@selector(contentView)];
        NSString *contentRect = @"-";
        if (hasContentView) {
            UIView *v = [(id)controller contentView];
            if ([v isKindOfClass:[UIView class]]) contentRect = DYYYPlayerGeomRect(v.frame);
        }
        UIView *root = controller.viewIfLoaded;
        NSString *line = [NSString stringWithFormat:
            @"v=%@ ev=live-cap cls=%@ contentView=%d cf=%@ root=%@ win=%.0fx%.0f",
            DYYY_VERSION, NSStringFromClass(controller.class), hasContentView ? 1 : 0, contentRect,
            root ? DYYYPlayerGeomRect(root.frame) : @"-",
            root.window.bounds.size.width, root.window.bounds.size.height];
        if (line.length > 240) line = [line substringToIndex:240];
        DYYYPlayerGeomEmit(line);
    } @catch (__unused NSException *exception) {
    }
#endif
}
// DYYYPlayerGeomProbe-END
@end
