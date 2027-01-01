#import "PXWindowMemory.h"
#import "PXWindowMemoryStore.h"
#import "PXWindowInputDiagnostics.h"
#import "PXWindowContinuity.h"
#import "PXWindowSourceLayout.h"
#import "PXWindowCanvasPolicy.h"
#import "PXWindowDiagnosticPolicy.h"
#import "PXWindowVisibilityPolicy.h"
#import "PXCloneRuntime.h"
#import "PXVisibleActivityPolicy.h"
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <stdlib.h>
#include <limits.h>

typedef NS_ENUM(unsigned, PXWMGeometryGate) {
    PXWMGateUnknown = 0, PXWMGateBinding, PXWMGateView, PXWMGateScene,
    PXWMGateTransient, PXWMGateReference, PXWMGateReady,
};

@class PXWMGesture;
@class PXWMEdgeTrace;
@class PXWMContext;
@interface PXWMEdgeTrace : NSObject
@property(nonatomic, weak) PXWMContext *context;
- (void)cancelSilently;
@end
__attribute__((objc_direct_members))
@interface PXWMContext : NSObject {
@public
    PXWMNativeLifecycle native;
    PXWMDiagnosticGate diagnosticGate;
    PXWMDiagnosticGate diagnosticIncidentGate;
    PXWMHostGate hostWatch;
    BOOL hostObservationBusy;
    BOOL userQuitConsumed; // Only an explicit native user-quit invocation may set this.
    PXWMSourceLayoutState sourceLayout;
}
@property(nonatomic, weak) id bridge;
@property(nonatomic, strong) dispatch_source_t exitSource;
@property(nonatomic, weak) UIView *canvas;
@property(nonatomic, weak) UIView *card;
@property(nonatomic, copy) NSString *bundle;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) BOOL interacting;
@property(nonatomic) BOOL savePending;
@property(nonatomic, strong) PXWMGesture *pendingGesture;
@property(nonatomic) PXWMRect initialTarget;
@property(nonatomic) PXWMRect initialNativeFrame;
@property(nonatomic) BOOL initialTargetAppliedAtBind;
/* A rebind of a parked card is not a request to expand it. */
@property(nonatomic) BOOL deferredDockFrame;
@property(nonatomic, copy) NSString *probeSignature;
@property(nonatomic, strong) dispatch_source_t diagnosticProbeTimer;
@property(nonatomic, strong) PXWMEdgeTrace *edgeExpansionTrace;
@property(nonatomic, strong) id visibilityHandle;
@property(nonatomic, weak) id visibilityScene;
@property(nonatomic) BOOL visibilityOwned;
@property(nonatomic) BOOL visibilityParkPending;
@property(nonatomic) BOOL visibilityParkSettled;
@property(nonatomic) BOOL visibilityRestorePending;
@property(nonatomic) BOOL visibilityCancelled;
@property(nonatomic) BOOL visibilityAwaitingOpen;
@property(nonatomic) BOOL visibilityReleasing;
@property(nonatomic) NSUInteger visibilityGateMask;
@property(nonatomic) NSUInteger visibilityGateCount;
@property(nonatomic) NSUInteger visibilityManagerFailure;
@property(nonatomic) NSUInteger visibilityParkCheckGeneration;
@property(nonatomic) NSUInteger visibilityEpoch;
@property(nonatomic) NSUInteger visibilityGeneration;
@property(nonatomic) BOOL diagnosticProbeEligible;
@property(nonatomic) NSUInteger diagnosticProbeNext;
@property(nonatomic) CFTimeInterval diagnosticProbeTime;
@property(nonatomic) unsigned diagnosticProbeFlags;
@property(nonatomic) BOOL diagnosticProbeKnown;
@property(nonatomic) unsigned diagnosticProbeSuppressed;
@property(nonatomic) BOOL sourceSizeSeen;
@property(nonatomic) NSUInteger sourceLayoutGeneration;
@property(nonatomic) uint64_t sourceLayoutSerial;
@property(nonatomic) uint64_t sourceLayoutEpoch;
@property(nonatomic, weak) id sourceLayoutBridge;
@property(nonatomic, weak) UIView *sourceLayoutCard;
@property(nonatomic, weak) UIView *sourceLayoutCanvas;
@property(nonatomic, weak) UIView *sourceLayoutCarrier;
@property(nonatomic, weak) UIWindow *sourceLayoutWindow;
@property(nonatomic) BOOL returnArmed;
@property(nonatomic) BOOL returnAway;
@property(nonatomic) BOOL returnLate;
@property(nonatomic) uint64_t returnGeneration;
@property(nonatomic) uint64_t returnEpoch;
@property(nonatomic) uint64_t returnSerial;
@property(nonatomic) uint64_t returnVersion;
@property(nonatomic) double measuredSourceW;
@property(nonatomic) double measuredSourceH;
@property(nonatomic) PXWMGeometry returnGeometry;
@property(nonatomic, weak) UIView * returnCard;
@property(nonatomic, weak) UIView * returnCarrier;
@property(nonatomic, weak) UIView * returnCanvas;
@property(nonatomic, weak) UIView * returnParent;
@property(nonatomic, weak) UIWindow * returnWindow;
@property(nonatomic, weak) id returnBridge;
@property(nonatomic) BOOL continuityActive;
@property(nonatomic) BOOL continuityMove;
@property(nonatomic) BOOL continuitySyncing;
@property(nonatomic) BOOL continuityScheduled;
@property(nonatomic) NSUInteger continuityScheduleGeneration;
@property(nonatomic, copy) NSString *continuitySyncKey;
@property(nonatomic) NSUInteger continuitySyncAttempts;
@property(nonatomic) NSUInteger continuityBudgetGeneration;
@property(nonatomic) NSUInteger continuityBudgetAttempts;
@property(nonatomic) NSUInteger continuityFrameReports;
@property(nonatomic) NSUInteger continuityGeneration;
@property(nonatomic) uint64_t continuityEpoch;
@property(nonatomic) unsigned continuityKey;
@property(nonatomic) PXWMGeometry continuityGeometry;
@property(nonatomic) BOOL keyboardRestorePending;
@property(nonatomic) NSUInteger keyboardRestoreGeneration;
@property(nonatomic) uint64_t keyboardRestoreSerial;
@property(nonatomic) uint64_t keyboardRestoreEpoch;
@property(nonatomic) CFTimeInterval keyboardRestoreDeadline;
@property(nonatomic) BOOL initialTargetActive;
@property(nonatomic) unsigned initialTargetKey;
@property(nonatomic) uint64_t initialTargetEpoch;
@property(nonatomic) CFTimeInterval initialTargetDeadline;
@property(nonatomic) BOOL initialContentRefreshed;
@property(nonatomic) BOOL initialFrameSubstituted;
@property(nonatomic) BOOL initialPreparationWaitLogged;
@property(nonatomic) BOOL restoring;
@property(nonatomic) BOOL resolved;
@property(nonatomic) BOOL keyKnown;
@property(nonatomic) unsigned key;
@property(nonatomic) unsigned geometryGate;
@property(nonatomic) NSUInteger restoreRetryAttempts;
@property(nonatomic) BOOL restoreRetryScheduled;
@property(nonatomic) unsigned restoreRetryLoggedGate;
@property(nonatomic) CFTimeInterval openedAt;
@end
@implementation PXWMContext
- (void)dealloc {
    if (_diagnosticProbeTimer) dispatch_source_cancel(_diagnosticProbeTimer);
    [_edgeExpansionTrace cancelSilently];
}
@end

@interface PXWMGesture : NSObject
@property(nonatomic, weak) PXWMContext *context;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) NSUInteger samples;
@property(nonatomic) uint64_t epoch;
@property(nonatomic) unsigned orientation;
@property(nonatomic) BOOL orientationKnown;
@property(nonatomic) BOOL resizing;
@property(nonatomic) BOOL startingSizeKnown;
@property(nonatomic) PXWMRect startingFrame;
@end
@implementation PXWMGesture
@end

@interface PXWMExpansion : NSObject
@property(nonatomic, weak) PXWMContext *context;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) uint64_t epoch;
@property(nonatomic) BOOL keyboardWasVisible;
@property(nonatomic) BOOL visibilityOnly;
@property(nonatomic) BOOL applied;
@end
@implementation PXWMExpansion
@end

@interface PXWMEdgeTrace ()
@property(nonatomic, strong) CADisplayLink *displayLink;
@property(nonatomic) unsigned phase;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) uint64_t openSerial;
@property(nonatomic) uint64_t traceID;
@property(nonatomic) uint64_t hostEpoch;
@property(nonatomic) NSUInteger proxyChecks;
@property(nonatomic) unsigned lastProxyFlags;
@property(nonatomic) CFTimeInterval started;
@property(nonatomic) CFTimeInterval lastTick;
@property(nonatomic) NSUInteger sampleCount;
@property(nonatomic) NSUInteger measuredSamples;
@property(nonatomic) NSUInteger cardPresentationSamples;
@property(nonatomic) NSUInteger cardPresentationMismatchSamples;
@property(nonatomic) NSUInteger modelContentMismatchSamples;
@property(nonatomic) NSUInteger presentedContentMismatchSamples;
@property(nonatomic) NSUInteger clippedSamples;
@property(nonatomic) NSUInteger canvasMismatchSamples;
@property(nonatomic) NSUInteger unmeasuredSamples;
@property(nonatomic) NSUInteger geometryProbeSamples;
@property(nonatomic) NSUInteger geometryUnavailableSamples;
@property(nonatomic) NSUInteger targetSamples;
@property(nonatomic) NSUInteger targetMismatchSamples;
@property(nonatomic) NSUInteger settledSamples;
@property(nonatomic) NSUInteger mismatchSamples;
@property(nonatomic) NSUInteger consecutiveMismatchSamples;
@property(nonatomic) NSUInteger clippingSamples;
@property(nonatomic) NSUInteger persistentMismatchSamples;
@property(nonatomic) NSUInteger hostedSurfaceKnownSamples;
@property(nonatomic) NSUInteger hostedSurfaceTrueSamples;
@property(nonatomic) NSUInteger sceneForegroundKnownSamples;
@property(nonatomic) NSUInteger sceneForegroundTrueSamples;
@property(nonatomic) NSUInteger hostAttachedSamples;
@property(nonatomic) NSUInteger hostVisibleSamples;
@property(nonatomic) NSUInteger hostWindowMismatchSamples;
@property(nonatomic) NSUInteger canvasLayerPresentationSamples;
@property(nonatomic) NSUInteger hostLayerPresentationSamples;
@property(nonatomic) BOOL lastHostedSurfaceKnown;
@property(nonatomic) BOOL lastHostedSurface;
@property(nonatomic) BOOL lastSceneForegroundKnown;
@property(nonatomic) BOOL lastSceneForeground;
@property(nonatomic) BOOL lastHostAttached;
@property(nonatomic) BOOL lastHostVisible;
@property(nonatomic) BOOL lastHostWindowSame;
@property(nonatomic) BOOL lastCanvasLayerPresentation;
@property(nonatomic) BOOL lastHostLayerPresentation;
@property(nonatomic) BOOL lastWindowKey;
@property(nonatomic) BOOL lastWindowKeyKnown;
@property(nonatomic) CGRect lastModelCard;
@property(nonatomic) CGRect lastShownCard;
@property(nonatomic) CGRect targetCard;
@property(nonatomic) CGRect lastCardBounds;
@property(nonatomic) CGSize lastWindowBounds;
@property(nonatomic) CGSize lastScreenBounds;
@property(nonatomic) CGAffineTransform lastCardTransform;
@property(nonatomic) PXWMRect lastModelContent;
@property(nonatomic) PXWMRect lastModelExpected;
@property(nonatomic) PXWMRect lastPresentedContent;
@property(nonatomic) PXWMRect lastPresentedExpected;
@property(nonatomic) CGSize lastCanvas;
@property(nonatomic) CGSize lastHost;
@property(nonatomic) CGSize lastSource;
@property(nonatomic) double maxFrameGapMs;
@property(nonatomic) double maxCardPositionDelta;
@property(nonatomic) double maxCardSizeDelta;
@property(nonatomic) double maxModelContentPositionDelta;
@property(nonatomic) double maxModelContentSizeDelta;
@property(nonatomic) double maxPresentedContentPositionDelta;
@property(nonatomic) double maxPresentedContentSizeDelta;
@property(nonatomic) double maxTargetPositionDelta;
@property(nonatomic) double maxTargetSizeDelta;
@property(nonatomic) BOOL targetKnown;
@property(nonatomic) BOOL targetApplied;
@property(nonatomic) BOOL nativeReturned;
@property(nonatomic) BOOL persistentFault;
@property(nonatomic) BOOL activeCounted;
- (void)sample:(CADisplayLink *)displayLink;
- (void)stopWithReason:(unsigned)reason;
- (void)setTargetFrame:(CGRect)frame applied:(BOOL)applied;
@end

static NSArray<PXWMExpansion *> *PXWMExpansionScope;
static void (*PXWMOriginalRestoreDockTapped)(id, SEL, id);
static void (*PXWMOriginalExternalOpen)(id, SEL, id, id);
static void (*PXWMOriginalDockTapped)(id, SEL, id);
static void (*PXWMOriginalBottomDoubleTapped)(id, SEL);
static void (*PXWMOriginalBottomHeld)(id, SEL, id);
static BOOL (*PXWMOriginalConfiguredAction)(id, SEL, id);
static BOOL (*PXWMOriginalConfiguredActionSearch)(id, SEL, id, BOOL);

static const void *PXWMContextKey = &PXWMContextKey;
static const void *PXWMOpenTicketKey = &PXWMOpenTicketKey;
static const void *PXWMGestureKey = &PXWMGestureKey;
static uint64_t PXWMNextSerial;
static uint64_t PXWMNextEdgeTraceID;
static NSUInteger PXWMActiveEdgeTraceCount;
static void PXWMRefreshDockControlLevel(void);
static NSHashTable<PXWMContext *> *PXWMContexts;
static Class PXWMCardClass;
static BOOL PXWMForegroundNotifying;
static BOOL PXWMLoadNotifying;
static void (*PXWMOriginalOpen)(id, SEL, id, id, id, void (^)(BOOL));
static void (*PXWMOriginalClose)(id, SEL);
static void (*PXWMOriginalLayout)(id, SEL);
static void (*PXWMOriginalMove)(id, SEL, id);
static void (*PXWMOriginalResize)(id, SEL, id);
static void (*PXWMOriginalControllerLayout)(id, SEL);
static void (*PXWMOriginalCardSetFrame)(id, SEL, CGRect);
static id (*PXWMOriginalCardInit)(id, SEL, CGRect);
static void (*PXWMOriginalSetSourceSize)(id, SEL, CGSize);
static void PXWMScheduleRestore(PXWMContext *context);
static void PXWMQueueContentSync(PXWMContext *context);
static void PXWMQueueSourceLayout(PXWMContext *context);
static void PXWMTryRestore(PXWMContext *context);
static void PXWMProbeContentGeometry(PXWMContext *context, unsigned stage);
static void PXWMScheduleExpansionProbe(PXWMContext *context, unsigned phase);
static void PXWMStopExpansionProbe(PXWMContext *context, unsigned reason);
static void PXWMScheduleInitialSettle(PXWMContext *context);
static BOOL PXWMIsParked(PXWMContext *context, BOOL allowKeyboard);
static void PXWMVisibilityAfterPark(PXWMContext *context);
static BOOL PXWMPrepareInitialLayoutWithNativeFrame(PXWMContext *context,
                                                   const PXWMRect *nativeFrameOverride,
                                                   BOOL allowingVisibleTicket);

static id PXWMObject(id target, NSString *name) {
    SEL selector = NSSelectorFromString(name);
    return PXCloneInstanceMethodMatches(target, selector, @encode(id), @[]) ? PXCloneSendId(target, selector) : nil;
}
static BOOL PXWMBool(id target, NSString *name) {
    SEL selector = NSSelectorFromString(name);
    return PXCloneInstanceMethodMatches(target, selector, @encode(BOOL), @[]) && PXCloneSendBool(target, selector);
}
static unsigned long long PXWMAppHash(NSString *bundle) {
    return PXWMIdentifierHash(bundle.UTF8String);
}
static void PXWMHostObserve(PXWMContext *context, unsigned boundary);
static void PXWMLog(PXWMContext *context, NSString *event, NSDictionary *details) {
    PXWindowMemoryStore *store = PXWindowMemoryStore.shared;
    NSDictionary *snapshot = store.snapshot;
    if (![snapshot[@"diagnostics"] boolValue]) return;
    NSMutableDictionary *state = [details mutableCopy] ?: [NSMutableDictionary dictionary];
    if (context) {
        state[@"appHash"] = @(PXWMAppHash(context.bundle));
        state[@"generation"] = @(context.generation);
        state[@"openSerial"] = @(context->native.serial);
        state[@"orientation"] = @(context.key);
        state[@"epoch"] = state[@"epoch"] ?: snapshot[@"epoch"] ?: @0;
        state[@"revision"] = state[@"revision"] ?: snapshot[@"revision"] ?: @0;
        CFTimeInterval now = CACurrentMediaTime();
        state[@"monotonicMs"] = @((uint64_t)(now*1000));
        if (context.openedAt > 0)
            state[@"elapsedMs"] = @((unsigned long long)(1000 * (now - context.openedAt)));
    }
    [store diagnostic:event details:state];
    // Reuse existing milestones, not new hooks. No observation from frame ticks.
    if (!context || !NSThread.isMainThread || context->hostObservationBusy) return;
    unsigned boundary=0;
    if ([event isEqual:@"gesture_begin"]) boundary=PXWHBegin;
    else if ([event isEqual:@"gesture_end_geometry"] || [event isEqual:@"gesture_cancel_no_save"] ||
             [event isEqual:@"save_skipped_non_normal_or_reset"]) boundary=PXWHEnd;
    else if ([event isEqual:@"native_park_no_size_save"]) boundary=PXWHPark;
    else if ([event isEqual:@"expansion_native_returned"]) boundary=PXWHExpand;
    else if ([event isEqual:@"content_geometry_probe"] || [event isEqual:@"scene_visibility_gate"]) boundary=PXWHLayout;
    if (boundary) PXWMHostObserve(context,boundary);
}
static PXWMRect PXWMFromRect(CGRect rect) {
    return (PXWMRect){rect.origin.x, rect.origin.y, rect.size.width, rect.size.height};
}
static CGRect PXWMToRect(PXWMRect rect) {
    return CGRectMake(rect.x, rect.y, rect.width, rect.height);
}
static UIView *PXWMFindCard(UIView *canvas) {
    for (UIView *view = canvas; view; view = view.superview)
        if (PXWMCardClass && [view isKindOfClass:PXWMCardClass]) return view;
    return nil;
}

/* Normal frames are never assigned in native parked/animation coordinates.
 * Do not require visibility or enabled input for an ordinary, unscaled first
 * frame: the vendor intentionally reveals that host only after binding. */
static BOOL PXWMCardInNormalSpace(UIView *card) {
    UIWindow *window = card.window;
    UIScreen *screen = UIScreen.mainScreen;
    if (!card || !card.superview || !window || window.screen != screen) return NO;
    CGSize ws = window.bounds.size, ss = screen.bounds.size;
    return PXWMNormalFrameSpace(YES, CGAffineTransformIsIdentity(card.transform),
                                ws.width, ws.height, ss.width, ss.height);
}

/* Host-side observations, not proof that remote input or a corner handle was
 * rendered. Only emitted at an ownership transition with diagnostics enabled. */
static void PXWMDockSpaceNote(PXWMContext *c, NSString *event, unsigned stage) {
    @try {
        if (![PXWindowMemoryStore.shared.snapshot[@"diagnostics"] boolValue]) return;
        UIView *card=c.card, *canvas=c.canvas; if (!card || !canvas) return;
        CALayer *layer=card.layer, *present=layer.presentationLayer;
        PXWMLog(c,event,@{@"stage":@(stage), @"cardScaleX":@(card.transform.a),
            @"cardScaleY":@(card.transform.d), @"cardBoundsW":@(card.bounds.size.width),
            @"windowPresent":@(card.window!=nil), @"canvasInteractive":@(canvas.userInteractionEnabled),
            @"cardRadius":@(layer.cornerRadius), @"shownCardRadius":@(present ? present.cornerRadius : -1),
            @"cardCorners":@(layer.maskedCorners), @"cardClips":@(layer.masksToBounds),
            @"canvasRadius":@(canvas.layer.cornerRadius), @"canvasClips":@(canvas.clipsToBounds)});
    } @catch (__unused NSException *e) { /* Optional evidence cannot control the handoff. */ }
}
static void PXWMDeferDockFrame(PXWMContext *context, unsigned stage) {
    BOOL first = !context.deferredDockFrame;
    context.returnArmed=NO; context.returnAway=NO; context.returnLate=NO;
    context.deferredDockFrame = YES;
    context.initialTargetActive = NO;
    context.initialTargetAppliedAtBind = NO;
    context.continuityActive = NO;
    context.continuityMove = NO;
    context.resolved = NO;
    if (first) PXWMDockSpaceNote(context,@"restore_frame_deferred_to_native",stage);
}

static BOOL PXWMOpeningTicketOwnsCanvas(PXWMContext *context, UIView *canvas) {
    return context && canvas && context.bridge && context.canvas == canvas &&
           context->native.entering && context->native.initialCleanupSeen &&
           !context->native.cancelled &&
           objc_getAssociatedObject(context.bridge, PXWMOpenTicketKey) == context &&
           context.bundle.length > 0;
}

/* A newly bound context still owns the first native frame until either the
 * initial target is prepared or a user/native lifecycle transition advances
 * its generation. This covers the handoff where native open has returned but
 * the first PXHostCard frame is written just afterwards. It is deliberately
 * limited to generation zero and never applies to an ordinary resize/layout. */
static BOOL PXWMInitialFrameMayPrepare(PXWMContext *context) {
    return context && !context.deferredDockFrame && PXWMInitialHandoffEligible((uint64_t)context->native.serial,
        context->native.initialCleanupSeen, context->native.cancelled,
        (uint64_t)context.generation, context.resolved, context.interacting,
        context.savePending, context->native.entering, context->native.bound);
}

/* The bridge republishes canvas/bundle for the incoming scene at some point
 * AFTER the native open returns (measured: still mismatched a few ms after a
 * successful exact-match bind). The window's own view tree stays authoritative:
 * the card about to be framed is the card captured when the binding was
 * confirmed, or an ancestor of the canvas this opening ticket received. Both
 * are limited to the unresolved generation-zero window of one open; an ordinary
 * resize/layout never satisfies them. */
static BOOL PXWMInitialHandoffOwnsCard(PXWMContext *context, UIView *card) {
    if (!PXWMInitialFrameMayPrepare(context) || !card) return NO;
    if (context.card == card) return YES;
    return context.canvas != nil && PXWMFindCard(context.canvas) == card;
}

/* Diagnostics must stay content-free: only nil/same/different, never a name. */
enum { PXWMLinkNil = 0, PXWMLinkSame = 1, PXWMLinkDifferent = 2 };
static unsigned PXWMLinkState(id observed, id expected) {
    if (!observed) return PXWMLinkNil;
    return observed == expected ? PXWMLinkSame : PXWMLinkDifferent;
}
static unsigned PXWMIdentityState(id observed, id expected) {
    if (!observed) return PXWMLinkNil;
    return [observed isEqual:expected] ? PXWMLinkSame : PXWMLinkDifferent;
}

/* The card being created right now is the earliest owner of the default frame.
 * Only claim it for the one unresolved opening ticket; several pending opens
 * must never be disambiguated by a guess. */
static PXWMContext *PXWMPendingInitialCardContext(void) {
    if (!NSThread.isMainThread || !PXWMContexts) return nil;
    PXWMContext *found = nil;
    for (PXWMContext *candidate in PXWMContexts.allObjects) {
        if (!PXWMInitialFrameMayPrepare(candidate) || candidate.card) continue;
        if (found) return nil; // Ambiguous: leave the original frame untouched.
        found = candidate;
    }
    return found;
}

/* Use a remembered frame at card creation only when it was recorded for the
 * screen we are on now; a different reference size is reconciled later. */
static BOOL PXWMInitialCardSavedFrame(PXWMContext *context, PXWMRect *target, unsigned *outKey) {
    if (!context || !target) return NO;
    PXWindowMemoryStore *store = PXWindowMemoryStore.shared;
    if (!store.isLoaded) return NO;
    NSDictionary *snapshot = store.snapshot;
    if (![snapshot[@"enabled"] boolValue]) return NO;
    CGSize screen = UIScreen.mainScreen.bounds.size;
    for (unsigned key = 0; key < 4; key++) {
        PXWMGeometry saved;
        if (!PXWindowMemoryGeometry(snapshot, context.bundle, key, &saved)) continue;
        if (!PXWMInitialCardFrameUsable(YES, true, saved.reference.width, saved.reference.height,
                                        screen.width, screen.height)) continue;
        if (!PXWMValidRect(saved.frame)) continue;
        *target = saved.frame;
        if (outKey) *outKey = key;
        return YES;
    }
    return NO;
}

/* During the synchronous native open, the bridge can still expose the previous
 * canvas/bundle for a short handoff window. The ticket already owns the
 * incoming canvas and the previous scene cleanup has completed, so this is a
 * narrower fact than a normal bound-context match. Never use it after the
 * ticket has left the entering state. */
static BOOL PXWMTicketMayUseIncomingAssociation(PXWMContext *context, BOOL preparingInitialLayout) {
    return preparingInitialLayout && PXWMOpeningTicketOwnsCanvas(context, context.canvas);
}

static BOOL PXWMBindingIsActive(PXWMContext *context) {
    id bridge = context.bridge;
    return context && bridge && objc_getAssociatedObject(bridge, PXWMContextKey) == context &&
           !objc_getAssociatedObject(bridge, PXWMOpenTicketKey) &&
           PXWMNativeBindingActive(&context->native, context->native.serial);
}

/* Read-only host evidence shared with short transition sampling. Only report a
 * BOOL as known after both the ABI check AND the call succeed. */
static unsigned PXWMHostBoolean(id object, NSString *name, unsigned known, unsigned yes) {
    @try {
        SEL selector=NSSelectorFromString(name);
        if (!PXCloneInstanceMethodMatches(object,selector,@encode(BOOL),@[])) return 0;
        BOOL value=((BOOL (*)(id,SEL))objc_msgSend)(object,selector);
        return known | (value ? yes : 0);
    } @catch (__unused NSException *exception) { return PXWHError; }
}
static id PXWMHostObject(id object, NSString *name, unsigned *flags) {
    @try {
        SEL selector=NSSelectorFromString(name);
        if (!PXCloneInstanceMethodMatches(object,selector,@encode(id),@[])) {
            if (object) *flags|=PXWHError;
            return nil;
        }
        return ((id (*)(id,SEL))objc_msgSend)(object,selector);
    } @catch (__unused NSException *exception) { *flags|=PXWHError; return nil; }
}
static unsigned PXWMHostFlags(PXWMContext *context, UIView *canvas, UIView *card, UIView *host) {
    unsigned flags=0;
    @try {
        id bridge=context.bridge;
        if (context.interacting || context.savePending) flags|=PXWHInteracting;
        if (context.visibilityParkPending || context.visibilityRestorePending || context.deferredDockFrame ||
            context.visibilityAwaitingOpen || context->native.entering || PXWMBool(bridge,@"fullscreenHandoff")) flags|=PXWHParking;
        if (card) flags|=PXWHCard;
        UIWindow *window=canvas.window;
        if (window) flags|=PXWHCanvasWindow;
        if (window && card.window==window) flags|=PXWHCardWindow;
        if (!canvas || PXWMHostObject(bridge,@"canvas",&flags)!=canvas ||
            ![PXWMHostObject(bridge,@"bundleID",&flags) isEqual:context.bundle]) return flags;
        flags|=PXWHOwner;
        flags|=PXWMHostBoolean(bridge,@"hasHostedSurface",PXWHSurfaceKnown,PXWHSurface);
        id scene=PXWMHostObject(bridge,@"scene",&flags);
        if (scene) flags|=PXWHScene;
        id settings=PXWMHostObject(scene,@"settings",&flags);
        flags|=PXWMHostBoolean(settings,@"isForeground",PXWHForegroundKnown,PXWHForeground);
        if (canvas.layer.presentationLayer) flags|=PXWHCanvasLayer;
        if (![host isKindOfClass:UIView.class]) return flags | (host ? PXWHError : 0);
        flags|=PXWHHost;
        if (host.layer.presentationLayer) flags|=PXWHHostLayer;
        if (host.window) flags|=PXWHHostWindow;
        if (window && host.window==window) flags|=PXWHSameWindow;
        if (host!=canvas && [host isDescendantOfView:canvas]) flags|=PXWHInCanvas;
        if (PXWMValidRect(PXWMFromRect(host.bounds)) && PXWMValidRect(PXWMFromRect(canvas.bounds))) flags|=PXWHBounds;
        if ((flags&PXWHHostPath)!=PXWHHostPath) return flags;
        UIView *view=host;
        for (unsigned i=0;view && i<64;i++,view=view.superview) {
            if (view.hidden || !(view.alpha>0.1)) break;
            if (view==window) { flags|=PXWHVisible; break; }
        }
        if (flags&PXWHBounds) {
            CGRect inWindow=[host convertRect:host.bounds toView:window];
            if (PXWMValidRect(PXWMFromRect(inWindow)) && PXWMValidRect(PXWMFromRect(window.bounds))) {
                flags|=PXWHIntersectionKnown;
                if (CGRectIntersectsRect(inWindow,window.bounds)) flags|=PXWHIntersects;
            }
        }
    } @catch (__unused NSException *exception) { flags|=PXWHError; }
    return flags;
}

