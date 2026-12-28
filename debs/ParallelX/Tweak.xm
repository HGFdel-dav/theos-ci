#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <notify.h>
#import <dlfcn.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import "Common/PXCloneCrane.h"
#import "Common/PXCloneMenu.h"
#import "Common/PXCloneLaunch.h"
#import "Common/PXClonePrefs.h"
#import "Common/PXCloneRuntime.h"
#import "Common/PXCloneURLRouter.h"
#import "Common/PXCloneProbe.h"
#import "Common/PXWindowMemory.h"
#import "Common/PXWindowMemoryStore.h"

#ifdef PXCLONE_STRIP_LOGS
#define NSLog(...) ((void)0)
#endif

// Both action signatures are intercepted by actual declaring class and ABI.
// alpha440 metadata places both configured-action entries on PXSceneBridge.
// may decide whether the clone item is consumed.
static BOOL (*PXOrigPerformAction2)(id, SEL, id, BOOL);
static BOOL (*PXOrigPerformAction1)(id, SEL, id);
static NSString *PXLastIdentifier;
static NSTimeInterval PXLastHandledTime;
static int PXNotifyToken = -1;
static int PXDockNotifyToken = -1;
static void (*PXOrigDragHandle)(id, SEL, id);
static void (*PXOrigContainersChanged)(id, SEL, id);
static void (*PXOrigContainerSettingsChanged)(id, SEL, id, id);
static BOOL PXRefreshInFlight;
static BOOL PXRefreshPending;

// Bounded retry window for the tap hook. The menu rows and the settings
// notification are installed on the first pass and stay installed even if the
// hook never appears, so a missing hook cannot hide the whole feature.
static const NSUInteger PXHookAttemptLimit = 120;
static const int64_t PXHookRetryDelayNS = 250 * NSEC_PER_MSEC;
// Preference load needs a turn of the run loop before start() sees the switch.
static const int64_t PXStartDelayNS = 800 * NSEC_PER_MSEC;

#pragma mark - Class resolution

// The loaded class list is snapshotted once: scanning it is cheap, but the
// bootstrap retries and every scan would otherwise allocate and walk ~20k
// classes on the main queue.
static Class *PXClassSnapshot(int *outCount) {
    static Class *classes;
    static int count;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        count = objc_getClassList(NULL, 0);
        if (count > 0) {
            classes = (Class *)malloc(sizeof(Class) * (size_t)count);
            count = classes ? objc_getClassList(classes, count) : 0;
        }
    });
    if (outCount) *outCount = count;
    return classes;
}

// Swift-backed classes are registered under their mangled Objective-C name
// (for example _TtC9ParallelX12PXPanelEntry), so a plain NSClassFromString can
// return nil. Fall back to a suffix scan over the loaded classes and cache it.
static Class PXResolveClass(NSString *name) {
    if (!name.length) return Nil;
    static NSMutableDictionary<NSString *, id> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSMutableDictionary dictionary]; });

    @synchronized (cache) {
        id cached = cache[name];
        if (cached) return cached == NSNull.null ? Nil : (Class)cached;
    }

    Class resolved = NSClassFromString(name);
    if (!resolved) {
        int count = 0;
        Class *classes = PXClassSnapshot(&count);
        for (int i = 0; i < count; i++) {
            Class cls = classes[i];
            if (!cls) continue;
            const char *raw = class_getName(cls);
            if (!raw) continue;
            NSString *candidate = @(raw);
            if (![candidate isEqualToString:name] && ![candidate hasSuffix:name]) continue;
            resolved = cls;
            break;
        }
    }

    @synchronized (cache) { cache[name] = resolved ? (id)resolved : (id)NSNull.null; }
    return resolved;
}

#pragma mark - Virtual items

static BOOL PXRecentlyHandled(NSString *identifier) {
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    BOOL duplicate = [PXLastIdentifier isEqualToString:identifier] && now - PXLastHandledTime < 0.08;
    PXLastIdentifier = [identifier copy];
    PXLastHandledTime = now;
    // Consecutive duplicate only: A→B→A must not swallow the return to A.
    return duplicate;
}

static NSString *PXIdentifierFromArgument(id argument) {
    if ([argument isKindOfClass:NSString.class]) return argument;
    if ([argument isKindOfClass:NSDictionary.class]) {
        id identifier = ((NSDictionary *)argument)[@"id"];
        if ([identifier isKindOfClass:NSString.class]) return identifier;
    }
    return nil;
}

// Handles only our virtual item. YES means PX must not continue its own path.
static BOOL PXHandleVirtualItem(id argument) {
    NSString *identifier = PXIdentifierFromArgument(argument);
    if (!identifier.length) return NO;
    NSDictionary *item = PXCloneItemForIdentifier(identifier);
    if (!item) return NO;

    NSString *bundle = item[@"bundle"];
    NSString *container = item[@"container"];
    if (!bundle.length || !container.length) return YES;
    if (PXRecentlyHandled(identifier)) return YES;

    [PXCloneLaunchController.shared requestBundle:bundle container:container];
    return YES;
}

static BOOL PXPerformAction2(id self, SEL _cmd, id argument, BOOL fromSearch) {
    if (PXHandleVirtualItem(argument)) return YES;
    return PXOrigPerformAction2 ? PXOrigPerformAction2(self, _cmd, argument, fromSearch) : NO;
}

static BOOL PXPerformAction1(id self, SEL _cmd, id argument) {
    if (PXHandleVirtualItem(argument)) return YES;
    return PXOrigPerformAction1 ? PXOrigPerformAction1(self, _cmd, argument) : NO;
}

