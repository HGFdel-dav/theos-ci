#import "DYYYRotationTrace.h"
#import "DYYYRotationTracePolicy.h"
#import "DYYYRotationTraceStore.h"
#import "DYYYConstants.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#include <unistd.h>
#include <math.h>
#include <errno.h>

#if defined(DYYY_DISABLE_DIAGNOSTICS) && DYYY_DISABLE_DIAGNOSTICS
/* Release: no sampling, getters, allocations or log worker; forwarding values is exact. */
BOOL DYYYRotationTraceEnabled(void) { return NO; }
BOOL DYYYRotationTraceActive(void) { return NO; }
uint64_t DYYYRotationTraceBegin(UIViewController *c,CGSize size,id<UIViewControllerTransitionCoordinator> coordinator) { return 0; }
void DYYYRotationTraceBound(UIViewController *c,uint64_t e,BOOL accepted) {}
void DYYYRotationTraceEnd(UIViewController *c,uint64_t e,BOOL cancelled) {}
void DYYYRotationTraceLeave(UIViewController *c) {}
void DYYYRotationTraceContainer(UIView *c,UIView *media,NSString *phase,NSInteger ori) {}
uint64_t DYYYRotationTraceBefore(UIView *v,NSString *op,CGRect r) { return 0; }
void DYYYRotationTraceAfter(UIView *v,uint64_t t,BOOL returned) {}
void DYYYRotationTraceForward(UIView *v,NSString *op,CGRect r,NSString *reason) {}
CGRect DYYYRotationTraceRect(UIView *v,NSString *op,CGRect r,NSString *reason) { return r; }
CGPoint DYYYRotationTracePoint(UIView *v,CGPoint p,NSString *reason) { return p; }
#else
/* UI-thread state only. No layout setters, dispatch-to-main, timers or view traversal. */
static DYYYTraceEpoch gTraceEpoch;
static __weak UIWindow *gTraceWindow;
static __weak UIViewController *gTraceController;
static __weak UIView *gTraceContainer;
static BOOL gTraceOpening, gTraceReading;
static void DYYYTraceControl(NSString *event,NSDictionary *fields);
static BOOL DYYYTraceEnabledCore(void);
static BOOL DYYYTraceActiveCore(void);
static uint64_t gTraceTicket;
static BOOL gTraceStoreStarted, gTraceStoreAttempted;
static BOOL gTraceFallback;
typedef struct {
    __unsafe_unretained UIView *view;
    __unsafe_unretained NSString *operation;
    uint64_t ticket,epoch;
    BOOL decisionSeen,forwardSeen;
    CGRect proposal;
} DYYYTraceScope;
static _Thread_local DYYYTraceScope gTraceScopes[4];
static _Thread_local unsigned gTraceScopeDepth;