static void PXWMHostObserve(PXWMContext *context, unsigned boundary) {
    if (!NSThread.isMainThread || !context || context->hostObservationBusy || !PXWMBindingIsActive(context)) return;
    uint64_t epoch=PXWindowMemoryStore.shared.hostDiagnosticEpoch;
    if (!epoch) return;
    double now=CACurrentMediaTime();
    if (boundary==PXWHLayout && context->hostWatch.epoch==epoch &&
        now-context->hostWatch.lastCheck<0.25) return;
    uint64_t serial=context->native.serial;
    NSUInteger generation=context.generation;
    UIView *canvas=context.canvas;
    context->hostObservationBusy=YES;
    @try {
        unsigned error=0;
        id host=PXWMHostObject(context.bridge,@"hostView",&error);
        UIView *card=PXWMFindCard(canvas) ?: context.card;
        unsigned flags=PXWMHostFlags(context,canvas,card,host)|error;
        if (!PXWMBindingIsActive(context) || generation!=context.generation ||
            serial!=context->native.serial || context.canvas!=canvas ||
            epoch!=PXWindowMemoryStore.shared.hostDiagnosticEpoch) return;
        PXWMHostRecord r=PXWMHostStep(&context->hostWatch,epoch,serial,generation,now,flags,boundary);
        if (!r.reason) return;
        PXWMLog(context,@"window_host_checkpoint",@{
            @"hostSchema":@1,@"hostEpoch":@(epoch),@"hostReason":@(r.reason),@"hostFlags":@(flags),
            @"hostPreviousKnown":@(r.previousKnown),@"hostPreviousFlags":@(r.previous),
            @"hostPreviousGeneration":@(r.previousGeneration),@"hostChecks":@(r.checks),
            @"hostGapMs":@(r.maxGap*1000),@"hostDropped":@(r.dropped),
            @"hostLossMask":@(r.lossMask),@"hostLost":@(r.lost),
            @"hostLossConfirmed":@(r.confirmed),@"diagIncident":@(r.newlyConfirmed),
            @"remoteRenderReceiptKnown":@NO,@"displayedPixelsObserved":@NO,@"proxyOnlyNotRenderProof":@YES});
    } @catch (__unused NSException *exception) { /* Never interrupt a native action. */ }
    @finally { context->hostObservationBusy=NO; }
}

/* One low-frequency clock only while bindings exist. A tick retains no window
 * across callbacks; all identities are acquired anew from the weak registry. */
static dispatch_source_t PXWMHostClock;
static NSUInteger PXWMHostCursor;
static uint64_t PXWMHostClockEpoch;
static void PXWMRefreshHostClock(void) {
    if (!NSThread.isMainThread) return;
    uint64_t epoch=PXWindowMemoryStore.shared.hostDiagnosticEpoch;
    BOOL hasBinding=NO;
    if (epoch) for (PXWMContext *c in PXWMContexts.allObjects) {
        if (PXWMBindingIsActive(c)) { hasBinding=YES; break; }
    }
    if (PXWMHostClock && (!hasBinding || epoch!=PXWMHostClockEpoch)) {
        dispatch_source_cancel(PXWMHostClock);
        PXWMHostClock=nil; PXWMHostCursor=0;
    }
    if (!hasBinding || PXWMHostClock) return;
    dispatch_source_t timer=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,dispatch_get_main_queue());
    if (!timer) return;
    PXWMHostClock=timer; PXWMHostClockEpoch=epoch;
    __weak dispatch_source_t weakTimer=timer;
    dispatch_source_set_event_handler(timer,^{
        dispatch_source_t live=weakTimer;
        if (!live || PXWMHostClock!=live) return;
        if (epoch!=PXWindowMemoryStore.shared.hostDiagnosticEpoch) { PXWMRefreshHostClock(); return; }
        NSArray<PXWMContext *> *contexts=PXWMContexts.allObjects;
        NSUInteger count=contexts.count, checked=0;
        for (NSUInteger n=0;n<count && checked<PXWMHostContextLimit;n++) {
            PXWMContext *current=contexts[(PXWMHostCursor++)%count];
            if (!PXWMBindingIsActive(current)) continue;
            if (PXWMHostClock!=live || epoch!=PXWindowMemoryStore.shared.hostDiagnosticEpoch) return;
            PXWMHostObserve(current,0); ++checked;
        }
        if (!checked && PXWMHostClock==live) PXWMRefreshHostClock();
    });
    int64_t interval=PXWHPeriodSeconds*NSEC_PER_SEC;
    dispatch_source_set_timer(timer,dispatch_time(DISPATCH_TIME_NOW,interval),interval,500*NSEC_PER_MSEC);
    dispatch_activate(timer);
}

/* SpringBoard already displays the app's real scene in the PXHostCard. The
 * registry is a presentation observation, NOT evidence an open will succeed.
 * Register only a verified, foreground scene whose live card is physically
 * reduced and visible; never create an app scene or replay its open request. */
/* The workspace getter is declared as SBSceneManager on supported SpringBoard
 * SDKs. The main-display manager is a subclass, but it is not guaranteed to
 * be the concrete runtime instance; several 15.x builds return the base class.
 * Gate actual selector ABIs at the use sites instead of requiring one subclass. */
static id PXWMVisibilityManager(NSUInteger *failure) {
    if (failure) *failure = 0;
    Class workspaceClass = NSClassFromString(@"SBMainWorkspace");
    if (!workspaceClass) { if (failure) *failure = 1; return nil; }
    SEL managerSelector = NSSelectorFromString(@"sceneManager");
    id manager = nil;
    BOOL accessorFound = NO, workspaceFound = NO, getterFound = NO, wrongClass = NO;
    // sharedInstanceIfExists can legally return a workspace whose inherited
    // FBSceneManager ivar is still nil. Continue to sharedInstance in that
    // case; stop only when an ABI-checked, acceptable manager is non-nil.
    for (NSString *name in @[@"sharedInstanceIfExists", @"sharedInstance"]) {
        SEL selector = NSSelectorFromString(name);
        if (!PXCloneClassMethodMatches(workspaceClass, selector, @encode(id), @[], NULL)) continue;
        accessorFound = YES;
        id workspace = nil;
        @try { workspace = PXCloneSendId((id)workspaceClass, selector); }
        @catch (__unused NSException *exception) { workspace = nil; }
        if (!workspace) continue;
        workspaceFound = YES;
        if (!PXCloneInstanceMethodMatches(workspace, managerSelector, @encode(id), @[])) continue;
        getterFound = YES;
        id candidate = nil;
        @try { candidate = PXCloneSendId(workspace, managerSelector); }
        @catch (__unused NSException *exception) { candidate = nil; }
        if (!candidate) continue;
        Class base = NSClassFromString(@"SBSceneManager");
        Class expected = NSClassFromString(@"SBMainDisplaySceneManager");
        if (!base && !expected) { if (failure) *failure = 6; return nil; }
        BOOL compatible = PXWMVisibilityManagerClassAllowed(
            base != Nil, expected != Nil,
            base && [candidate isKindOfClass:base], expected && [candidate isKindOfClass:expected]);
        if (compatible) { manager = candidate; break; }
        wrongClass = YES;
    }
    if (manager) return manager;
    if (failure) *failure = wrongClass ? 7 : !accessorFound ? 2 : !workspaceFound ? 3 :
                             !getterFound ? 4 : 5;
    return nil;
}

static id PXWMVisibilityHandle(id manager, id scene) {
    SEL selector = NSSelectorFromString(@"existingSceneHandleForScene:");
    if (!PXCloneInstanceMethodMatches(manager, selector, @encode(id), @[@"@"])) return nil;
    @try { return PXCloneSendId1(manager, selector, scene); }
    @catch (__unused NSException *exception) { return nil; }
}

static BOOL PXWMVisibilityContains(id manager, id handle, BOOL *known) {
    if (known) *known = NO;
    SEL listSelector = NSSelectorFromString(@"externalForegroundApplicationSceneHandles");
    if (!PXCloneInstanceMethodMatches(manager, listSelector, @encode(id), @[])) return NO;
    id handles = nil;
    @try { handles = PXCloneSendId(manager, listSelector); }
    @catch (__unused NSException *exception) { return NO; }
    SEL contains = @selector(containsObject:);
    if (!PXCloneInstanceMethodMatches(handles, contains, @encode(BOOL), @[@"@"])) return NO;
    if (known) *known = YES;
    @try { return PXCloneSendBool1(handles, contains, handle); }
    @catch (__unused NSException *exception) { if (known) *known = NO; return NO; }
}

enum {
    PXWMVisibilityGateParkTransition = 1,
    PXWMVisibilityGateSceneMissing,
    PXWMVisibilityGateNotForeground,
    PXWMVisibilityGateSurfaceMissing,
    PXWMVisibilityGateManagerMissing,
    PXWMVisibilityGateHandleMissing,
    PXWMVisibilityGateSceneMismatch,
    PXWMVisibilityGateListUnreadable,
    PXWMVisibilityGateAlreadyReportedElsewhere,
    PXWMVisibilityGateAddUnavailable,
    PXWMVisibilityGateAddException,
    PXWMVisibilityGateReadbackFailed,
    PXWMVisibilityGateRegistered,
    PXWMVisibilityGateOtherTransition,
};

/* One content-free incident per distinct visibility gate, at most fourteen
 * per open. This survives the 256-entry rolling ring without logging every
 * display tick. Bundle/app IDs, URLs and page contents are never included. */
static void PXWMVisibilityNote(PXWMContext *context, unsigned gate, BOOL parked,
                               BOOL foreground, BOOL attached, BOOL managerFound,
                               BOOL handleFound, BOOL sceneMatched, BOOL listKnown,
                               BOOL present) {
    if (!context || gate == 0 || gate >= 32 || context.visibilityGateCount >= 14) return;
    NSUInteger bit = (NSUInteger)1 << gate;
    if (context.visibilityGateMask & bit) return;
    context.visibilityGateMask |= bit;
    context.visibilityGateCount++;
    PXWMLog(context, @"scene_visibility_gate", @{
        @"diagIncident":@YES, @"visibilityGate":@(gate), @"parked":@(parked),
        @"foreground":@(foreground), @"surfaceAttached":@(attached),
        @"managerFound":@(managerFound), @"handleFound":@(handleFound),
        @"managerFailure":@(context.visibilityManagerFailure),
        @"sceneMatched":@(sceneMatched), @"listKnown":@(listKnown), @"present":@(present)
    });
}

static void PXWMVisibilityReconcile(PXWMContext *context);

static void PXWMVisibilityUnreportAttempt(PXWMContext *context, NSUInteger generation, unsigned attempt) {
    if (!context || context.visibilityGeneration != generation || !context.visibilityOwned ||
        !context.visibilityHandle) return;
    id manager = PXWMVisibilityManager(NULL);
    BOOL known = NO;
    BOOL present = PXWMVisibilityContains(manager, context.visibilityHandle, &known);
    SEL remove = NSSelectorFromString(@"_removeReportedForegroundExternalApplicationSceneHandle:");
    if (known && present && PXCloneInstanceMethodMatches(manager, remove, @encode(void), @[@"@"])) {
        @try { PXCloneSendVoid1(manager, remove, context.visibilityHandle); }
        @catch (__unused NSException *exception) { known = NO; }
        if (known) {
            BOOL stillKnown = NO;
            present = PXWMVisibilityContains(manager, context.visibilityHandle, &stillKnown);
            known = stillKnown;
        }
    }
    if (known && !present) {
        context.visibilityReleasing = NO;
        context.visibilityOwned = NO;
        context.visibilityHandle = nil;
        context.visibilityScene = nil;
        PXWMLog(context, @"scene_visibility_unreported", @{@"attempt":@(attempt)});
        if (PXWMBindingIsActive(context)) {
            __weak PXWMContext *weakContext = context;
            dispatch_async(dispatch_get_main_queue(), ^{
                PXWMVisibilityReconcile(weakContext);
            });
        }
        return;
    }
    if (attempt < 7) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 125 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            PXWMVisibilityUnreportAttempt(context, generation, attempt + 1);
        });
    } else {
        context.visibilityReleasing = NO;
        PXWMLog(context, @"scene_visibility_unreport_unverified", @{@"attempt":@(attempt)});
    }
}

static void PXWMVisibilityUnreport(PXWMContext *context) {
    if (!context || context.visibilityReleasing) return;
    NSUInteger generation = ++context.visibilityGeneration;
    if (!context.visibilityOwned || !context.visibilityHandle) {
        context.visibilityOwned = NO;
        context.visibilityHandle = nil;
        context.visibilityScene = nil;
        return;
    }
    context.visibilityReleasing = YES;
    PXWMVisibilityUnreportAttempt(context, generation, 0);
}

static BOOL PXWMSceneVisibilitySurface(PXWMContext *context, BOOL *reducedWindow, BOOL allowParked) {
    if (reducedWindow) *reducedWindow = NO;
    if (!NSThread.isMainThread || !context || !context.bridge) return NO;
    UIView *canvas = context.canvas;
    UIView *host = PXWMObject(context.bridge, @"hostView");
    UIView *card = PXWMFindCard(canvas);
    BOOL parked = allowParked && PXWMIsParked(context, NO);
    if (!canvas || PXWMObject(context.bridge, @"canvas") != canvas || !card ||
        ![PXWMObject(context.bridge, @"bundleID") isEqual:context.bundle] ||
        (!parked && !PXWMCardInNormalSpace(card)) || !PXWMBool(context.bridge, @"hasHostedSurface") ||
        ![host isKindOfClass:UIView.class] || host == canvas ||
        ![host isDescendantOfView:canvas]) return NO;
    UIWindow *window = card.window;
    if (!window || canvas.window != window || host.window != window ||
        window.screen != UIScreen.mainScreen || window.hidden || window.alpha <= 0.1) return NO;
    BOOL allVisible = NO;
    for (UIView *view = host; view; view = view.superview) {
        if (view.hidden || view.alpha <= 0.1) return NO;
        if (view == window) { allVisible = YES; break; }
    }
    if (!allVisible) return NO;
    CGRect cardRect = [card convertRect:card.bounds toView:window];
    CGRect hostRect = [host convertRect:host.bounds toView:window];
    CGRect shownCard = CGRectIntersection(cardRect, window.bounds);
    CGRect shownHost = CGRectIntersection(hostRect, window.bounds);
    if (!CGRectIntersectsRect(shownCard, shownHost) || CGRectIsNull(shownCard) || CGRectIsEmpty(shownCard) ||
        CGRectIsNull(shownHost) || CGRectIsEmpty(shownHost)) return NO;
    CGSize screen = UIScreen.mainScreen.bounds.size;
    CGFloat shortScreen = fmin(screen.width, screen.height);
    CGFloat longScreen = fmax(screen.width, screen.height);
    // In the alpha511 dock the full-size card is transformed inside a full-screen
    // UIWindow. During parking, use its visible transformed rect; for a separate
    // small host UIWindow, use the actually visible intersection.
    CGSize measured = parked ? shownCard.size : cardRect.size;
    CGFloat shortSide = fmin(measured.width, measured.height);
    CGFloat longSide = fmax(measured.width, measured.height);
    BOOL reduced = shortSide <= shortScreen + 3 && longSide <= longScreen + 3 &&
                   (shortSide < shortScreen - 3 || longSide < longScreen - 3);
    if (parked && !reduced) return NO;
    if (reducedWindow) *reducedWindow = reduced;
    return YES;
}

/* Integer ABI is selected from runtime encoding, never cast a scalar to id. */
static int PXWMActivityPIDObserved(id object, unsigned *status) {
    if (status) *status = PXWMDUnavailable;
    @try {
        for (NSString *name in @[@"currentPID", @"pid"]) {
            SEL selector = NSSelectorFromString(name);
            if (PXCloneInstanceMethodMatches(object, selector, @encode(int), @[])) {
                int pid = ((int (*)(id,SEL))objc_msgSend)(object, selector);
                if (status) *status = pid > 1 ? PXWMDOK : PXWMDInvalid;
                return pid > 1 ? pid : 0;
            }
            if (PXCloneInstanceMethodMatches(object, selector, @encode(NSInteger), @[])) {
                NSInteger pid = ((NSInteger (*)(id,SEL))objc_msgSend)(object, selector);
                if (status) *status = pid > 1 && pid <= INT_MAX ? PXWMDOK : PXWMDInvalid;
                return pid > 1 && pid <= INT_MAX ? (int)pid : 0;
            }
        }
    } @catch (__unused NSException *exception) { if (status) *status = PXWMDException; }
    return 0;
}
static int PXWMActivityPID(id object) {
    return PXWMActivityPIDObserved(object, NULL);
}
static id PXWMActivityApplicationForPIDObserved(int pid, unsigned *status) {
    if (pid <= 1) return nil;
    if (status) *status = PXWMDUnavailable;
    Class cls = NSClassFromString(@"SBApplicationController");
    @try {
        for (NSString *name in @[@"sharedInstanceIfExists", @"sharedInstance"]) {
            SEL shared = NSSelectorFromString(name);
            if (!PXCloneClassMethodMatches(cls, shared, @encode(id), @[], NULL)) continue;
            id controller = PXCloneSendId((id)cls, shared);
            if (!controller) continue;
            SEL lookup = NSSelectorFromString(@"applicationWithPid:");
            NSString *integer = [NSString stringWithUTF8String:@encode(int)];
            NSString *wideInteger = [NSString stringWithUTF8String:@encode(NSInteger)];
            if (PXCloneInstanceMethodMatches(controller, lookup, @encode(id), @[integer])) {
                if (status) *status = PXWMDEmpty; /* overwritten on non-nil or exception */
                return ((id (*)(id,SEL,int))objc_msgSend)(controller, lookup, pid);
            }
            if (PXCloneInstanceMethodMatches(controller, lookup, @encode(id), @[wideInteger])) {
                if (status) *status = PXWMDEmpty;
                return ((id (*)(id,SEL,NSInteger))objc_msgSend)(controller, lookup, (NSInteger)pid);
            }
        }
    } @catch (__unused NSException *exception) { if (status) *status = PXWMDException; }
    return nil;
}
static id PXWMActivityApplicationForPID(int pid) {
    return PXWMActivityApplicationForPIDObserved(pid, NULL);
}
static BOOL PXWMActivityLocalStable(PXWMContext *context) {
    return PXWMBindingIsActive(context) && !context->native.entering &&
        !context.visibilityCancelled && !context.visibilityReleasing &&
        !context.visibilityAwaitingOpen && !context.visibilityRestorePending &&
        !context.visibilityParkPending && !context.deferredDockFrame &&
        !context.interacting && !context.savePending && !context.continuityMove;
}
static BOOL PXWMActivityStable(PXWMContext *context) {
    SEL fullscreen = NSSelectorFromString(@"fullscreenHandoff");
    if (!PXWMActivityLocalStable(context) ||
        !PXCloneInstanceMethodMatches(context.bridge, fullscreen, @encode(BOOL), @[]) ||
        PXWMBool(context.bridge, @"fullscreenHandoff")) return NO;
    return PXWMActivityLocalStable(context);
}
static PXVAVisibleRect PXWMActivityRect(CGRect rect) {
    return (PXVAVisibleRect){rect.origin.x, rect.origin.y, rect.size.width, rect.size.height};
}
/* Extra correction-only gate: retain the old surface/parking implementation.
 * A host wholly clipped by ANY intermediate ancestor is not visible. */
static BOOL PXWMActivityClippedSurface(UIView *host, UIWindow *window) {
    if (!host || !window || host.window != window) return NO;
    PXVAVisibleRect visible = PXWMActivityRect([host convertRect:host.bounds toView:window]);
    if (!PXVisibleActivityClip(&visible, PXWMActivityRect(window.bounds))) return NO;
    UIView *view = host;
    for (unsigned depth = 0; view && depth < 128; ++depth, view = view.superview) {
        if (view.hidden || !(view.alpha > 0.1)) return NO;
        if (view.clipsToBounds && !PXVisibleActivityClip(&visible,
                PXWMActivityRect([view convertRect:view.bounds toView:window]))) return NO;
        if (view == window) return YES;
    }
    return NO;
}
BOOL PXWindowMemoryHasVisibleApplicationObserved(id application, unsigned *reason,
    PXWMIdentityReport *initial, NSString *__strong *checkedIdentifier) {
    if (checkedIdentifier) *checkedIdentifier = nil;
    PXWMIdentityReport unused;
    if (!initial) initial = &unused;
    *initial = (PXWMIdentityReport){0};
    if (reason) *reason = 1;
    if (!NSThread.isMainThread) return NO;
    Class appClass = NSClassFromString(@"SBApplication");
    if (!appClass || ![application isKindOfClass:appClass]) {
        initial->input = appClass ? PXWMDInvalid : PXWMDUnavailable;
        return NO;
    }
    initial->input = PXWMDOK;
    @try {
        NSString *bundle = PXWMObject(application, @"bundleIdentifier");
        int pid = PXWMActivityPIDObserved(application, &initial->process);
        if (![bundle isKindOfClass:NSString.class] || !bundle.length) {
            initial->identifier = PXWMDInvalid;
            return NO;
        }
        initial->identifier = PXWMDOK;
        if (checkedIdentifier) *checkedIdentifier = bundle;
        if (pid <= 1) return NO;
        {
            id found = PXWMActivityApplicationForPIDObserved(pid, &initial->reverse);
            if (found != application) {
                if (found) initial->reverse = PXWMDDifferent;
                return NO;
            }
            initial->reverse = PXWMDOK;
        }
        PXWMContext *match = nil;
        for (PXWMContext *context in PXWMContexts.allObjects) {
            if (![context.bundle isEqual:bundle] || !PXWMBindingIsActive(context)) continue;
            if (match) { if (reason) *reason = 2; return NO; }
            match = context;
        }
        if (reason) *reason = 3;
        if (!match || !PXWMActivityStable(match)) return NO;
        id bridge = match.bridge;
        uint64_t serial = match->native.serial;
        NSUInteger generation = match.generation;
        UIView *canvas = match.canvas;
        id scene = PXWMObject(bridge, @"scene");
        id process = PXWMObject(scene, @"clientProcess");
        if (reason) *reason = 4;
        if (!scene || !process || PXWMActivityPID(process) != pid ||
            ![PXWMObject(process, @"bundleIdentifier") isEqual:bundle]) return NO;
        id settings = PXWMObject(scene, @"settings");
        if (reason) *reason = 5;
        if (!PXWMBool(settings, @"isForeground")) return NO;
        BOOL reduced = NO;
        if (reason) *reason = 6;
        if (!PXWMSceneVisibilitySurface(match, &reduced, NO) || !reduced) return NO;
        UIView *host = PXWMObject(bridge, @"hostView");
        UIWindow *window = canvas.window;
        if (![host isKindOfClass:UIView.class] || !window ||
            !PXWMValidRect(PXWMFromRect(canvas.bounds)) ||
            !PXWMValidRect(PXWMFromRect(host.bounds)) ||
            !PXWMValidRect(PXWMFromRect(window.bounds)) ||
            !PXWMValidRect(PXWMFromRect([host convertRect:host.bounds toView:window]))) return NO;
        if (!PXWMActivityClippedSurface(host, window)) return NO;
        /* Complete ALL private identity queries before the final local snapshot.
         * That snapshot calls no arbitrary bridge/scene/process getter. */
        if (reason) *reason = 7;
        if (!PXWMActivityStable(match) || match.generation != generation ||
            match->native.serial != serial || match.bridge != bridge || match.canvas != canvas ||
            PXWMObject(bridge, @"scene") != scene || PXWMObject(scene, @"clientProcess") != process ||
            PXWMObject(scene, @"settings") != settings || !PXWMBool(settings, @"isForeground") ||
            PXWMActivityPID(process) != pid || PXWMActivityPID(application) != pid ||
            PXWMActivityApplicationForPID(pid) != application) return NO;
        /* Identity getters may have reentered a close/rebind. Check geometry
         * again, then finish with only direct context/association state. */
        if (!PXWMActivityClippedSurface(host, window) || canvas.window != window) return NO;
        if (!PXVisibleActivityFresh(serial, match->native.serial, generation, match.generation,
                                     PXWMActivityLocalStable(match), match.bridge == bridge, match.canvas == canvas)) return NO;
        if (reason) *reason = 0;
        return YES;
    } @catch (__unused NSException *exception) {
        if (reason) *reason = 8;
        return NO;
    }
}

BOOL PXWindowMemoryHasVisibleApplication(id application, unsigned *reason) {
    return PXWindowMemoryHasVisibleApplicationObserved(application, reason, NULL, NULL);
}

static void PXWMVisibilityReconcile(PXWMContext *context) {
    if (!NSThread.isMainThread || !context || !PXWMBindingIsActive(context)) return;
    if (context.visibilityCancelled || context.visibilityReleasing || context.visibilityAwaitingOpen) return;
    BOOL fullscreen = PXWMBool(context.bridge, @"fullscreenHandoff");
    if (fullscreen) {
        context.visibilityEpoch++;
        PXWMVisibilityUnreport(context);
        return;
    }
    if (context.visibilityRestorePending && !context.deferredDockFrame &&
        PXWMCardInNormalSpace(PXWMFindCard(context.canvas))) {
        context.visibilityRestorePending = NO;
        context.visibilityParkPending = NO;
        context.visibilityParkSettled = NO;
        context.visibilityParkCheckGeneration++;
    }
    // The park flag remains set for the whole docked lifetime. It is a
    // transition only until the native card/window geometry proves the dock
    // has actually settled; stable park is precisely when it must be reported.
    BOOL parked = context.visibilityParkPending && context.visibilityParkSettled && PXWMIsParked(context, NO);
    BOOL parkingTransition = context.visibilityParkPending && !parked;
    BOOL otherTransition = context.interacting || context.savePending || context.continuityMove ||
                           context.deferredDockFrame || context->native.entering;
    BOOL transitioning = parkingTransition || otherTransition;
    id scene = PXWMObject(context.bridge, @"scene");
    id settings = PXWMObject(scene, @"settings");
    BOOL foreground = PXWMBool(settings, @"isForeground");
    if (context.visibilityOwned && (!foreground || context.visibilityScene != scene)) {
        PXWMVisibilityUnreport(context);
        return;
    }
    if (!scene) {
        PXWMVisibilityNote(context, PXWMVisibilityGateSceneMissing, parked, foreground,
                           NO, NO, NO, NO, NO, NO);
        return;
    }
    if (!foreground) {
        PXWMVisibilityNote(context, PXWMVisibilityGateNotForeground, parked, foreground,
                           NO, NO, NO, NO, NO, NO);
        return;
    }
    if (transitioning) {
        PXWMVisibilityNote(context, parkingTransition ? PXWMVisibilityGateParkTransition :
                           PXWMVisibilityGateOtherTransition, parked, foreground,
                           NO, NO, NO, NO, NO, NO);
        return;
    }
    BOOL reduced = NO;
    BOOL attached = PXWMSceneVisibilitySurface(context, &reduced, parked);
    if (!attached && !context.visibilityOwned) {
        PXWMVisibilityNote(context, PXWMVisibilityGateSurfaceMissing, parked, foreground,
                           attached, NO, NO, NO, NO, NO);
        return;
    }
    NSUInteger managerFailure = 0;
    id manager = PXWMVisibilityManager(&managerFailure);
    context.visibilityManagerFailure = managerFailure;
    if (!manager) {
        if (context.visibilityOwned) PXWMVisibilityUnreport(context);
        PXWMVisibilityNote(context, PXWMVisibilityGateManagerMissing, parked, foreground,
                           attached, NO, NO, NO, NO, NO);
        return;
    }
    id handle = PXWMVisibilityHandle(manager, scene);
    if (!handle) {
        if (context.visibilityOwned) PXWMVisibilityUnreport(context);
        PXWMVisibilityNote(context, PXWMVisibilityGateHandleMissing, parked, foreground,
                           attached, YES, NO, NO, NO, NO);
        return;
    }
    BOOL sceneMatches = PXWMObject(handle, @"scene") == scene;
    if (!sceneMatches) {
        if (context.visibilityOwned) PXWMVisibilityUnreport(context);
        PXWMVisibilityNote(context, PXWMVisibilityGateSceneMismatch, parked, foreground,
                           attached, YES, YES, NO, NO, NO);
        return;
    }
    if (context.visibilityHandle && context.visibilityHandle != handle) {
        BOOL releaseFirst = context.visibilityOwned;
        PXWMVisibilityUnreport(context);
        if (releaseFirst) return; // Re-read after verified cleanup, never overlap owners.
    }
    BOOL owned = context.visibilityOwned && context.visibilityHandle == handle;
    PXWMVisibilityPlan plan = PXWMVisibilityDecide(
        YES, otherTransition, attached, reduced, sceneMatches, foreground, fullscreen, owned);
    if (plan == PXWMVisibilityRemoveReport) { PXWMVisibilityUnreport(context); return; }
    if (plan == PXWMVisibilityKeep && !(owned && attached && reduced && foreground)) {
        PXWMVisibilityNote(context, PXWMVisibilityGateSurfaceMissing, parked, foreground,
                           attached, YES, YES, YES, NO, NO);
        return;
    }
    BOOL known = NO;
    BOOL present = PXWMVisibilityContains(manager, handle, &known);
    if (!known) {
        PXWMVisibilityNote(context, PXWMVisibilityGateListUnreadable, parked, foreground,
                           attached, YES, YES, YES, NO, NO);
        return;
    }
    if (present) {
        if (owned || (context.visibilityHandle == handle && context.visibilityScene == scene)) return;
        context.visibilityHandle = handle;
        context.visibilityScene = scene;
        context.visibilityOwned = NO;
        PXWMVisibilityNote(context, PXWMVisibilityGateAlreadyReportedElsewhere, parked, foreground,
                           attached, YES, YES, YES, YES, YES);
        return;
    }
    if (owned) PXWMLog(context, @"scene_visibility_membership_lost", @{ @"diagIncident":@YES });
    context.visibilityOwned = NO;
    context.visibilityHandle = nil;
    context.visibilityScene = nil;
    SEL add = NSSelectorFromString(@"_addReportedForegroundExternalApplicationSceneHandle:");
    if (!PXCloneInstanceMethodMatches(manager, add, @encode(void), @[@"@"])) {
        PXWMVisibilityNote(context, PXWMVisibilityGateAddUnavailable, parked, foreground,
                           attached, YES, YES, YES, YES, NO);
        return;
    }
    @try { PXCloneSendVoid1(manager, add, handle); }
    @catch (__unused NSException *exception) {
        PXWMVisibilityNote(context, PXWMVisibilityGateAddException, parked, foreground,
                           attached, YES, YES, YES, YES, NO);
        return;
    }
    present = PXWMVisibilityContains(manager, handle, &known);
    if (!known || !present) {
        PXWMVisibilityNote(context, PXWMVisibilityGateReadbackFailed, parked, foreground,
                           attached, YES, YES, YES, known, present);
        return;
    }
    context.visibilityHandle = handle;
    context.visibilityScene = scene;
    context.visibilityOwned = YES;
    context.visibilityGeneration++;
    PXWMVisibilityNote(context, PXWMVisibilityGateRegistered, parked, foreground,
                       attached, YES, YES, YES, YES, YES);
}