// The declaring class is discovered by ABI instead of by name: the entry point
// lives on a Swift class whose Objective-C name is not stable across builds,
// and an inherited implementation must not be hooked once per subclass. The
// method-existence check runs first so the signature matcher - the expensive
// part - is only reached for the handful of classes that implement the
// selector at all.
static Class PXClassDeclaringSelector(SEL selector, const char *returnType,
                                      NSArray<NSString *> *argumentTypes) {
    int count = 0;
    Class *classes = PXClassSnapshot(&count);
    if (!classes) return Nil;
    for (int i = 0; i < count; i++) {
        Class cls = classes[i];
        if (!cls) continue;
        Method method = class_getInstanceMethod(cls, selector);
        if (!method) continue;
        if (!PXCloneClassInstanceMethodMatches(cls, selector, returnType, argumentTypes)) continue;
        Class super = class_getSuperclass(cls);
        Method inherited = super ? class_getInstanceMethod(super, selector) : NULL;
        if (inherited &&
            method_getImplementation(method) == method_getImplementation(inherited)) continue;
        return cls;
    }
    return Nil;
}

static BOOL PXInstallActionHook(void) {
    BOOL hooked = NO;

    if (PXOrigPerformAction2) {
        hooked = YES;
    } else {
        SEL selector = NSSelectorFromString(@"performConfiguredAction:fromSearchFavorites:");
        Class cls = PXClassDeclaringSelector(selector, @encode(BOOL),
                                             @[@"@", [NSString stringWithUTF8String:@encode(BOOL)]]);
        IMP original = NULL;
        if (cls && PXCloneHookMessage(cls, selector, (IMP)PXPerformAction2, &original)) {
            PXOrigPerformAction2 = (BOOL (*)(id, SEL, id, BOOL))original;
            hooked = YES;
        }
    }

    if (PXOrigPerformAction1) {
        hooked = YES;
    } else {
        SEL selector = NSSelectorFromString(@"performConfiguredAction:");
        Class cls = PXClassDeclaringSelector(selector, @encode(BOOL), @[@"@"]);
        IMP original = NULL;
        if (cls && PXCloneHookMessage(cls, selector, (IMP)PXPerformAction1, &original)) {
            PXOrigPerformAction1 = (BOOL (*)(id, SEL, id))original;
            hooked = YES;
        }
    }

    return hooked;
}

static void PXRefreshAndSync(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ PXRefreshAndSync(); }); return;
    }
    // Keep an ordinary refresh from repeatedly requesting folder reads.
    // A newer input already queued wins; don't publish its predecessor.
    if (PXRefreshInFlight) { PXRefreshPending = YES; return; }
    PXRefreshInFlight = YES;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        BOOL loaded = [PXClonePrefs.shared reloadSnapshot:&error];
        [PXCloneCrane refreshCatalogWithCompletion:^(NSArray<NSDictionary *> *catalog, NSError *catalogError) {
            PXRefreshInFlight = NO;
            if (!PXRefreshPending && loaded && catalog.count && !catalogError) PXCloneSyncMenu();
            if (PXRefreshPending) {
                PXRefreshPending = NO;
                dispatch_async(dispatch_get_main_queue(), ^{ PXRefreshAndSync(); });
            }
        }];
    });
}

static void PXDragHandle(id self, SEL command, id gesture) {
    if ([gesture isKindOfClass:UIGestureRecognizer.class] &&
        ((UIGestureRecognizer *)gesture).state == UIGestureRecognizerStateBegan) PXRefreshAndSync();
    if (PXOrigDragHandle) PXOrigDragHandle(self, command, gesture);
}

static void PXContainersChanged(id self, SEL command, id bundle) {
    if (PXOrigContainersChanged) PXOrigContainersChanged(self, command, bundle);
    PXRefreshAndSync();
}

static void PXContainerSettingsChanged(id self, SEL command, id container, id bundle) {
    if (PXOrigContainerSettingsChanged) PXOrigContainerSettingsChanged(self, command, container, bundle);
    PXRefreshAndSync();
}

// Only synchronous original-IMP forwarding owns this main-thread stack depth.
// It expires on return (including exceptions), never on a timer or another process.
static NSUInteger PXURLForwardDepth;
static NSUInteger PXURLPaymentForwardDepth;
static NSUInteger PXURLTrustedForwardDepth;
static NSUInteger PXURLUntrustedForwardDepth;
#define PX_FORWARD_URL(expression) do { \
    BOOL pxMainForward = NSThread.isMainThread; \
    if (pxMainForward) ++PXURLForwardDepth; \
    @try { expression; } \
    @finally { if (pxMainForward) --PXURLForwardDepth; } \
} while (0)
#define PX_FORWARD_TAGGED(counter, expression) do { \
    BOOL pxMainTagged = NSThread.isMainThread; \
    if (pxMainTagged) ++counter; \
    @try { PX_FORWARD_URL(expression); } \
    @finally { if (pxMainTagged) --counter; } \
} while (0)
#define PX_FORWARD_PAYMENT(expression) PX_FORWARD_TAGGED(PXURLPaymentForwardDepth, expression)
#define PX_FORWARD_TRUSTED(expression) PX_FORWARD_TAGGED(PXURLTrustedForwardDepth, expression)
#define PX_FORWARD_UNTRUSTED(expression) PX_FORWARD_TAGGED(PXURLUntrustedForwardDepth, expression)

typedef void (*PXOpenRequestIMP)(id, SEL, id, id, id);
typedef void (*PXWorkspaceRequestIMP)(id, SEL, id, id, id, id, id);
typedef void (*PXOpenURLCoreIMP)(id, SEL, id, BOOL, BOOL, id, id, id);
static PXOpenRequestIMP PXOrigHandleOpenRequest;
static PXWorkspaceRequestIMP PXOrigWorkspaceRequest;
static PXWorkspaceRequestIMP PXOrigUntrustedWorkspaceRequest;
static PXWorkspaceRequestIMP PXOrigTrustedWorkspaceRequest;
static SEL PXTrustedWorkspaceSelector;
static PXOpenURLCoreIMP PXOrigOpenURLCore;
static BOOL PXServiceRequestInstalled;
static BOOL PXWorkspaceRequestInstalled;
static BOOL PXUntrustedWorkspaceRequestInstalled;
static BOOL PXTrustedWorkspaceRequestInstalled;
static BOOL PXOpenURLCoreInstalled;