static BOOL DYYYTraceOnMain(void) { return [NSThread isMainThread]; }
static BOOL DYYYTraceEnabledCore(void) {
    if (!DYYYTraceOnMain()) return NO;
    @try {
        NSUserDefaults *d=[NSUserDefaults standardUserDefaults];
        /* Existing user-agreement and FS gates; an explicit NO disables only this diagnostic. */
        id enabled=[d objectForKey:@"DYYYRotationDiagnosticsEnabled"];
        return [d boolForKey:@"DYYYUserAgreementAccepted"] && [d boolForKey:@"DYYYEnableFullScreen"] &&
            (!enabled || [enabled boolValue]);
    } @catch (__unused NSException *e) { return NO; }
}
static BOOL DYYYTraceActiveCore(void) {
    if (!DYYYTraceOnMain() || !gTraceEpoch.active) return NO;
    DYYYTraceStoreStats stats=DYYYTraceStoreGetStats();
    if (!stats.accepting || stats.worker_done) { gTraceEpoch.active=false;return NO; }
    NSString *ended=nil;
    if (!DYYYTraceEnabledCore()) ended=@"disabled";
    else if (!gTraceWindow || (gTraceFallback ? !gTraceContainer : !gTraceController)) ended=@"owner-gone";
    else if (!DYYYTraceEpochLive(&gTraceEpoch,CACurrentMediaTime())) ended=@"expired";
    if (ended) {
        DYYYTraceControl(@"observation-ended",@{@"reason":ended});gTraceEpoch.active=false;return NO;
    }
    return YES;
}
// 固定阶段字面量，绝不传路径。即使线程创建失败也不在 UI 线程输出。
extern void DYYYNSLog(NSString *format, ...);
static void DYYYTraceReport(const char *stage, int error) {
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            @try { DYYYNSLog(@"[DYYYRotationStore] v=%@ stage=%s errno=%d",DYYY_VERSION,stage,error); }
            @catch (__unused NSException *e) {}
        }
    });
}
static BOOL DYYYTraceStartStore(void) {
    if (gTraceStoreAttempted) return gTraceStoreStarted;
    gTraceStoreAttempted=YES;
    /* No filesystem calls here: the C worker creates/checks/opens the private directory. */
    NSString *home=NSHomeDirectory();
    NSString *name=[NSString stringWithFormat:@"rotation-%@-p%d-%llu.jsonl",DYYY_VERSION,getpid(),
        (unsigned long long)(CACurrentMediaTime()*1000000.0)];
    gTraceStoreStarted=DYYYTraceStoreStartInHome(home.fileSystemRepresentation,name.UTF8String,DYYYTraceReport);
    if (!gTraceStoreStarted) DYYYTraceReport("start",errno);
    return gTraceStoreStarted;
}
static NSString *DYYYTraceObject(id object) {
    return object ? [NSString stringWithFormat:@"%p",(__bridge void *)object] : @"nil";
}
static NSDictionary *DYYYTraceView(UIView *view) {
    if (!view) return @{};
    CGAffineTransform t=view.transform;
    NSString *cls=NSStringFromClass(view.class) ?: @"?";
    if (cls.length>64) cls=[cls substringToIndex:64];
    BOOL validFrame=CGAffineTransformIsIdentity(t);
    return @{@"id":DYYYTraceObject(view),@"class":cls,@"bounds":NSStringFromCGRect(view.bounds),
        @"frame":validFrame ? (id)NSStringFromCGRect(view.frame) : (id)NSNull.null,
        @"frameValid":@(validFrame),@"center":NSStringFromCGPoint(view.center),
        @"transform":NSStringFromCGAffineTransform(t)};
}
static BOOL DYYYTraceSameWindow(UIView *view) {
    return view && view.window && view.window==gTraceWindow;
}
static BOOL DYYYTraceWithinOwner(UIView *view) {
    UIView *root=gTraceFallback ? gTraceContainer : gTraceController.viewIfLoaded;
    if (!root) return NO;
    /* Only walk the known player's parents, never search subviews or global windows. */
    for (NSUInteger depth=0;view && depth<10;depth++,view=view.superview) if (view==root) return YES;
    return NO;
}
static void DYYYTraceEmit(NSString *event,NSDictionary *fields) {
    if (!gTraceStoreStarted || !DYYYTraceStoreGetStats().accepting) return;
    @try {
        NSMutableDictionary *row=[@{@"v":DYYY_VERSION,@"pid":@(getpid()),@"epoch":@(gTraceEpoch.epoch),
            @"seq":@(++gTraceEpoch.sequence),@"mono":@(CACurrentMediaTime()),@"event":event,
            @"dropped":@(DYYYTraceStoreDropped()),@"ready":@(DYYYTraceStoreReady()),
            @"writerError":@(DYYYTraceStoreLastError()),@"written":@(DYYYTraceStoreWritten())} mutableCopy];
        [row addEntriesFromDictionary:fields];
        NSData *data=[NSJSONSerialization dataWithJSONObject:row options:0 error:nil];
        if (data.length && data.length<=DYYY_TRACE_LINE_MAX) DYYYTraceStoreEnqueue(data.bytes,data.length);
    } @catch (__unused NSException *e) { /* Only the record is lost. Original operation still runs. */ }
}
static NSDictionary *DYYYTraceViews(UIView *view) {
    UIWindow *window=view.window;
    NSInteger orientation=0;
    if (@available(iOS 13.0,*)) orientation=window.windowScene.interfaceOrientation;
    return @{@"view":DYYYTraceView(view),@"parent":DYYYTraceView(view.superview),
        @"window":DYYYTraceObject(window),@"windowBounds":NSStringFromCGRect(window.bounds),
        @"orientation":@(orientation)};
}
static void DYYYTraceControl(NSString *event,NSDictionary *fields) {
    /* Completion can arrive after sampling expired; it must not impersonate a newer epoch. */
    if (gTraceEpoch.epoch && gTraceEpoch.control<DYYY_TRACE_CONTROL_MAX) {
        gTraceEpoch.control++;DYYYTraceEmit(event,fields);
    }
}
static uint64_t DYYYTraceOpen(UIViewController *controller,UIView *root,CGSize target,BOOL fallback) {
    if (gTraceEpoch.epochs>=DYYY_TRACE_EPOCH_MAX) { gTraceEpoch.active=false;return 0; }
    if (gTraceOpening || !DYYYTraceEnabledCore() || !root.window || !DYYYTraceStartStore() ||
        !DYYYTraceStoreGetStats().accepting) return 0;
    gTraceOpening=YES;
    uint64_t epoch=0;
    @try {
        /* Collect getters before publishing a new epoch. Nested begin while opening is ignored. */
        UIWindow *window=root.window;
        NSMutableDictionary *fields=[DYYYTraceViews(root) mutableCopy];
        fields[@"controller"]=DYYYTraceObject(controller);fields[@"target"]=NSStringFromCGSize(target);
        fields[@"source"]=fallback ? @"container-fallback" : @"public-transition";
        if (gTraceEpoch.active) DYYYTraceControl(@"superseded",@{});
        epoch=DYYYTraceEpochBegin(&gTraceEpoch,CACurrentMediaTime());
        if (epoch) {
            gTraceWindow=window;gTraceController=controller;gTraceContainer=fallback?root:nil;gTraceFallback=fallback;
            DYYYTraceControl(@"begin",fields);
        }
        return epoch;
    } @finally { gTraceOpening=NO; }
}
static uint64_t DYYYTraceBeginCore(UIViewController *controller,CGSize target,id<UIViewControllerTransitionCoordinator> coordinator) {
    uint64_t epoch=0;
    @try {
        if (!controller || !DYYYTraceEnabledCore()) return 0;
        UIView *root=controller.viewIfLoaded;
        epoch=DYYYTraceOpen(controller,root,target,NO);
        if (epoch) {
            NSDictionary *context=coordinator ? @{@"present":@YES,@"animated":@(coordinator.isAnimated),
                @"interactive":@(coordinator.isInteractive),@"targetTransform":NSStringFromCGAffineTransform(coordinator.targetTransform)} : @{@"present":@NO};
            if (epoch!=gTraceEpoch.epoch) return 0;
            DYYYTraceControl(@"context",context);
        }
        return epoch;
    } @catch (__unused NSException *e) {
        if (epoch && epoch==gTraceEpoch.epoch) { DYYYTraceEpochEnd(&gTraceEpoch,epoch);gTraceWindow=nil; }
        return 0;
    }
}
static void DYYYTraceBoundCore(UIViewController *controller,uint64_t epoch,BOOL accepted) {
    @try {
        if (!DYYYTraceOnMain() || !epoch || epoch!=gTraceEpoch.epoch || gTraceController!=controller) return;
        if (!DYYYTraceEnabledCore()) { DYYYTraceEpochEnd(&gTraceEpoch,epoch);return; }
        DYYYTraceControl(@"completion-binding",@{@"accepted":@(accepted)});
        /* A rejected registration is not a completion or a successful rotation. */
    } @catch (__unused NSException *e) {}
}
static void DYYYTraceEndCore(UIViewController *controller,uint64_t epoch,BOOL cancelled) {
    @try {
        if (!DYYYTraceOnMain() || !epoch || epoch!=gTraceEpoch.epoch || controller!=gTraceController || gTraceEpoch.completion_seen) return;
        gTraceEpoch.completion_seen=true;
        if (DYYYTraceEnabledCore()) {
            NSMutableDictionary *f=[DYYYTraceViews(controller.viewIfLoaded) mutableCopy];f[@"cancelled"]=@(cancelled);
            if (epoch!=gTraceEpoch.epoch) return;
            f[@"samplingActive"]=@(gTraceEpoch.active);DYYYTraceControl(@"completion",f);
        }
        if (epoch==gTraceEpoch.epoch) { DYYYTraceEpochEnd(&gTraceEpoch,epoch);gTraceWindow=nil; }
    } @catch (__unused NSException *e) { DYYYTraceEpochEnd(&gTraceEpoch,epoch); }
}
static void DYYYTraceLeaveCore(UIViewController *controller) {
    @try {
        if (!DYYYTraceOnMain() || !gTraceEpoch.active || controller!=gTraceController) return;
        if (DYYYTraceEnabledCore()) DYYYTraceControl(@"controller-left",@{});
        /* Ends sampling, not the public transition: a late real completion may still be recorded. */
        DYYYTraceEpochEnd(&gTraceEpoch,gTraceEpoch.epoch);gTraceWindow=nil;
    } @catch (__unused NSException *e) {}
}

