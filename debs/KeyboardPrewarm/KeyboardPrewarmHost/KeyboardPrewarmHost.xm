// Hidden-input warmup mechanism adapted from react-native-keyboard-controller
// cebb315fbc81efe9471ef488af237554f1fbcdee, ios/extensions/UIResponder.swift.
// Copyright (c) 2021 Kiryl Ziusko, MIT; see THIRD-PARTY-NOTICES.md.
// Eligibility/lifecycle is deliberately stricter. No claim of keyboard readiness.
#import <UIKit/UIKit.h>
#import <CoreFoundation/CoreFoundation.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <unistd.h>
#import "KeyboardPrewarmPaths.h"
#import "KeyboardPrewarmPreferences.h"
#import "KeyboardPrewarmHostProtocol.h"
#import "KeyboardPrewarmHostPolicy.h"

// All mutable state is main-thread-owned; the I/O queue carries snapshots only.
static dispatch_queue_t kpwhIO;
static dispatch_source_t kpwhMemory;
static CFRunLoopObserverRef kpwhIdle;
static NSMutableArray *kpwhObservers;
static NSDictionary *kpwhSettings;
static __weak UIWindow *kpwhWindow;
static UITextField *kpwhField;
static BOOL kpwhEnabled,kpwhSpent,kpwhRunning,kpwhPressure,kpwhHooks;
static unsigned kpwhGeneration,kpwhReadGeneration;
static int kpwhStateToken=-1;
static double kpw_two_host_now(void) { return NSProcessInfo.processInfo.systemUptime; }
static void kpw_two_host_publish(unsigned phase) {
    if (kpwhStateToken<0 || getpid()>0x7ffff) return;
    if (notify_set_state(kpwhStateToken,kpw_two_host_pack((uint32_t)kpw_two_host_now(),(uint32_t)getpid(),phase))==NOTIFY_STATUS_OK)
        notify_post(KPWH_STATE);
}
static void kpw_two_host_cancel(unsigned phase,BOOL consume) {
    kpwhGeneration++;
    if (consume) kpwhSpent=YES;
    if (kpwhIdle) {
        CFRunLoopRemoveObserver(CFRunLoopGetMain(),kpwhIdle,kCFRunLoopCommonModes);
        CFRelease(kpwhIdle);kpwhIdle=NULL;
    }
    kpwhWindow=nil;kpw_two_host_publish(phase);
}
static void kpw_two_host_input(void) {
    if (!kpwhSpent) {kpwhReadGeneration++;kpw_two_host_cancel(KPWH_INPUT,YES);}
}
static void kpw_two_host_environment(void) {
    kpwhReadGeneration++;kpwhEnabled=NO;
    kpw_two_host_cancel(KPWH_ENVIRONMENT,kpwhHooks);
}