/* The native completion may run inline (before binding) or after a cold start.
 * Never retain a card or scene for a delayed callback. No repeating timer. */
static void PXWMVisibilityAfterReveal(PXWMContext *context, BOOL ok) {
    if (!context) return;
    __weak PXWMContext *weak = context;
    dispatch_async(dispatch_get_main_queue(), ^{
        PXWMContext *current = weak;
        if (!PXWMBindingIsActive(current) || current.visibilityCancelled) return;
        current.visibilityAwaitingOpen = NO;
        if (!ok) {
            current.visibilityCancelled = YES;
            current.visibilityEpoch++;
            PXWMVisibilityUnreport(current);
            return;
        }
        if (current.visibilityParkPending && !current.visibilityRestorePending) return;
        NSUInteger epoch = ++current.visibilityEpoch;
        uint64_t serial = current->native.serial;
        PXWMVisibilityReconcile(current);
        // Catch the end of reveal/attachment and slow cold starts; read live state every time.
        const unsigned checkpoints[] = {160, 550, 1250, 2300};
        for (unsigned i = 0; i < sizeof(checkpoints)/sizeof(checkpoints[0]); i++) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, checkpoints[i] * NSEC_PER_MSEC),
                           dispatch_get_main_queue(), ^{
                PXWMContext *live = weak;
                if (!PXWMBindingIsActive(live) || live->native.serial != serial ||
                    live.visibilityEpoch != epoch || live.visibilityCancelled) return;
                PXWMVisibilityReconcile(live);
            });
        }
    });
}

static void PXWMVisibilityAfterPark(PXWMContext *context) {
    if (!NSThread.isMainThread || !context || !context.visibilityParkPending ||
        !PXWMBindingIsActive(context)) return;
    NSUInteger checkGeneration = ++context.visibilityParkCheckGeneration;
    NSUInteger epoch = context.visibilityEpoch;
    uint64_t serial = context->native.serial;
    __weak PXWMContext *weak = context;
    __block BOOL previouslyParked = NO;
    const unsigned checkpoints[] = {180, 430, 850, 1250};
    for (unsigned i = 0; i < sizeof(checkpoints)/sizeof(checkpoints[0]); i++) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, checkpoints[i] * NSEC_PER_MSEC),
                       dispatch_get_main_queue(), ^{
            PXWMContext *live = weak;
            if (!PXWMBindingIsActive(live) || live->native.serial != serial ||
                live.visibilityEpoch != epoch || live.visibilityParkCheckGeneration != checkGeneration ||
                !live.visibilityParkPending || live.visibilityCancelled) return;
            BOOL parked = PXWMIsParked(live, NO);
            if (parked && previouslyParked) {
                // Two independent reads show the scaled card is no longer in
                // the native park animation. The docked state can now be reported.
                live.visibilityParkSettled = YES;
                live.visibilityParkCheckGeneration++;
                PXWMVisibilityReconcile(live);
                PXWMRefreshDockControlLevel();
                return;
            }
            previouslyParked = parked;
            if (i + 1 == sizeof(checkpoints)/sizeof(checkpoints[0]))
                PXWMVisibilityNote(live, PXWMVisibilityGateParkTransition, NO, YES,
                                   NO, NO, NO, NO, NO, NO);
        });
    }
}

static void PXWMVisibilityAfterParkWindow(UIWindow *window) {
    if (!NSThread.isMainThread || !PXWMContexts || PXWMContexts.allObjects.count > 32) return;
    for (PXWMContext *context in PXWMContexts.allObjects)
        if (context.visibilityParkPending && (!window || context.canvas.window == window))
            PXWMVisibilityAfterPark(context);
}

static void PXWMVisibilityReconcileWindow(UIWindow *window) {
    if (!NSThread.isMainThread) return;
    for (PXWMContext *context in PXWMContexts.allObjects)
        if (window ? context.canvas.window == window : context.visibilityParkPending)
            PXWMVisibilityReconcile(context);
}

void PXWindowMemorySceneDidUpdate(id scene) {
    if (!scene) return;
    /* Defer past the scene-settings callback so an add/remove cannot reenter
     * the manager while its own visibility transaction is still notifying. */
    dispatch_async(dispatch_get_main_queue(), ^{
        for (PXWMContext *context in PXWMContexts.allObjects) {
            if (PXWMObject(context.bridge, @"scene") == scene || context.visibilityScene == scene)
                PXWMVisibilityReconcile(context);
        }
        PXWMRefreshDockControlLevel();
    });
}

#include "PXWindowExitWatch.inc"
#include "PXUserQuitObserve.inc"
#include "PXOldSplitRepair.inc"

/* The host UIWindow covers the display; native resizing changes its inner
 * PXHostCard, not the display-filling window or the hosted content transform. */
static BOOL PXWMReadGeometry(PXWMContext *context, BOOL preparingInitialLayout,
                             const PXWMRect *nativeFrameOverride, PXWMGeometry *out, unsigned *key,
                             BOOL allowKeyboardForExplicitDockRestore) {
    BOOL active = PXWMBindingIsActive(context);
    BOOL currentTicket = context && context.bridge &&
        objc_getAssociatedObject(context.bridge, PXWMOpenTicketKey) == context;
    BOOL entering = currentTicket && context->native.entering &&
        context->native.initialCleanupSeen && !context->native.cancelled;
    if (!active && !(preparingInitialLayout && entering)) {
        context.geometryGate = PXWMGateBinding; return NO;
    }
    UIView *canvas = context.canvas;
    UIView *card = PXWMFindCard(canvas);
    if (card) context.card = card;
    /* Only the first-open handoff may fall back to the card captured at bind. */
    else if (preparingInitialLayout && PXWMInitialFrameMayPrepare(context)) card = context.card;
    UIWindow *window = card.window;
    context.geometryGate = PXWMGateView;
    if (!card || !canvas || !window || !card.superview || window.screen != UIScreen.mainScreen) return NO;
    // A new host has valid geometry while its window is still hidden. Requiring
    // visibility here used to postpone memory until AFTER the default appeared.
    if (!preparingInitialLayout) {
        if (window.hidden || window.alpha <= 0.1) return NO;
        for (UIView *view = card; view; view = view.superview)
            if (view.hidden || view.alpha <= 0.1) return NO;
    }
    context.geometryGate = PXWMGateScene;
    id bridgeBundle = PXWMObject(context.bridge, @"bundleID");
    BOOL bridgeCanvasMatches = PXWMObject(context.bridge, @"canvas") == canvas;
    BOOL bundleMatches = [bridgeBundle isEqual:context.bundle] || bridgeBundle == nil;
    BOOL ticketOwnsIncoming = PXWMTicketMayUseIncomingAssociation(context, preparingInitialLayout) && bundleMatches;
    /* A republished bridge canvas no longer identifies the incoming scene, but
     * the card we are about to frame still does. Never accept a foreign bundle. */
    BOOL handoffOwnsCard = preparingInitialLayout && bundleMatches &&
        PXWMInitialHandoffOwnsCard(context, card);
    if ((!bridgeCanvasMatches || !bundleMatches) && !ticketOwnsIncoming && !handoffOwnsCard) return NO;
    if (!preparingInitialLayout && (!canvas.userInteractionEnabled ||
        !PXWMObject(context.bridge, @"scene") || !PXWMBool(context.bridge, @"hasHostedSurface"))) return NO;
    context.geometryGate = PXWMGateTransient;
    if (!CGAffineTransformIsIdentity(card.transform) || PXWMBool(context.bridge, @"fullscreenHandoff") ||
        (PXWMBool(context.bridge, @"isHostedKeyboardVisible") && !allowKeyboardForExplicitDockRestore)) return NO;
    CGSize screen = UIScreen.mainScreen.bounds.size;
    CGSize host = window.bounds.size;
    context.geometryGate = PXWMGateReference;
    /* Reject separate dock/icon windows. Rotation can exchange the axes. */
    if (fabs(fmin(host.width,host.height)-fmin(screen.width,screen.height)) > 3 ||
        fabs(fmax(host.width,host.height)-fmax(screen.width,screen.height)) > 3) return NO;
    CGRect reference = CGRectIntersection(card.superview.bounds,
                        [window convertRect:window.bounds toView:card.superview]);
    /* Native root controllers can rotate their coordinate space while the
     * UIWindow stays portrait. Use the card's reference axes, not screen axes. */
    CGSize content = CGSizeZero;
    SEL source = NSSelectorFromString(@"hostedSourceSize");
    BOOL measuredSource=PXCloneInstanceMethodMatches(context.bridge, source, @encode(CGSize), @[]);
    if (measuredSource) {
        @try { content = ((CGSize (*)(id,SEL))objc_msgSend)(context.bridge, source); }
        @catch (__unused NSException *exception) { return NO; }
    } else if (!preparingInitialLayout) {
        content = canvas.bounds.size;
    }
    // Initial restore never guesses content axes from a still-default canvas.
    // The original hostedSourceSize forwards to its real sourceSize, cleared by close.
    if (!isfinite(content.width) || !isfinite(content.height) || content.width <= 0 || content.height <= 0) return NO;
    PXWMRect nativeFrame = nativeFrameOverride ? *nativeFrameOverride : PXWMFromRect(card.frame);
    PXWMGeometry geometry = {nativeFrame, PXWMFromRect(reference)};
    if (!PXWMValidGeometry(geometry)) return NO;
    context.measuredSourceW=measuredSource ? content.width : 0;
    context.measuredSourceH=measuredSource ? content.height : 0;
    context.geometryGate = PXWMGateReady;
    context.card = card;
    if (out) *out = geometry;
    if (key) *key = PXWMOrientationKey(reference.size.width > reference.size.height,
                                      content.width > content.height);
    return YES;
}

static BOOL PXWMNormalGeometry(PXWMContext *context, PXWMGeometry *out, unsigned *key) {
    return PXWMReadGeometry(context, NO, NULL, out, key, NO);
}

/* Runtime target is separate from the opening ticket. User moves update its
 * centre; a real resize replaces it. Epoch/generation/identity prevent stale
 * work from reaching a different window or a cleared preference snapshot. */
static void PXWMDiagnosticReasonLog(PXWMContext *context,unsigned lane,unsigned reason,BOOL incident) {
    if (!context || ![PXWindowMemoryStore.shared.snapshot[@"diagnostics"] boolValue]) return;
    PXWMDiagnosticGate *gate=incident ? &context->diagnosticIncidentGate : &context->diagnosticGate;
    if (!PXWMDiagnosticShouldRecord(gate,(uint64_t)context.generation,lane,reason)) {
        if (gate->count>=PXWMDiagnosticReasonLimit && !gate->limitReported) {
            gate->limitReported=true;
            PXWMLog(context,@"diagnostic_reason_limit",@{@"lane":@(lane),@"lastReason":@(reason),
                @"criticalLane":@(incident),@"recorded":@(gate->count)});
        }
        return;
    }
    UIView *card=context.card;
    CGRect frame=card ? card.frame : CGRectZero;
    PXWMLog(context,@"continuity_decision",
        @{@"lane":@(lane),@"reason":@(reason),@"diagIncident":@(incident),
          @"gate":@(context.geometryGate),@"active":@(context.continuityActive),
          @"interacting":@(context.interacting),@"savePending":@(context.savePending),
          @"targetEpoch":@(context.continuityEpoch),@"targetGeneration":@(context.continuityGeneration),
          @"targetKey":@(context.continuityKey),@"attempts":@(context.continuitySyncAttempts),
          @"totalAttempts":@(context.continuityBudgetAttempts),
          @"x":@(frame.origin.x),@"y":@(frame.origin.y),@"w":@(frame.size.width),@"h":@(frame.size.height),
          @"targetX":@(context.continuityGeometry.frame.x),@"targetY":@(context.continuityGeometry.frame.y),
          @"targetW":@(context.continuityGeometry.frame.width),@"targetH":@(context.continuityGeometry.frame.height),
          @"windowPresent":@(card.window!=nil),@"hidden":@(card.window.hidden),
          @"windowAlpha":@(card.window.alpha),@"cardHidden":@(card.hidden),@"cardAlpha":@(card.alpha),
          @"scenePresent":@(PXWMObject(context.bridge,@"scene")!=nil),
          @"surface":@(PXWMBool(context.bridge,@"hasHostedSurface")),
          @"keyboard":@(PXWMBool(context.bridge,@"isHostedKeyboardVisible")),
          @"fullscreen":@(PXWMBool(context.bridge,@"fullscreenHandoff")),
          @"canvasInteractive":@(context.canvas.userInteractionEnabled),
          @"bundleMatch":@([PXWMObject(context.bridge,@"bundleID") isEqual:context.bundle]),
          @"canvasMatch":@(PXWMObject(context.bridge,@"canvas")==context.canvas)});
}

/* Observe the existing apply boundaries. These samples do not change frame,
 * visibility, animation or scheduling. Model vs presentation is explicit. */
static void PXWMFirstFrameSnapshot(PXWMContext *context,PXWMRect target,unsigned path,unsigned phase) {
    if (!context || ![PXWindowMemoryStore.shared.snapshot[@"diagnostics"] boolValue]) return;
    UIView *card=context.card;
    if (!card) { PXWMDiagnosticReasonLog(context,PXWMLaneFirstFrame,PXWMReasonNoCard,NO); return; }
    CGRect frame=card.frame,bounds=card.bounds;
    CALayer *presentation=card.layer.presentationLayer;
    CGRect shown=presentation ? presentation.frame : card.layer.frame;
    CGAffineTransform transform=card.transform;
    BOOL visible=card.window && !card.window.hidden && card.window.alpha>0.1;
    for (UIView *view=card;view;view=view.superview)
        if (view.hidden || view.alpha<=0.1) visible=NO;
    BOOL differs= !PXWMRectNear(PXWMFromRect(frame),target,1);
    PXWMLog(context,@"first_frame_boundary",
        @{@"path":@(path),@"phase":@(phase),@"visible":@(visible),@"hasPresentation":@(presentation!=nil),
          @"x":@(frame.origin.x),@"y":@(frame.origin.y),@"w":@(frame.size.width),@"h":@(frame.size.height),
          @"boundsX":@(bounds.origin.x),@"boundsY":@(bounds.origin.y),
          @"centerX":@(card.center.x),@"centerY":@(card.center.y),
          @"shownX":@(shown.origin.x),@"shownY":@(shown.origin.y),
          @"shownW":@(shown.size.width),@"shownH":@(shown.size.height),
          @"targetX":@(target.x),@"targetY":@(target.y),
          @"targetW":@(target.width),@"targetH":@(target.height),
          @"ta":@(transform.a),@"tb":@(transform.b),@"tc":@(transform.c),@"td":@(transform.d),
          @"tx":@(transform.tx),@"ty":@(transform.ty),
          @"windowPresent":@(card.window!=nil),@"windowHidden":@(card.window.hidden),
          @"diagIncident":@(phase==0 && visible && differs && target.width>0)});
}

static void PXWMArmContinuity(PXWMContext *context, PXWMGeometry geometry,
                              unsigned key, uint64_t epoch, BOOL moving) {
    NSDictionary *snapshot = PXWindowMemoryStore.shared.snapshot;
    if (!context || !PXWMBindingIsActive(context) || !PXWMValidGeometry(geometry) ||
        ![snapshot[@"enabled"] boolValue] || epoch != [snapshot[@"epoch"] unsignedLongLongValue]) {
        unsigned reason=!PXWMBindingIsActive(context) ? PXWMReasonBinding :
            !PXWMValidGeometry(geometry) ? PXWMReasonGeometry :
            ![snapshot[@"enabled"] boolValue] ? PXWMReasonDisabled : PXWMReasonEpoch;
        PXWMDiagnosticReasonLog(context,PXWMLaneArm,reason,NO); return;
    }
    context.continuityFrameReports=0;
    context.continuityGeometry = geometry;
    context.continuityKey = key;
    context.continuityEpoch = epoch;
    context.continuityGeneration = context.generation;
    context.continuityMove = moving;
    context.continuityActive = YES;
    if (moving || key!=1 || !context.returnAway) {
        context.returnArmed=NO; context.returnAway=NO; context.returnLate=NO;
    }
    if (key==0 && !moving && !context.interacting && !context.savePending &&
        !context.deferredDockFrame && geometry.frame.height>geometry.frame.width &&
        geometry.reference.height>geometry.reference.width && context.card.window &&
        PXWMRectNear(geometry.frame,PXWMFromRect(context.card.frame),1)) {
        context.returnGeometry=geometry;
        context.returnGeneration=context.generation; context.returnSerial=context->native.serial;
        context.returnEpoch=epoch; context.returnCard=context.card; context.returnWindow=context.card.window;
        context.returnParent=context.card.superview; context.returnCanvas=context.canvas;
        context.returnCarrier=context.canvas.superview; context.returnBridge=context.bridge;
        context.returnArmed=YES;
    }
    PXWMLog(context,@"continuity_armed",@{@"moving":@(moving),@"key":@(key),@"targetEpoch":@(epoch),
        @"x":@(geometry.frame.x),@"y":@(geometry.frame.y),@"w":@(geometry.frame.width),@"h":@(geometry.frame.height)});
}

static BOOL PXWMKeyboardExpansionAuthorized(PXWMContext *context) {
    NSDictionary *snapshot=PXWindowMemoryStore.shared.snapshot;
    return context && context.keyboardRestorePending && PXWMBindingIsActive(context) &&
        context.generation==context.keyboardRestoreGeneration &&
        context->native.serial==context.keyboardRestoreSerial &&
        context.continuityEpoch==context.keyboardRestoreEpoch &&
        [snapshot[@"enabled"] boolValue] &&
        [snapshot[@"epoch"] unsignedLongLongValue]==context.keyboardRestoreEpoch &&
        CACurrentMediaTime()<=context.keyboardRestoreDeadline;
}

/* A portrait return belongs to one observed card, not to an app name. The
 * anchor cannot be refreshed from a horizontal intermediate restore. */
static BOOL PXWMReturnOwns(PXWMContext *c, PXWMRect reference) {
    if (!c || !c.returnArmed || c.interacting || c.savePending || c.continuityMove ||
        c.deferredDockFrame || c.keyboardRestorePending || PXWMExpansionScope.count || !PXWMBindingIsActive(c) ||
        c.generation!=c.returnGeneration || c->native.serial!=c.returnSerial ||
        !c.returnWindow || !c.returnCarrier || !c.returnCard || !c.returnCanvas ||
        c.card!=c.returnCard || c.canvas!=c.returnCanvas || c.bridge!=c.returnBridge ||
        c.card.window!=c.returnWindow || c.canvas.window!=c.returnWindow ||
        c.canvas.superview!=c.returnCarrier || c.card.superview!=c.returnParent || !c.returnParent ||
        !PXWMRectNear(reference,c.returnGeometry.reference,1) ||
        !PXWMCardInNormalSpace(c.card) || PXWMFindCard(c.canvas)!=c.card ||
        !c.canvas.userInteractionEnabled || PXWMObject(c.bridge,@"canvas")!=c.canvas ||
        ![PXWMObject(c.bridge,@"bundleID") isEqual:c.bundle] ||
        PXWMBool(c.bridge,@"fullscreenHandoff") || PXWMBool(c.bridge,@"isHostedKeyboardVisible")) return NO;
    NSDictionary *snapshot=PXWindowMemoryStore.shared.snapshot;
    return [snapshot[@"enabled"] boolValue] &&
           [snapshot[@"epoch"] unsignedLongLongValue]==c.returnEpoch;
}

/* Called at both actual direction consumers. A coalesced 0 -> 1 -> 0
 * can invalidate continuity at setFrame before key 1 reaches TryRestore. */
static void PXWMReturnObserve(PXWMContext *c, PXWMGeometry current, unsigned key) {
    if (!c.returnArmed) return;
    if (key>1 || !PXWMReturnOwns(c,current.reference)) {
        c.returnArmed=NO; c.returnAway=NO; c.returnLate=NO; return;
    }
    if (key!=1 || c.returnAway || c.restoring || c.continuitySyncing ||
        c.measuredSourceW<=c.measuredSourceH || !c.continuityActive || c.continuityKey!=0 ||
        c.continuityGeneration!=c.generation || c.continuityEpoch!=c.returnEpoch ||
        !PXWMRectNear(current.frame,c.returnGeometry.frame,1)) return;
    c.returnAway=YES; c.returnLate=NO;
}

/* A provisional fallback must not lock out a later, source-shaped native
 * portrait. Apply the same remembered bounds as in the frame-first path.
 * Do not accept a different source event, a size change from a gesture,
 * or a stale frame from another card. No delay, polling or storage write. */
static void PXWMReturnLateFrame(PXWMContext *c, PXWMRect incoming) {
    if (!c.returnLate || c.continuityKey!=0 || c.restoring || c.continuitySyncing ||
        incoming.height<=incoming.width) return;
    PXWMGeometry anchor=c.returnGeometry;
    if (c->sourceLayout.version!=c.returnVersion || !PXWMReturnOwns(c,anchor.reference)) {
        c.returnLate=NO; return;
    }
    if (!PXWMValidGeometry((PXWMGeometry){incoming,anchor.reference}) ||
        c.measuredSourceH<=c.measuredSourceW || c.measuredSourceW<=0 ||
        fabs(incoming.width-incoming.height*c.measuredSourceW/c.measuredSourceH)>1) return;
    c.returnLate=NO;
    PXWMRect next;
    if (PXWMRestore(anchor,anchor.reference,incoming,&next) && next.height>next.width) {
        anchor.frame=next;
        c.continuityGeometry=anchor;
        c.returnGeometry=anchor;
    }
}

static BOOL PXWMContinuityReady(PXWMContext *context) {
    if (!context || !context.continuityActive || context.restoring) {
        PXWMDiagnosticReasonLog(context,PXWMLaneReady,context.restoring ? PXWMReasonRestoring : PXWMReasonInactive,NO);
        return NO;
    }
    NSDictionary *snapshot = PXWindowMemoryStore.shared.snapshot;
    PXWMGeometry current; unsigned key = 0;
    BOOL keyboardVisible=PXWMBool(context.bridge,@"isHostedKeyboardVisible");
    BOOL keyboardRestore=keyboardVisible && PXWMKeyboardExpansionAuthorized(context);
    BOOL normal = keyboardRestore ? PXWMReadGeometry(context,NO,NULL,&current,&key,YES) :
        PXWMNormalGeometry(context, &current, &key);
    BOOL identity = PXWMObject(context.bridge,@"canvas") == context.canvas &&
        [PXWMObject(context.bridge,@"bundleID") isEqual:context.bundle] &&
        PXWMFindCard(context.canvas) == context.card;
    BOOL reference = normal && PXWMRectNear(current.reference,context.continuityGeometry.reference,1);
    if (normal && context.returnArmed && key!=0) PXWMReturnObserve(context,current,key);
    BOOL transient = !normal || !context.canvas.userInteractionEnabled ||
        PXWMBool(context.bridge,@"fullscreenHandoff") ||
        PXWMBool(context.bridge,@"isHostedKeyboardVisible");
    BOOL allowed = PXWMContinuityAllowed(PXWMBindingIsActive(context),identity,
        [snapshot[@"enabled"] boolValue],context.continuityEpoch,
        [snapshot[@"epoch"] unsignedLongLongValue],context.continuityGeneration,
        context.generation,transient && !keyboardRestore,normal && key==context.continuityKey,reference);
    if (!allowed) {
        unsigned reason=!PXWMBindingIsActive(context) ? PXWMReasonBinding : !identity ? PXWMReasonIdentity :
            ![snapshot[@"enabled"] boolValue] ? PXWMReasonDisabled :
            context.continuityEpoch!=[snapshot[@"epoch"] unsignedLongLongValue] ? PXWMReasonEpoch :
            context.continuityGeneration!=context.generation ? PXWMReasonGeneration :
            transient ? PXWMReasonTransient : key!=context.continuityKey ? PXWMReasonDirection : PXWMReasonReference;
        PXWMDiagnosticReasonLog(context,PXWMLaneReady,reason,reason==PXWMReasonIdentity);
    }
    if (context.continuityEpoch != [snapshot[@"epoch"] unsignedLongLongValue] ||
        context.continuityGeneration != context.generation || ![snapshot[@"enabled"] boolValue] ||
        (normal && (!reference || key!=context.continuityKey))) {
        context.continuityActive=NO;
        context.initialTargetActive=NO;
    }
    return allowed;
}

static BOOL PXWMContentGeometryDetailed(PXWMContext *context, PXWMRect *shown,
                                       PXWMRect *expected, double *scale, CGSize *sourceOut) {
    UIView *canvas = context.canvas;
    UIView *host = PXWMObject(context.bridge,@"hostView");
    if (!canvas || ![host isKindOfClass:UIView.class] || host==canvas ||
        ![host isDescendantOfView:canvas] || !host.window || host.window!=canvas.window) {
        PXWMDiagnosticReasonLog(context,PXWMLaneContent,(!canvas || ![host isKindOfClass:UIView.class]) ?
            PXWMReasonNoHost : PXWMReasonHostTree,NO); return NO;
    }
    CGSize source = CGSizeZero;
    SEL selector = NSSelectorFromString(@"sourceSize");
    if (!PXCloneInstanceMethodMatches(context.bridge,selector,@encode(CGSize),@[])) {
        PXWMDiagnosticReasonLog(context,PXWMLaneContent,PXWMReasonNoSourceMethod,YES); return NO;
    }
    @try { source=((CGSize (*)(id,SEL))objc_msgSend)(context.bridge,selector); }
    @catch (__unused NSException *exception) {
        PXWMDiagnosticReasonLog(context,PXWMLaneContent,PXWMReasonSourceException,YES); return NO;
    }
    if (!PXWMContentFit(PXWMFromRect(canvas.bounds),source.width,source.height,expected,scale)) {
        PXWMDiagnosticReasonLog(context,PXWMLaneContent,PXWMReasonSourceSize,NO); return NO;
    }
    if (sourceOut) *sourceOut=source;
    CGRect converted=[host convertRect:host.bounds toView:canvas];
    *shown=PXWMFromRect(converted);
    if (!PXWMValidRect(*shown)) PXWMDiagnosticReasonLog(context,PXWMLaneContent,PXWMReasonConvertedRect,YES);
    return PXWMValidRect(*shown);
}
static BOOL PXWMContentGeometry(PXWMContext *context, PXWMRect *shown,
                                PXWMRect *expected, double *scale) {
    return PXWMContentGeometryDetailed(context,shown,expected,scale,NULL);
}