// Private callback argument signatures are unknown. A confirmed @? is copied
// as an object and passed only to its original IMP; it is never invoked here.
static void PXHandleOpenRequest(id self, SEL command, id service, id request, id completion) {
    if (!PXOrigHandleOpenRequest) return;
    [PXCloneProbe log:@"FBREQ hit class=%@", NSStringFromClass([request class])];
    NSURL *paymentURL = [PXCloneURLRouter paymentURLForRequest:request options:nil];
    if (!NSThread.isMainThread || PXURLPaymentForwardDepth || (PXURLForwardDepth && !paymentURL)) {
        PX_FORWARD_URL(PXOrigHandleOpenRequest(self, command, service, request, completion));
        return;
    }
    id ownedCompletion = [completion copy];
    void (^proceed)(void) = ^{
        if (paymentURL) PX_FORWARD_PAYMENT(PXOrigHandleOpenRequest(self, command, service, request, ownedCompletion));
        else PX_FORWARD_URL(PXOrigHandleOpenRequest(self, command, service, request, ownedCompletion));
    };
    if (!paymentURL) { proceed(); return; }
    [PXCloneProbe log:@"FBREQ payment=1"];
    if ([PXCloneURLRouter handleOpenRequest:request options:nil proceed:proceed]) return;
    proceed();
}

static id PXTrustedApplicationForPID(int pid) {
    if (pid <= 1 || !NSThread.isMainThread) return nil;
    Class controllerClass = NSClassFromString(@"SBApplicationController");
    if (!controllerClass) return nil;
    id controller = nil;
    for (NSString *name in @[@"sharedInstanceIfExists", @"sharedInstance"]) {
        SEL shared = NSSelectorFromString(name);
        if (!PXCloneClassMethodMatches(controllerClass, shared, @encode(id), @[], NULL)) continue;
        @try { controller = PXCloneSendId((id)controllerClass, shared); }
        @catch (__unused NSException *exception) { controller = nil; }
        if (controller) break;
    }
    if (!controller) return nil;
    SEL lookup = NSSelectorFromString(@"applicationWithPid:");
    NSString *intType = [NSString stringWithUTF8String:@encode(int)];
    if (!PXCloneInstanceMethodMatches(controller, lookup, @encode(id), @[intType])) return nil;
    @try { return ((id (*)(id, SEL, int))objc_msgSend)(controller, lookup, pid); }
    @catch (__unused NSException *exception) { return nil; }
}

static NSString *PXTrustedOriginBundle(id origin) {
    if (!origin || !NSThread.isMainThread) return nil;
    SEL bundleSelector = NSSelectorFromString(@"bundleIdentifier");
    Class attributionClass = NSClassFromString(@"SBActivityAttribution");
    if (attributionClass && [origin isKindOfClass:attributionClass] &&
        PXCloneInstanceMethodMatches(origin, bundleSelector, @encode(id), @[])) {
        @try {
            id bundle = PXCloneSendId(origin, bundleSelector);
            if ([bundle isKindOfClass:NSString.class] && [(NSString *)bundle length]) return bundle;
        } @catch (__unused NSException *exception) { }
    }
    SEL pidSelector = NSSelectorFromString(@"pid");
    if (!PXCloneInstanceMethodMatches(origin, pidSelector, @encode(int), @[])) return nil;
    int pid = 0;
    @try { pid = ((int (*)(id, SEL))objc_msgSend)(origin, pidSelector); }
    @catch (__unused NSException *exception) { return nil; }
    id sourceApplication = PXTrustedApplicationForPID(pid);
    if (!sourceApplication) return nil;
    if (!PXCloneInstanceMethodMatches(sourceApplication, bundleSelector, @encode(id), @[])) return nil;
    @try {
        id bundle = PXCloneSendId(sourceApplication, bundleSelector);
        return [bundle isKindOfClass:NSString.class] && [(NSString *)bundle length] ? bundle : nil;
    } @catch (__unused NSException *exception) { return nil; }
}

static id PXTrustedApplicationForRequest(id request, NSString **bundleOut) {
    if (!request || !NSThread.isMainThread) return nil;
    NSString *bundle = nil;
    if ([request isKindOfClass:NSString.class]) {
        bundle = (NSString *)request;
    } else {
        SEL bundleSelector = NSSelectorFromString(@"bundleIdentifier");
        if (!PXCloneInstanceMethodMatches(request, bundleSelector, @encode(id), @[])) return nil;
        @try {
            id value = PXCloneSendId(request, bundleSelector);
            if (![value isKindOfClass:NSString.class]) return nil;
            bundle = value;
        } @catch (__unused NSException *exception) { return nil; }
    }
    if (!bundle.length) return nil;
    Class controllerClass = NSClassFromString(@"SBApplicationController");
    if (!controllerClass) return nil;
    id controller = nil;
    for (NSString *name in @[@"sharedInstanceIfExists", @"sharedInstance"]) {
        SEL shared = NSSelectorFromString(name);
        if (!PXCloneClassMethodMatches(controllerClass, shared, @encode(id), @[], NULL)) continue;
        @try { controller = PXCloneSendId((id)controllerClass, shared); }
        @catch (__unused NSException *exception) { controller = nil; }
        if (controller) break;
    }
    if (!controller) return nil;
    SEL lookup = NSSelectorFromString(@"applicationWithBundleIdentifier:");
    if (!PXCloneInstanceMethodMatches(controller, lookup, @encode(id), @[@"@"])) return nil;
    @try {
        id application = PXCloneSendId1(controller, lookup, bundle);
        if (!application) return nil;
        if (bundleOut) *bundleOut = bundle;
        return application;
    } @catch (__unused NSException *exception) { return nil; }
}