// Read-only private getters reuse the ABI checks already used by KPW Visible.
// No setter, keyboard selection, LSApplicationWorkspace or Config.m is linked here.
static id kpw_two_host_get(id object,NSString *name) {
    SEL selector=NSSelectorFromString(name);
    if (!object || ![object respondsToSelector:selector]) return nil;
    Method method=class_getInstanceMethod(object_getClass(object),selector);
    if (!method || method_getNumberOfArguments(method)!=2) return nil;
    char result[64]={0};method_getReturnType(method,result,sizeof(result));
    if (result[0]!='@') return nil;
    return ((id(*)(id,SEL))objc_msgSend)(object,selector);
}
static BOOL kpw_two_host_target(void) {
    id controller=kpw_two_host_get(NSClassFromString(@"UIKeyboardInputModeController"),@"sharedInputModeController");
    id mode=kpw_two_host_get(controller,@"currentInputMode") ?: kpw_two_host_get(controller,@"_currentInputMode");
    NSString *identifier=kpw_two_host_get(mode,@"identifier");
    if (![identifier isKindOfClass:NSString.class] || ![identifier hasPrefix:KPWH_KEYBOARD]) return NO;
    if ([identifier isEqual:KPWH_KEYBOARD]) return YES;
    unichar next=[identifier characterAtIndex:KPWH_KEYBOARD.length];
    if (next=='.') {
        NSString *language=kpw_two_host_get(mode,@"primaryLanguage");
        if (![language isKindOfClass:NSString.class] || !language.length) return NO;
        NSString *suffix=[[identifier substringFromIndex:KPWH_KEYBOARD.length+1] stringByReplacingOccurrencesOfString:@"_" withString:@"-"];
        return [suffix caseInsensitiveCompare:[language stringByReplacingOccurrencesOfString:@"_" withString:@"-"]]==NSOrderedSame;
    }
    return next=='-' || next==':' || next=='@' || next=='/' || next=='_' || next=='~';
}
static NSDictionary *kpw_two_host_read(void) {
    @autoreleasepool {
        // Require mapped current root to agree with the common cached resolver.
        // Do not accept a historical readable root, CFPreferences or the real var.
        NSString *root=kpw_two_hiddenRoot();
        NSString *mapped=[kpw_two_resourcePath(@"/") stringByResolvingSymlinksInPath];
        if (!root.length || ![mapped isEqual:root.stringByResolvingSymlinksInPath]) return nil;
        NSDictionary *raw=kpw_two_readPlist(kpw_two_preferencesPath());
        if (![raw[@"Enabled"] isKindOfClass:NSNumber.class] || ![raw[@"HostPreload"] isKindOfClass:NSNumber.class] ||
            ![raw[@"KeyboardBundleID"] isKindOfClass:NSString.class] || ![raw[@"Revision"] isKindOfClass:NSString.class]) return nil;
        NSString *revision=raw[@"Revision"];
        if (!revision.length || revision.length>64) return nil;
        return @{@"Enabled":@([raw[@"Enabled"] boolValue]),@"HostPreload":@([raw[@"HostPreload"] boolValue]),
            @"KeyboardBundleID":raw[@"KeyboardBundleID"],@"Revision":revision};
    }
}
static BOOL kpw_two_host_enabled(NSDictionary *settings) {
    return [settings[@"Enabled"] boolValue] && [settings[@"HostPreload"] boolValue] &&
        [settings[@"KeyboardBundleID"] isEqual:KPWH_KEYBOARD];
}
static BOOL kpw_two_host_safe(void) {
    return !kpwhPressure && UIApplication.sharedApplication.protectedDataAvailable &&
        !NSProcessInfo.processInfo.lowPowerModeEnabled &&
        NSProcessInfo.processInfo.thermalState<NSProcessInfoThermalStateSerious;
}
static UIWindow *kpw_two_host_window(void) {
    UIApplication *app=UIApplication.sharedApplication;
    if (app.applicationState!=UIApplicationStateActive) return nil;
    UIWindow *key=nil;unsigned scenes=0;
    for (UIScene *scene in app.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class] || scene.activationState!=UISceneActivationStateForegroundActive) continue;
        UIWindowScene *ws=(UIWindowScene *)scene;
        if (ws.screen!=UIScreen.mainScreen || ++scenes>1) return nil;
        for (UIWindow *window in ws.windows) {
            if (window.hidden || window.alpha<=0) continue;
            if (window.windowLevel!=UIWindowLevelNormal) return nil;
            if (window.isKeyWindow) { if (key) return nil;key=window; }
        }
    }
    if (!key || !key.userInteractionEnabled || !key.rootViewController.isViewLoaded ||
        key.rootViewController.view.window!=key) return nil;
    UIViewController *vc=key.rootViewController;
    for (unsigned i=0;vc && i<32;i++) {
        if (vc.presentedViewController || vc.isBeingPresented || vc.isBeingDismissed || vc.transitionCoordinator) return nil;
        UIViewController *next=nil;
        if ([vc isKindOfClass:UINavigationController.class]) next=((UINavigationController *)vc).visibleViewController;
        else if ([vc isKindOfClass:UITabBarController.class]) next=((UITabBarController *)vc).selectedViewController;
        if (!next) return key;
        vc=next;
    }
    return nil;
}
// Bounded full-window scan. Unknown/oversized trees fail closed, including
// hidden responders; no sendAction fallback that can run host application code.
static BOOL kpw_two_host_clear(void) {
    unsigned count=0;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            NSMutableArray<UIView *> *pending=[NSMutableArray arrayWithObject:window];
            while (pending.count) {
                if (++count>2048) return NO;
                UIView *view=pending.lastObject;[pending removeLastObject];
                if (view.isFirstResponder) return NO;
                if (pending.count+view.subviews.count>2048) return NO;
                [pending addObjectsFromArray:view.subviews];
            }
        }
    }
    return YES;
}