static double PXWMEdgePositionError(PXWMRect a,PXWMRect b) {
    return fmax(fabs(a.x-b.x),fabs(a.y-b.y));
}
static double PXWMEdgeSizeError(PXWMRect a,PXWMRect b) {
    return fmax(fabs(a.width-b.width),fabs(a.height-b.height));
}
@implementation PXWMEdgeTrace
- (void)cancelSilently {
    CADisplayLink *link=self.displayLink; self.displayLink=nil; [link invalidate];
    @synchronized([PXWMEdgeTrace class]) {
        if (self.activeCounted) {
            if (PXWMActiveEdgeTraceCount) PXWMActiveEdgeTraceCount--;
            self.activeCounted=NO;
        }
    }
}
- (void)setTargetFrame:(CGRect)frame applied:(BOOL)applied {
    if (CGRectIsNull(frame) || CGRectIsInfinite(frame) || !isfinite(frame.origin.x) ||
        !isfinite(frame.origin.y) || !isfinite(frame.size.width) || !isfinite(frame.size.height) ||
        frame.size.width<=0 || frame.size.height<=0) return;
    self.targetCard=frame; self.targetKnown=YES; self.targetApplied=applied;
}
- (void)stopWithReason:(unsigned)reason {
    if (!self.displayLink && !self.activeCounted) return;
    PXWMContext *context=self.context;
    [self cancelSilently];
    if (context.edgeExpansionTrace==self) context.edgeExpansionTrace=nil;
    if (!context || !self.sampleCount || !NSThread.isMainThread ||
        reason==PXWMEdgeTraceReasonDisabled || reason==PXWMEdgeTraceReasonInvalidContext ||
        context.generation!=self.generation || context->native.serial!=self.openSerial ||
        self.hostEpoch!=PXWindowMemoryStore.shared.hostDiagnosticEpoch || !PXWMBindingIsActive(context)) return;
    PXWMLog(context,@"edge_window_trace_summary",@{
        @"edgeTraceSchema":@1,@"phase":@(self.phase),@"traceID":@(self.traceID),
        @"traceGeneration":@(self.generation),@"traceOpenSerial":@(self.openSerial),
        @"hostEpoch":@(self.hostEpoch),@"proxyChecks":@(self.proxyChecks),@"lastProxyFlags":@(self.lastProxyFlags),
        @"finishReason":@(reason),@"targetKnown":@(self.targetKnown),
        @"targetApplied":@(self.targetApplied),@"nativeReturned":@(self.nativeReturned),
        @"sampleCount":@(self.sampleCount),@"measuredSamples":@(self.measuredSamples),
        @"unmeasuredSamples":@(self.unmeasuredSamples),
        @"geometryProbeSamples":@(self.geometryProbeSamples),
        @"geometryUnavailableSamples":@(self.geometryUnavailableSamples),
        @"hostedSurfaceKnownSamples":@(self.hostedSurfaceKnownSamples),
        @"hostedSurfaceTrueSamples":@(self.hostedSurfaceTrueSamples),
        @"sceneForegroundKnownSamples":@(self.sceneForegroundKnownSamples),
        @"sceneForegroundTrueSamples":@(self.sceneForegroundTrueSamples),
        @"hostAttachedSamples":@(self.hostAttachedSamples),
        @"hostVisibleSamples":@(self.hostVisibleSamples),
        @"hostWindowMismatchSamples":@(self.hostWindowMismatchSamples),
        @"canvasLayerPresentationSamples":@(self.canvasLayerPresentationSamples),
        @"hostLayerPresentationSamples":@(self.hostLayerPresentationSamples),
        @"lastHostedSurfaceKnown":@(self.lastHostedSurfaceKnown),
        @"lastHostedSurface":@(self.lastHostedSurface),
        @"lastSceneForegroundKnown":@(self.lastSceneForegroundKnown),
        @"lastSceneForeground":@(self.lastSceneForeground),
        @"lastHostAttached":@(self.lastHostAttached),
        @"lastHostVisible":@(self.lastHostVisible),
        @"lastHostWindowSame":@(self.lastHostWindowSame),
        @"lastCanvasLayerPresentation":@(self.lastCanvasLayerPresentation),
        @"lastHostLayerPresentation":@(self.lastHostLayerPresentation),
        @"lastWindowKeyKnown":@(self.lastWindowKeyKnown),@"lastWindowKey":@(self.lastWindowKey),
        @"remoteRenderReceiptKnown":@NO,@"displayedPixelsObserved":@NO,
        @"proxyOnlyNotRenderProof":@YES,
        @"cardPresentationSamples":@(self.cardPresentationSamples),
        @"cardPresentationMismatchSamples":@(self.cardPresentationMismatchSamples),
        @"modelContentMismatchSamples":@(self.modelContentMismatchSamples),
        @"presentedContentMismatchSamples":@(self.presentedContentMismatchSamples),
        @"clippingSamples":@(self.clippingSamples),@"canvasMismatchSamples":@(self.canvasMismatchSamples),
        @"targetSamples":@(self.targetSamples),@"targetMismatchSamples":@(self.targetMismatchSamples),
        @"settledSamples":@(self.settledSamples),@"mismatchSamples":@(self.mismatchSamples),
        @"durationMs":@(MAX(0,(CACurrentMediaTime()-self.started)*1000)),
        @"maxFrameGapMs":@(self.maxFrameGapMs),@"maxCardPositionDelta":@(self.maxCardPositionDelta),
        @"maxCardSizeDelta":@(self.maxCardSizeDelta),
        @"maxModelContentPositionDelta":@(self.maxModelContentPositionDelta),
        @"maxModelContentSizeDelta":@(self.maxModelContentSizeDelta),
        @"maxPresentedContentPositionDelta":@(self.maxPresentedContentPositionDelta),
        @"maxPresentedContentSizeDelta":@(self.maxPresentedContentSizeDelta),
        @"maxTargetPositionDelta":@(self.maxTargetPositionDelta),@"maxTargetSizeDelta":@(self.maxTargetSizeDelta),
        @"modelX":@(self.lastModelCard.origin.x),@"modelY":@(self.lastModelCard.origin.y),
        @"modelW":@(self.lastModelCard.size.width),@"modelH":@(self.lastModelCard.size.height),
        @"shownX":@(self.lastShownCard.origin.x),@"shownY":@(self.lastShownCard.origin.y),
        @"shownW":@(self.lastShownCard.size.width),@"shownH":@(self.lastShownCard.size.height),
        @"cardBoundsW":@(self.lastCardBounds.size.width),@"cardBoundsH":@(self.lastCardBounds.size.height),
        @"windowBoundsW":@(self.lastWindowBounds.width),@"windowBoundsH":@(self.lastWindowBounds.height),
        @"screenW":@(self.lastScreenBounds.width),@"screenH":@(self.lastScreenBounds.height),
        @"cardTransformA":@(self.lastCardTransform.a),@"cardTransformB":@(self.lastCardTransform.b),
        @"cardTransformC":@(self.lastCardTransform.c),@"cardTransformD":@(self.lastCardTransform.d),
        @"cardTransformTX":@(self.lastCardTransform.tx),@"cardTransformTY":@(self.lastCardTransform.ty),
        @"targetX":@(self.targetCard.origin.x),@"targetY":@(self.targetCard.origin.y),
        @"targetW":@(self.targetCard.size.width),@"targetH":@(self.targetCard.size.height),
        @"canvasW":@(self.lastCanvas.width),@"canvasH":@(self.lastCanvas.height),
        @"hostW":@(self.lastHost.width),@"hostH":@(self.lastHost.height),
        @"sourceW":@(self.lastSource.width),@"sourceH":@(self.lastSource.height),
        @"contentX":@(self.lastModelContent.x),@"contentY":@(self.lastModelContent.y),
        @"contentW":@(self.lastModelContent.width),@"contentH":@(self.lastModelContent.height),
        @"expectedX":@(self.lastModelExpected.x),@"expectedY":@(self.lastModelExpected.y),
        @"expectedW":@(self.lastModelExpected.width),@"expectedH":@(self.lastModelExpected.height),
        @"presentedContentX":@(self.lastPresentedContent.x),@"presentedContentY":@(self.lastPresentedContent.y),
        @"presentedContentW":@(self.lastPresentedContent.width),@"presentedContentH":@(self.lastPresentedContent.height),
        @"presentedExpectedX":@(self.lastPresentedExpected.x),@"presentedExpectedY":@(self.lastPresentedExpected.y),
        @"presentedExpectedW":@(self.lastPresentedExpected.width),@"presentedExpectedH":@(self.lastPresentedExpected.height),
        @"persistentFault":@(self.persistentFault),@"traceCapture":@(self.phase==2 || self.phase==3),
        @"diagIncident":@NO});
}
- (void)sample:(CADisplayLink *)displayLink {
    if (!NSThread.isMainThread || !displayLink || displayLink!=self.displayLink) return;
    PXWMContext *context=self.context;
    if (!context) { [self cancelSilently]; return; }
    if (!self.hostEpoch || self.hostEpoch!=PXWindowMemoryStore.shared.hostDiagnosticEpoch) {
        [self stopWithReason:PXWMEdgeTraceReasonDisabled]; return;
    }
    if (context.edgeExpansionTrace!=self || context.generation!=self.generation ||
        context->native.serial!=self.openSerial || !PXWMBindingIsActive(context)) {
        [self stopWithReason:PXWMEdgeTraceReasonInvalidContext]; return;
    }
    CFTimeInterval now=CACurrentMediaTime();
    double elapsed=(now-self.started)*1000;
    if (!PXWMEdgeTraceMaySample((unsigned)self.sampleCount,elapsed)) {
        [self stopWithReason:self.sampleCount>=PXWMEdgeTraceSampleLimit ?
            PXWMEdgeTraceReasonSampleCap : PXWMEdgeTraceReasonDuration]; return;
    }
    if (self.sampleCount) self.maxFrameGapMs=fmax(self.maxFrameGapMs,(now-self.lastTick)*1000);
    self.lastTick=now; self.sampleCount++;
    UIView *canvas=context.canvas,*card=context.card ?: PXWMFindCard(canvas);
    unsigned hostReadError=0;
    UIView *host=PXWMHostObject(context.bridge,@"hostView",&hostReadError);
    BOOL checkHost=self.sampleCount==1 || (self.sampleCount%PXWMHostCheckStride)==0;
    if (checkHost) {
        unsigned f=PXWMHostFlags(context,canvas,card,host)|hostReadError;
        if (!(f&PXWHOwner) || self.displayLink!=displayLink || context.edgeExpansionTrace!=self ||
            context.generation!=self.generation || context->native.serial!=self.openSerial ||
            !PXWMBindingIsActive(context)) {
            [self stopWithReason:PXWMEdgeTraceReasonInvalidContext]; return;
        }
        self.proxyChecks++; self.lastProxyFlags=f;
        self.lastHostedSurfaceKnown=(f&PXWHSurfaceKnown)!=0;
        self.lastHostedSurface=(f&PXWHSurface)!=0;
        self.lastSceneForegroundKnown=(f&PXWHForegroundKnown)!=0;
        self.lastSceneForeground=(f&PXWHForeground)!=0;
        self.lastHostWindowSame=(f&PXWHSameWindow)!=0;
        self.lastHostAttached=(f&PXWHHostPath)==PXWHHostPath;
        self.lastHostVisible=(f&PXWHVisible)!=0;
        self.lastCanvasLayerPresentation=(f&PXWHCanvasLayer)!=0;
        self.lastHostLayerPresentation=(f&PXWHHostLayer)!=0;
        self.lastWindowKeyKnown=card.window!=nil; self.lastWindowKey=card.window.isKeyWindow;
        if (self.lastHostedSurfaceKnown) self.hostedSurfaceKnownSamples++;
        if (self.lastHostedSurface) self.hostedSurfaceTrueSamples++;
        if (self.lastSceneForegroundKnown) self.sceneForegroundKnownSamples++;
        if (self.lastSceneForeground) self.sceneForegroundTrueSamples++;
        if (self.lastHostAttached) self.hostAttachedSamples++;
        if (self.lastHostVisible) self.hostVisibleSamples++;
        if ((f&(PXWHCanvasWindow|PXWHHostWindow))==(PXWHCanvasWindow|PXWHHostWindow) && !self.lastHostWindowSame)
            self.hostWindowMismatchSamples++;
        if (self.lastCanvasLayerPresentation) self.canvasLayerPresentationSamples++;
        if (self.lastHostLayerPresentation) self.hostLayerPresentationSamples++;
    }
    if (!canvas || !card) { self.unmeasuredSamples++; return; }
    CGRect model=card.layer.frame;
    CALayer *presentation=card.layer.presentationLayer;
    CGRect shown=presentation ? presentation.frame : model;
    self.lastModelCard=model; self.lastShownCard=shown;
    self.lastCardBounds=card.bounds;
    self.lastCardTransform=card.transform;
    self.lastScreenBounds=UIScreen.mainScreen.bounds.size;
    self.lastWindowBounds=card.window ? card.window.bounds.size : CGSizeZero;
    BOOL cardTween=NO;
    if (presentation) {
        self.cardPresentationSamples++;
        double px=fmax(fabs(model.origin.x-shown.origin.x),fabs(model.origin.y-shown.origin.y));
        double sz=fmax(fabs(model.size.width-shown.size.width),fabs(model.size.height-shown.size.height));
        self.maxCardPositionDelta=fmax(self.maxCardPositionDelta,px);
        self.maxCardSizeDelta=fmax(self.maxCardSizeDelta,sz);
        cardTween=px>1 || sz>1;
        if (cardTween) self.cardPresentationMismatchSamples++;
    }
    BOOL geometrySample=self.phase==2 || self.phase==3 || checkHost;
    if (!geometrySample) {
        if (self.sampleCount>=PXWMEdgeTraceSampleLimit)
            [self stopWithReason:PXWMEdgeTraceReasonSampleCap];
        return;
    }
    self.geometryProbeSamples++;
    if (self.phase>=2 && self.targetKnown) {
        self.targetSamples++;
        double px=fmax(fabs(model.origin.x-self.targetCard.origin.x),fabs(model.origin.y-self.targetCard.origin.y));
        double sz=fmax(fabs(model.size.width-self.targetCard.size.width),fabs(model.size.height-self.targetCard.size.height));
        self.maxTargetPositionDelta=fmax(self.maxTargetPositionDelta,px);
        self.maxTargetSizeDelta=fmax(self.maxTargetSizeDelta,sz);
        if (px>1 || sz>1) self.targetMismatchSamples++;
    }
    PXWMRect content={0},expected={0}; CGSize source=CGSizeZero; double scale=0;
    BOOL measured=PXWMContentGeometryDetailed(context,&content,&expected,&scale,&source);
    PXWMRect shownContent={0},shownExpected={0}; BOOL shownMeasured=NO;
    BOOL contentMismatch=NO,shownMismatch=NO,clipped=NO,canvasMismatch=NO;
    if (measured) {
        self.measuredSamples++; contentMismatch=!PXWMRectNear(content,expected,1);
        self.lastModelContent=content; self.lastModelExpected=expected;
        self.lastCanvas=canvas.bounds.size; self.lastSource=source;
        if ([host isKindOfClass:UIView.class]) self.lastHost=host.bounds.size;
        double px=PXWMEdgePositionError(content,expected),sz=PXWMEdgeSizeError(content,expected);
        self.maxModelContentPositionDelta=fmax(self.maxModelContentPositionDelta,px);
        self.maxModelContentSizeDelta=fmax(self.maxModelContentSizeDelta,sz);
        if (contentMismatch) self.modelContentMismatchSamples++;
        CGRect bounds=canvas.bounds;
        clipped=content.x<bounds.origin.x-1 || content.y<bounds.origin.y-1 ||
            content.x+content.width>CGRectGetMaxX(bounds)+1 || content.y+content.height>CGRectGetMaxY(bounds)+1;
        if (clipped) self.clippingSamples++;
        canvasMismatch=fabs(canvas.bounds.size.width-card.bounds.size.width)>1 ||
            fabs(canvas.bounds.size.height-card.bounds.size.height)>1;
        if (canvasMismatch) self.canvasMismatchSamples++;
        if ([host isKindOfClass:UIView.class] && host!=canvas && [host isDescendantOfView:canvas] &&
            host.window && host.window==canvas.window) {
            CALayer *canvasLayer=canvas.layer.presentationLayer ?: canvas.layer;
            CALayer *hostLayer=host.layer.presentationLayer ?: host.layer;
            CGRect rect=[hostLayer convertRect:hostLayer.bounds toLayer:canvasLayer];
            shownContent=PXWMFromRect(rect); double fitScale=0;
            shownMeasured=PXWMContentFit(PXWMFromRect(canvasLayer.bounds),source.width,source.height,
                                           &shownExpected,&fitScale) && PXWMValidRect(shownContent);
            if (shownMeasured) {
                shownMismatch=!PXWMRectNear(shownContent,shownExpected,1);
                self.lastPresentedContent=shownContent; self.lastPresentedExpected=shownExpected;
            }
        }
        if (shownMeasured) {
            double pxShown=PXWMEdgePositionError(shownContent,shownExpected);
            double szShown=PXWMEdgeSizeError(shownContent,shownExpected);
            self.maxPresentedContentPositionDelta=fmax(self.maxPresentedContentPositionDelta,pxShown);
            self.maxPresentedContentSizeDelta=fmax(self.maxPresentedContentSizeDelta,szShown);
            if (shownMismatch) self.presentedContentMismatchSamples++;
        }
    } else { self.unmeasuredSamples++; self.geometryUnavailableSamples++; }
    BOOL targetMismatch=self.phase>=2 && self.targetApplied && self.targetKnown &&
        !PXWMRectNear(PXWMFromRect(model),PXWMFromRect(self.targetCard),1);
    BOOL mismatch=contentMismatch || shownMismatch || clipped || canvasMismatch || targetMismatch;
    if (mismatch) self.mismatchSamples++;
    BOOL settled=measured && !contentMismatch && (!shownMeasured || !shownMismatch) && !clipped &&
        !canvasMismatch && !cardTween && !targetMismatch;
    if (settled) self.settledSamples++;
    if (mismatch && !cardTween) {
        if (self.consecutiveMismatchSamples<NSUIntegerMax) self.consecutiveMismatchSamples++;
    } else self.consecutiveMismatchSamples=0;
    self.persistentFault=self.persistentFault || (self.phase==3 &&
        (clipped || canvasMismatch || (self.targetApplied && targetMismatch) ||
         self.consecutiveMismatchSamples>=3));
    (void)scale;
    if (self.sampleCount>=PXWMEdgeTraceSampleLimit)
        [self stopWithReason:PXWMEdgeTraceReasonSampleCap];
}
@end
static void PXWMScheduleExpansionProbe(PXWMContext *context,unsigned phase) {
    if (!NSThread.isMainThread || !context ||
        ![PXWindowMemoryStore.shared.snapshot[@"diagnostics"] boolValue]) return;
    uint64_t epoch=PXWindowMemoryStore.shared.hostDiagnosticEpoch;
    if (!epoch || !PXWMBindingIsActive(context)) return;
    PXWMStopExpansionProbe(context,PXWMEdgeTraceReasonReplaced);
    UIView *card=context.card ?: PXWMFindCard(context.canvas);
    if (!card || !context.canvas) {
        PXWMLog(context,@"edge_window_trace_unavailable",@{@"edgeTraceSchema":@1,@"phase":@(phase)});
        return;
    }
    PXWMEdgeTrace *trace=[PXWMEdgeTrace new]; trace.context=context; trace.phase=phase; trace.hostEpoch=epoch;
    trace.generation=context.generation; trace.openSerial=context->native.serial;
    trace.started=CACurrentMediaTime(); trace.targetCard=CGRectZero;
    if (++PXWMNextEdgeTraceID==0) ++PXWMNextEdgeTraceID;
    trace.traceID=PXWMNextEdgeTraceID;
    BOOL acquired=NO;
    @synchronized([PXWMEdgeTrace class]) {
        if (PXWMActiveEdgeTraceCount<PXWMDiagnosticEdgeTraceLimit) {
            PXWMActiveEdgeTraceCount++; trace.activeCounted=YES; acquired=YES;
        }
    }
    if (!acquired) {
        PXWMLog(context,@"edge_window_trace_unavailable",@{@"edgeTraceSchema":@1,
            @"phase":@(phase),@"reason":@1,@"activeLimit":@(PXWMDiagnosticEdgeTraceLimit)});
        return;
    }
    context.edgeExpansionTrace=trace;
    CALayer *p=card.layer.presentationLayer; CGRect model=card.layer.frame,shown=p ? p.frame : model;
    UIWindow *window=card.window; CGAffineTransform transform=card.transform;
    CGSize windowSize=window ? window.bounds.size : CGSizeZero;
    PXWMLog(context,@"edge_window_trace_started",@{
        @"edgeTraceSchema":@1,@"phase":@(phase),@"traceID":@(trace.traceID),@"hostEpoch":@(epoch),
        @"traceGeneration":@(trace.generation),@"traceOpenSerial":@(trace.openSerial),
        @"sampleLimit":@(PXWMEdgeTraceSampleLimit),@"durationLimitMs":@(PXWMEdgeTraceDurationMs),
        @"startModelX":@(model.origin.x),@"startModelY":@(model.origin.y),
        @"startModelW":@(model.size.width),@"startModelH":@(model.size.height),
        @"startShownX":@(shown.origin.x),@"startShownY":@(shown.origin.y),
        @"startShownW":@(shown.size.width),@"startShownH":@(shown.size.height),
        @"startCardBoundsW":@(card.bounds.size.width),@"startCardBoundsH":@(card.bounds.size.height),
        @"startCardTransformA":@(transform.a),@"startCardTransformB":@(transform.b),
        @"startCardTransformC":@(transform.c),@"startCardTransformD":@(transform.d),
        @"startCardTransformTX":@(transform.tx),@"startCardTransformTY":@(transform.ty),
        @"startCanvasW":@(context.canvas.bounds.size.width),@"startCanvasH":@(context.canvas.bounds.size.height),
        @"startWindowW":@(windowSize.width),@"startWindowH":@(windowSize.height),
        @"screenW":@(UIScreen.mainScreen.bounds.size.width),@"screenH":@(UIScreen.mainScreen.bounds.size.height)});
    CADisplayLink *link=[CADisplayLink displayLinkWithTarget:trace selector:@selector(sample:)];
    trace.displayLink=link; [link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}
static void PXWMStopExpansionProbe(PXWMContext *context,unsigned reason) {
    PXWMEdgeTrace *trace=context.edgeExpansionTrace; if (trace) [trace stopWithReason:reason];
}
static BOOL PXWMReconcileRuntimeFrame(PXWMContext *context) {
    if (!PXWMContinuityReady(context) || context.interacting || context.savePending ||
        context.continuitySyncing) {
        PXWMDiagnosticReasonLog(context,PXWMLaneReconcile,context.interacting ? PXWMReasonInteracting :
            context.savePending ? PXWMReasonSavePending : context.continuitySyncing ? PXWMReasonSyncing : PXWMReasonInactive,NO);
        return NO;
    }
    UIView *card=context.card;
    PXWMRect actual=PXWMFromRect(card.frame),target=context.continuityGeometry.frame;
    if (PXWMRectNear(actual,target,0.5)) return NO;
    context.restoring=YES;
    @try {
        [UIView performWithoutAnimation:^{
            card.frame=PXWMToRect(target);
            [card setNeedsLayout]; [card layoutIfNeeded];
        }];
    } @finally { context.restoring=NO; }
    PXWMLog(context,@"runtime_geometry_reconciled",
        @{@"diagIncident":@YES,@"fromX":@(actual.x),@"fromY":@(actual.y),@"fromW":@(actual.width),@"fromH":@(actual.height),
          @"toX":@(target.x),@"toY":@(target.y),@"toW":@(target.width),@"toH":@(target.height)});
    return YES;
}

/* Pin the complete view/bridge ticket across the queued callback, including
 * the native carrier between card and canvas. A reparented same-bundle canvas
 * is not the old repair target. */
static BOOL PXWMContentSyncOwns(PXWMContext *c, UIView *card, UIView *canvas,
                                UIView *carrier, id bridge, UIWindow *window,
                                NSUInteger generation, uint64_t serial, uint64_t epoch) {
    return c && card && canvas && carrier && bridge && window && c.generation==generation &&
        PXWMContentSyncMayLayout(c.savePending,c.interacting,c.continuityMove) &&
        c->native.serial==serial && c.continuityEpoch==epoch &&
        c.card==card && c.canvas==canvas && c.bridge==bridge && canvas.superview==carrier &&
        card.window==window && canvas.window==window && PXWMFindCard(canvas)==card &&
        PXWMObject(bridge,@"canvas")==canvas &&
        [PXWMObject(bridge,@"bundleID") isEqual:c.bundle] && PXWMContinuityReady(c);
}

/* alpha511: card -> full-size UIView carrier (flex W/H) -> UIView canvas
 * (flex W/H), then the scene content. Accept a direct canvas too, but never
 * infer an arbitrary descendant or change layout flags/classes to make it fit. */
static UIView *PXWMCanvasCarrier(PXWMContext *c) {
    UIView *card=c.card,*canvas=c.canvas,*carrier=canvas.superview;
    if (!card || !canvas || !carrier) return nil;
    if (carrier==card) return card;
    UIViewAutoresizing flex=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    if (carrier.superview!=card || ![carrier isMemberOfClass:UIView.class] ||
        ![canvas isMemberOfClass:UIView.class] ||
        carrier.autoresizingMask!=flex || canvas.autoresizingMask!=flex ||
        !CGAffineTransformIsIdentity(carrier.transform)) return nil;
    return carrier;
}

static BOOL PXWMCanvasMatchesCard(PXWMContext *c) {
    UIView *card=c.card,*canvas=c.canvas,*carrier=PXWMCanvasCarrier(c);
    if (!carrier || !CGAffineTransformIsIdentity(canvas.transform)) return NO;
    BOOL carrierMatches=carrier==card ||
        PXWMCanvasGeometryMatches(PXWMFromRect(card.bounds),PXWMFromRect(carrier.bounds),
                                   PXWMFromRect(carrier.frame));
    return carrierMatches &&
        PXWMCanvasGeometryMatches(PXWMFromRect(carrier.bounds),PXWMFromRect(canvas.bounds),
                                   PXWMFromRect(canvas.frame));
}

/* Try original card layout first, then its verified full-card carrier/canvas
 * in parent-before-child order. Never touch the card/content transforms,
 * interaction, clipping, autosizing flags, or any unrecognized view tree. */
static BOOL PXWMRepairHostedCanvas(PXWMContext *c, UIView *card, UIView *canvas,
                                   UIView *carrier, id bridge, UIWindow *window,
                                   NSUInteger generation, uint64_t serial, uint64_t epoch) {
    if (!PXWMContentSyncOwns(c,card,canvas,carrier,bridge,window,generation,serial,epoch) ||
        PXWMCanvasCarrier(c)!=carrier) return NO;
    BOOL repaired=NO;
    NSArray<UIView *> *surfaces=carrier==card ? @[canvas] : @[carrier,canvas];
    /* Validate both layers before changing either. A nonzero/inset canvas
     * must not cause a partial write to its otherwise plausible carrier. */
    for (UIView *surface in surfaces) {
        CGRect b=surface.bounds,f=surface.frame;
        UIView *parent=surface.superview;
        if (PXWMKeyboardExpansionAuthorized(c) &&
            !PXWMCanvasGeometryMatches(PXWMFromRect(parent.bounds),PXWMFromRect(b),PXWMFromRect(f)) &&
            !PXWMCanvasWasDockScaled(PXWMFromRect(parent.bounds),PXWMFromRect(b),PXWMFromRect(f))) {
            PXWMLog(c,@"keyboard_expansion_canvas_shape_rejected",@{@"layer":@(surface==canvas?2:1)});
            return NO;
        }
        if (!CGAffineTransformIsIdentity(surface.transform) ||
            !PXWMValidRect(PXWMFromRect(b)) || !PXWMValidRect(PXWMFromRect(f)) ||
            fabs(b.origin.x)>0.001 || fabs(b.origin.y)>0.001 ||
            fabs(f.origin.x-surface.superview.bounds.origin.x)>1 ||
            fabs(f.origin.y-surface.superview.bounds.origin.y)>1) return NO;
    }
    for (UIView *surface in surfaces) {
        BOOL owns=PXWMContentSyncOwns(c,card,canvas,carrier,bridge,window,generation,serial,epoch);
        if (!owns || PXWMCanvasCarrier(c)!=carrier) return NO;
        UIView *parent=surface==carrier ? card : carrier;
        PXWMCanvasRepairGate gate={
            .ready=owns, .sameObjects=owns, .normalSpace=PXWMCardInNormalSpace(card),
            .nativeExpansion=PXWMExpansionScope.count>0, .deferred=c.deferredDockFrame,
            .interacting=c.interacting, .savePending=c.savePending,
            .directChild=surface.superview==parent,
            .canvasIdentity=CGAffineTransformIsIdentity(surface.transform),
            .frameAtTarget=PXWMRectNear(PXWMFromRect(card.frame),c.continuityGeometry.frame,0.5)
        };
        PXWMRect target;
        if (!PXWMCanvasRepairTarget(gate,PXWMFromRect(parent.bounds),PXWMFromRect(surface.bounds),
                                    PXWMFromRect(surface.frame),&target)) continue;
        [UIView performWithoutAnimation:^{
            surface.frame=PXWMToRect(target);
            if (!PXWMContentSyncMayLayout(c.savePending,c.interacting,c.continuityMove)) return;
            [surface setNeedsLayout];
            if (!PXWMContentSyncMayLayout(c.savePending,c.interacting,c.continuityMove)) return;
            [surface layoutIfNeeded];
        }];
        repaired=YES;
    }
    return repaired &&
        PXWMContentSyncOwns(c,card,canvas,carrier,bridge,window,generation,serial,epoch) &&
        PXWMCanvasMatchesCard(c);
}

static void PXWMQueueContentSync(PXWMContext *context) {
    if (!context || (context.continuityScheduled && context.continuityScheduleGeneration==context.generation) ||
        context.continuitySyncing || context.restoring ||
        !PXWMContentSyncMayLayout(context.savePending,context.interacting,context.continuityMove) ||
        !PXWMContinuityReady(context) || !PXWMOriginalLayout) {
        unsigned reason=context.continuityScheduled ? PXWMReasonQueued : context.continuitySyncing ? PXWMReasonSyncing :
            context.restoring ? PXWMReasonRestoring : context.savePending ? PXWMReasonSavePending :
            !context.continuityActive ? PXWMReasonInactive :
            !PXWMOriginalLayout ? PXWMReasonNoLayout : context.interacting ? PXWMReasonResize : PXWMReasonTransient;
        PXWMDiagnosticReasonLog(context,PXWMLaneQueue,reason,reason==PXWMReasonNoLayout); return;
    }
    PXWMRect shown,expected; double scale=0;
    if (!PXWMContentGeometry(context,&shown,&expected,&scale)) return;
    BOOL canvasMatches=PXWMCanvasMatchesCard(context);
    BOOL outerMatches=PXWMRectNear(PXWMFromRect(context.card.frame),context.continuityGeometry.frame,1);
    if (PXWMRestoredContentMatches(outerMatches,canvasMatches,YES,shown,expected)) return;
    NSString *syncKey=[NSString stringWithFormat:@"%llu/%lu/%@/%@/%.4f/%@",
        (unsigned long long)context.continuityEpoch,(unsigned long)context.generation,
        NSStringFromCGRect(context.card.bounds),NSStringFromCGRect(context.canvas.bounds),
        scale,NSStringFromCGRect(PXWMToRect(expected))];
    if (![context.continuitySyncKey isEqual:syncKey]) {
        context.continuitySyncKey=syncKey; context.continuitySyncAttempts=0;
    }
    if (context.continuityBudgetGeneration!=context.generation) {
        context.continuityBudgetGeneration=context.generation;
        context.continuityBudgetAttempts=0;
    }
    if (!PXWMContentSyncMayAttempt((unsigned)context.continuitySyncAttempts,
                                  (unsigned)context.continuityBudgetAttempts)) {
        PXWMDiagnosticReasonLog(context,PXWMLaneQueue,PXWMReasonBudget,YES); return;
    }
    context.continuityScheduled=YES;
    NSUInteger generation=context.generation;
    context.continuityScheduleGeneration=generation;
    NSDictionary *diagnosticTicket=@{@"appHash":@(PXWMAppHash(context.bundle)),
        @"openSerial":@(context->native.serial),@"generation":@(generation),
        @"epoch":@(context.continuityEpoch)};
    PXWMLog(context,@"content_sync_queued",@{@"diagIncident":@YES,@"attempts":@(context.continuitySyncAttempts),
        @"totalAttempts":@(context.continuityBudgetAttempts),@"expectedW":@(expected.width),@"expectedH":@(expected.height)});
    __weak PXWMContext *weakContext=context;
    __weak UIView *queuedCard=context.card,*queuedCanvas=context.canvas,*queuedCarrier=context.canvas.superview;
    __weak id queuedBridge=context.bridge;
    __weak UIWindow *queuedWindow=context.card.window;
    uint64_t queuedSerial=context->native.serial,queuedEpoch=context.continuityEpoch;
    /* One coalesced next-main-turn correction per observed layout change.
     * This is not a polling loop; probes are read-only and never call this. */
    dispatch_async(dispatch_get_main_queue(), ^{
        PXWMContext *current=weakContext;
        if (!current) {
            [PXWindowMemoryStore.shared diagnostic:@"content_sync_context_released" details:diagnosticTicket]; return;
        }
        if (current.continuityScheduleGeneration==generation) current.continuityScheduled=NO;
        UIView *card=queuedCard,*canvas=queuedCanvas,*carrier=queuedCarrier;
        id bridge=queuedBridge; UIWindow *window=queuedWindow;
        if (current.generation!=generation || current.continuitySyncing ||
            !PXWMContentSyncOwns(current,card,canvas,carrier,bridge,window,generation,queuedSerial,queuedEpoch)) {
            PXWMDiagnosticReasonLog(current,PXWMLaneCallback,current.generation!=generation ? PXWMReasonGeneration :
                current.continuitySyncing ? PXWMReasonSyncing : current.savePending ? PXWMReasonSavePending :
                current.interacting ? PXWMReasonResize : PXWMReasonTransient,NO);
            return;
        }
        PXWMRect before,target; double expectedScale=0;
        if (!PXWMContentGeometry(current,&before,&target,&expectedScale)) return;
        BOOL canvasStillMatches=PXWMCanvasMatchesCard(current);
        BOOL outerStillMatches=PXWMRectNear(PXWMFromRect(card.frame),current.continuityGeometry.frame,1);
        if (PXWMRestoredContentMatches(outerStillMatches,canvasStillMatches,YES,before,target)) {
            PXWMLog(current,@"content_sync_already_matched",@{@"queuedGeneration":@(generation)}); return;
        }
        if (![current.continuitySyncKey isEqual:syncKey] ||
            !PXWMContentSyncMayAttempt((unsigned)current.continuitySyncAttempts,
                                      (unsigned)current.continuityBudgetAttempts)) {
            PXWMDiagnosticReasonLog(current,PXWMLaneCallback,
                ![current.continuitySyncKey isEqual:syncKey] ? PXWMReasonChangedTarget : PXWMReasonBudget,YES); return;
        }
        /* A source/geometry getter can synchronously end a gesture. Do not
         * charge the retry budget or request layout on an unsettled window. */
        if (!PXWMContentSyncMayLayout(current.savePending,current.interacting,current.continuityMove)) return;
        current.continuitySyncAttempts++; current.continuityBudgetAttempts++;
        current.continuitySyncing=YES;
        BOOL canvasRepaired=NO;
        @try {
            [card setNeedsLayout];
            if (!PXWMContentSyncMayLayout(current.savePending,current.interacting,current.continuityMove)) return;
            [card layoutIfNeeded];
            canvasRepaired=PXWMRepairHostedCanvas(current,card,canvas,carrier,bridge,window,
                                                   generation,queuedSerial,queuedEpoch);
            /* Layout may synchronously close/repark/rebind the host. Recheck
             * after both layout boundaries, before invoking its content bridge. */
            if (!PXWMContentSyncOwns(current,card,canvas,carrier,bridge,window,generation,queuedSerial,queuedEpoch)) return;
            PXWMOriginalLayout(bridge,NSSelectorFromString(@"layoutHost"));
        } @finally { current.continuitySyncing=NO; }
        if (!PXWMContentSyncOwns(current,card,canvas,carrier,bridge,window,generation,queuedSerial,queuedEpoch)) return;
        PXWMRect after={0},afterTarget={0}; double afterScale=0;
        BOOL measured=PXWMContentGeometry(current,&after,&afterTarget,&afterScale);
        BOOL finalCanvasMatches=PXWMCanvasMatchesCard(current);
        BOOL finalOuterMatches=PXWMRectNear(PXWMFromRect(card.frame),current.continuityGeometry.frame,1);
        BOOL restored=PXWMRestoredContentMatches(finalOuterMatches,finalCanvasMatches,measured,after,afterTarget);
        PXWMLog(current,@"content_layout_reconciled",
            @{@"beforeX":@(before.x),@"beforeY":@(before.y),
              @"beforeW":@(before.width),@"beforeH":@(before.height),
              @"expectedW":@(target.width),@"expectedH":@(target.height),
              @"measured":@(measured),@"matches":@(restored),
              @"outerMatches":@(finalOuterMatches),@"canvasMatches":@(finalCanvasMatches),
              @"canvasRepaired":@(canvasRepaired),
              @"afterX":@(measured ? after.x : 0),@"afterY":@(measured ? after.y : 0),
              @"afterW":@(measured ? after.width : 0),@"afterH":@(measured ? after.height : 0),
              @"attempts":@(current.continuitySyncAttempts),@"totalAttempts":@(current.continuityBudgetAttempts),
              @"diagIncident":@(!restored)});
        if (restored && PXWMKeyboardExpansionAuthorized(current)) current.keyboardRestorePending=NO;
        PXWMProbeContentGeometry(current,6);
    });
}

static void PXWMVerifyRestore(PXWMContext *context, PXWMRect restored, unsigned key, uint64_t epoch) {
    NSUInteger expectedGeneration = context.generation;
    BOOL watchReturn=key==0 && context.returnLate && context.returnArmed;
    uint64_t watchedVersion=context.returnVersion;
    __weak PXWMContext *weakContext = context;
    __weak UIView *verifiedCard=context.card,*verifiedCanvas=context.canvas,*verifiedCarrier=context.canvas.superview;
    __weak id verifiedBridge=context.bridge;
    __weak UIWindow *verifiedWindow=context.card.window;
    uint64_t verifiedSerial=context->native.serial;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,250*NSEC_PER_MSEC),dispatch_get_main_queue(), ^{
        PXWMContext *check = weakContext;
        if (!PXWMBindingIsActive(check) || check.generation != expectedGeneration ||
            check.interacting || check.savePending || check.key != key ||
            check->native.serial!=verifiedSerial || check.card!=verifiedCard ||
            check.canvas!=verifiedCanvas || check.bridge!=verifiedBridge ||
            !verifiedCarrier || verifiedCanvas.superview!=verifiedCarrier ||
            !verifiedWindow || verifiedCard.window!=verifiedWindow ||
            verifiedCanvas.window!=verifiedWindow ||
            PXWMObject(verifiedBridge,@"canvas")!=verifiedCanvas ||
            ![PXWMObject(verifiedBridge,@"bundleID") isEqual:check.bundle] ||
            [PXWindowMemoryStore.shared.snapshot[@"epoch"] unsignedLongLongValue] != epoch) return;
        PXWMGeometry later;
        unsigned laterKey = 0;
        BOOL allowKeyboard=PXWMKeyboardExpansionAuthorized(check) &&
            PXWMBool(check.bridge,@"isHostedKeyboardVisible");
        BOOL normal = allowKeyboard ? PXWMReadGeometry(check,NO,NULL,&later,&laterKey,YES) :
            PXWMNormalGeometry(check, &later, &laterKey);
        /* A single admitted late frame may replace the provisional target.
         * Compare to the approved geometry, never to the observed later frame. */
        PXWMRect verificationTarget=restored;
        if (watchReturn) {
            if (!check.returnArmed || check.returnAway || !check.continuityActive ||
                check.returnVersion!=watchedVersion || check->sourceLayout.version!=watchedVersion ||
                (normal && !PXWMReturnOwns(check,later.reference))) return;
            if (!check.returnLate) verificationTarget=check.returnGeometry.frame;
        }
        BOOL outerMatches = normal && laterKey == key && fabs(later.frame.x-verificationTarget.x)<1 &&
            fabs(later.frame.y-verificationTarget.y)<1 && fabs(later.frame.width-verificationTarget.width)<1 &&
            fabs(later.frame.height-verificationTarget.height)<1;
        PXWMRect content={0},expected={0}; double scale=0;
        BOOL measured=normal && PXWMContentGeometry(check,&content,&expected,&scale);
        BOOL canvasMatches=PXWMCanvasMatchesCard(check);
        BOOL stable=PXWMRestoredContentMatches(outerMatches,canvasMatches,measured,content,expected);
        PXWMLog(check, !normal ? @"restore_postlayout_geometry_pending" :
                (stable ? @"restore_postlayout_geometry_verified" : @"restore_postlayout_geometry_changed"),
                @{@"normal":@(normal),@"matches":@(stable),@"gate":@(check.geometryGate),
                  @"outerMatches":@(outerMatches),@"canvasMatches":@(canvasMatches),
                  @"contentMeasured":@(measured),@"diagIncident":@(normal && !stable)});
    });
}

