#import <objc/message.h>
#import "KeyboardPrewarmRuntime.h"

static BOOL kpw_two_bool(id o,NSString *key,BOOL fallback) {
    SEL s=NSSelectorFromString(key);
    if (kpw_two_supports(o,s,'B',"")) return ((bool (*)(id,SEL))objc_msgSend)(o,s);
    if (kpw_two_supports(o,s,'c',"")) return ((signed char (*)(id,SEL))objc_msgSend)(o,s)!=0;
    return fallback;
}
NSString *kpw_two_desktopBlocker(void) {
    @try {
        id lock=kpw_two_get(NSClassFromString(@"SBLockScreenManager"),@"sharedInstance");
        if (kpw_two_bool(lock,@"isUILocked",YES)) return @"锁屏中或无法确认解锁";
        UIApplication *app=UIApplication.sharedApplication;
        if (!app.protectedDataAvailable) return @"尚未解锁受保护数据";
        SEL front=NSSelectorFromString(@"_accessibilityFrontMostApplication");
        BOOL canRead=kpw_two_supports(app,front,'@',"");
        if (canRead && kpw_two_get(app,NSStringFromSelector(front))) return @"已有应用在前台";
        return kpw_two_bool(app,@"isShowingHomescreen",canRead) ? nil : @"未确认处于桌面";
    } @catch (NSException *ex) { (void)ex;return @"无法确认桌面状态"; }
}
BOOL kpw_two_desktop(void) { return kpw_two_desktopBlocker()==nil; }
BOOL kpw_two_foregroundHost(void) {
    // During app handoff SpringBoard's accessibility-frontmost object may be
    // nil. Accept only an unlocked, protected-data-available surface that is
    // explicitly not the Home screen; unknown states remain fail-closed.
    @try {
        id lock=kpw_two_get(NSClassFromString(@"SBLockScreenManager"),@"sharedInstance");
        BOOL locked=kpw_two_bool(lock,@"isUILocked",YES);
        if (locked) return NO;
        UIApplication *app=UIApplication.sharedApplication;
        if (!app.protectedDataAvailable) return NO;
        SEL front=NSSelectorFromString(@"_accessibilityFrontMostApplication");
        if (kpw_two_supports(app,front,'@',"")) {
            id candidate=((id (*)(id,SEL))objc_msgSend)(app,front);
            if (candidate) return YES;
        }
        SEL home=NSSelectorFromString(@"isShowingHomescreen");
        BOOL supportsB=kpw_two_supports(app,home,'B',"");
        BOOL supportsC=kpw_two_supports(app,home,'c',"");
        if (!supportsB && !supportsC) return NO;
        BOOL isHome=supportsB ? ((bool (*)(id,SEL))objc_msgSend)(app,home) : ((signed char (*)(id,SEL))objc_msgSend)(app,home)!=0;
        return kpw_two_allowForegroundFallback(locked,app.protectedDataAvailable,supportsB||supportsC,isHome);
    } @catch (NSException *ex) {(void)ex;return NO;}
}
static UIWindowScene *kpw_two_scene(void) {
    UIWindowScene *backup=nil;
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
        if (![s isKindOfClass:UIWindowScene.class]) continue;
        UIWindowScene *w=(UIWindowScene *)s;
        if (w.screen!=UIScreen.mainScreen || w.activationState==UISceneActivationStateUnattached) continue;
        for (UIWindow *win in w.windows) {
            if (win.isKeyWindow && !win.hidden) return w;
            if (!win.hidden && !backup) backup=w;
        }
        if (!backup || w.activationState==UISceneActivationStateForegroundActive) backup=w;
    }
    return backup;
}
static BOOL kpw_two_matches(id mode,NSString *bid) {
    NSString *value=kpw_two_get(mode,@"identifier");
    if (![value isKindOfClass:NSString.class] || !bid.length || ![value hasPrefix:bid]) return NO;
    if (value.length==bid.length) return YES;
    unichar next=[value characterAtIndex:bid.length];
    // Dotted variants must agree with the mode's own language, not just share a bundle prefix.
    if (next=='.') {
        NSString *language=kpw_two_get(mode,@"primaryLanguage");
        if (![language isKindOfClass:NSString.class] || !language.length) return NO;
        NSString *suffix=[[value substringFromIndex:bid.length+1] stringByReplacingOccurrencesOfString:@"_" withString:@"-"];
        return [suffix caseInsensitiveCompare:[language stringByReplacingOccurrencesOfString:@"_" withString:@"-"]]==NSOrderedSame;
    }
    return next=='-' || next==':' || next=='@' || next=='/' || next=='_' || next=='~';
}
static id kpw_two_controller(void) {
    return kpw_two_get(NSClassFromString(@"UIKeyboardInputModeController"),@"sharedInputModeController");
}
static id kpw_two_current(void) {
    id c=kpw_two_controller();
    return kpw_two_get(c,@"currentInputMode") ?: kpw_two_get(c,@"_currentInputMode");
}
static BOOL kpw_two_isTarget(NSString *bid) {
    @try { return kpw_two_matches(kpw_two_current(),bid); }
    @catch (NSException *e) { (void)e;kpw_two_log(@"mode",@"currentUnavailable=1");return NO; }
}
// A temporarily missing or unreadable mode list is not a reason to skip focus.
static id kpw_two_target(NSString *bid,NSString *stage) {
    BOOL listed=NO,hasID=NO,prefixOnly=NO;
    id best=nil;
    @try {
        id c=kpw_two_controller();
        for (NSString *key in @[@"activeInputModes",@"enabledInputModes",@"public"]) {
            NSArray *list=[key isEqual:@"public"] ? UITextInputMode.activeInputModes : kpw_two_get(c,key);
            if (![list isKindOfClass:NSArray.class]) continue;
            for (id m in list) {
                listed=YES;
                NSString *value=kpw_two_get(m,@"identifier");
                if (![value isKindOfClass:NSString.class] || !value.length) continue;
                hasID=YES;
                if ([value isEqual:bid]) {best=m;break;}
                if (kpw_two_matches(m,bid)) {if (!best) best=m;}
                else if ([value hasPrefix:bid]) prefixOnly=YES;
            }
            if (best) break;
        }
        kpw_two_log(@"mode",@"stage=%@ controller=%d listed=%d hasID=%d prefixOnly=%d modeFound=%d",stage,c!=nil,listed,hasID,prefixOnly,best!=nil);
    } @catch (NSException *e) { (void)e;kpw_two_log(@"mode",@"stage=%@ lookupUnavailable=1",stage);return nil; }
    return best;
}
static BOOL kpw_two_select(id target) {
    if (!target) return NO;
    BOOL sent=NO;
    @try {
        id c=kpw_two_controller();
        for (NSString *name in @[@"setCurrentInputMode:",@"_setCurrentInputMode:"]) {
            SEL sel=NSSelectorFromString(name);
            if (!kpw_two_supports(c,sel,'v',"@")) continue;
            sent=YES;((void(*)(id,SEL,id))objc_msgSend)(c,sel,target);break;
        }
        id impl=kpw_two_get(NSClassFromString(@"UIKeyboardImpl"),@"sharedInstance");
        SEL sel=NSSelectorFromString(@"setKeyboardInputMode:userInitiated:");
        if (kpw_two_supports(impl,sel,'v',"@B")) {
            sent=YES;((void(*)(id,SEL,id,bool))objc_msgSend)(impl,sel,target,true);
        }
    } @catch (NSException *e) { (void)e;kpw_two_log(@"mode",@"selectionUnavailable=1"); }
    return sent;
}