static BOOL PXTryTrustedHostedSelfOpen(id self, id request, id options,
                                       id settings, id origin, id result) {
    if (!PXOrigTrustedWorkspaceRequest || !PXTrustedWorkspaceSelector ||
        !NSThread.isMainThread || PXURLPaymentForwardDepth || PXURLTrustedForwardDepth ||
        PXURLUntrustedForwardDepth || !request) return NO;
    @try {
        NSString *bundle = nil;
        id application = PXTrustedApplicationForRequest(request, &bundle);
        if (!application || !bundle.length) return NO;
        NSString *sourceBundle = PXTrustedOriginBundle(origin);
        if (!sourceBundle || ![sourceBundle isEqualToString:bundle]) return NO;
        if (![PXCloneLaunchController.shared hasVisibleHostedBridgeForBundle:bundle]) return NO;
        id ownedResult = [result copy];
        [PXCloneProbe log:@"SBREQ trusted_self source_and_target_match=1"];
        PX_FORWARD_TRUSTED(PXOrigTrustedWorkspaceRequest(self, PXTrustedWorkspaceSelector,
                                                        application, options, settings, origin, ownedResult));
        return YES;
    } @catch (NSException *exception) {
        [PXCloneProbe log:@"SBREQ trusted_self_exception class=%@", exception.class];
        return NO;
    }
}

static void PXHandleUntrustedWorkspaceRequest(id self, SEL command, id request, id options,
                                              id settings, id origin, id result) {
    if (!PXOrigUntrustedWorkspaceRequest) return;
    [PXCloneProbe log:@"SBUNTRUSTED hit class=%@", NSStringFromClass([request class])];
    NSURL *paymentURL = [PXCloneURLRouter paymentURLForRequest:request options:options];
    if (!NSThread.isMainThread || PXURLPaymentForwardDepth ||
        PXURLTrustedForwardDepth || PXURLUntrustedForwardDepth) {
        PX_FORWARD_URL(PXOrigUntrustedWorkspaceRequest(self, command, request, options,
                                                       settings, origin, result));
        return;
    }

    // When this is the outer request (rather than a reentry from another hook),
    // keep the same verified payment chooser and pass its selected URL through
    // this original entry exactly once.
    if (paymentURL) {
        id ownedResult = [result copy];
        void (^proceed)(void) = ^{
            PX_FORWARD_PAYMENT(PXOrigUntrustedWorkspaceRequest(self, command, request, options,
                                                               settings, origin, ownedResult));
        };
        [PXCloneProbe log:@"SBUNTRUSTED payment=1"];
        if ([PXCloneURLRouter handleOpenRequest:request options:options proceed:proceed]) return;
        proceed();
        return;
    }

    // The activity exception is only for a same-app request whose source
    // identity and currently visible hosted bridge both agree.
    if (!PXTryTrustedHostedSelfOpen(self, request, options, settings, origin, result)) {
        PX_FORWARD_UNTRUSTED(PXOrigUntrustedWorkspaceRequest(self, command, request, options,
                                                             settings, origin, result));
    }
}


static void PXHandleWorkspaceRequest(id self, SEL command, id request, id options,
                                     id settings, id origin, id result) {
    if (!PXOrigWorkspaceRequest) return;
    [PXCloneProbe log:@"SBREQ hit class=%@ keys=%@", NSStringFromClass([request class]),
        [options isKindOfClass:NSDictionary.class]
            ? [[(NSDictionary *)options allKeys] componentsJoinedByString:@","] : @"(nodict)"];
    NSURL *paymentURL = [PXCloneURLRouter paymentURLForRequest:request options:options];
    if (!NSThread.isMainThread || PXURLTrustedForwardDepth || PXURLUntrustedForwardDepth ||
        (PXURLForwardDepth && (PXURLPaymentForwardDepth || !paymentURL))) {
        PX_FORWARD_URL(PXOrigWorkspaceRequest(self, command, request, options, settings, origin, result));
        return;
    }
    if (!paymentURL) {
        PX_FORWARD_URL(PXOrigWorkspaceRequest(self, command, request, options, settings, origin, result));
        return;
    }
    id ownedResult = [result copy];
    void (^proceed)(void) = ^{
        PX_FORWARD_PAYMENT(PXOrigWorkspaceRequest(self, command, request, options, settings, origin, ownedResult));
    };
    [PXCloneProbe log:@"SBREQ payment=1"];
    if ([PXCloneURLRouter handleOpenRequest:request options:options proceed:proceed]) return;
    proceed();
}

// The URL-bearing SpringBoard entry predates the bundle-only workspace entry.
// Runtime @? confirms block ownership, not the block's internal call signature.
static void PXHandleOpenURLCore(id self, SEL command, id url, BOOL display,
                                BOOL animating, id settings, id origin, id result) {
    if (!PXOrigOpenURLCore) return;
    [PXCloneProbe log:@"SBURL hit %@", [url isKindOfClass:NSURL.class] ? ((NSURL *)url).absoluteString : [url description]];
    if (!NSThread.isMainThread || PXURLForwardDepth ||
        ![url isKindOfClass:NSURL.class] || ![PXCloneURLRouter isPaymentURL:(NSURL *)url]) {
        PX_FORWARD_URL(PXOrigOpenURLCore(self, command, url, display, animating, settings, origin, result));
        return;
    }
    id ownedResult = [result copy];
    void (^proceed)(void) = ^{
        PX_FORWARD_URL(PXOrigOpenURLCore(self, command, url, display, animating, settings, origin, ownedResult));
    };
    [PXCloneProbe log:@"SBCORE payment=1"];
    if ([PXCloneURLRouter handleOpenURL:(NSURL *)url proceed:proceed]) return;
    proceed();
}