/* Do not read Swift dockedHosts/activeBridge fields. The bound bridge/canvas
 * identity is enough: native parking leaves this existing card transformed in
 * a separate dock window; the original expansion reuses that same card. */
static BOOL PXWMIsParked(PXWMContext *context, BOOL allowKeyboard) {
    if (!PXWMBindingIsActive(context) || context.interacting || context.savePending ||
        PXWMObject(context.bridge, @"canvas") != context.canvas ||
        ![PXWMObject(context.bridge, @"bundleID") isEqual:context.bundle] ||
        PXWMBool(context.bridge, @"fullscreenHandoff") ||
        (PXWMBool(context.bridge, @"isHostedKeyboardVisible") && !allowKeyboard)) return NO;
    UIView *card = PXWMFindCard(context.canvas);
    UIWindow *window = card.window;
    if (!card || !window || window.screen != UIScreen.mainScreen) return NO;
    context.card = card;
    CGSize host = window.bounds.size, screen = UIScreen.mainScreen.bounds.size;
    BOOL smallWindow = fabs(fmin(host.width,host.height)-fmin(screen.width,screen.height)) > 3 ||
                       fabs(fmax(host.width,host.height)-fmax(screen.width,screen.height)) > 3;
    return smallWindow || !CGAffineTransformIsIdentity(card.transform);
}

/* The vendor keeps the dock controls in a separate, normally transparent
 * UIWindow. When a hosted scene becomes key after a two-dock side swap, UIKit
 * can order that app window ahead of an equal-level handle window: taps inside
 * the scaled card then land in app content, not the existing PXDock recognizer.
 * Keep the real handle window just above the parked scene windows (but below
 * app/system alerts). PXHandleWindow's native hitTest remains the pass-through
 * policy outside its own controls. Never make it key or synthesize a touch. */
static const void *PXWMDockControlBaseLevelKey = &PXWMDockControlBaseLevelKey;
static void PXWMRefreshDockControlLevel(void) {
    if (!NSThread.isMainThread || !PXWMContexts || !PXUQPanelOwner) return;
    UIWindow *control = PXWMObject(PXUQPanelOwner, @"handleWindow");
    if (![control isKindOfClass:UIWindow.class] || control.screen != UIScreen.mainScreen) return;
    NSNumber *saved = objc_getAssociatedObject(control, PXWMDockControlBaseLevelKey);
    CGFloat base = saved ? saved.doubleValue : control.windowLevel;
    BOOL parked = NO;
    CGFloat highestHost = -CGFLOAT_MAX;
    NSHashTable<PXWMContext *> *contexts = PXWMContexts;
    if (contexts.allObjects.count > 32) return;
    for (PXWMContext *context in contexts.allObjects) {
        if (!context.visibilityParkPending || !context.visibilityParkSettled || !PXWMIsParked(context, NO)) continue;
        UIWindow *host = context.card.window;
        if (!host || host.hidden || host.alpha <= 0.1 || host.screen != UIScreen.mainScreen) continue;
        parked = YES;
        highestHost = fmax(highestHost, host.windowLevel);
    }
    if (!parked) {
        if (!saved) return;
        control.windowLevel = base;
        objc_setAssociatedObject(control, PXWMDockControlBaseLevelKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if (!saved) objc_setAssociatedObject(control, PXWMDockControlBaseLevelKey, @(base),
                                         OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    // Alert-level windows own their overlays. Do not compete with them.
    if (highestHost >= UIWindowLevelAlert - 1) return;
    CGFloat target = fmax(base, highestHost + 1);
    if (target < UIWindowLevelAlert && control.windowLevel < target)
        control.windowLevel = target;
}

static NSArray<PXWMExpansion *> *PXWMBeginExpansion(NSString *bundle, UIWindow *triggerWindow, BOOL allowKeyboard) {
    if (!NSThread.isMainThread) return @[];
    NSDictionary *snapshot = PXWindowMemoryStore.shared.isLoaded ? PXWindowMemoryStore.shared.snapshot : nil;
    BOOL remember = [snapshot[@"enabled"] boolValue];
    NSMutableArray *scope = [NSMutableArray array];
    @try {
    for (PXWMContext *context in PXWMContexts.allObjects) {
        if ((!remember && !context.visibilityParkPending) || (bundle && ![context.bundle isEqual:bundle]) ||
            (triggerWindow && context.canvas.window != triggerWindow) || !PXWMIsParked(context,allowKeyboard)) continue;
        PXWMExpansion *event = [PXWMExpansion new];
        event.context = context; event.generation = context.generation;
        if (!remember) {
            // Visibility follows the native restore even if frame memory is off.
            // Never let this event apply geometry, even if enabled mid-animation.
            event.visibilityOnly = YES;
            [scope addObject:event];
            continue;
        }
        context.keyboardRestorePending=NO;
        event.epoch = [snapshot[@"epoch"] unsignedLongLongValue];
        event.keyboardWasVisible=PXWMBool(context.bridge,@"isHostedKeyboardVisible");
        context.initialTargetActive = NO;
        [scope addObject:event];
        PXWMScheduleExpansionProbe(context,2);
        PXWMLog(context, @"expansion_native_entry", @{@"epoch":@(event.epoch)});
    }
    } @catch (__unused NSException *exception) {
        [PXWindowMemoryStore.shared diagnostic:@"expansion_observation_exception" details:@{}];
        return @[];
    }
    return scope;
}

static void PXWMEndExpansion(NSArray<PXWMExpansion *> *scope) {
    for (PXWMExpansion *event in scope) {
        PXWMContext *context = event.context;
        PXWMEdgeTrace *trace=event.visibilityOnly ? nil : context.edgeExpansionTrace;
        if (trace && trace.openSerial==context->native.serial && trace.generation==context.generation) {
            trace.nativeReturned=YES;
            trace.phase=3;
            [trace setTargetFrame:context.card.layer.frame applied:event.applied];
        }
        if (!event.visibilityOnly) PXWMLog(context, @"expansion_native_returned", @{ @"targetApplied":@(event.applied) });
        if (!PXWMBindingIsActive(context) || event.generation != context.generation) continue;
        context.visibilityRestorePending = context.visibilityParkPending;
        if (!context.deferredDockFrame && PXWMCardInNormalSpace(context.card)) {
            context.visibilityParkPending=NO;
            context.visibilityParkSettled=NO;
            context.visibilityRestorePending=NO;
            context.visibilityParkCheckGeneration++;
        }
        PXWMVisibilityReconcile(context);
        if (!context.visibilityAwaitingOpen) PXWMVisibilityAfterReveal(context, YES);
    }
}

static BOOL PXWMExpansionTarget(PXWMContext *context, CGRect incoming, CGRect *result) {
    if (!context || !result || context.restoring || !PXWMExpansionScope.count) return NO;
    PXWMExpansion *event = nil;
    for (PXWMExpansion *candidate in PXWMExpansionScope)
        if (candidate.context == context) { event = candidate; break; }
    NSDictionary *snapshot = PXWindowMemoryStore.shared.snapshot;
    if (!event || event.visibilityOnly || !PXWindowMemoryStore.shared.isLoaded || ![snapshot[@"enabled"] boolValue] ||
        !PXWMMayApplyExpansion(PXWMExpansionScope != nil, YES,
         PXWMBindingIsActive(context), event.generation == context.generation,
         context.interacting, context.savePending,
         event.epoch == [snapshot[@"epoch"] unsignedLongLongValue], event.applied)) return NO;
    PXWMRect nativeFrame = PXWMFromRect(incoming), restored;
    PXWMGeometry geometry, saved;
    unsigned key = 0;
    if (!PXWMReadGeometry(context, YES, &nativeFrame, &geometry, &key,event.keyboardWasVisible)) {
        PXWMLog(context, @"expansion_target_not_ready", @{@"gate":@(context.geometryGate)});
        return NO;
    }
    if (!PXWindowMemoryGeometry(snapshot, context.bundle, key, &saved)) {
        PXWMLog(context, @"expansion_native_default", @{@"key":@(key)});
        return NO;
    }
    if (!PXWMRestore(saved, geometry.reference, nativeFrame, &restored)) return NO;
    event.applied = YES;
    if (context.deferredDockFrame) {
        context.deferredDockFrame = NO;
        PXWMDockSpaceNote(context,@"restore_frame_native_expansion",3);
    }
    context.key = key; context.keyKnown = YES; context.resolved = YES;
    context.keyboardRestorePending=event.keyboardWasVisible;
    if (event.keyboardWasVisible) {
        context.keyboardRestoreGeneration=context.generation;
        context.keyboardRestoreSerial=context->native.serial;
        context.keyboardRestoreEpoch=event.epoch;
        context.keyboardRestoreDeadline=CACurrentMediaTime()+5.0;
    }
    *result = PXWMToRect(restored);
    PXWMEdgeTrace *trace=context.edgeExpansionTrace;
    if (trace && trace.openSerial==context->native.serial && trace.generation==context.generation)
        [trace setTargetFrame:*result applied:YES];
    PXWMArmContinuity(context,(PXWMGeometry){restored,geometry.reference},key,event.epoch,NO);
    PXWMLog(context, @"expansion_remembered_target", @{@"fromW":@(incoming.size.width),
              @"fromH":@(incoming.size.height), @"toW":@(restored.width), @"toH":@(restored.height),
              @"revision":snapshot[@"revision"] ?: @0});
    PXWMVerifyRestore(context, restored, key, event.epoch);
    return YES;
}

/* The verified alpha440 restore path runs the animation block synchronously:
 * card transform identity -> setFrame -> layoutIfNeeded -> bridge.layoutHost.
 * Scope ends when the exact original selector returns, even after exceptions.
 * No return-address tricks, timer extension, private Swift offsets or repeated
 * frame writes. If a later version defers that block, this safely does nothing. */
static void PXWMRestoreDockTapped(id self, SEL command, id gesture) {
    if (!PXWMOriginalRestoreDockTapped) return;
    if (!NSThread.isMainThread || PXWMExpansionScope) {
        PXWMOriginalRestoreDockTapped(self, command, gesture); return;
    }
    UIWindow *triggerWindow = [gesture isKindOfClass:UIGestureRecognizer.class] ?
                              [(UIGestureRecognizer *)gesture view].window : nil;
    if (!triggerWindow) { PXWMOriginalRestoreDockTapped(self, command, gesture); return; }
    NSArray *previous = PXWMExpansionScope;
    NSArray *scope = PXWMBeginExpansion(nil, triggerWindow, YES);
    PXWMExpansionScope = scope;
    @try { PXWMOriginalRestoreDockTapped(self, command, gesture); }
    @finally {
        PXWMExpansionScope = previous;
        PXWMEndExpansion(scope);
        PXWMRefreshDockControlLevel();
    }
}
static void PXWMExternalOpen(id self, SEL command, id bundle, id source) {
    if (!PXWMOriginalExternalOpen) return;
    if (!NSThread.isMainThread || PXWMExpansionScope || ![bundle isKindOfClass:NSString.class]) {
        PXWMOriginalExternalOpen(self, command, bundle, source); return;
    }
    NSArray *previous = PXWMExpansionScope;
    NSArray *scope = PXWMBeginExpansion(bundle, nil, NO);
    PXWMExpansionScope = scope;
    @try { PXWMOriginalExternalOpen(self, command, bundle, source); }
    @finally { PXWMExpansionScope = previous; PXWMEndExpansion(scope); }
}

/* A parked app selected from the original rail/search also goes through the
 * native dock restore function. Preserve action consumption/BOOL exactly; no
 * route/account/payment handling belongs to the memory adapter. */
static BOOL PXWMConfiguredAction(id self, SEL command, id action) {
    if (!PXWMOriginalConfiguredAction) return NO;
    if (!NSThread.isMainThread || PXWMExpansionScope)
        return PXWMOriginalConfiguredAction(self, command, action);
    NSArray *previous = PXWMExpansionScope;
    NSArray *scope = PXWMBeginExpansion(nil, nil, NO);
    PXWMExpansionScope = scope;
    @try { return PXWMOriginalConfiguredAction(self, command, action); }
    @finally { PXWMExpansionScope = previous; PXWMEndExpansion(scope); }
}
static BOOL PXWMConfiguredActionSearch(id self, SEL command, id action, BOOL fromSearch) {
    if (!PXWMOriginalConfiguredActionSearch) return NO;
    if (!NSThread.isMainThread || PXWMExpansionScope)
        return PXWMOriginalConfiguredActionSearch(self, command, action, fromSearch);
    NSArray *previous = PXWMExpansionScope;
    NSArray *scope = PXWMBeginExpansion(nil, nil, NO);
    PXWMExpansionScope = scope;
    @try { return PXWMOriginalConfiguredActionSearch(self, command, action, fromSearch); }
    @finally { PXWMExpansionScope = previous; PXWMEndExpansion(scope); }
}

/* The alpha455 open path can make the new window visible while its geometry
 * gate is still catching up. Resolve the ticket before forwarding the first
 * default PXHostCard frame so the original reveal uses the saved target. */
/* Resolve the exact current canvas card even before PXSceneBridge.open returns
 * and publishes its ticket as the long-lived binding. This is needed because
 * the default PXHostCard frame write is earlier than our post-open retry. */
static PXWMContext *PXWMContextForCardFrame(UIView *card) {
    if (!NSThread.isMainThread || !card || !PXWMContexts) return nil;
    PXWMContext *match = nil;
    for (PXWMContext *candidate in PXWMContexts.allObjects) {
        BOOL bound = PXWMBindingIsActive(candidate);
        BOOL currentTicket = candidate.bridge && !candidate->native.cancelled &&
            objc_getAssociatedObject(candidate.bridge, PXWMOpenTicketKey) == candidate;
        if (!bound && !currentTicket) continue;
        BOOL ownsCard = candidate.card == card;
        if (!ownsCard && PXWMInitialHandoffOwnsCard(candidate, card)) {
            ownsCard = YES;
            if (!candidate.card) candidate.card = card;
        }
        if (!ownsCard && currentTicket && candidate.canvas &&
            (PXWMObject(candidate.bridge, @"canvas") == candidate.canvas ||
             PXWMTicketMayUseIncomingAssociation(candidate, YES))) {
            id bridgeBundle = PXWMObject(candidate.bridge, @"bundleID");
            BOOL bundleMatches = [bridgeBundle isEqual:candidate.bundle] || bridgeBundle == nil;
            if (bundleMatches)
                ownsCard = PXWMFindCard(candidate.canvas) == card;
        }
        if (!ownsCard) continue;
        if (match) return nil; // Ambiguous context: leave the original frame untouched.
        match = candidate;
        if (!candidate.card && currentTicket) candidate.card = card;
    }
    return match;
}

/* Content-free probe: does the hosted canvas track the host card? A mismatch
 * means the window frame is right while the content is still laid out for
 * another size. Sizes only; never any content, name or identifier. */
static void PXWMProbeContentGeometry(PXWMContext *context, unsigned stage) {
    if (!context || ![PXWindowMemoryStore.shared.snapshot[@"diagnostics"] boolValue]) return;
    UIView *card = context.card;
    if (!card) card = PXWMFindCard(context.canvas);
    if (!card) return;
    UIView *canvas = context.canvas;
    id bridge = context.bridge;
    UIView *host = PXWMObject(bridge, @"hostView");
    if (![host isKindOfClass:UIView.class]) host = nil;
    CGSize cardSize = card.bounds.size;
    CGSize canvasSize = canvas ? canvas.bounds.size : CGSizeZero;
    CGSize hostSize = host ? host.bounds.size : CGSizeZero;
    CGSize source = CGSizeZero;
    SEL sel = NSSelectorFromString(@"sourceSize");
    if (bridge && PXCloneInstanceMethodMatches(bridge, sel, @encode(CGSize), @[])) {
        @try { source = ((CGSize (*)(id,SEL))objc_msgSend)(bridge, sel); }
        @catch (__unused NSException *exception) { source = CGSizeZero; }
    }
    CGAffineTransform t = host ? host.transform : CGAffineTransformIdentity;
    PXWMRect shown={0},fit={0}; double expected=0;
    BOOL measured=PXWMContentGeometry(context,&shown,&fit,&expected);
    double scale=measured && source.width>0 ? shown.width/source.width : 0;
    double boundsRatio=(source.width>0 && hostSize.width>0) ? hostSize.width/source.width : 0;
    CGRect canvasBounds=canvas ? canvas.bounds : CGRectZero;
    BOOL clip=measured && (shown.x<canvasBounds.origin.x-1 || shown.y<canvasBounds.origin.y-1 ||
        shown.x+shown.width>CGRectGetMaxX(canvasBounds)+1 ||
        shown.y+shown.height>CGRectGetMaxY(canvasBounds)+1);
    BOOL canvasMismatch = fabs(canvasSize.width - cardSize.width) > 1 ||
                          fabs(canvasSize.height - cardSize.height) > 1;
    BOOL scaleMismatch=measured && (fabs(shown.width-fit.width)>1 || fabs(shown.height-fit.height)>1);
    BOOL positionMismatch=measured && (fabs(shown.x-fit.x)>1 || fabs(shown.y-fit.y)>1);
    CGRect cardFrame=card.frame;
    CALayer *presentation=card.layer.presentationLayer;
    CGRect visibleFrame=presentation ? presentation.frame : card.layer.frame;
    /* Include position/full transform and ownership, not only the dimensions. */
    NSString *signature=[NSString stringWithFormat:@"%@|%@|%@|%@|%@|%@|%@|%d/%d/%d/%d",
        NSStringFromCGRect(cardFrame),NSStringFromCGRect(visibleFrame),NSStringFromCGRect(canvasBounds),
        NSStringFromCGSize(source),NSStringFromCGRect(PXWMToRect(shown)),NSStringFromCGAffineTransform(t),
        NSStringFromCGSize(hostSize),(int)measured,(int)clip,(int)canvasMismatch,(int)positionMismatch];
    if (stage > 0 && [signature isEqualToString:context.probeSignature ?: @""]) return;
    unsigned flags=(measured?1u:0u)|(canvasMismatch?2u:0u)|(scaleMismatch?4u:0u)|(positionMismatch?8u:0u);
    CFTimeInterval now=CACurrentMediaTime();
    if (stage>0 && stage!=6 && context.diagnosticProbeKnown && flags==context.diagnosticProbeFlags &&
        now-context.diagnosticProbeTime<0.25) {
        if (context.diagnosticProbeSuppressed<65535) context.diagnosticProbeSuppressed++;
        return;
    }
    unsigned suppressed=context.diagnosticProbeSuppressed;context.diagnosticProbeSuppressed=0;
    context.diagnosticProbeTime=now;context.diagnosticProbeFlags=flags;context.diagnosticProbeKnown=YES;
    context.probeSignature = signature;
    PXWMLog(context, @"content_geometry_probe",
            @{@"stage":@(stage),@"suppressed":@(suppressed),
              @"cardW":@(cardSize.width), @"cardH":@(cardSize.height),
              @"canvasW":@(canvasSize.width), @"canvasH":@(canvasSize.height),
              @"hostW":@(hostSize.width), @"hostH":@(hostSize.height),
              @"sourceW":@(source.width), @"sourceH":@(source.height),
              @"probeSchema":@3,@"measured":@(measured),@"boundsRatio":@(boundsRatio),
              @"scale":@(scale), @"expectScale":@(expected), @"ta":@((double)t.a),
              @"tb":@((double)t.b),@"tc":@((double)t.c),@"td":@((double)t.d),
              @"tx":@((double)t.tx),@"ty":@((double)t.ty),
              @"cardX":@(cardFrame.origin.x),@"cardY":@(cardFrame.origin.y),
              @"shownX":@(visibleFrame.origin.x),@"shownY":@(visibleFrame.origin.y),
              @"shownW":@(visibleFrame.size.width),@"shownH":@(visibleFrame.size.height),
              @"contentX":@(shown.x),@"contentY":@(shown.y),
              @"contentW":@(shown.width),@"contentH":@(shown.height),
              @"bundleMatch":@([PXWMObject(bridge,@"bundleID") isEqual:context.bundle]),
              @"canvasMatch":@(PXWMObject(bridge,@"canvas")==canvas),
              @"cardMatch":@(PXWMFindCard(canvas)==card),
              @"clip":@(clip ? 1 : 0), @"canvasMismatch":@(canvasMismatch ? 1 : 0),
              @"positionMismatch":@(positionMismatch),@"scaleMismatch":@(scaleMismatch ? 1 : 0),
              @"diagIncident":@(measured && (positionMismatch || scaleMismatch || canvasMismatch))});
}

static void PXWMStopProbe(PXWMContext *context) {
    dispatch_source_t timer = context.diagnosticProbeTimer;
    if (!timer) return;
    context.diagnosticProbeTimer = nil;
    dispatch_source_cancel(timer);
}

static void PXWMArmProbe(dispatch_source_t timer, NSUInteger tick) {
    int64_t delay = tick < 30 ? NSEC_PER_SEC : 5 * NSEC_PER_SEC;
    dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, delay),
                              DISPATCH_TIME_FOREVER, 100 * NSEC_PER_MSEC);
}

/* Diagnostics only. Keep the old 30 fast and 101 slow samples when enabled. */
static void PXWMUpdateProbe(PXWMContext *context, BOOL enabled) {
    if (!context.diagnosticProbeEligible) return;
    if (!enabled || !PXWMBindingIsActive(context)) {
        PXWMStopProbe(context);
        return;
    }
    if (context.diagnosticProbeTimer || context.diagnosticProbeNext > 130) return;
    dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0,
                                                      dispatch_get_main_queue());
    if (!timer) return;
    context.diagnosticProbeTimer = timer;
    __weak PXWMContext *weakContext = context;
    __weak dispatch_source_t weakTimer = timer;
    dispatch_source_set_event_handler(timer, ^{
        PXWMContext *current = weakContext;
        dispatch_source_t firingTimer = weakTimer;
        if (!current || !firingTimer || current.diagnosticProbeTimer != firingTimer) return;
        if (!PXWMBindingIsActive(current) || ![PXWindowMemoryStore.shared.snapshot[@"diagnostics"] boolValue]) {
            PXWMStopProbe(current);
            return;
        }
        PXWMProbeContentGeometry(current, 4);
        if (current.diagnosticProbeTimer != firingTimer) return;
        if (++current.diagnosticProbeNext <= 130) PXWMArmProbe(firingTimer, current.diagnosticProbeNext);
        else PXWMStopProbe(current);
    });
    PXWMArmProbe(timer, context.diagnosticProbeNext);
    dispatch_activate(timer);
}