static void DYYYTraceContainerCore(UIView *container,UIView *media,NSString *phase,NSInteger orientation) {
    @try {
        if (!DYYYTraceEnabledCore() || !container.window) return;
        static char orientationKey;
        BOOL before=[phase isEqualToString:@"orient-before"] || [phase isEqualToString:@"refresh-before"];
        if (before) {
            NSNumber *prior=objc_getAssociatedObject(container,&orientationKey);
            objc_setAssociatedObject(container,&orientationKey,@(orientation),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            BOOL changed=prior && prior.integerValue!=orientation;
            BOOL firstLandscape=!prior && (orientation==3 || orientation==4);
            BOOL active=DYYYTraceActiveCore();
            BOOL sameFallback=active && gTraceFallback && gTraceContainer==container && gTraceWindow==container.window;
            if ((changed || firstLandscape) && (!active || sameFallback)) {
                /* Every new fallback direction gets fresh quota; same-direction duplicate calls do not.
                 * A container never supersedes a public transition or a different window's active epoch. */
                DYYYTraceOpen(nil,container,container.window.bounds.size,YES);
            }
        }
        if (!DYYYTraceActiveCore() || !DYYYTraceSameWindow(container) ||
            !DYYYTraceEpochTake(&gTraceEpoch,CACurrentMediaTime(),1,false)) return;
        DYYYTraceEmit(phase,@{@"container":DYYYTraceView(container),@"media":DYYYTraceView(media),
            @"orientationRequest":@(orientation),@"windowBounds":NSStringFromCGRect(container.window.bounds),
            @"fallback":@(gTraceFallback)});
    } @catch (__unused NSException *e) {}
}
static uint64_t DYYYTraceBeforeCore(UIView *view,NSString *operation,CGRect proposal) {
    @try {
        if (!DYYYTraceActiveCore() || !DYYYTraceSameWindow(view) || gTraceScopeDepth>=4) return 0;
        uint64_t expectedEpoch=gTraceEpoch.epoch;
        /* Actual TTPlayerView2 entry only; no parent walk, no descendant search. */
        Class player=NSClassFromString(@"TTPlayerView2");
        if (!player || ![view isKindOfClass:player] || !DYYYTraceWithinOwner(view) ||
            !DYYYTraceEpochTake(&gTraceEpoch,CACurrentMediaTime(),4,false)) return 0;
        uint64_t ticket=++gTraceTicket;
        /* Snapshot first: a failing getter must not leak a thread-local ticket. */
        NSMutableDictionary *f=[DYYYTraceViews(view) mutableCopy];
        f[@"ticket"]=@(ticket);f[@"operation"]=operation;f[@"proposal"]=NSStringFromCGRect(proposal);
        if (expectedEpoch!=gTraceEpoch.epoch || !DYYYTraceActiveCore()) return 0;
        gTraceScopes[gTraceScopeDepth++]=(DYYYTraceScope){view,operation,ticket,expectedEpoch,NO,NO,proposal};
        DYYYTraceEmit(@"setter-entry",f);
        return ticket;
    } @catch (__unused NSException *e) { return 0; }
}
static void DYYYTraceAfterCore(UIView *view,uint64_t ticket,BOOL returned) {
    if (!ticket || !DYYYTraceOnMain() || !gTraceScopeDepth) return;
    DYYYTraceScope scope=gTraceScopes[gTraceScopeDepth-1];
    if (scope.ticket!=ticket || scope.view!=view) return;
    /* Pop before reading UIKit properties: nested setters cannot borrow the completed ticket. */
    gTraceScopes[--gTraceScopeDepth]=(DYYYTraceScope){0};
    @try {
        if (scope.epoch!=gTraceEpoch.epoch || !DYYYTraceEnabledCore() || !DYYYTraceSameWindow(view)) return;
        NSMutableDictionary *f=[DYYYTraceViews(view) mutableCopy];
        f[@"ticket"]=@(ticket);f[@"operation"]=scope.operation ?: @"?";f[@"returned"]=@(returned);
        f[@"decisionObserved"]=@(scope.decisionSeen);f[@"forwardObserved"]=@(scope.forwardSeen);
        if (scope.epoch!=gTraceEpoch.epoch) return;
        DYYYTraceEmit(returned ? @"setter-return" : @"setter-unwound",f);
    } @catch (__unused NSException *e) {}
}
static void DYYYTraceChoice(UIView *view,NSString *operation,CGRect outgoing,NSString *reason,BOOL forwarded) {
    /* Common coordinator paths incur only TLS checks without a TTPlayerView2 ticket. */
    if (!gTraceScopeDepth || !DYYYTraceOnMain()) return;
    DYYYTraceScope *scope=&gTraceScopes[gTraceScopeDepth-1];
    @try {
        if (scope->view!=view || scope->epoch!=gTraceEpoch.epoch || ![scope->operation isEqualToString:operation]) return;
        BOOL *seen=forwarded?&scope->forwardSeen:&scope->decisionSeen;
        if (*seen || !DYYYTraceEnabledCore()) return;
        *seen=YES;
        CGRect input=scope->proposal;
        BOOL same=(input.origin.x==outgoing.origin.x || (isnan(input.origin.x)&&isnan(outgoing.origin.x))) &&
            (input.origin.y==outgoing.origin.y || (isnan(input.origin.y)&&isnan(outgoing.origin.y))) &&
            (input.size.width==outgoing.size.width || (isnan(input.size.width)&&isnan(outgoing.size.width))) &&
            (input.size.height==outgoing.size.height || (isnan(input.size.height)&&isnan(outgoing.size.height)));
        DYYYTraceEmit(forwarded?@"dyyy-forward":@"dyyy-decision",@{@"ticket":@(scope->ticket),@"operation":operation,
            @"outgoing":NSStringFromCGRect(outgoing),@"rewritten":@(!same),@"reason":reason,@"view":DYYYTraceObject(view)});
    } @catch (__unused NSException *e) {}
}
static void DYYYTraceForwardCore(UIView *view,NSString *operation,CGRect outgoing,NSString *reason) {
    DYYYTraceChoice(view,operation,outgoing,reason,YES);
}
static CGRect DYYYTraceRectCore(UIView *view,NSString *operation,CGRect outgoing,NSString *reason) {
    DYYYTraceChoice(view,operation,outgoing,reason,NO);return outgoing;
}
static CGPoint DYYYTracePointCore(UIView *view,CGPoint outgoing,NSString *reason) {
    DYYYTraceChoice(view,@"center",(CGRect){outgoing,CGSizeZero},reason,NO);return outgoing;
}

/* Reentrant getter callbacks skip diagnostics only. They still execute their original operation.
 * No view/configuration locks, no I/O, and errno is restored on every observer return. */
#define DYYY_TRACE_RETURN(type,fallback,body) \
    int savedErrno=errno; type result=(fallback); \
    @try { if (DYYYTraceOnMain() && !gTraceReading) { gTraceReading=YES; \
        @try { result=(body); } @finally { gTraceReading=NO; } \
    } } @catch (__unused NSException *e) {} errno=savedErrno; return result
#define DYYY_TRACE_VOID(body) \
    int savedErrno=errno; \
    @try { if (DYYYTraceOnMain() && !gTraceReading) { gTraceReading=YES; \
        @try { body; } @finally { gTraceReading=NO; } \
    } } @catch (__unused NSException *e) {} errno=savedErrno
BOOL DYYYRotationTraceEnabled(void) { DYYY_TRACE_RETURN(BOOL,NO,DYYYTraceEnabledCore()); }
BOOL DYYYRotationTraceActive(void) { DYYY_TRACE_RETURN(BOOL,NO,DYYYTraceActiveCore()); }
uint64_t DYYYRotationTraceBegin(UIViewController *c,CGSize size,id<UIViewControllerTransitionCoordinator> coordinator) {
    DYYY_TRACE_RETURN(uint64_t,0,DYYYTraceBeginCore(c,size,coordinator));
}
void DYYYRotationTraceBound(UIViewController *c,uint64_t e,BOOL accepted) { DYYY_TRACE_VOID(DYYYTraceBoundCore(c,e,accepted)); }
void DYYYRotationTraceEnd(UIViewController *c,uint64_t e,BOOL cancelled) { DYYY_TRACE_VOID(DYYYTraceEndCore(c,e,cancelled)); }
void DYYYRotationTraceLeave(UIViewController *c) { DYYY_TRACE_VOID(DYYYTraceLeaveCore(c)); }
void DYYYRotationTraceContainer(UIView *c,UIView *media,NSString *phase,NSInteger ori) { DYYY_TRACE_VOID(DYYYTraceContainerCore(c,media,phase,ori)); }
uint64_t DYYYRotationTraceBefore(UIView *v,NSString *op,CGRect r) { DYYY_TRACE_RETURN(uint64_t,0,DYYYTraceBeforeCore(v,op,r)); }
void DYYYRotationTraceAfter(UIView *v,uint64_t t,BOOL returned) { DYYY_TRACE_VOID(DYYYTraceAfterCore(v,t,returned)); }
void DYYYRotationTraceForward(UIView *v,NSString *op,CGRect r,NSString *reason) {
    if (!gTraceScopeDepth) return;
    DYYY_TRACE_VOID(DYYYTraceForwardCore(v,op,r,reason));
}
CGRect DYYYRotationTraceRect(UIView *v,NSString *op,CGRect r,NSString *reason) {
    if (!gTraceScopeDepth) return r;
    DYYY_TRACE_RETURN(CGRect,r,DYYYTraceRectCore(v,op,r,reason));
}
CGPoint DYYYRotationTracePoint(UIView *v,CGPoint p,NSString *reason) {
    if (!gTraceScopeDepth) return p;
    DYYY_TRACE_RETURN(CGPoint,p,DYYYTracePointCore(v,p,reason));
}
#endif /* DYYY_DISABLE_DIAGNOSTICS */