static BOOL PXInstallURLRoutingHook(void) {
    if (!PXWorkspaceRequestInstalled) {
        SEL selector = NSSelectorFromString(@"_handleOpenApplicationRequest:options:activationSettings:origin:withResult:");
        Class cls = PXClassDeclaringSelector(selector, @encode(void), @[@"@", @"@", @"@", @"@", @"@?"]);
        IMP original = NULL;
        if (cls && PXCloneHookMessage(cls, selector, (IMP)PXHandleWorkspaceRequest, &original)) {
            PXOrigWorkspaceRequest = (PXWorkspaceRequestIMP)original;
            PXWorkspaceRequestInstalled = YES;
            [PXCloneProbe log:@"SBHOOK installed"];
        }
    }
    if (!PXTrustedWorkspaceRequestInstalled) {
        SEL selector = NSSelectorFromString(@"_handleTrustedOpenRequestForApplication:options:activationSettings:origin:withResult:");
        Class cls = PXClassDeclaringSelector(selector, @encode(void), @[@"@", @"@", @"@", @"@", @"@?"]);
        Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
        IMP implementation = method ? method_getImplementation(method) : NULL;
        if (cls && implementation) {
            PXOrigTrustedWorkspaceRequest = (PXWorkspaceRequestIMP)implementation;
            PXTrustedWorkspaceSelector = selector;
            PXTrustedWorkspaceRequestInstalled = YES;
            [PXCloneProbe log:@"SBTRUSTED available"];
        }
    }
    if (!PXUntrustedWorkspaceRequestInstalled) {
        SEL selector = NSSelectorFromString(@"_handleUntrustedOpenRequestForApplication:options:activationSettings:origin:withResult:");
        Class cls = PXClassDeclaringSelector(selector, @encode(void), @[@"@", @"@", @"@", @"@", @"@?"]);
        IMP original = NULL;
        if (cls && PXCloneHookMessage(cls, selector, (IMP)PXHandleUntrustedWorkspaceRequest, &original)) {
            PXOrigUntrustedWorkspaceRequest = (PXWorkspaceRequestIMP)original;
            PXUntrustedWorkspaceRequestInstalled = YES;
            [PXCloneProbe log:@"SBUNTRUSTEDHOOK installed"];
        }
    }
    if (!PXOpenURLCoreInstalled) {
        SEL selector = NSSelectorFromString(@"_openURLCore:display:animating:activationSettings:origin:withResult:");
        NSString *boolType = [NSString stringWithUTF8String:@encode(BOOL)];
        Class cls = PXClassDeclaringSelector(selector, @encode(void),
            @[@"@", boolType, boolType, @"@", @"@", @"@?"]);
        IMP original = NULL;
        if (cls && PXCloneHookMessage(cls, selector, (IMP)PXHandleOpenURLCore, &original)) {
            PXOrigOpenURLCore = (PXOpenURLCoreIMP)original;
            PXOpenURLCoreInstalled = YES;
            [PXCloneProbe log:@"SBCOREHOOK installed"];
        }
    }
    // Optional: absence or any ABI mismatch must never keep bootstrap alive.
    if (!PXServiceRequestInstalled) {
        Class service = NSClassFromString(@"FBSystemService");
        SEL selector = NSSelectorFromString(@"systemService:handleOpenApplicationRequest:withCompletion:");
        IMP original = NULL;
        if (PXCloneClassInstanceMethodMatches(service, selector, @encode(void), @[@"@", @"@", @"@?"]) &&
            PXCloneHookMessage(service, selector, (IMP)PXHandleOpenRequest, &original)) {
            PXOrigHandleOpenRequest = (PXOpenRequestIMP)original;
            PXServiceRequestInstalled = YES;
            [PXCloneProbe log:@"FBHOOK installed"];
        }
    }
    return PXWorkspaceRequestInstalled || PXUntrustedWorkspaceRequestInstalled || PXOpenURLCoreInstalled;
}

// UIKit's public completion signature is known; private callbacks above are
// deliberately opaque. Every original has one selector and one install guard.
typedef void (^PXOpenURLCompletion)(BOOL success);
typedef BOOL (*PXOpenURLIMP)(id, SEL, NSURL *);
typedef void (*PXOpenURLOptionsIMP)(id, SEL, NSURL *, NSDictionary *, PXOpenURLCompletion);
typedef BOOL (*PXWorkspaceOpenIMP)(id, SEL, id, id);
static PXOpenURLIMP PXOrigOpenURL;
static PXOpenURLOptionsIMP PXOrigOpenURLOptions;
static PXWorkspaceOpenIMP PXOrigWorkspaceSensitiveOpen;
static PXWorkspaceOpenIMP PXOrigWorkspacePublicOpen;
static BOOL PXOpenURLInstalled;
static BOOL PXOpenURLOptionsInstalled;
static BOOL PXWorkspaceSensitiveOpenInstalled;
static BOOL PXWorkspacePublicOpenInstalled;

static BOOL PXProbeOpenURL(id self, SEL command, NSURL *url) {
    if (!PXOrigOpenURL) return NO;
    if (!NSThread.isMainThread || PXURLForwardDepth ||
        ![url isKindOfClass:NSURL.class] || ![PXCloneURLRouter isPaymentURL:url]) {
        PX_FORWARD_URL(return PXOrigOpenURL(self, command, url));
    }
    // Preserve the synchronous BOOL if the router declines or forwards now.
    __block BOOL forwarded = NO;
    __block BOOL originalResult = NO;
    void (^proceed)(void) = ^{
        PX_FORWARD_URL(originalResult = PXOrigOpenURL(self, command, url));
        forwarded = YES;
    };
    [PXCloneProbe log:@"UIOPEN payment=1"];
    if ([PXCloneURLRouter handleOpenURL:url proceed:proceed])
        return forwarded ? originalResult : YES;
    proceed();
    return originalResult;
}