/* The vendor gives the card its default frame here, before any window exists.
 * Hand the remembered frame to the original call instead of fighting the first
 * frame afterwards. Everything stays referential: one pending open, a record
 * made for this screen, and the original call is always executed. */
static id PXWMCardInit(id self, SEL command, CGRect frame) {
    if (!PXWMOriginalCardInit) return nil;
    CGRect adjusted = frame;
    if (NSThread.isMainThread && PXWMContexts) {
        PXWMContext *context = PXWMPendingInitialCardContext();
        PXWMRect target = {0, 0, 0, 0}; unsigned key = 0;
        if (context && PXWMInitialCardSavedFrame(context, &target, &key)) {
            adjusted = PXWMToRect(target);
            context.card = (UIView *)self;
            context.initialNativeFrame = PXWMFromRect(frame);
            context.initialTarget = target;
            context.initialTargetKey = key;
            context.key = key;
            context.keyKnown = YES;
            context.initialTargetEpoch = [PXWindowMemoryStore.shared.snapshot[@"epoch"] unsignedLongLongValue];
            context.initialTargetDeadline = CACurrentMediaTime() + 2.0;
            context.initialTargetActive = YES;
            context.resolved = YES;
            context.initialPreparationWaitLogged = NO;
            context.initialContentRefreshed = NO;
            context.initialFrameSubstituted = NO;
            PXWMLog(context, @"first_frame_memory_applied_at_init",
                    @{@"defaultW":@(frame.size.width), @"defaultH":@(frame.size.height),
                      @"targetW":@(target.width), @"targetH":@(target.height),
                      @"orientationKey":@(key),
                      @"revision":PXWindowMemoryStore.shared.snapshot[@"revision"] ?: @0});
        }
    }
    return PXWMOriginalCardInit(self, command, adjusted);
}

static void PXWMCardSetFrame(id self, SEL command, CGRect frame) {
    if (PXWMOriginalCardSetFrame) {
        if (NSThread.isMainThread && PXWMContexts) {
            PXWMContext *context = PXWMContextForCardFrame((UIView *)self);
            if (!context) {
                /* Bounded: one content-free record per opening serial, so a
                 * failed first frame always says whether the hook even resolved
                 * an owning context. */
                static uint64_t lastMissSerial;
                uint64_t serial = 0; NSUInteger pending = 0;
                for (PXWMContext *candidate in PXWMContexts.allObjects)
                    if (PXWMInitialFrameMayPrepare(candidate)) {
                        pending++;
                        if (candidate->native.serial > serial) serial = candidate->native.serial;
                    }
                if (serial && serial != lastMissSerial) {
                    lastMissSerial = serial;
                    PXWMLog(nil, @"first_frame_no_context",
                            @{@"serial":@(serial), @"pending":@(pending),
                              @"w":@(frame.size.width), @"h":@(frame.size.height)});
                }
            }
            CGRect expandedTarget;
            if (PXWMExpansionTarget(context, frame, &expandedTarget)) frame = expandedTarget;
            if (PXWMContinuityReady(context) &&
                (!context.interacting || context.continuityMove) &&
                (!context.savePending || context.continuityMove)) {
                if (context.returnLate) PXWMReturnLateFrame(context,PXWMFromRect(frame));
                PXWMRect requested=PXWMFromRect(frame), target=context.continuityGeometry.frame;
                BOOL accepted=YES;
                if (context.continuityMove) {
                    PXWMGeometry moving={requested,context.continuityGeometry.reference};
                    accepted=PXWMKeepMoveSize(context.continuityGeometry,moving,&target);
                }
                if (accepted) {
                    if (!PXWMRectNear(requested,target,0.5) && context.continuityFrameReports++<6)
                        PXWMLog(context,@"runtime_frame_preserved",
                            @{@"fromX":@(requested.x),@"fromY":@(requested.y),
                              @"fromW":@(requested.width),@"fromH":@(requested.height),
                              @"toX":@(target.x),@"toY":@(target.y),
                              @"toW":@(target.width),@"toH":@(target.height),
                              @"moving":@(context.continuityMove)});
                    frame=PXWMToRect(target);
                    if (context.continuityMove) {
                        PXWMGeometry latest=context.continuityGeometry;
                        latest.frame=target;
                        context.continuityGeometry=latest;
                    }
                }
            }
            BOOL preflightReady = PXWMInitialFrameMayPrepare(context) &&
                !context.initialTargetActive && !context.restoring &&
                !context.interacting && !context.savePending;
            PXWMRect pendingDefault = PXWMFromRect(frame);
            if (preflightReady) context.card = (UIView *)self;
            if (preflightReady && !context.initialTargetActive && PXWMCardInNormalSpace((UIView *)self)) {
                if (context.card != (UIView *)self || context.initialNativeFrame.width < 1 || context.initialNativeFrame.height < 1)
                    context.initialNativeFrame = pendingDefault;
                context.card = (UIView *)self;
                NSDictionary *snapshot = PXWindowMemoryStore.shared.snapshot;
                BOOL loaded = PXWindowMemoryStore.shared.isLoaded;
                PXWMGeometry pending, saved; unsigned key = 0;
                BOOL geometryReady = PXWMReadGeometry(context, YES, &pendingDefault, &pending, &key,NO);
                BOOL hasRecord = loaded && [snapshot[@"enabled"] boolValue] && geometryReady &&
                    PXWindowMemoryGeometry(snapshot, context.bundle, key, &saved);
                BOOL prepared = NO;
                if (geometryReady && hasRecord && !context.resolved) {
                    PXWMRect initialNative = context.initialNativeFrame;
                    prepared = PXWMPrepareInitialLayoutWithNativeFrame(context, &initialNative, YES);
                }
                if (prepared)
                    PXWMLog(context, @"first_frame_memory_ready",
                            @{@"defaultW":@(pendingDefault.width), @"defaultH":@(pendingDefault.height),
                              @"targetW":@(context.initialTarget.width), @"targetH":@(context.initialTarget.height),
                              @"revision":snapshot[@"revision"] ?: @0});
                if (!prepared) {
                    if (!geometryReady) { if (PXWMShouldLogRestoreWait((unsigned)++context.restoreRetryAttempts, context.geometryGate, context.restoreRetryLoggedGate)) {
                        context.restoreRetryLoggedGate=context.geometryGate;
                        PXWMLog(context, @"first_frame_memory_waiting_for_native_source",
                                @{@"gate":@(context.geometryGate), @"attempt":@(context.restoreRetryAttempts),
                                  @"defaultW":@(context.initialNativeFrame.width), @"defaultH":@(context.initialNativeFrame.height),
                                  @"canvas":@(PXWMLinkState(PXWMObject(context.bridge, @"canvas"), context.canvas)),
                                  @"bundle":@(PXWMIdentityState(PXWMObject(context.bridge, @"bundleID"), context.bundle)),
                                  @"cardOwns":@(PXWMInitialHandoffOwnsCard(context, (UIView *)self) ? 1 : 0),
                                  @"hidden":@(((UIView *)self).window.hidden ? 1 : 0)}); } }
                    else if (!context.initialPreparationWaitLogged) { context.initialPreparationWaitLogged=YES; if (!loaded) PXWMLog(context, @"first_frame_memory_waiting_for_store", @{@"revision":snapshot[@"revision"] ?: @0}); else if (![snapshot[@"enabled"] boolValue]) PXWMLog(context, @"first_frame_memory_disabled", @{@"revision":snapshot[@"revision"] ?: @0}); else if (!hasRecord) PXWMLog(context, @"first_frame_memory_no_record", @{@"orientationKey":@(key), @"revision":snapshot[@"revision"] ?: @0}); else PXWMLog(context, @"first_frame_memory_not_prepared", @{@"gate":@(context.geometryGate), @"resolved":@(context.resolved)}); }
                }
            }
            /* A frame applied at bind is held for as long as this window lives and
             * the user keeps their hands off it: the vendor reloads content seconds
             * later and would otherwise snap the window back to its default size. */
            BOOL holding = context.initialTargetAppliedAtBind ||
                CACurrentMediaTime() < context.initialTargetDeadline;
            BOOL fullscreen = context.bridge && PXWMBool(context.bridge, @"fullscreenHandoff");
            NSDictionary *holdSnapshot=PXWindowMemoryStore.shared.snapshot;
            BOOL holdBlocked = context.deferredDockFrame || fullscreen ||
                (context.initialTargetActive && !PXWMCardInNormalSpace((UIView *)self)) ||
                ![holdSnapshot[@"enabled"] boolValue] ||
                context.initialTargetEpoch != [holdSnapshot[@"epoch"] unsignedLongLongValue] ||
                PXWMBool(context.bridge,@"isHostedKeyboardVisible");
            if (holdBlocked && (![(holdSnapshot)[@"enabled"] boolValue] ||
                context.initialTargetEpoch != [holdSnapshot[@"epoch"] unsignedLongLongValue]))
                context.initialTargetActive=NO;
            if (context && context.initialTargetActive && !context.restoring && !context.interacting &&
                !context.savePending && holding && !holdBlocked) {
                CGRect target = PXWMToRect(context.initialTarget);
                CGRect native = PXWMToRect(context.initialNativeFrame);
                BOOL sameNative = fabs(frame.origin.x-native.origin.x)<0.5 &&
                    fabs(frame.origin.y-native.origin.y)<0.5 && fabs(frame.size.width-native.size.width)<0.5 &&
                    fabs(frame.size.height-native.size.height)<0.5;
                BOOL same = fabs(frame.origin.x-target.origin.x)<0.5 && fabs(frame.origin.y-target.origin.y)<0.5 &&
                    fabs(frame.size.width-target.size.width)<0.5 && fabs(frame.size.height-target.size.height)<0.5;
                if (!same && (sameNative || context.initialTargetAppliedAtBind)) {
                    if (!context.initialFrameSubstituted) {
                        context.initialFrameSubstituted = YES;
                        PXWMLog(context, @"restore_initial_frame_substituted",
                                @{ @"fromW":@(frame.size.width), @"fromH":@(frame.size.height),
                                   @"toW":@(target.size.width), @"toH":@(target.size.height) });
                    }
                    frame = target;
                }
            }
        }
        PXWMOriginalCardSetFrame(self, command, frame);
        if (NSThread.isMainThread) PXWMQueueContentSync(PXWMContextForCardFrame((UIView *)self));
    }
}

/* One settle pass after the reveal animation ends: if the vendor animation still
 * forced a different frame, set the saved frame without animation; then run the
 * original layoutHost once so hosted content is measured against the real size.
 * No repeating timers, no frame polling, no content transform editing. */
static void PXWMScheduleInitialSettle(PXWMContext *context) {
    __weak PXWMContext *weakContext = context;
    unsigned key = context.initialTargetKey;
    uint64_t epoch = context.initialTargetEpoch;
    NSUInteger generation=context.generation;
    __weak UIView *scheduledCard=context.card;
    __weak UIWindow *scheduledWindow=scheduledCard.window;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,900*NSEC_PER_MSEC),dispatch_get_main_queue(), ^{
        PXWMContext *current = weakContext;
        if (!current || !current.initialTargetActive || current.generation!=generation) {
            PXWMDiagnosticReasonLog(current,PXWMLaneFirstFrame,current.generation!=generation ?
                PXWMReasonGeneration : PXWMReasonInactive,NO); return;
        }
        /* Keep holding when this target came from bind; only the timeout path ends here. */
        if (!current.initialTargetAppliedAtBind) current.initialTargetActive = NO;
        if (!PXWMBindingIsActive(current) || current.interacting || current.savePending ||
            !current.keyKnown || current.key != key || !current.card) {
            PXWMDiagnosticReasonLog(current,PXWMLaneFirstFrame,!PXWMBindingIsActive(current) ? PXWMReasonBinding :
                current.interacting ? PXWMReasonInteracting : current.savePending ? PXWMReasonSavePending :
                !current.card ? PXWMReasonNoCard : PXWMReasonDirection,NO); return;
        }
        NSDictionary *live=PXWindowMemoryStore.shared.snapshot;
        if (![live[@"enabled"] boolValue] || [live[@"epoch"] unsignedLongLongValue] != epoch) {
            PXWMDiagnosticReasonLog(current,PXWMLaneFirstFrame,
                [live[@"enabled"] boolValue] ? PXWMReasonEpoch : PXWMReasonDisabled,NO); return;
        }
        UIView *card = current.card;
        if (!scheduledCard || card!=scheduledCard || !scheduledWindow || card.window!=scheduledWindow ||
            PXWMFindCard(current.canvas)!=card || PXWMObject(current.bridge,@"canvas")!=current.canvas ||
            ![PXWMObject(current.bridge,@"bundleID") isEqual:current.bundle]) return;
        if (!PXWMCardInNormalSpace(card)) { PXWMDeferDockFrame(current,2); return; }
        if (current.deferredDockFrame || PXWMBool(current.bridge,@"fullscreenHandoff") ||
            PXWMBool(current.bridge,@"isHostedKeyboardVisible")) return;
        CGRect target = PXWMToRect(current.initialTarget);
        CGRect native = PXWMToRect(current.initialNativeFrame);
        PXWMFirstFrameSnapshot(current,current.initialTarget,3,0);
        CGRect actual = card.frame;
        BOOL matches = fabs(actual.origin.x-target.origin.x)<1 && fabs(actual.origin.y-target.origin.y)<1 &&
            fabs(actual.size.width-target.size.width)<1 && fabs(actual.size.height-target.size.height)<1;
        BOOL nativeDefault = fabs(actual.origin.x-native.origin.x)<1 && fabs(actual.origin.y-native.origin.y)<1 &&
            fabs(actual.size.width-native.size.width)<1 && fabs(actual.size.height-native.size.height)<1;
        if (!matches && !nativeDefault) {
            PXWMLog(current, @"restore_initial_settle_skipped_native_change",
                    @{@"actualW":@(actual.size.width), @"actualH":@(actual.size.height)});
            return;
        }
        if (!matches) {
            current.restoring = YES;
            [UIView performWithoutAnimation:^{
                card.frame = target;
                [card setNeedsLayout]; [card layoutIfNeeded];
            }];
            current.restoring = NO;
            CGRect settled = card.frame;
            PXWMLog(current, @"restore_initial_geometry_settled",
                    @{ @"fromW":@(actual.size.width), @"fromH":@(actual.size.height),
                       @"toW":@(settled.size.width), @"toH":@(settled.size.height),
                       @"substituted":@(current.initialFrameSubstituted) });
        }
        if (!current.initialContentRefreshed && current.bridge && PXWMOriginalLayout) {
            current.initialContentRefreshed = YES;
            PXWMOriginalLayout(current.bridge, NSSelectorFromString(@"layoutHost"));
            PXWMProbeContentGeometry(current, 3);
            PXWMLog(current, @"restore_initial_content_refreshed",
                    @{ @"substituted":@(current.initialFrameSubstituted) });
            PXWMProbeContentGeometry(current, 1);
        }
        PXWMFirstFrameSnapshot(current,current.initialTarget,3,1);
    });
}

/* Native layoutHost already has the true sourceSize, before it fits hosted
 * content. Prepare its outer hostCard here, not after scene visibility. Keep
 * the original layout call and its animations; never hide a window or edit a
 * hosted content transform to disguise a late correction. */
static BOOL PXWMPrepareInitialLayoutWithNativeFrame(PXWMContext *context,
                                                   const PXWMRect *nativeFrameOverride,
                                                   BOOL allowingVisibleTicket) {
    if (!context || context.deferredDockFrame || context.restoring) return NO;
    id bridge = context.bridge;
    BOOL currentTicket = bridge && objc_getAssociatedObject(bridge, PXWMOpenTicketKey) == context;
    id bridgeBundle = PXWMObject(bridge, @"bundleID");
    BOOL ticketOwnsIncoming = PXWMTicketMayUseIncomingAssociation(context, allowingVisibleTicket) &&
        ([bridgeBundle isEqual:context.bundle] || bridgeBundle == nil);
    BOOL handoffOwnsCard = allowingVisibleTicket &&
        ([bridgeBundle isEqual:context.bundle] || bridgeBundle == nil) &&
        PXWMInitialHandoffOwnsCard(context, context.card);
    BOOL matching = bridge && context.canvas &&
        ((PXWMObject(bridge, @"canvas") == context.canvas &&
          ([bridgeBundle isEqual:context.bundle] ||
           (allowingVisibleTicket && currentTicket && bridgeBundle == nil))) ||
         ticketOwnsIncoming || handoffOwnsCard);
    PXWindowMemoryStore *store = PXWindowMemoryStore.shared;
    NSDictionary *snapshot = store.snapshot;
    BOOL ticketOwns = PXWMOpeningTicketOwnsCanvas(context, context.canvas);
    BOOL standardPermission = PXWMMayPrepareInitialLayout(PXWMBindingIsActive(context), currentTicket,
          context->native.entering, context->native.initialCleanupSeen, context->native.cancelled,
          matching, store.isLoaded, [snapshot[@"enabled"] boolValue], context.resolved,
          context.interacting, context.savePending);
    BOOL visibleTicketPermission = allowingVisibleTicket && ticketOwns && matching &&
          store.isLoaded && [snapshot[@"enabled"] boolValue] && !context.resolved &&
          !context.interacting && !context.savePending;
    if (!standardPermission && !visibleTicketPermission) return NO;
    PXWMGeometry native, saved;
    unsigned key = 0;
    if (!PXWMReadGeometry(context, YES, nativeFrameOverride, &native, &key,NO) ||
        !PXWindowMemoryGeometry(snapshot, context.bundle, key, &saved)) return NO;
    PXWMRect restored;
    if (!PXWMRestore(saved, native.reference, native.frame, &restored)) return NO;
    UIView *card = context.card;
    PXWMFirstFrameSnapshot(context,restored,2,0);
    context.restoring = YES;
    [UIView performWithoutAnimation:^{
        card.frame = PXWMToRect(restored);
        [card setNeedsLayout]; [card layoutIfNeeded];
    }];
    context.restoring = NO;
    PXWMFirstFrameSnapshot(context,restored,2,1);
    CGRect actual = card.frame;
    BOOL matched = fabs(actual.origin.x-restored.x)<1 && fabs(actual.origin.y-restored.y)<1 &&
        fabs(actual.size.width-restored.width)<1 && fabs(actual.size.height-restored.height)<1;
    if (matched) {
        context.key = key;
        context.keyKnown = YES;
        context.resolved = YES;
        context.initialTarget = restored;
        context.initialNativeFrame = native.frame;
        context.initialTargetKey = key;
        context.initialTargetEpoch = [snapshot[@"epoch"] unsignedLongLongValue];
        context.initialTargetDeadline = CACurrentMediaTime() + 2.0;
        context.initialTargetActive = YES;
        context.initialPreparationWaitLogged = NO;
        context.initialContentRefreshed = NO;
        context.initialFrameSubstituted = NO;
        PXWMArmContinuity(context,(PXWMGeometry){restored,native.reference},key,
                          [snapshot[@"epoch"] unsignedLongLongValue],NO);
        PXWMScheduleInitialSettle(context);
    }
    PXWMLog(context, matched ? @"restore_initial_geometry_prepared" : @"restore_initial_geometry_rejected",
            @{@"x":@(actual.origin.x),@"y":@(actual.origin.y),@"w":@(actual.size.width),@"h":@(actual.size.height),
              @"beforeW":@(native.frame.width),@"beforeH":@(native.frame.height),
              @"expectedW":@(restored.width),@"expectedH":@(restored.height),
              @"windowHidden":@(card.window.hidden),@"surface":@(PXWMBool(bridge,@"hasHostedSurface")),
              @"nativeEntering":@(context->native.entering),@"revision":snapshot[@"revision"] ?: @0});
    if (matched) PXWMVerifyRestore(context, restored, key, [snapshot[@"epoch"] unsignedLongLongValue]);
    return matched;
}

static BOOL PXWMPrepareInitialLayout(PXWMContext *context) {
    return PXWMPrepareInitialLayoutWithNativeFrame(context, NULL, NO);
}

/* A source event grants one native-layout opportunity, not permission to
 * invent a memory target, clear transforms, or replenish content-sync budgets. */
static BOOL PXWMSourceLayoutOwns(PXWMContext *c) {
    if (!c) return NO;
    NSDictionary *snapshot=PXWindowMemoryStore.shared.snapshot;
    UIView *card=c.sourceLayoutCard,*canvas=c.sourceLayoutCanvas;
    UIWindow *window=c.sourceLayoutWindow;
    if (!c || !PXWMBindingIsActive(c) || !card || !canvas || !window ||
        c.generation!=c.sourceLayoutGeneration || c->native.serial!=c.sourceLayoutSerial ||
        ![snapshot[@"enabled"] boolValue] ||
        [snapshot[@"epoch"] unsignedLongLongValue]!=c.sourceLayoutEpoch ||
        c.card!=card || c.canvas!=canvas || c.bridge!=c.sourceLayoutBridge ||
        canvas.superview!=c.sourceLayoutCarrier || !c.sourceLayoutCarrier ||
        card.window!=window || canvas.window!=window || PXWMFindCard(canvas)!=card ||
        PXWMObject(c.bridge,@"canvas")!=canvas ||
        ![PXWMObject(c.bridge,@"bundleID") isEqual:c.bundle] || c.deferredDockFrame) return NO;
    for (PXWMContext *other in PXWMContexts.allObjects)
        if (other!=c && other.bridge==c.bridge && PXWMBindingIsActive(other)) return NO;
    return YES;
}
static void PXWMNoteSourceLayout(PXWMContext *c, CGSize size, BOOL alreadyLaidOut) {
    if (!c || !PXWMSourceLayoutObserve(&c->sourceLayout,size.width,size.height,alreadyLaidOut)) return;
    c.sourceLayoutGeneration=c.generation;
    c.sourceLayoutSerial=c->native.serial;
    c.sourceLayoutEpoch=[PXWindowMemoryStore.shared.snapshot[@"epoch"] unsignedLongLongValue];
    c.sourceLayoutCard=c.card; c.sourceLayoutCanvas=c.canvas;
    c.sourceLayoutBridge=c.bridge;
    c.sourceLayoutCarrier=c.canvas.superview; c.sourceLayoutWindow=c.card.window;
}
static void PXWMQueueSourceLayout(PXWMContext *context) {
    if (!context || !context->sourceLayout.pending || context->sourceLayout.busy) return;
    uint64_t observed=context->sourceLayout.version;
    if (!PXWMSourceLayoutOwns(context)) {
        PXWMSourceLayoutRetire(&context->sourceLayout,observed); return;
    }
    if (context.interacting || context.savePending || context.restoring || context.continuitySyncing ||
        !PXWMOriginalLayout || !PXWMCardInNormalSpace(context.card)) return;
    uint64_t ticket=PXWMSourceLayoutReserve(&context->sourceLayout);
    if (!ticket) return;
    __weak PXWMContext *weakContext=context;
    dispatch_async(dispatch_get_main_queue(), ^{
        PXWMContext *c=weakContext;
        if (!c || c->sourceLayout.queued!=ticket) return;
        if (!PXWMSourceLayoutTake(&c->sourceLayout,ticket)) {
            /* A newer externally observed size superseded this queued event.
             * Do not let this old ticket clear the newer one (including ABA). */
            PXWMQueueSourceLayout(c); return;
        }
        if (!PXWMSourceLayoutOwns(c)) {
            PXWMSourceLayoutRetire(&c->sourceLayout,ticket); return;
        }
        if (c.interacting || c.savePending || c.restoring || c.continuitySyncing ||
            !PXWMOriginalLayout || !PXWMCardInNormalSpace(c.card)) return;
        if (!PXWMNormalGeometry(c,NULL,NULL)) return;
        CGSize source=CGSizeZero;
        SEL getter=NSSelectorFromString(@"sourceSize");
        if (!PXCloneInstanceMethodMatches(c.bridge,getter,@encode(CGSize),@[])) {
            PXWMSourceLayoutRetire(&c->sourceLayout,ticket); return;
        }
        @try { source=((CGSize (*)(id,SEL))objc_msgSend)(c.bridge,getter); }
        @catch (__unused NSException *exception) {
            PXWMSourceLayoutRetire(&c->sourceLayout,ticket); return;
        }
        if (!PXWMSourceLayoutOwns(c) || c->sourceLayout.version!=ticket ||
            !PXWMSourceSizeSame(source.width,source.height,c->sourceLayout.width,c->sourceLayout.height)) {
            PXWMSourceLayoutRetire(&c->sourceLayout,ticket); return;
        }
        /* Consume before entering vendor code. An identical setter cannot
         * create more work; one genuinely newer nested size may follow up. */
        PXWMSourceLayoutRetire(&c->sourceLayout,ticket);
        UIView *workCard=c.card,*workCanvas=c.canvas,*workCarrier=c.canvas.superview;
        UIWindow *workWindow=c.card.window; id workBridge=c.bridge;
        NSUInteger workGeneration=c.generation;
        uint64_t workSerial=c->native.serial,workEpoch=c.sourceLayoutEpoch;
        BOOL nativeReturned=NO;
        c->sourceLayout.busy=true;
        @try {
            PXWMOriginalLayout(c.bridge,NSSelectorFromString(@"layoutHost"));
            nativeReturned=YES;
            if (!PXWMSourceLayoutOwns(c) || c->sourceLayout.version!=ticket ||
                c.interacting || c.savePending || !PXWMNormalGeometry(c,NULL,NULL)) return;
            PXWMTryRestore(c); // Exact-key restore only; never force resolved=NO.
            if (!PXWMSourceLayoutOwns(c) || c->sourceLayout.version!=ticket ||
                c.interacting || c.savePending) return;
            PXWMReconcileRuntimeFrame(c);
            PXWMQueueContentSync(c);
            PXWMLog(c,@"source_layout_refreshed",@{@"sourceW":@(source.width),
                @"sourceH":@(source.height),@"sourceEvent":@(ticket)});
            PXWMProbeContentGeometry(c,7);
        } @catch (__unused NSException *exception) {
            PXWMLog(c,@"source_layout_failed",@{@"sourceEvent":@(ticket)});
        } @finally {
            c->sourceLayout.busy=false;
            if (nativeReturned && c.generation==workGeneration && c->native.serial==workSerial &&
                c.sourceLayoutEpoch==workEpoch && c.card==workCard && c.canvas==workCanvas &&
                c.bridge==workBridge && c.canvas.superview==workCarrier && c.card.window==workWindow &&
                PXWMSourceLayoutOwns(c) && PXWMSourceLayoutFollowup(&c->sourceLayout,ticket))
                PXWMQueueSourceLayout(c);
        }
    });
}