@interface KeyboardPrewarmSession : NSObject
@property(nonatomic,strong) UIWindow *window;
@property(nonatomic,weak) UIWindow *prior;
@property(nonatomic,strong) UITextField *field;
@property(nonatomic,strong) id observer;
@property(nonatomic,copy) NSString *bid, *path;
@property(nonatomic,copy) NSString *(^blocked)(void);
@property(nonatomic,copy) void (^finish)(NSString *,int,pid_t);
@property(nonatomic) BOOL shown,matched,owned,requesting,found,repairSent;
@property(nonatomic) int tries, scenes;
@property(nonatomic) double began;
@end
@implementation KeyboardPrewarmSession
@end
static KeyboardPrewarmSession *session;
static void kpw_two_clear(KeyboardPrewarmSession *s) {
    if (s.observer) [NSNotificationCenter.defaultCenter removeObserver:s.observer];
    s.observer=nil;
    BOOL owned=s.window.isKeyWindow;
    if (s.field.isFirstResponder) [s.field resignFirstResponder];
    s.window.hidden=YES;
    if (owned && s.prior && !s.prior.hidden && s.window.windowScene==s.prior.windowScene && kpw_two_desktop()) {
        BOOL taken=NO;
        for (UIWindow *w in s.window.windowScene.windows) if (w!=s.window && w.isKeyWindow) taken=YES;
        if (!taken) [s.prior makeKeyWindow];
    }
    s.field=nil;s.window=nil;s.prior=nil;
}
static void kpw_two_end(KeyboardPrewarmSession *s,NSString *note,pid_t pid) {
    if (!s || s!=session) return;
    session=nil;kpw_two_clear(s);
    kpw_two_snapshot(s.bid,s.matched,s.shown,s.owned,pid,s.tries,note);
    s.finish([NSString stringWithFormat:@"%@（%.1f 秒）",note,NSProcessInfo.processInfo.systemUptime-s.began],s.tries,pid);
}
void kpw_two_cancelVisible(NSString *reason) { kpw_two_end(session,reason,0); }
BOOL kpw_two_expectsKeyboard(void) {
    return session && session.window.isKeyWindow && (session.requesting || session.field.isFirstResponder);
}
static BOOL kpw_two_continue(KeyboardPrewarmSession *s,UIWindow *window) {
    if (s!=session) return NO;
    NSString *blocker=s.blocked();
    if (!blocker && window && (window!=s.window || !window.isKeyWindow)) blocker=@"窗口焦点已让出";
    if (blocker) { kpw_two_end(s,blocker,0);return NO; }
    return s==session;
}
static void kpw_two_focus(KeyboardPrewarmSession *s,UIWindow *window,BOOL retry) {
    if (!kpw_two_continue(s,window)) return;
    UITextField *field=s.field;
    if (retry && field.isFirstResponder) [field resignFirstResponder];
    if (!kpw_two_continue(s,window)) return;
    s.requesting=YES;
    BOOL accepted=[field becomeFirstResponder];
    s.requesting=NO;
    kpw_two_log(@"window",@"retry=%d becomeFirstResponder=%d isFirstResponder=%d",retry,accepted,field.isFirstResponder);
}
// Re-query after UIKit actually opens a keyboard. A stale notification cannot
// address another attempt. At most one compensating switch per owned field.
static void kpw_two_repair(KeyboardPrewarmSession *s,UITextField *field,NSString *stage) {
    if (s!=session || field!=s.field || !s.shown || s.repairSent) return;
    if (!kpw_two_continue(s,s.window)) return;
    BOOL owned=field.isFirstResponder && s.window.isKeyWindow;
    BOOL matched=kpw_two_isTarget(s.bid);
    if (!kpw_two_reselect(s.shown,owned,matched,s.repairSent)) return;
    id target=kpw_two_target(s.bid,stage);
    if (!target || !kpw_two_continue(s,s.window) || !field.isFirstResponder) return;
    s.found=YES;s.repairSent=YES;
    BOOL sent=kpw_two_select(target);
    kpw_two_log(@"mode",@"stage=%@ repair=1 sent=%d targetSelected=%d",stage,sent,kpw_two_isTarget(s.bid));
}
static void kpw_two_later(KeyboardPrewarmSession *s,double t,dispatch_block_t task) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(t*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        if (s!=session) return;
        @try { task(); } @catch (NSException *e) { (void)e;kpw_two_end(s,@"系统接口不可用",0); }
    });
}