static void PXProbeOpenURLOptions(id self, SEL command, NSURL *url,
                                  NSDictionary *options, PXOpenURLCompletion completion) {
    if (!PXOrigOpenURLOptions) return;
    if (!NSThread.isMainThread || PXURLForwardDepth ||
        ![url isKindOfClass:NSURL.class] || ![PXCloneURLRouter isPaymentURL:url]) {
        PX_FORWARD_URL(PXOrigOpenURLOptions(self, command, url, options, completion));
        return;
    }
    PXOpenURLCompletion ownedCompletion = [completion copy];
    void (^proceed)(void) = ^{
        PX_FORWARD_URL(PXOrigOpenURLOptions(self, command, url, options, ownedCompletion));
    };
    [PXCloneProbe log:@"UIOPEN-OPTIONS payment=1"];
    if ([PXCloneURLRouter handleOpenURL:url proceed:proceed]) return;
    proceed();
}

// Each entry supplies its own original; the saved IMP always matches _cmd.
static BOOL PXRouteWorkspaceOpen(id self, SEL command, id url, id options, PXWorkspaceOpenIMP original) {
    if (!original) return NO;
    if (!NSThread.isMainThread || PXURLForwardDepth ||
        ![url isKindOfClass:NSURL.class] || ![PXCloneURLRouter isPaymentURL:(NSURL *)url]) {
        PX_FORWARD_URL(return original(self, command, url, options));
    }
    __block BOOL forwarded = NO;
    __block BOOL originalResult = NO;
    void (^proceed)(void) = ^{
        PX_FORWARD_URL(originalResult = original(self, command, url, options));
        forwarded = YES;
    };
    [PXCloneProbe log:@"LSOPEN payment=1"];
    if ([PXCloneURLRouter handleOpenURL:(NSURL *)url proceed:proceed])
        return forwarded ? originalResult : YES;
    proceed();
    return originalResult;
}

static BOOL PXProbeWorkspaceSensitiveOpen(id self, SEL command, id url, id options) {
    return PXRouteWorkspaceOpen(self, command, url, options, PXOrigWorkspaceSensitiveOpen);
}

static BOOL PXProbeWorkspacePublicOpen(id self, SEL command, id url, id options) {
    return PXRouteWorkspaceOpen(self, command, url, options, PXOrigWorkspacePublicOpen);
}

static BOOL PXInstallProbeHooks(void) {
    Class app = NSClassFromString(@"UIApplication");
    SEL plain = NSSelectorFromString(@"openURL:");
    if (!PXOpenURLInstalled && PXCloneClassInstanceMethodMatches(app, plain, @encode(BOOL), @[@"@"])) {
        IMP original = NULL;
        if (PXCloneHookMessage(app, plain, (IMP)PXProbeOpenURL, &original)) {
            PXOrigOpenURL = (PXOpenURLIMP)original;
            PXOpenURLInstalled = YES;
        }
    }
    SEL options = NSSelectorFromString(@"openURL:options:completionHandler:");
    if (!PXOpenURLOptionsInstalled &&
        PXCloneClassInstanceMethodMatches(app, options, @encode(void), @[@"@", @"@", @"@?"])) {
        IMP original = NULL;
        if (PXCloneHookMessage(app, options, (IMP)PXProbeOpenURLOptions, &original)) {
            PXOrigOpenURLOptions = (PXOpenURLOptionsIMP)original;
            PXOpenURLOptionsInstalled = YES;
        }
    }
    Class workspace = NSClassFromString(@"LSApplicationWorkspace");
    SEL sensitive = NSSelectorFromString(@"openSensitiveURL:withOptions:");
    if (!PXWorkspaceSensitiveOpenInstalled &&
        PXCloneClassInstanceMethodMatches(workspace, sensitive, @encode(BOOL), @[@"@", @"@"])) {
        IMP original = NULL;
        if (PXCloneHookMessage(workspace, sensitive, (IMP)PXProbeWorkspaceSensitiveOpen, &original)) {
            PXOrigWorkspaceSensitiveOpen = (PXWorkspaceOpenIMP)original;
            PXWorkspaceSensitiveOpenInstalled = YES;
        }
    }
    SEL publicOpen = NSSelectorFromString(@"openURL:withOptions:");
    if (!PXWorkspacePublicOpenInstalled &&
        PXCloneClassInstanceMethodMatches(workspace, publicOpen, @encode(BOOL), @[@"@", @"@"])) {
        IMP original = NULL;
        if (PXCloneHookMessage(workspace, publicOpen, (IMP)PXProbeWorkspacePublicOpen, &original)) {
            PXOrigWorkspacePublicOpen = (PXWorkspaceOpenIMP)original;
            PXWorkspacePublicOpenInstalled = YES;
        }
    }
    return YES;
}

#undef PX_FORWARD_URL

// The hosted panel opens apps through its own entry, not only through the
// workspace: hook both so a payment jump is visible instead of guessed.
static void (*PXOrigExternalOpen)(id, SEL, id, id);
static void (*PXOrigCompleteURLReturn)(id, SEL, id, id);
static BOOL PXExternalOpenInstalled;
static BOOL PXCompleteURLReturnInstalled;

static void PXExternalOpen(id self, SEL _cmd, id bundle, id source) {
    [PXCloneProbe log:@"PXEXT bundle=%@ source=%@",
        [bundle isKindOfClass:NSString.class] ? bundle : @"(nonstring)",
        [source isKindOfClass:NSString.class] ? source : @"(none)"];
    if (PXOrigExternalOpen) PXOrigExternalOpen(self, _cmd, bundle, source);
}