/* sourceSize is the native evidence that the app's content axes are known.
 * Acting on this event is earlier than any 100ms retry and is not polling.
 * It only prepares a current opening ticket; every other call is delegated. */
static void PXWMSetSourceSize(id self, SEL command, CGSize size) {
    if (PXWMOriginalSetSourceSize) PXWMOriginalSetSourceSize(self, command, size);
    if (!NSThread.isMainThread || !PXWMContexts) return;
    /* Preserve the original synchronous FIRST-source preparation. Later
     * source changes are independent coalesced events, not a one-shot flag. */
    if (!PXWMSourceSizeValid(size.width,size.height)) {
        for (PXWMContext *candidate in PXWMContexts.allObjects)
            if (candidate.bridge==self && candidate.sourceSizeSeen && PXWMBindingIsActive(candidate))
                PXWMNoteSourceLayout(candidate,size,NO);
    } else if (PXWMOriginalLayout) {
        for (PXWMContext *candidate in PXWMContexts.allObjects) {
            if (candidate.bridge != self || !candidate.keyKnown) continue;
            if (!PXWMBindingIsActive(candidate) || candidate.deferredDockFrame ||
                !PXWMCardInNormalSpace(candidate.card)) continue;
            if (candidate.sourceSizeSeen) {
                PXWMNoteSourceLayout(candidate,size,NO);
                PXWMQueueSourceLayout(candidate);
                continue;
            }
            if (candidate.interacting || candidate.savePending) continue;
            candidate.sourceSizeSeen = YES;
            PXWMNoteSourceLayout(candidate,size,YES);
            candidate->sourceLayout.busy=true;
            @try { PXWMOriginalLayout(self, NSSelectorFromString(@"layoutHost")); }
            @finally { candidate->sourceLayout.busy=false; }
            PXWMLog(candidate, @"content_relaid_after_source_size",
                    @{@"sourceW":@(size.width), @"sourceH":@(size.height)});
            PXWMProbeContentGeometry(candidate, 5);
            PXWMQueueSourceLayout(candidate);
            break;
        }
    }
    PXWMContext *context = nil;
    for (PXWMContext *candidate in PXWMContexts.allObjects) {
        if (candidate.bridge != self || !PXWMOpeningTicketOwnsCanvas(candidate, candidate.canvas)) continue;
        if (context) return; // More than one current ticket: never choose by guess.
        context = candidate;
    }
    if (!context || context.resolved || context.initialTargetActive || context.interacting ||
        context.savePending || !PXWindowMemoryStore.shared.isLoaded) return;
    PXWMPrepareInitialLayoutWithNativeFrame(context, NULL, YES);
}

static void PXWMTryRestore(PXWMContext *context) {
    if (!context || context.restoring || context.interacting || context.savePending ||
        !PXWindowMemoryStore.shared.isLoaded) return;
    PXWMGeometry native;
    unsigned key = 0;
    if (!PXWMNormalGeometry(context, &native, &key)) return;
    if (context.deferredDockFrame) {
        /* Native may return to normal layout without the dock-tap selector.
         * Only accept a visible, interactive, exact current surface (the normal
         * geometry gate above); read the record afresh, not a pre-lock target. */
        if (PXWMObject(context.bridge,@"canvas")!=context.canvas ||
            ![PXWMObject(context.bridge,@"bundleID") isEqual:context.bundle] ||
            !PXWMCardInNormalSpace(context.card)) return;
        context.deferredDockFrame = NO;
        PXWMDockSpaceNote(context,@"restore_frame_native_ready",4);
    }
    if (context.returnArmed && (key!=0 || context.returnAway)) PXWMReturnObserve(context,native,key);
    BOOL returning=key==0 && context.returnAway && context.returnArmed &&
        context.measuredSourceW>0 && context.measuredSourceH>context.measuredSourceW &&
        !context.continuitySyncing && PXWMReturnOwns(context,native.reference);
    BOOL directionChange=context.resolved && context.keyKnown && context.key<=1 && key<=1 && context.key!=key;
    unsigned previousKey=context.key;
    uint64_t version=context->sourceLayout.version;
    BOOL shouldRestore = PXWMMayRestoreLayout(context.resolved, context.keyKnown,
                                            context.key, key, context.interacting, context.savePending);
    context.keyKnown = YES; context.key = key;
    if (!shouldRestore && !returning) return;
    NSDictionary *snapshot = PXWindowMemoryStore.shared.snapshot;
    context.resolved = YES;
    if (![snapshot[@"enabled"] boolValue]) {
        PXWMLog(context, @"restore_disabled", @{}); return;
    }
    PXWMGeometry saved;
    if (!PXWindowMemoryGeometry(snapshot, context.bundle, key, &saved)) {
        /* A missing or cleared entry is never a licence to recreate it from
         * runtime state. Retire the trip instead of rereading every layout. */
        if (returning) { context.returnArmed=NO; context.returnAway=NO; context.returnLate=NO; }
        PXWMLog(context, @"restore_native_default", @{}); return;
    }
    BOOL transientShape=(native.frame.width>native.frame.height)!=(key==1);
    BOOL portraitRecord=saved.frame.height>saved.frame.width;
    BOOL fallback=returning && portraitRecord && transientShape;
    /* If the source leads the outer frame, a uniform fit using the transient
     * frame would make a wrong-shaped continuity lock. Without an anchor
     * let the next real frame settle; never force a guessed rotation. */
    if (!fallback && directionChange && transientShape &&
        ((key==0 && portraitRecord) || (key==1 && saved.frame.width>saved.frame.height))) {
        context.key=previousKey;
        return;
    }
    PXWMRect shape=fallback ? context.returnGeometry.frame : native.frame;
    PXWMRect restored;
    if (!PXWMRestore(saved, native.reference, shape, &restored)) {
        PXWMLog(context, @"restore_rejected_geometry", @{}); return;
    }
    UIView *card = context.card;
    CGRect requested = PXWMToRect(restored);
    if (returning) {
        if (!PXWMReturnOwns(context,native.reference) || context->sourceLayout.version!=version) return;
        context.returnAway=NO; context.initialTargetActive=NO;
    }
    context.restoring = YES;
    @try { [UIView performWithoutAnimation:^{
        card.frame = requested;
        [card setNeedsLayout]; [card layoutIfNeeded];
        [card.window.rootViewController.view setNeedsLayout];
        [card.window.rootViewController.view layoutIfNeeded];
        if (returning && (!PXWMReturnOwns(context,native.reference) || context->sourceLayout.version!=version)) return;
        SEL layout = NSSelectorFromString(@"layoutHost");
        if (PXCloneInstanceMethodMatches(context.bridge, layout, @encode(void), @[]))
            PXCloneSendVoid(context.bridge, layout);
    }]; } @finally { context.restoring = NO; }
    if (returning) {
        PXWMGeometry now; unsigned observedKey=0;
        if (!PXWMNormalGeometry(context,&now,&observedKey) || observedKey!=key ||
            !PXWMReturnOwns(context,now.reference) || context->sourceLayout.version!=version) return;
    }
    CGRect actual = card.frame;
    BOOL matched = fabs(actual.origin.x-requested.origin.x)<1 && fabs(actual.origin.y-requested.origin.y)<1 &&
                   fabs(actual.size.width-requested.size.width)<1 && fabs(actual.size.height-requested.size.height)<1;
    if (matched) {
        PXWMArmContinuity(context,(PXWMGeometry){PXWMFromRect(actual),native.reference},key,
                          [snapshot[@"epoch"] unsignedLongLongValue],NO);
        if (fallback && context.returnArmed) {
            context.returnLate=YES; context.returnVersion=version;
            PXWMLog(context,@"portrait_return_anchor",@{@"key":@(key)});
        }
        PXWMQueueContentSync(context);
    }
    PXWMLog(context, matched ? @"restore_geometry_applied" : @"restore_native_layout_changed",
            @{ @"x": @(actual.origin.x), @"y": @(actual.origin.y), @"w": @(actual.size.width),
               @"h": @(actual.size.height), @"expectedW":@(requested.size.width), @"expectedH":@(requested.size.height),
               @"beforeW":@(native.frame.width), @"beforeH":@(native.frame.height),
               @"windowHidden":@(card.window.hidden),
               @"revision":snapshot[@"revision"] ?: @0, @"surface":@(PXWMBool(context.bridge,@"hasHostedSurface")) });
    PXWMVerifyRestore(context, restored, key, [snapshot[@"epoch"] unsignedLongLongValue]);
}

/* Geometry may not have a live scene/hostedSurface at the instant the user
 * begins resizing the just-opened window. Direction is a weaker fact than
 * permission to save: derive only host/content axes from the visible view tree,
 * then the normal full gate revalidates those axes and the frame at gesture end. */
static BOOL PXWMCaptureGestureOrientation(PXWMContext *context, unsigned *key) {
    if (!PXWMBindingIsActive(context) || !context.canvas.userInteractionEnabled) return NO;
    UIView *canvas = context.canvas;
    UIView *card = PXWMFindCard(canvas);
    UIWindow *window = canvas.window;
    if (!card || !window || !card.superview || window.screen != UIScreen.mainScreen ||
        window.hidden || window.alpha <= 0.1 || !CGAffineTransformIsIdentity(card.transform)) return NO;
    for (UIView *view = card; view; view = view.superview)
        if (view.hidden || view.alpha <= 0.1) return NO;
    UIView *parent = card.superview;
    CGRect visibleHost = CGRectIntersection(parent.bounds, [window convertRect:window.bounds toView:parent]);
    if (CGRectIsEmpty(visibleHost) || CGRectIsNull(visibleHost)) return NO;
    CGSize content = canvas.bounds.size;
    SEL source = NSSelectorFromString(@"hostedSourceSize");
    if (PXCloneInstanceMethodMatches(context.bridge, source, @encode(CGSize), @[])) {
        @try { content = ((CGSize (*)(id, SEL))objc_msgSend)(context.bridge, source); }
        @catch (__unused NSException *exception) { return NO; }
    }
    if (!isfinite(content.width) || !isfinite(content.height) || content.width <= 0 || content.height <= 0) return NO;
    if (key) *key = PXWMOrientationKey(visibleHost.size.width > visibleHost.size.height,
                                      content.width > content.height);
    return YES;
}

/* Starting frame is observable before a newly hosted scene reports its source
 * axes. This is only a before/after user-resize sample, not permission to save
 * or restore: the normal scene/direction gate is still required at the end. */
static BOOL PXWMCaptureGestureFrame(PXWMContext *context, PXWMRect *frame) {
    if (!frame || !PXWMBindingIsActive(context) || !context.canvas.userInteractionEnabled ||
        PXWMBool(context.bridge, @"fullscreenHandoff") ||
        PXWMBool(context.bridge, @"isHostedKeyboardVisible")) return NO;
    UIView *card = PXWMFindCard(context.canvas);
    UIWindow *window = card.window;
    if (!card || !window || !card.superview || window.screen != UIScreen.mainScreen ||
        window.hidden || window.alpha <= 0.1 || !CGAffineTransformIsIdentity(card.transform)) return NO;
    for (UIView *view = card; view; view = view.superview)
        if (view.hidden || view.alpha <= 0.1) return NO;
    CGSize host = window.bounds.size, screen = UIScreen.mainScreen.bounds.size;
    if (fabs(fmin(host.width,host.height)-fmin(screen.width,screen.height)) > 3 ||
        fabs(fmax(host.width,host.height)-fmax(screen.width,screen.height)) > 3) return NO;
    CGRect reference = CGRectIntersection(card.superview.bounds,
                      [window convertRect:window.bounds toView:card.superview]);
    PXWMGeometry geometry = {PXWMFromRect(card.frame), PXWMFromRect(reference)};
    if (!PXWMValidGeometry(geometry)) return NO;
    *frame = geometry.frame;
    return YES;
}

static PXWMContext *PXWMContextForGesture(UIGestureRecognizer *gesture) {
    UIWindow *window = gesture.view.window;
    if (!window) return nil;
    PXWMContext *match = nil;
    for (PXWMContext *context in PXWMContexts.allObjects) {
        if (!PXWMBindingIsActive(context) || context.canvas.window != window || !PXWMFindCard(context.canvas)) continue;
        if (match) return nil; // Never write one panel's geometry to an ambiguous window.
        match = context;
    }
    return match;
}

static void PXWMSettleSave(PXWMGesture *stamp, NSUInteger attempt) {
    PXWMContext *context = stamp.context;
    if (!PXWMBindingIsActive(context) || stamp.generation != context.generation || context.interacting ||
        !context.savePending || context.pendingGesture != stamp) return;
    PXWMGeometry geometry;
    unsigned key = 0;
    UIView *card = PXWMFindCard(context.canvas);
    CGSize host = card.window.bounds.size, screen = UIScreen.mainScreen.bounds.size;
    BOOL parked = card && card.window &&
        (fabs(fmin(host.width,host.height)-fmin(screen.width,screen.height)) > 3 ||
         fabs(fmax(host.width,host.height)-fmax(screen.width,screen.height)) > 3);
    if (parked) {
        context.continuityActive=NO; context.continuityMove=NO;
        context.savePending = NO; context.pendingGesture = nil;
        context.generation++;
        PXWMLog(context, @"save_cancelled_parked_window", @{});
        return;
    }
    // A geometry animation may still be showing a preview. Unrelated opacity
    // and shadow animations do not prevent reading the settled frame.
    CALayer *presentation = card.layer.presentationLayer;
    CGRect modelFrame = card.layer.frame;
    CGRect shownFrame = presentation ? presentation.frame : modelFrame;
    BOOL animation = presentation && card.layer.animationKeys.count > 0 &&
        (fabs(modelFrame.origin.x - shownFrame.origin.x) >= 1 ||
         fabs(modelFrame.origin.y - shownFrame.origin.y) >= 1 ||
         fabs(modelFrame.size.width - shownFrame.size.width) >= 1 ||
         fabs(modelFrame.size.height - shownFrame.size.height) >= 1);
    if (animation && attempt < 20) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 50*NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            PXWMSettleSave(stamp, attempt+1);
        }); return;
    }
    BOOL normal = PXWMNormalGeometry(context, &geometry, &key);
    if (PXWMMayWaitForGestureGeometry(normal, stamp.samples, 30)) {
        stamp.samples++;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,100*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
            PXWMSettleSave(stamp,attempt);
        });
        return; // keep savePending set so a late restore cannot overwrite the user
    }
    context.savePending = NO; context.pendingGesture = nil;
    if (!normal) {
        context.continuityActive=NO; context.continuityMove=NO;
        PXWMLog(context, @"save_skipped_non_normal_or_reset", @{ @"gate":@(context.geometryGate), @"samples":@(stamp.samples) });
        return;
    }
    BOOL orientationKnown = stamp.orientationKnown;
    unsigned orientation = stamp.orientation;
    BOOL orientationResolved = PXWMResolveGestureOrientation(YES, &orientationKnown, &orientation, key);
    stamp.orientationKnown = orientationKnown;
    stamp.orientation = orientation;
    if (!orientationResolved) {
        context.continuityActive=NO; context.continuityMove=NO;
        PXWMLog(context, @"save_skipped_direction_change", @{ @"known":@(orientationKnown), @"started":@(orientation), @"current":@(key) });
        return;
    }
    if (!PXWMMayStoreGesture(stamp.orientationKnown, stamp.orientation, key,
                              stamp.generation, context.generation, NO) ||
        !PXWMMayCommitGesture(stamp.orientationKnown, stamp.orientation, key,
                              stamp.generation, context.generation)) {
        context.continuityActive=NO; context.continuityMove=NO;
        PXWMLog(context, @"save_skipped_direction_change", @{ @"known":@(stamp.orientationKnown),
                   @"started":@(stamp.orientation), @"current":@(key), @"samples":@(stamp.samples) });
        return;
    }
    NSDictionary *snapshot = PXWindowMemoryStore.shared.snapshot;
    if (!PXWMMaySave([snapshot[@"enabled"] boolValue], stamp.epoch,
                    [snapshot[@"epoch"] unsignedLongLongValue], !animation, normal, YES)) {
        context.continuityActive=NO; context.continuityMove=NO;
        PXWMLog(context, @"save_skipped_non_normal_or_reset", @{@"gate":@(context.geometryGate),
                   @"normal":@(normal), @"animation":@(animation), @"epoch":@(stamp.epoch),
                   @"currentEpoch":snapshot[@"epoch"] ?: @0}); return;
    }
    context.key = key; context.keyKnown = YES; context.resolved = YES;
    if (!stamp.resizing) {
        PXWMGeometry saved,merged;
        PXWMRect target;
        BOOL hasSize=PXWMContinuityReady(context) && context.continuityKey==key;
        if (hasSize) saved=context.continuityGeometry;
        else hasSize=PXWindowMemoryGeometry(snapshot,context.bundle,key,&saved);
        if (hasSize && PXWMUpdateRememberedPosition(saved,geometry,&merged) &&
            PXWMRestore(merged,geometry.reference,geometry.frame,&target) &&
            !PXWMRectNear(geometry.frame,target,0.5)) {
            context.restoring=YES;
            @try {
                [UIView performWithoutAnimation:^{
                    card.frame=PXWMToRect(target);
                    [card setNeedsLayout]; [card layoutIfNeeded];
                }];
            } @finally { context.restoring=NO; }
            geometry.frame=PXWMFromRect(card.frame);
            if (!PXWMValidGeometry(geometry)) return;
        }
    }
    PXWMArmContinuity(context,geometry,key,stamp.epoch,NO);
    PXWMQueueContentSync(context);
    PXWMQueueSourceLayout(context);
    PXWMLog(context,@"gesture_end_geometry",
        @{@"x":@(geometry.frame.x),@"y":@(geometry.frame.y),
          @"w":@(geometry.frame.width),@"h":@(geometry.frame.height),@"resize":@(stamp.resizing)});
    if (stamp.resizing) {
        BOOL startingKnown = stamp.startingSizeKnown;
        if (!PXWMUserSizeChanged(startingKnown, stamp.startingFrame, geometry.frame)) {
            /* An unreadable starting frame must not throw the gesture away: the
             * window is normal, settled and the user finished a resize. Only a
             * *known* unchanged size is a real no-op. */
            if (startingKnown) {
                PXWMLog(context, @"resize_unchanged_no_save", @{@"startingSizeKnown":@YES});
                return;
            }
            PXWMLog(context, @"resize_unknown_start_saved",
                    @{@"w":@(geometry.frame.width), @"h":@(geometry.frame.height)});
        }
        PXWMLog(context, @"save_user_geometry", @{@"x":@(geometry.frame.x),@"y":@(geometry.frame.y),
                  @"w":@(geometry.frame.width),@"h":@(geometry.frame.height), @"resize":@YES,
                  @"beforeW":@(stamp.startingFrame.width), @"beforeH":@(stamp.startingFrame.height)});
        [PXWindowMemoryStore.shared saveGeometry:geometry bundle:context.bundle orientation:key observedEpoch:stamp.epoch];
    } else {
        PXWMLog(context, @"save_user_position_only", @{@"x":@(geometry.frame.x),@"y":@(geometry.frame.y),
                  @"observedW":@(geometry.frame.width),@"observedH":@(geometry.frame.height), @"resize":@NO});
        [PXWindowMemoryStore.shared savePosition:geometry bundle:context.bundle orientation:key observedEpoch:stamp.epoch];
    }
}