static void kpw_two_attempt(KeyboardPrewarmSession *s) {
    if (!kpw_two_continue(s,nil)) return;
    UIWindowScene *scene=kpw_two_scene();
    id target=scene ? kpw_two_target(s.bid,@"before") : nil;
    int plan=kpw_two_windowPlan(scene!=nil,target!=nil);
    if (plan==0) {
        kpw_two_log(@"begin",@"scene=0 retry=%d",s.scenes);
        if (++s.scenes<=10) kpw_two_later(s,1,^{kpw_two_attempt(s);});
        else kpw_two_end(s,@"未取得桌面窗口",0);
        return;
    }
    if (!kpw_two_continue(s,nil)) return;
    s.shown=s.owned=s.matched=s.repairSent=NO;
    s.found=target!=nil;
    for (UIWindow *w in scene.windows) if (w.isKeyWindow) { s.prior=w;break; }
    if (plan==2) {
        BOOL sent=kpw_two_select(target);
        if (kpw_two_continue(s,nil) && !kpw_two_isTarget(s.bid)) sent=kpw_two_select(target) || sent;
        kpw_two_log(@"mode",@"stage=before sent=%d targetSelected=%d",sent,kpw_two_isTarget(s.bid));
    }
    if (!kpw_two_continue(s,nil)) return;
    s.tries++;
    kpw_two_log(@"begin",@"scene=1 modeFound=%d attempt=%d selected=%@",s.found,s.tries,kpw_two_cleanID(s.bid));
    UIWindow *window=[[UIWindow alloc] initWithWindowScene:scene];
    window.frame=scene.coordinateSpace.bounds;
    window.backgroundColor=UIColor.clearColor;
    // Keep the window eligible for focus. Turn off touches on its clear host below.
    window.windowLevel=UIWindowLevelAlert-1;
    UIViewController *host=[UIViewController new];
    host.view.backgroundColor=UIColor.clearColor;
    UITextField *field=[[UITextField alloc] initWithFrame:CGRectMake(0,0,1,1)];
    field.autocorrectionType=UITextAutocorrectionTypeNo;
    field.autocapitalizationType=UITextAutocapitalizationTypeNone;
    field.textColor=UIColor.clearColor;field.tintColor=UIColor.clearColor;
    [host.view addSubview:field];window.rootViewController=host;
    s.field=field;s.window=window;
    __weak KeyboardPrewarmSession *weak=s;
    s.observer=[NSNotificationCenter.defaultCenter addObserverForName:UIKeyboardDidShowNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
        KeyboardPrewarmSession *current=weak;
        if (!current || current!=session || field!=current.field || current.shown) return;
        if (!field.isFirstResponder || !current.window.isKeyWindow) return;
        current.shown=YES;kpw_two_log(@"keyboard",@"didShow=1");
        // Leave UIKit's notification stack before changing modes.
        kpw_two_later(current,0,^{kpw_two_repair(current,field,@"shown");});
    }];
    [window makeKeyAndVisible];
    host.view.userInteractionEnabled=NO;
    kpw_two_later(s,0.2,^{kpw_two_focus(s,window,NO);});
    kpw_two_later(s,1.2,^{
        if (s.shown) kpw_two_repair(s,field,@"settled");
        else kpw_two_focus(s,window,YES);
    });
    kpw_two_later(s,2.5,^{
        if (!kpw_two_continue(s,window)) return;
        kpw_two_repair(s,field,@"closing");
        if (!kpw_two_continue(s,window)) return;
        BOOL own=field.isFirstResponder && window.isKeyWindow;
        BOOL matches=kpw_two_isTarget(s.bid);
        BOOL shown=s.shown;s.owned=own;s.matched=matches;
        kpw_two_clear(s);
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
            pid_t pid=kpw_two_pid(s.path);
            kpw_two_later(s,0,^{
                kpw_two_log(@"evidence",@"keyboardShown=%d modeSwitched=%d extensionRunning=%d pid=%d modeFound=%d repair=%d",shown,matches,pid>0,pid,s.found,s.repairSent);
                if (kpw_two_ready(own,shown,matches,pid)) { kpw_two_end(s,@"已弹出并检测到目标进程",pid);return; }
                if (shown && !own) { kpw_two_end(s,@"键盘焦点已让出",pid);return; }
                if (pid==0 && s.tries<3 && !s.blocked()) {
                    kpw_two_log(@"attempt",@"retryAfter=1s");
                    kpw_two_later(s,1,^{kpw_two_attempt(s);});return;
                }
                NSString *reason=!shown ? @"未确认键盘弹出" :
                    !matches && !s.found ? @"已弹出，仍未识别到目标键盘" :
                    !matches ? @"已弹出，未确认切到目标键盘" :
                    !s.path.length ? @"已切到目标，未找到扩展文件" :
                    pid<0 ? @"已切到目标，无法核对进程" : @"已切到目标，未检测到进程";
                kpw_two_end(s,reason,pid);
            });
        });
    });
}
void kpw_two_launch(NSString *bid,NSString *path,NSString *(^blocked)(void),void (^finish)(NSString *,int,pid_t)) {
    if (session) return;
    KeyboardPrewarmSession *s=[KeyboardPrewarmSession new];
    session=s;s.began=NSProcessInfo.processInfo.systemUptime;
    s.bid=bid;s.path=path;s.blocked=blocked;s.finish=finish;
    kpw_two_later(s,0,^{kpw_two_attempt(s);});
}