static void PXCompleteURL(id self, SEL _cmd, id source, id window) {
    [PXCloneProbe log:@"PXURLRET source=%@", source ?: @"(nil)"];
    if (PXOrigCompleteURLReturn) PXOrigCompleteURLReturn(self, _cmd, source, window);
}

static void PXInstallExternalHooks(void) {
    Class panel = PXResolveClass(@"PXPanelEntry");
    if (!panel) return;
    Class metaclass = object_getClass((id)panel);
    if (!PXExternalOpenInstalled) {
        SEL selector = NSSelectorFromString(@"externalOpenApplication:source:");
        IMP original = NULL;
        NSArray *args = @[@"@", @"@"];
        if (PXCloneClassMethodMatches(panel, selector, @encode(void), args, NULL) &&
            PXCloneHookMessage(metaclass, selector, (IMP)PXExternalOpen, &original)) {
            PXOrigExternalOpen = (void (*)(id, SEL, id, id))original;
            PXExternalOpenInstalled = YES;
            [PXCloneProbe log:@"PXEXT hooked"];
        }
    }
    if (!PXCompleteURLReturnInstalled) {
        SEL selector = NSSelectorFromString(@"completeURLReturnFromSource:window:");
        IMP original = NULL;
        NSArray *args = @[@"@", @"@"];
        if (PXCloneClassMethodMatches(panel, selector, @encode(void), args, NULL) &&
            PXCloneHookMessage(metaclass, selector, (IMP)PXCompleteURL, &original)) {
            PXOrigCompleteURLReturn = (void (*)(id, SEL, id, id))original;
            PXCompleteURLReturnInstalled = YES;
            [PXCloneProbe log:@"PXURLRET hooked"];
        }
    }
}

static BOOL PXInstallRefreshHooks(void) {
    // Current alpha391 metadata and the device libcrane both confirm these
    // selectors. No timer loop or Settings-only refresh is required.
    Class panel = PXResolveClass(@"PXPanelEntry");
    if (!PXOrigDragHandle) {
        SEL selector = NSSelectorFromString(@"dragHandle:");
        IMP original = NULL;
        if (PXCloneClassInstanceMethodMatches(panel, selector, @encode(void), @[@"@"]) &&
            PXCloneHookMessage(panel, selector, (IMP)PXDragHandle, &original))
            PXOrigDragHandle = (void (*)(id, SEL, id))original;
    }
    Class crane = NSClassFromString(@"CraneManager");
    if (!PXOrigContainersChanged) {
        SEL selector = NSSelectorFromString(@"_observers_didChangeContainersOfApplicationWithIdentifier:");
        IMP original = NULL;
        if (PXCloneClassInstanceMethodMatches(crane, selector, @encode(void), @[@"@"]) &&
            PXCloneHookMessage(crane, selector, (IMP)PXContainersChanged, &original))
            PXOrigContainersChanged = (void (*)(id, SEL, id))original;
    }
    if (!PXOrigContainerSettingsChanged) {
        SEL selector = NSSelectorFromString(@"_observers_didChangeContainerSettingsForContainerWithIdentifier:onApplicationWithIdentifier:");
        IMP original = NULL;
        if (PXCloneClassInstanceMethodMatches(crane, selector, @encode(void), @[@"@", @"@"]) &&
            PXCloneHookMessage(crane, selector, (IMP)PXContainerSettingsChanged, &original))
            PXOrigContainerSettingsChanged = (void (*)(id, SEL, id, id))original;
    }
    return PXOrigDragHandle && PXOrigContainersChanged && PXOrigContainerSettingsChanged;
}

static BOOL PXDylibImageLoaded(const char *needle) {
    uint32_t count = _dyld_image_count();
    for (uint32_t index = 0; index < count; index++) {
        const char *name = _dyld_get_image_name(index);
        if (name && strstr(name, needle)) return YES;
    }
    return NO;
}

// pluginEnabled lives in the Darwin notify state of this name, not only in the
// plist: PXPluginIsEnabled returns a cached copy of it and start() bails while
// it is 0. A restart of the jailbreak leaves the state at 0, so force it and
// post so the tweak's own observer refreshes the cache before start runs.
static const char *PXPluginStateName = "com.moxuan.parallelx.plugin-state";

static uint64_t PXPluginState(void) {
    int token = -1;
    uint64_t value = 0;
    if (notify_register_check(PXPluginStateName, &token) != NOTIFY_STATUS_OK) return 0;
    notify_get_state(token, &value);
    notify_cancel(token);
    return value;
}

static void PXForcePluginState(void) {
    int token = -1;
    if (notify_register_check(PXPluginStateName, &token) != NOTIFY_STATUS_OK) return;
    notify_set_state(token, 1);
    notify_cancel(token);
    notify_post(PXPluginStateName);
    [PXCloneProbe log:@"ORIG-STATE-FORCED now=%llu", (unsigned long long)PXPluginState()];
}

// Do not call vendor constructors or old image offsets. Let dyld initialize
// the image once; on the main queue use only its checked panel class methods.

static BOOL PXClassHasValue(Class cls, NSString *key) {
    if (!cls) return NO;
    @try { return [cls valueForKey:key] != nil; }
    @catch (__unused NSException *exception) { return NO; }
}