static void PXWMGestureAction(id panel, SEL command, UIGestureRecognizer *gesture,
                             void (*original)(id,SEL,id)) {
    if (!NSThread.isMainThread || ![gesture isKindOfClass:UIGestureRecognizer.class]) {
        if (original) original(panel,command,gesture); return;
    }
    UIGestureRecognizerState phase = gesture.state;
    if (phase==UIGestureRecognizerStateCancelled || phase==UIGestureRecognizerStateFailed) {
        PXWMGesture *cancelled=objc_getAssociatedObject(gesture,PXWMGestureKey);
        cancelled.context.continuityActive=NO;
        cancelled.context.continuityMove=NO;
    }
    if (phase == UIGestureRecognizerStateBegan) {
        PXWMContext *context = PXWMContextForGesture(gesture);
        if (context) {
            PXWMGeometry moveAnchor=context.continuityGeometry;
            unsigned moveKey=context.continuityKey;
            BOOL canKeepSize=PXWMContinuityReady(context);
            NSDictionary *moveSnapshot=PXWindowMemoryStore.shared.snapshot;
            if (!canKeepSize && context.continuityActive &&
                context.continuityGeneration==context.generation &&
                context.continuityEpoch==[moveSnapshot[@"epoch"] unsignedLongLongValue] &&
                [moveSnapshot[@"enabled"] boolValue] && PXWMValidGeometry(moveAnchor))
                canKeepSize=YES; // Retain the known target; Ready still gates every application.
            if (!canKeepSize) canKeepSize=PXWMNormalGeometry(context,&moveAnchor,&moveKey);
            context.keyboardRestorePending=NO;
            context.returnArmed=NO; context.returnAway=NO; context.returnLate=NO;
            context.generation++; context.interacting = YES; context.resolved = YES; context.savePending = NO;
            context.continuityActive=NO; context.continuityMove=NO;
            context.pendingGesture = nil;
            context.initialTargetActive = NO;
            PXWMGesture *stamp = [PXWMGesture new];
            stamp.context = context; stamp.generation = context.generation;
            stamp.epoch = [PXWindowMemoryStore.shared.snapshot[@"epoch"] unsignedLongLongValue];
            stamp.resizing = command == NSSelectorFromString(@"resizeHost:");
            PXWMRect startingFrame = {0};
            stamp.startingSizeKnown = PXWMCaptureGestureFrame(context, &startingFrame);
            stamp.startingFrame = startingFrame;
            unsigned startingKey = 0;
            stamp.orientationKnown = PXWMCaptureGestureOrientation(context, &startingKey);
            stamp.orientation = startingKey;
            if (stamp.orientationKnown) { context.keyKnown = YES; context.key = startingKey; }
            if (!stamp.resizing && canKeepSize)
                PXWMArmContinuity(context,moveAnchor,moveKey,stamp.epoch,YES);
            objc_setAssociatedObject(gesture,PXWMGestureKey,stamp,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            PXWMLog(context, @"gesture_begin", @{@"resize":@(command == NSSelectorFromString(@"resizeHost:")),
                     @"geometryKnown":@(stamp.orientationKnown), @"gate":@(context.geometryGate),
                     @"startKnown":@(stamp.startingSizeKnown),@"startX":@(startingFrame.x),
                     @"startY":@(startingFrame.y),@"startW":@(startingFrame.width),
                     @"startH":@(startingFrame.height),@"sizeHeld":@(context.continuityActive)});
        } else {
            PXWMLog(nil, @"gesture_no_bound_window", @{@"resize":@(command == NSSelectorFromString(@"resizeHost:"))});
        }
    }
    if (original) original(panel,command,gesture);
    PXWMGesture *activeStamp=objc_getAssociatedObject(gesture,PXWMGestureKey);
    if (activeStamp && !activeStamp.resizing && phase!=UIGestureRecognizerStateCancelled &&
        phase!=UIGestureRecognizerStateFailed) {
        PXWMContext *moving=activeStamp.context;
        PXWMGeometry observed; unsigned observedKey=0;
        if (PXWMContinuityReady(moving) && PXWMNormalGeometry(moving,&observed,&observedKey) &&
            observedKey==moving.continuityKey) {
            PXWMRect target;
            if (PXWMKeepMoveSize(moving.continuityGeometry,observed,&target)) {
                PXWMGeometry latest=moving.continuityGeometry; latest.frame=target;
                moving.continuityGeometry=latest;
                if (!PXWMRectNear(observed.frame,target,0.5)) {
                    moving.restoring=YES;
                    @try {
                        moving.card.frame=PXWMToRect(target);
                        [moving.card setNeedsLayout]; [moving.card layoutIfNeeded];
                    } @finally { moving.restoring=NO; }
                }
            }
        }
        PXWMQueueContentSync(moving);
    }
    if (phase == UIGestureRecognizerStateEnded || phase == UIGestureRecognizerStateCancelled ||
        phase == UIGestureRecognizerStateFailed) {
        PXWMGesture *stamp = objc_getAssociatedObject(gesture,PXWMGestureKey);
        PXWMContext *context = stamp.context;
        if (stamp && context.generation == stamp.generation) {
            context.interacting = NO;
            if (phase == UIGestureRecognizerStateEnded) {
                context.savePending = YES;
                context.pendingGesture = stamp;
                PXWMSettleSave(stamp,0);
            } else {
                context.savePending = NO;
                context.pendingGesture = nil;
                context.generation++;
                context.continuityActive=NO; context.continuityMove=NO;
                PXWMLog(context,@"gesture_cancel_no_save",@{});
            }
        }
        objc_setAssociatedObject(gesture,PXWMGestureKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}
static void PXWMMove(id self,SEL command,id gesture) {
    PXWMGestureAction(self,command,gesture,PXWMOriginalMove);
}
static void PXWMResize(id self,SEL command,id gesture) {
    PXWMGestureAction(self,command,gesture,PXWMOriginalResize);
}
/* Observe only the existing normal card(s) touched by this native action.
 * A resize which already ended may finish its normal, settled save BEFORE
 * parking; any still-unsettled callback is cancelled, never sampled in dock. */
static void PXWMPrepareForNativePark(UIWindow *window) {
    if (!NSThread.isMainThread) return;
    NSMutableArray<PXWMContext *> *matches = [NSMutableArray array];
    for (PXWMContext *context in PXWMContexts.allObjects) {
        if (!PXWMBindingIsActive(context) || (window && context.canvas.window != window)) continue;
        UIView *card = PXWMFindCard(context.canvas);
        UIWindow *hostWindow = card.window;
        if (!card || !hostWindow || hostWindow.hidden || hostWindow.alpha <= 0.1 ||
            hostWindow.screen != UIScreen.mainScreen || !CGAffineTransformIsIdentity(card.transform)) continue;
        CGSize host = hostWindow.bounds.size, screen = UIScreen.mainScreen.bounds.size;
        if (fabs(fmin(host.width,host.height)-fmin(screen.width,screen.height)) > 3 ||
            fabs(fmax(host.width,host.height)-fmax(screen.width,screen.height)) > 3) continue;
        [matches addObject:context];
    }
    if (matches.count != 1) return;
    PXWMContext *context = matches.firstObject;
    if (context.pendingGesture && context.savePending && !context.interacting)
        PXWMSettleSave(context.pendingGesture,0);
    context.generation++;
    context.returnArmed=NO; context.returnAway=NO; context.returnLate=NO;
    context.visibilityParkPending = YES;
    context.visibilityParkSettled = NO;
    context.visibilityParkCheckGeneration++;
    context.visibilityRestorePending = NO;
    context.visibilityEpoch++;
    PXWMVisibilityUnreport(context);
    context.keyboardRestorePending=NO;
    context.savePending = NO; context.pendingGesture = nil;
    context.interacting = NO; context.initialTargetActive = NO;
    context.continuityActive=NO; context.continuityMove=NO;
    PXWMScheduleExpansionProbe(context,1);
    PXWMLog(context, @"native_park_no_size_save", @{});
}
static void PXWMDockTapped(id self, SEL command, id sender) {
    if (NSThread.isMainThread) PXUQPanelOwner=self;
    UIWindow *window = [sender isKindOfClass:UIView.class] ? [(UIView *)sender window] : nil;
    PXWMPrepareForNativePark(window);
    if (PXWMOriginalDockTapped) PXWMOriginalDockTapped(self, command, sender);
    PXWMVisibilityReconcileWindow(window);
    PXWMVisibilityAfterParkWindow(window);
    PXWMRefreshDockControlLevel();
}
static void PXWMBottomDoubleTapped(id self, SEL command) {
    if (NSThread.isMainThread) PXUQPanelOwner=self;
    PXWMPrepareForNativePark(nil);
    if (PXWMOriginalBottomDoubleTapped) PXWMOriginalBottomDoubleTapped(self, command);
    PXWMVisibilityReconcileWindow(nil);
    PXWMVisibilityAfterParkWindow(nil);
    PXWMRefreshDockControlLevel();
}
static void PXWMBottomHeld(id self, SEL command, id gesture) {
    if (NSThread.isMainThread) PXUQPanelOwner=self;
    UIWindow *window = [gesture isKindOfClass:UIGestureRecognizer.class] ?
                       [(UIGestureRecognizer *)gesture view].window : nil;
    if ([gesture isKindOfClass:UIGestureRecognizer.class] &&
        [(UIGestureRecognizer *)gesture state] == UIGestureRecognizerStateBegan)
        PXWMPrepareForNativePark(window);
    if (PXWMOriginalBottomHeld) PXWMOriginalBottomHeld(self, command, gesture);
    PXWMVisibilityReconcileWindow(window);
    PXWMVisibilityAfterParkWindow(window);
    PXWMRefreshDockControlLevel();
}

static PXWMContext *PXWMDetachBinding(id bridge) {
    PXWMContext *context = objc_getAssociatedObject(bridge, PXWMContextKey);
    if (context) {
        PXWMHostObserve(context,PXWHClose);
        PXWMStopProbe(context);
        PXWMStopExpansionProbe(context,PXWMEdgeTraceReasonWindowClosed);
        if (context.exitSource) {
            dispatch_source_cancel(context.exitSource);
            context.exitSource = nil;
            PXWMLog(context, @"exit_watch_detached", @{});
        }
        context.visibilityCancelled = YES;
        context.visibilityEpoch++;
        PXWMVisibilityUnreport(context);
        PXWMNativeClose(&context->native);
        context.generation++;
        context.pendingGesture = nil; context.savePending = NO;
        context.initialTargetActive = NO;
        context.continuityActive=NO; context.continuityMove=NO;
        objc_setAssociatedObject(bridge, PXWMContextKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        PXWMRefreshHostClock();
    }
    return context;
}

static void PXWMOpen(id self,SEL command,id bundle,id canvas,id overlay,void (^completion)(BOOL)) {
    if (!PXWMOriginalOpen) return;
    if (!NSThread.isMainThread) {
        PXWMOriginalOpen(self,command,bundle,canvas,overlay,completion);
        return;
    }
    // The bridge closes the previous scene synchronously before assigning the
    // incoming canvas. Until the native call returns, track only a ticket.
    // If native rejects the request without closing, leave the old binding alone.
    PXWMContext *superseded = objc_getAssociatedObject(self, PXWMOpenTicketKey);
    if (superseded) superseded->native.cancelled = true;
    PXWMContext *ticket = nil;
    if ([bundle isKindOfClass:NSString.class] && [bundle length] && [canvas isKindOfClass:UIView.class]) {
        ticket = [PXWMContext new];
        ticket.openedAt = CACurrentMediaTime();
        ticket.bridge = self; ticket.canvas = canvas; ticket.bundle = bundle;
        if (++PXWMNextSerial == 0) ++PXWMNextSerial;
        PXWMNativeBegin(&ticket->native, PXWMNextSerial);
        PXWMLog(ticket, @"native_open_observed", @{});
    }
    objc_setAssociatedObject(self, PXWMOpenTicketKey, ticket, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (ticket && PXWMContexts) [PXWMContexts addObject:ticket];
    void (^forwardCompletion)(BOOL) = completion;
    if (ticket && completion) {
        // Native can return with an attached canvas before a deferred rejection.
        // Until this exact open completes, layout callbacks must not publish it.
        ticket.visibilityAwaitingOpen = YES;
        void (^nativeCompletion)(BOOL) = [completion copy];
        NSUInteger openingGeneration=ticket.generation;
        forwardCompletion = ^(BOOL ok) {
            @try {
                void (^prepareOwnTicket)(void) = ^{
                    if (ok && ticket.generation==openingGeneration && !ticket->native.cancelled &&
                        (objc_getAssociatedObject(self,PXWMOpenTicketKey)==ticket || PXWMBindingIsActive(ticket)))
                        PXWMPrepareInitialLayout(ticket);
                };
                if (NSThread.isMainThread) prepareOwnTicket();
                else dispatch_sync(dispatch_get_main_queue(),prepareOwnTicket);
            } @catch (__unused NSException *exception) {
                PXWMLog(ticket, @"restore_initial_geometry_exception", @{});
            }
            nativeCompletion(ok);
            PXWMVisibilityAfterReveal(ticket, ok);
            if (NSThread.isMainThread && ticket.generation==openingGeneration && PXWMBindingIsActive(ticket))
                PXWindowInputDiagnosticsObserve(self,6);
        };
    }
    BOOL returnedNormally = NO;
    @try {
        PXWMOriginalOpen(self,command,bundle,canvas,overlay,forwardCompletion);
        returnedNormally = YES;
    } @finally {
        if (ticket) {
            BOOL current = objc_getAssociatedObject(self, PXWMOpenTicketKey) == ticket;
            if (current) objc_setAssociatedObject(self, PXWMOpenTicketKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            BOOL matches = returnedNormally && current && PXWMObject(self, @"canvas") == canvas &&
                           [PXWMObject(self, @"bundleID") isEqual:ticket.bundle];
            if (PXWMNativeReturned(&ticket->native, current, matches, returnedNormally)) {
                objc_setAssociatedObject(self, PXWMContextKey, ticket, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                [PXWMContexts addObject:ticket];
                PXWMArmExit(ticket, 0);
                PXWindowInputDiagnosticsBind(self,ticket.canvas,ticket.bundle,ticket->native.serial,ticket.openedAt);
                /* Remember the card while canvas and bundle still match exactly. */
                if (!ticket.card) ticket.card = PXWMFindCard(ticket.canvas);
                if (!ticket.card) {
                    id hostView = PXWMObject(self, @"hostView");
                    if ([hostView isKindOfClass:UIView.class]) ticket.card = PXWMFindCard(hostView);
                }
                /* Bind is the last moment canvas+bundle still match this open, and
                 * the window has not been shown yet. Hand the remembered frame to
                 * the card here instead of waiting for the vendor's later write. */
                PXWMRect bindTarget; unsigned bindKey = 0;
                BOOL bindRecord = PXWMInitialCardSavedFrame(ticket, &bindTarget, &bindKey);
                if (bindRecord && !ticket.card) {
                    /* Bounded: one record per open says the record existed but the
                     * card was not reachable at bind. */
                    static uint64_t lastBindMissSerial;
                    if (lastBindMissSerial != ticket->native.serial) {
                        lastBindMissSerial = ticket->native.serial;
                        PXWMLog(ticket, @"first_frame_bind_no_card",
                                @{@"serial":@(ticket->native.serial)});
                    }
                }
                /* A wake refresh may reopen the very same still-parked canvas.
                 * The saved frame belongs to the expanded coordinate space. */
                if (bindRecord && ticket.card && !ticket.card.window && CGAffineTransformIsIdentity(ticket.card.transform)) {
                    /* A fresh unattached card is not proof of parking. Leave its
                     * initial ticket eligible for the next native layout. */
                    PXWMLog(ticket,@"first_frame_waiting_for_window",@{});
                } else if (bindRecord && ticket.card && !PXWMCardInNormalSpace(ticket.card))
                    PXWMDeferDockFrame(ticket,1);
                else if (bindRecord && ticket.card) {
                    UIView *card = ticket.card;
                    PXWMRect nativeFrame = PXWMFromRect(card.frame);
                    ticket.initialNativeFrame = nativeFrame;
                    ticket.initialTarget = bindTarget;
                    ticket.initialTargetKey = bindKey;
                    ticket.key = bindKey;
                    ticket.keyKnown = YES;
                    ticket.initialTargetEpoch =
                        [PXWindowMemoryStore.shared.snapshot[@"epoch"] unsignedLongLongValue];
                    ticket.initialTargetDeadline = CACurrentMediaTime() + 2.0;
                    ticket.initialTargetAppliedAtBind = YES;
                    ticket.initialFrameSubstituted = NO;
                    ticket.initialContentRefreshed = NO;
                    PXWMFirstFrameSnapshot(ticket,bindTarget,1,0);
                    ticket.restoring = YES;
                    [UIView performWithoutAnimation:^{
                        card.frame = PXWMToRect(bindTarget);
                        [card setNeedsLayout]; [card layoutIfNeeded];
                    }];
                    ticket.restoring = NO;
                    PXWMFirstFrameSnapshot(ticket,bindTarget,1,1);
                    ticket.initialTargetActive = YES;
                    ticket.resolved = YES;
                    PXWMGeometry remembered;
                    NSDictionary *bindSnapshot=PXWindowMemoryStore.shared.snapshot;
                    if (PXWindowMemoryGeometry(bindSnapshot,ticket.bundle,bindKey,&remembered))
                        PXWMArmContinuity(ticket,remembered,bindKey,ticket.initialTargetEpoch,NO);
                    PXWMLog(ticket, @"first_frame_memory_applied_at_bind",
                            @{@"fromW":@(nativeFrame.width), @"fromH":@(nativeFrame.height),
                              @"toW":@(bindTarget.width), @"toH":@(bindTarget.height),
                              @"orientationKey":@(bindKey),
                              @"revision":PXWindowMemoryStore.shared.snapshot[@"revision"] ?: @0});
                    /* Same one-shot settle the prepared path uses: if the vendor
                     * animation later lands on the native default, put the
                     * remembered frame back once, without animation. */
                    PXWMScheduleInitialSettle(ticket);
                    ticket.diagnosticProbeEligible = YES;
                    PXWMProbeContentGeometry(ticket, 0);
                    PXWMUpdateProbe(ticket, [bindSnapshot[@"diagnostics"] boolValue]);
                }
                PXWMLog(ticket, @"native_window_bound", @{});
            } else {
                PXWMLog(ticket, @"native_window_not_bound", @{@"current":@(current), @"matches":@(matches),
                        @"returned":@(returnedNormally), @"initialCleanup":@(ticket->native.initialCleanupSeen)});
            }
        }
    }
    if (PXWMBindingIsActive(ticket)) {
        PXWMVisibilityReconcile(ticket);
        if (!completion) PXWMVisibilityAfterReveal(ticket, YES);
    }
    BOOL knownSize = NO;
    if (ticket.bundle.length) {
        NSDictionary *snapshot = PXWindowMemoryStore.shared.snapshot;
        PXWMGeometry savedGeometry;
        knownSize = PXWindowMemoryGeometry(snapshot, ticket.bundle, 0, &savedGeometry) ||
                    PXWindowMemoryGeometry(snapshot, ticket.bundle, 1, &savedGeometry) ||
                    PXWindowMemoryGeometry(snapshot, ticket.bundle, 2, &savedGeometry) ||
                    PXWindowMemoryGeometry(snapshot, ticket.bundle, 3, &savedGeometry);
    }
    PXWMLog(ticket, knownSize ? @"native_window_bound_with_memory" : @"native_window_bound_default",
            @{@"memoryLoaded":@(PXWindowMemoryStore.shared.isLoaded)});
    if (PXWMBindingIsActive(ticket)) {
        PXWMRefreshHostClock();
        PXWMHostObserve(ticket,0);
        if (!ticket.edgeExpansionTrace) PXWMScheduleExpansionProbe(ticket,4);
    }
    BOOL geometryReady = PXWMNormalGeometry(ticket, NULL, NULL);
    if (!ticket.resolved) {
        if (geometryReady) PXWMTryRestore(ticket);
        if (!ticket.resolved) PXWMScheduleRestore(ticket);
    }
    __weak PXWMContext *weakContext = ticket;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,3*NSEC_PER_SEC),dispatch_get_main_queue(), ^{
        PXWMContext *pending = weakContext;
        if (PXWMBindingIsActive(pending) && !pending.resolved && !pending.deferredDockFrame && !pending.interacting)
            PXWMLog(pending, @"restore_waiting_native_geometry", @{@"gate":@(pending.geometryGate),
                     @"attempts":@(pending.restoreRetryAttempts), @"loaded":@(PXWindowMemoryStore.shared.isLoaded)});
    });
}
static void PXWMLayout(id self,SEL command) {
    PXWMContext *context = nil;
    if (NSThread.isMainThread) {
        // The synchronous initial close must still run. Only the current
        // post-cleanup ticket can prepare geometry inside native open.
        context = objc_getAssociatedObject(self,PXWMOpenTicketKey) ?: objc_getAssociatedObject(self,PXWMContextKey);
        PXWMPrepareInitialLayout(context);
        PXWMReconcileRuntimeFrame(context);
    }
    if (PXWMOriginalLayout) PXWMOriginalLayout(self,command);
    if (NSThread.isMainThread) {
        PXWMReconcileRuntimeFrame(context);
        PXWMQueueContentSync(context);
        PXWMProbeContentGeometry(context,3);
        PXWindowInputDiagnosticsObserve(self,8);
        // Native layout establishes hostCard's default geometry and sourceSize.
        // Apply saved geometry now, before the original returns to its reveal/centering
        // completion; otherwise the first visible frame can still be the default.
        if (context && context->native.entering)
            PXWMPrepareInitialLayout(context);
        PXWMTryRestore(context);
        if (context && !context.resolved) PXWMScheduleRestore(context);
        PXWMQueueSourceLayout(context);
        PXWMVisibilityReconcile(context);
    }
}
static void PXWMClose(id self,SEL command) {
    PXWindowInputDiagnosticsClose(self);
    if (NSThread.isMainThread) {
        PXWMContext *ticket = objc_getAssociatedObject(self, PXWMOpenTicketKey);
        PXWMContext *context = PXWMDetachBinding(self);
        BOOL initial = ticket && PXWMNativeClose(&ticket->native);
        if (initial) PXWMLog(ticket, @"native_initial_cleanup_preserved", @{});
        else if (context || ticket)
            PXWMLog(context ?: ticket, @"native_close_no_transient_save", @{});
    }
    if (PXWMOriginalClose) PXWMOriginalClose(self,command);
    PXWMRefreshDockControlLevel();
}
static void PXWMControllerLayout(id self,SEL command) {
    if (PXWMOriginalControllerLayout) PXWMOriginalControllerLayout(self,command);
    if (!NSThread.isMainThread) return;
    UIWindow *window = [self isKindOfClass:UIViewController.class] ? [(UIViewController *)self view].window : nil;
    for (PXWMContext *context in PXWMContexts.allObjects) {
        if (!window || context.canvas.window != window) continue;
        PXWindowInputDiagnosticsObserve(context.bridge,9);
        PXWMReconcileRuntimeFrame(context);
        PXWMQueueContentSync(context);
        if (context->native.entering && !context.resolved)
            PXWMPrepareInitialLayoutWithNativeFrame(context, NULL, YES);
        PXWMTryRestore(context);
        if (!context.resolved) PXWMScheduleRestore(context);
        PXWMQueueSourceLayout(context);
        PXWMVisibilityReconcile(context);
    }
}
static Class PXWMVendorClass(NSString *suffix) {
    unsigned count = 0;
    Class *classes = objc_copyClassList(&count);
    Class found = Nil;
    for (unsigned i=0; i<count; ++i) {
        const char *image = class_getImageName(classes[i]);
        if (image && [[NSString stringWithUTF8String:image].lastPathComponent isEqual:@"ParallelX.dylib"] &&
            [NSStringFromClass(classes[i]) hasSuffix:suffix]) { found = classes[i]; break; }
    }
    free(classes); return found;
}
BOOL PXWindowMemoryInstall(Class panel,Class bridge,Class hostController) {
    if (!NSThread.isMainThread) return NO;
    PXWindowMemoryStore *store = PXWindowMemoryStore.shared;
    BOOL quitReady = PXUQInstall();
    if (!PXWMForegroundNotifying) {
        PXWMForegroundNotifying = YES;
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification
                    object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            (void)note;
            [store reload];
            [store diagnostic:@"springboard_foreground_reload" details:@{}];
        }];
    }
    if (PXWMOriginalOpen && PXWMOriginalMove && PXWMOriginalResize && PXWMOriginalLayout &&
        PXWMOriginalClose && PXWMOriginalControllerLayout && PXWMOriginalCardSetFrame &&
        PXWMOriginalRestoreDockTapped && PXWMOriginalExternalOpen) return quitReady;
    [store reload];
    PXWMCardClass = PXWMVendorClass(@"PXHostCard");
    if (!hostController) hostController = PXWMVendorClass(@"PXHostViewController");
    NSArray *objects = @[@"@"];
    SEL move = NSSelectorFromString(@"moveHost:");
    SEL resize = NSSelectorFromString(@"resizeHost:");
    SEL open = NSSelectorFromString(@"openApplication:inView:keyboardOverlay:completion:");
    SEL layout = NSSelectorFromString(@"layoutHost");
    SEL close = NSSelectorFromString(@"close");
    SEL controllerLayout = @selector(viewDidLayoutSubviews);
    SEL cardFrame = @selector(setFrame:);
    if (!PXWMCardClass || !PXCloneClassInstanceMethodMatches(panel,move,@encode(void),objects) ||
        !PXCloneClassInstanceMethodMatches(panel,resize,@encode(void),objects) ||
        !PXCloneClassInstanceMethodMatches(bridge,open,@encode(void),@[@"@",@"@",@"@",@"@?"]) ||
        !PXCloneClassInstanceMethodMatches(bridge,layout,@encode(void),@[]) ||
        !PXCloneClassInstanceMethodMatches(bridge,close,@encode(void),@[]) ||
        !PXCloneClassInstanceMethodMatches(hostController,controllerLayout,@encode(void),@[])) return NO;
    if (!PXWMContexts) PXWMContexts = [NSHashTable weakObjectsHashTable];
    (void)PXWindowInputDiagnosticsInstall(bridge); // Optional observer never gates original startup.
#define PXWM_HOOK(klass,selector,replacement,target,type) \
    do { if (!(target)) { IMP saved = NULL; \
        if (PXCloneHookMessage(klass,selector,(IMP)replacement,&saved)) target = (type)saved; } } while(0)
    PXWM_HOOK(panel,move,PXWMMove,PXWMOriginalMove,void (*)(id,SEL,id));
    PXWM_HOOK(panel,resize,PXWMResize,PXWMOriginalResize,void (*)(id,SEL,id));
    PXWM_HOOK(bridge,open,PXWMOpen,PXWMOriginalOpen,void (*)(id,SEL,id,id,id,void (^)(BOOL)));
    PXWM_HOOK(bridge,layout,PXWMLayout,PXWMOriginalLayout,void (*)(id,SEL));
    PXWM_HOOK(bridge,close,PXWMClose,PXWMOriginalClose,void (*)(id,SEL));
    PXWM_HOOK(hostController,controllerLayout,PXWMControllerLayout,PXWMOriginalControllerLayout,void (*)(id,SEL));
    PXWM_HOOK(PXWMCardClass,cardFrame,PXWMCardSetFrame,PXWMOriginalCardSetFrame,void (*)(id,SEL,CGRect));
    SEL cardInit = @selector(initWithFrame:);
    // Optional: if the vendor ever stops creating cards with a frame, the
    // pre-existing first-frame path stays the fallback.
    if (PXCloneClassInstanceMethodMatches(PXWMCardClass, cardInit, @encode(id),
            @[[NSString stringWithUTF8String:@encode(CGRect)]]))
        PXWM_HOOK(PXWMCardClass,cardInit,PXWMCardInit,PXWMOriginalCardInit,id (*)(id,SEL,CGRect));
    SEL setSourceSize = NSSelectorFromString(@"setSourceSize:");
    NSString *sizeType = [NSString stringWithUTF8String:@encode(CGSize)];
    if (PXCloneClassInstanceMethodMatches(bridge, setSourceSize, @encode(void), @[sizeType]))
        PXWM_HOOK(bridge,setSourceSize,PXWMSetSourceSize,PXWMOriginalSetSourceSize,void (*)(id,SEL,CGSize));
    Class dockCoordinator = PXWMVendorClass(@"PXDockCoordinator");
    SEL restoreDock = NSSelectorFromString(@"restoreDockTapped:");
    if (PXCloneClassInstanceMethodMatches(dockCoordinator, restoreDock, @encode(void), objects))
        PXWM_HOOK(dockCoordinator,restoreDock,PXWMRestoreDockTapped,PXWMOriginalRestoreDockTapped,void (*)(id,SEL,id));
    SEL parkDock = NSSelectorFromString(@"dockTapped:");
    SEL parkDouble = NSSelectorFromString(@"bottomDoubleTapped");
    SEL parkHeld = NSSelectorFromString(@"bottomHeld:");
    if (PXCloneClassInstanceMethodMatches(panel, parkDock, @encode(void), objects))
        PXWM_HOOK(panel,parkDock,PXWMDockTapped,PXWMOriginalDockTapped,void (*)(id,SEL,id));
    if (PXCloneClassInstanceMethodMatches(panel, parkDouble, @encode(void), @[]))
        PXWM_HOOK(panel,parkDouble,PXWMBottomDoubleTapped,PXWMOriginalBottomDoubleTapped,void (*)(id,SEL));
    if (PXCloneClassInstanceMethodMatches(panel, parkHeld, @encode(void), objects))
        PXWM_HOOK(panel,parkHeld,PXWMBottomHeld,PXWMOriginalBottomHeld,void (*)(id,SEL,id));
    SEL configured = NSSelectorFromString(@"performConfiguredAction:");
    SEL configuredSearch = NSSelectorFromString(@"performConfiguredAction:fromSearchFavorites:");
    if (PXCloneClassInstanceMethodMatches(bridge, configured, @encode(BOOL), objects))
        PXWM_HOOK(bridge,configured,PXWMConfiguredAction,PXWMOriginalConfiguredAction,BOOL (*)(id,SEL,id));
    if (PXCloneClassInstanceMethodMatches(bridge, configuredSearch, @encode(BOOL),
            @[@"@", [NSString stringWithUTF8String:@encode(BOOL)]]))
        PXWM_HOOK(bridge,configuredSearch,PXWMConfiguredActionSearch,PXWMOriginalConfiguredActionSearch,BOOL (*)(id,SEL,id,BOOL));
    SEL externalOpen = NSSelectorFromString(@"externalOpenApplication:source:");
    NSArray *externalOpenArgs = @[@"@", @"@"];
    if (PXCloneClassMethodMatches(panel, externalOpen, @encode(void), externalOpenArgs, NULL))
        PXWM_HOOK(object_getClass((id)panel),externalOpen,PXWMExternalOpen,PXWMOriginalExternalOpen,void (*)(id,SEL,id,id));
#undef PXWM_HOOK
    if (!PXWMLoadNotifying) {
        PXWMLoadNotifying = YES;
        [NSNotificationCenter.defaultCenter addObserverForName:PXWindowMemoryDidLoadNotification
              object:store
              queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            (void)note;
            (void)PXUQInstall();
            NSDictionary *snapshot = store.snapshot;
            [store diagnostic:@"runtime_snapshot_received" details:@{@"loaded":@(store.isLoaded),
                       @"revision":snapshot[@"revision"] ?: @0}];
            BOOL diagnostics = [snapshot[@"diagnostics"] boolValue];
            PXWMRefreshHostClock();
            for (PXWMContext *context in PXWMContexts.allObjects) {
                uint64_t epoch=store.hostDiagnosticEpoch;
                if (!epoch || context.edgeExpansionTrace.hostEpoch!=epoch)
                    PXWMStopExpansionProbe(context,PXWMEdgeTraceReasonDisabled);
                if (!epoch) context->hostWatch=(PXWMHostGate){0};
                else if (context->hostWatch.epoch!=epoch) PXWMHostObserve(context,0);
                PXWMUpdateProbe(context, diagnostics);
                PXWMTryRestore(context);
                if (context && !context.resolved) PXWMScheduleRestore(context);
            }
        }];
    }
    BOOL ready = PXWMOriginalOpen && PXWMOriginalMove && PXWMOriginalResize && PXWMOriginalLayout &&
                 PXWMOriginalClose && PXWMOriginalControllerLayout;
    [store diagnostic:@"hook_status" details:@{@"ready":@(ready),
        @"userQuitSourceReady":@(PXUQSourceOriginal != NULL), @"userQuitConfirmReady":@(PXUQConfirmOriginal != NULL),
        @"cardFrameReady":@(PXWMOriginalCardSetFrame != NULL),
        @"cardInitReady":@(PXWMOriginalCardInit != NULL),
        @"dockExpansionReady":@(PXWMOriginalRestoreDockTapped != NULL),
        @"externalExpansionReady":@(PXWMOriginalExternalOpen != NULL),
        @"actionExpansionReady":@(PXWMOriginalConfiguredAction != NULL && PXWMOriginalConfiguredActionSearch != NULL),
        @"parkBoundaryReady":@(PXWMOriginalDockTapped != NULL && PXWMOriginalBottomDoubleTapped != NULL &&
                              PXWMOriginalBottomHeld != NULL)}];
    return ready && quitReady;
}

/* The original can bind a valid app window before its source geometry is ready.
 * Retry only this geometry read for a bounded 10 seconds; no reopen, no
 * process termination, no window-frame polling loop and no user action is sent. */
static void PXWMScheduleRestore(PXWMContext *context) {
    const NSUInteger maxAttempts = 100;
    if (!context || !PXWMBindingIsActive(context) || context.resolved || context.interacting ||
        context.deferredDockFrame || context.restoreRetryScheduled || context.restoreRetryAttempts >= maxAttempts ||
        !PXWindowMemoryStore.shared.isLoaded) return;
    context.restoreRetryAttempts++;
    NSUInteger attempt = context.restoreRetryAttempts;
    NSUInteger generation = context.generation;
    unsigned observedKey = context.key;
    BOOL keyKnown = context.keyKnown;
    context.restoreRetryScheduled = YES;
    if (PXWMShouldLogRestoreWait((unsigned)attempt, context.geometryGate, context.restoreRetryLoggedGate)) {
        context.restoreRetryLoggedGate = context.geometryGate;
        PXWMLog(context, @"restore_retry_scheduled", @{@"attempt":@(attempt),@"gate":@(context.geometryGate)});
    }
    __weak PXWMContext *weakContext = context;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,100*NSEC_PER_MSEC),dispatch_get_main_queue(), ^{
        PXWMContext *context = weakContext;
        if (!context) return;
        context.restoreRetryScheduled = NO;
        if (!PXWMBindingIsActive(context) || context.generation != generation ||
            context.interacting || context.savePending || context.resolved) return;
        PXWMGeometry geometry;
        unsigned key = 0;
        if (!PXWMNormalGeometry(context,&geometry,&key)) {
            if (context.restoreRetryAttempts >= maxAttempts)
                PXWMLog(context,@"restore_retry_limit",@{@"attempt":@(attempt),@"gate":@(context.geometryGate)});
            else PXWMScheduleRestore(context);
            return;
        }
        if (keyKnown && key != observedKey) {
            context.key = key;
            context.keyKnown = YES;
            context.resolved = YES;
            PXWMLog(context,@"restore_retry_direction_changed",@{@"from":@(observedKey),@"to":@(key)});
            return;
        }
        context.key = key;
        context.keyKnown = YES;
        PXWMLog(context,@"restore_geometry_ready",@{@"attempt":@(attempt)});
        PXWMTryRestore(context);
    });
}