static void kpw_two_host_attempt(unsigned ticket,UIWindow *window,double readAt) {
    if (!kpw_two_host_ticket(ticket,kpwhGeneration) || !kpwhEnabled || kpwhSpent) return;
    __block BOOL accepted=NO;BOOL clean=YES;unsigned outcome=KPWH_INPUT;
    UITextField *field=nil;
    @try {
        BOOL same=window && window==kpwhWindow && window==kpw_two_host_window();
        BOOL active=UIApplication.sharedApplication.applicationState==UIApplicationStateActive;
        BOOL fresh=kpw_two_host_fresh(readAt,kpw_two_host_now());
        BOOL safe=kpw_two_host_safe();
        // Function arguments do not short-circuit. Reject unsafe/old window
        // states before walking views or touching the private input-mode getter.
        if (!active || !fresh || !safe || !same) {kpw_two_host_cancel(!fresh?KPWH_BUSY:KPWH_ENVIRONMENT,YES);return;}
        BOOL clear=kpw_two_host_clear();
        if (!clear) {kpw_two_host_cancel(KPWH_INPUT,YES);return;}
        BOOL target=kpw_two_host_target();
        if (!kpw_two_host_allow(kpwhEnabled,kpwhSpent,active,fresh,YES,safe,target,clear,same)) {
            kpw_two_host_cancel(KPWH_MODE,YES);return;
        }
        field=[[UITextField alloc] initWithFrame:CGRectZero];
        field.hidden=YES;field.accessibilityElementsHidden=YES;field.isAccessibilityElement=NO;
        kpwhField=field;[window addSubview:field];
        // addSubview may synchronously run host callbacks. Do not override a
        // user/automatic responder acquired in that reentrant work.
        if (!kpw_two_host_ticket(ticket,kpwhGeneration) || !kpwhEnabled || kpwhSpent ||
            !kpw_two_host_fresh(readAt,kpw_two_host_now()) || window!=kpw_two_host_window() || !kpw_two_host_safe() || !kpw_two_host_target() || !kpw_two_host_clear() || !kpw_two_host_fresh(readAt,kpw_two_host_now())) {
            kpw_two_host_cancel(KPWH_INPUT,YES);return;
        }
        kpwhSpent=YES;kpwhRunning=YES;kpw_two_host_publish(KPWH_ATTEMPTED);
        // This is real UIKit work, not file prefetch. Its synchronous internals
        // cannot be preempted by our cancellation or a dispatch timer.
        [UIView performWithoutAnimation:^{ accepted=[field becomeFirstResponder]; }];
        outcome=accepted ? KPWH_CLEANED : KPWH_DECLINED;
    } @catch (NSException *exception) {
        (void)exception;kpwhSpent=YES;outcome=KPWH_EXCEPTION;kpw_two_host_publish(KPWH_EXCEPTION);
    } @finally {
        // Never endEditing a window or restore an earlier user responder.
        // A normal field that took focus during reentry must stay untouched.
        @try {
            if (field.isFirstResponder) clean=[field resignFirstResponder];
        } @catch (NSException *exception) { (void)exception;clean=NO; }
        // Independently attempt removal even if querying/resigning threw.
        @try { [field removeFromSuperview]; }
        @catch (NSException *exception) { (void)exception;clean=NO; }
        @try { clean=clean && !field.isFirstResponder && field.superview==nil; }
        @catch (NSException *exception) { (void)exception;clean=NO; }
        // If cleanup is uncertain retain our identity, latch failure and never
        // retry. Catching an exception is not proof of restored UIKit state.
        kpwhField=clean?nil:field;kpwhRunning=NO;
        if (field) kpw_two_host_cancel(clean?outcome:KPWH_CLEANUP_FAILED,YES);
    }
}
static void kpw_two_host_installHooks(void);
static void kpw_two_host_arm(void) {
    if (!kpwhEnabled || kpwhSpent || UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) return;
    if (!kpw_two_host_safe()) {kpw_two_host_cancel(KPWH_ENVIRONMENT,YES);return;}
    UIWindow *window=nil;
    @try { window=kpw_two_host_window(); } @catch (NSException *exception) {(void)exception;}
    if (!window) {kpw_two_host_cancel(KPWH_WINDOW,YES);return;}
    kpwhWindow=window;unsigned ticket=kpwhGeneration;
    __weak UIWindow *weakWindow=window;
    double expected=kpw_two_host_now()+1.5;
    NSDictionary *settings=kpwhSettings;
    kpw_two_host_publish(KPWH_WAITING);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(1.5*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        if (!kpw_two_host_ticket(ticket,kpwhGeneration) || !kpwhEnabled || kpwhSpent) return;
        if (!kpw_two_host_timely(expected,kpw_two_host_now())) {kpw_two_host_cancel(KPWH_BUSY,YES);return;}
        // Re-read after the wait. The main-thread notification invalidates this
        // ticket before starting any newer asynchronous settings read.
        dispatch_async(kpwhIO,^{
            NSDictionary *fresh=nil;double readAt=kpw_two_host_now();
            @try {fresh=kpw_two_host_read();} @catch (NSException *exception) {(void)exception;}
            dispatch_async(dispatch_get_main_queue(),^{
                if (!kpw_two_host_ticket(ticket,kpwhGeneration) || !kpwhEnabled || kpwhSpent) return;
                if (!fresh || ![fresh isEqual:settings] || !kpw_two_host_enabled(fresh)) {kpw_two_host_cancel(KPWH_CONFIG,YES);return;}
                if (!kpw_two_host_fresh(readAt,kpw_two_host_now())) {kpw_two_host_cancel(KPWH_BUSY,YES);return;}
                // One nonrepeating run-loop opportunity, not a claim that CPU
                // is idle. Interaction and scene changes invalidate the ticket.
                kpwhIdle=CFRunLoopObserverCreateWithHandler(kCFAllocatorDefault,kCFRunLoopBeforeWaiting,NO,0,^(CFRunLoopObserverRef observer,CFRunLoopActivity activity){
                    (void)activity;
                    if (kpwhIdle==observer) {
                        CFRunLoopRemoveObserver(CFRunLoopGetMain(),observer,kCFRunLoopCommonModes);
                        CFRelease(kpwhIdle);kpwhIdle=NULL;
                    }
                    kpw_two_host_attempt(ticket,weakWindow,readAt);
                });
                if (!kpwhIdle) {kpw_two_host_cancel(KPWH_BUSY,YES);return;}
                CFRunLoopAddObserver(CFRunLoopGetMain(),kpwhIdle,kCFRunLoopCommonModes);
            });
        });
    });
}
static void kpw_two_host_reload(void) {
    unsigned request=++kpwhReadGeneration;
    // No further disk reads or overwriting terminal outcome after consumption.
    if (kpwhSpent) return;
    kpwhEnabled=NO;kpw_two_host_cancel(KPWH_READING,NO);
    dispatch_async(kpwhIO,^{
        NSDictionary *settings=nil;double readAt=kpw_two_host_now();
        @try {settings=kpw_two_host_read();} @catch (NSException *exception) {(void)exception;}
        dispatch_async(dispatch_get_main_queue(),^{
            if (request!=kpwhReadGeneration) return;
            kpwhSettings=settings;kpwhEnabled=kpw_two_host_enabled(settings) && kpw_two_host_fresh(readAt,kpw_two_host_now());
            if (!kpwhEnabled) {kpw_two_host_publish(KPWH_OFF);return;}
            kpw_two_host_installHooks();
            if (kpwhSpent) {kpw_two_host_publish(KPWH_INPUT);return;}
            kpw_two_host_arm();
        });
    });
}
static void kpw_two_host_observe(NSNotificationName name,void (^handler)(NSNotification *)) {
    id token=[NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:handler];
    if (token) [kpwhObservers addObject:token];
}
%group KPWHostEvents
%hook UIApplication
- (void)sendEvent:(UIEvent *)event {
    if (event.type==UIEventTypeTouches) kpw_two_host_input();
    %orig(event);
}
%end
%end
static void kpw_two_host_installHooks(void) {
    if (kpwhHooks) return;kpwhHooks=YES;
    %init(KPWHostEvents);
}
%ctor {
    @autoreleasepool {
        if (![NSBundle.mainBundle.bundleIdentifier isEqual:KPWH_ID]) return;
        // Observe the first touch before asynchronous preference I/O. The hook
        // always forwards the event exactly once; default-off never preloads.
        kpw_two_host_installHooks();
        dispatch_async(dispatch_get_main_queue(),^{
            kpwhIO=dispatch_queue_create("com.stobhk.keyboardprewarm.minis-read",dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,QOS_CLASS_UTILITY,0));
            kpwhObservers=[NSMutableArray array];
            int state=-1;
            if (notify_register_check(KPWH_STATE,&state)==NOTIFY_STATUS_OK) kpwhStateToken=state;
            kpw_two_host_observe(UIApplicationDidBecomeActiveNotification,^(NSNotification *note){(void)note;kpw_two_host_reload();});
            for (NSNotificationName name in @[UIApplicationWillResignActiveNotification,UIApplicationDidEnterBackgroundNotification,UISceneWillDeactivateNotification,UISceneDidDisconnectNotification])
                kpw_two_host_observe(name,^(NSNotification *note){(void)note;kpw_two_host_environment();});
            kpw_two_host_observe(UIApplicationDidReceiveMemoryWarningNotification,^(NSNotification *note){
                (void)note;kpwhPressure=YES;kpw_two_host_environment();
            });
            for (NSNotificationName name in @[NSProcessInfoPowerStateDidChangeNotification,NSProcessInfoThermalStateDidChangeNotification])
                kpw_two_host_observe(name,^(NSNotification *note){(void)note;if(!kpw_two_host_safe()) kpw_two_host_environment();});
            for (NSNotificationName name in @[UITextFieldTextDidBeginEditingNotification,UITextViewTextDidBeginEditingNotification])
                kpw_two_host_observe(name,^(NSNotification *note){if(note.object!=kpwhField) kpw_two_host_input();});
            kpw_two_host_observe(UIKeyboardWillShowNotification,^(NSNotification *note){(void)note;if(!kpwhRunning) kpw_two_host_input();});
            int changes=-1;
            notify_register_dispatch(KPW_CHANGE,&changes,dispatch_get_main_queue(),^(int token){(void)token;kpw_two_host_reload();});
            kpwhMemory=dispatch_source_create(DISPATCH_SOURCE_TYPE_MEMORYPRESSURE,0,DISPATCH_MEMORYPRESSURE_WARN|DISPATCH_MEMORYPRESSURE_CRITICAL,dispatch_get_main_queue());
            if (kpwhMemory) {
                dispatch_source_set_event_handler(kpwhMemory,^{kpwhPressure=YES;kpw_two_host_environment();});
                dispatch_resume(kpwhMemory);
            }
            kpw_two_host_reload();
        });
    }
}