// The hosted panel builds its UI from +[PXPanelEntry start], but start returns
// early while pluginEnabled is unset and only refreshes when a panel window
// already exists. probe state before/after so the next round is a fact, not a
// guess; updatePluginEnabled is the same entry the settings notification uses.
static void PXStartOriginalPanel(NSUInteger step) {
    Class panel = NSClassFromString(@"ParallelX.PXPanelEntry");
    if (!panel) panel = NSClassFromString(@"PXPanelEntry");
    if (!panel) {
        [PXCloneProbe log:@"ORIG-START-MISSING step=%lu image=%d",
            (unsigned long)step, (int)PXDylibImageLoaded("ParallelX.dylib")];
        return;
    }
    SEL start = NSSelectorFromString(@"start");
    if (!PXCloneClassMethodMatches(panel, start, @encode(void), @[], NULL)) {
        [PXCloneProbe log:@"ORIG-START-UNRESPONSIVE step=%lu", (unsigned long)step];
        return;
    }
    SEL refresh = NSSelectorFromString(@"refreshHandleSettings");
    SEL update = NSSelectorFromString(@"updatePluginEnabled");
    if (step == 0) PXForcePluginState();
    [PXCloneProbe log:@"ORIG-STATE step=%lu enable=%llu panel=%d handle=%d", (unsigned long)step,
        (unsigned long long)PXPluginState(),
        (int)PXClassHasValue(panel, @"panelWindow"), (int)PXClassHasValue(panel, @"handleWindow")];
    if (PXCloneClassMethodMatches(panel, update, @encode(void), @[], NULL)) PXCloneSendVoid((id)panel, update);
    if (PXCloneClassMethodMatches(panel, refresh, @encode(void), @[], NULL)) PXCloneSendVoid((id)panel, refresh);
    PXCloneSendVoid((id)panel, start);
    [PXCloneProbe log:@"ORIG-START-CALL step=%lu after handle=%d", (unsigned long)step,
        (int)PXClassHasValue(panel, @"handleWindow")];
    if (step >= 2) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)),
        dispatch_get_main_queue(), ^{ PXStartOriginalPanel(step + 1); });
}

// Keeps the image loaded even if its own constructor bailed before the class
// was registered, then runs the start sequence above.
static void PXEnsureOriginalPanel(void) {
    static BOOL done = NO;
    if (done) return;
    done = YES;
    BOOL image = PXDylibImageLoaded("ParallelX.dylib");
    [PXCloneProbe log:@"ORIG-PRESENT image=%d class=%d", (int)image,
        (int)(NSClassFromString(@"ParallelX.PXPanelEntry") != nil)];
    if (!image) {
        void *handle = dlopen("/usr/lib/TweakInject/ParallelX.dylib", RTLD_NOW);
        if (!handle) handle = dlopen("/Library/MobileSubstrate/DynamicLibraries/ParallelX.dylib", RTLD_NOW);
        if (!handle) {
            const char *why = dlerror();
            [PXCloneProbe log:@"ORIG-DLOPEN-FAIL %s", why ?: "(nil)"];
            return;
        }
    }
    PXStartOriginalPanel(0);
}

// Run only after dyld returned to the main run loop. In particular, do not
// dlopen Crane or create its shared manager from the dylib initializer.
// A named bounded retry avoids scheduling a nil, weak self-referencing block.
static void PXBootstrap(NSUInteger attempt) {
    NSString *bundleID = NSBundle.mainBundle.bundleIdentifier;
    if (attempt == 0) [PXCloneProbe log:@"BOOT-LOADED bid=%@", bundleID ?: @"(nil)"];
    BOOL springboard = [bundleID isEqualToString:@"com.apple.springboard"];
    // Match the SpringBoard-only image filter; never install in app/extensions.
    if (!springboard) return;
    if (attempt == 0) {
        (void)PXClonePrefs.shared;
        (void)PXWindowMemoryStore.shared;
        if (PXNotifyToken < 0) {
            int status = notify_register_dispatch(PXClonePrefsNotification.UTF8String, &PXNotifyToken,
                                                  dispatch_get_main_queue(), ^(int token) {
                (void)token;
                PXInstallActionHook();
                PXRefreshAndSync();
            });
            if (status != NOTIFY_STATUS_OK) PXNotifyToken = -1;
        }
        if (PXDockNotifyToken < 0) {
            int status = notify_register_dispatch(PXClonePickerEdited, &PXDockNotifyToken,
                                                  dispatch_get_main_queue(), ^(int token) {
                (void)token;
                PXRefreshAndSync();
            });
            if (status != NOTIFY_STATUS_OK) PXDockNotifyToken = -1;
        }
        PXRefreshAndSync();
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, PXStartDelayNS),
            dispatch_get_main_queue(), ^{ PXEnsureOriginalPanel(); });
    }

    BOOL actionReady = PXInstallActionHook();
    BOOL refreshReady = PXInstallRefreshHooks();
    BOOL launchReady = [PXCloneLaunchController installNativeHooks];
    BOOL routingReady = PXInstallURLRoutingHook();
    BOOL memoryReady = PXWindowMemoryInstall(PXResolveClass(@"PXPanelEntry"),
                                            PXResolveClass(@"PXSceneBridge"), Nil);
    PXInstallProbeHooks();
    PXInstallExternalHooks();
    if ((actionReady && refreshReady && launchReady && routingReady && memoryReady) || attempt >= PXHookAttemptLimit) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, PXHookRetryDelayNS),
                   dispatch_get_main_queue(), ^{ PXBootstrap(attempt + 1); });
}

%ctor {
    // Runs before any queued work: the next SpringBoard start then sees the
    // switch already on, so the hosted image initialises natively instead of
    // being re-run (double Swift metadata registration caused respring loops).
    PXForcePluginState();
    // ParallelXClone.plist limits this image to SpringBoard; avoid querying
    // Foundation from dyld's initializer while its Objective-C state is busy.
    dispatch_async(dispatch_get_main_queue(), ^{ PXBootstrap(0); });
}

%dtor {
    if (PXNotifyToken >= 0) notify_cancel(PXNotifyToken);
    if (PXDockNotifyToken >= 0) notify_cancel(PXDockNotifyToken);
}
