#import <objc/message.h>
#import "KeyboardPrewarmRuntime.h"

static BOOL kpw_two_bool(id o,NSString *key,BOOL fallback) {
    SEL s=NSSelectorFromString(key);
    if (kpw_two_supports(o,s,'B',"")) return ((bool (*)(id,SEL))objc_msgSend)(o,s);
    if (kpw_two_supports(o,s,'c',"")) return ((signed char (*)(id,SEL))objc_msgSend)(o,s)!=0;
    return fallback;
}
BOOL kpw_two_desktop(void) {
    @try {
        id lock=kpw_two_get(NSClassFromString(@"SBLockScreenManager"),@"sharedInstance");
        if (kpw_two_bool(lock,@"isUILocked",YES)) return NO;
        UIApplication *app=UIApplication.sharedApplication;
        if (!app.protectedDataAvailable) return NO;
        SEL front=NSSelectorFromString(@"_accessibilityFrontMostApplication");
        BOOL canRead=kpw_two_supports(app,front,'@',"");
        if (canRead && kpw_two_get(app,NSStringFromSelector(front))) return NO;
        return kpw_two_bool(app,@"isShowingHomescreen",canRead);
    } @catch (NSException *ex) { (void)ex;return NO; }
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
    if (![value isKindOfClass:NSString.class] || ![value hasPrefix:bid] || !bid.length) return NO;
    if (value.length==bid.length) return YES;
    unichar next=[value characterAtIndex:bid.length];
    return next=='-' || next==':' || next=='@' || next=='/' || next=='_' || next=='~';
}
static id kpw_two_controller(void) {
    return kpw_two_get(NSClassFromString(@"UIKeyboardInputModeController"),@"sharedInputModeController");
}
static id kpw_two_current(void) {
    id c=kpw_two_controller();
    return kpw_two_get(c,@"currentInputMode") ?: kpw_two_get(c,@"_currentInputMode");
}
static id kpw_two_target(NSString *bid) {
    id c=kpw_two_controller();
    for (NSString *key in @[@"activeInputModes",@"enabledInputModes"]) {
        NSArray *list=kpw_two_get(c,key);
        if (![list isKindOfClass:NSArray.class]) continue;
        id best=nil;
        for (id m in list) if (kpw_two_matches(m,bid)) {
            if ([kpw_two_get(m,@"identifier") isEqual:bid]) return m;
            if (!best) best=m;
        }
        if (best) return best;
    }
    for (UITextInputMode *m in UITextInputMode.activeInputModes) if (kpw_two_matches(m,bid)) return m;
    return nil;
}
static void kpw_two_select(id target) {
    id c=kpw_two_controller();
    for (NSString *name in @[@"setCurrentInputMode:",@"_setCurrentInputMode:"]) {
        SEL sel=NSSelectorFromString(name);
        if (!kpw_two_supports(c,sel,'v',"@")) continue;
        ((void(*)(id,SEL,id))objc_msgSend)(c,sel,target);break;
    }
    id impl=kpw_two_get(NSClassFromString(@"UIKeyboardImpl"),@"sharedInstance");
    SEL sel=NSSelectorFromString(@"setKeyboardInputMode:userInitiated:");
    if (kpw_two_supports(impl,sel,'v',"@B")) ((void(*)(id,SEL,id,bool))objc_msgSend)(impl,sel,target,true);
}

@interface KeyboardPrewarmSession : NSObject
@property(nonatomic,strong) UIWindow *window;
@property(nonatomic,weak) UIWindow *prior;
@property(nonatomic,strong) UITextField *field;
@property(nonatomic,strong) id observer;
@property(nonatomic,copy) NSString *bid, *path;
@property(nonatomic,copy) BOOL (^safe)(void);
@property(nonatomic,copy) void (^finish)(NSString *,int,pid_t);
@property(nonatomic) BOOL shown,matched,owned;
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
void kpw_two_cancelVisible(void) { kpw_two_end(session,@"已让位",0); }
static void kpw_two_later(KeyboardPrewarmSession *s,double t,dispatch_block_t task) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(t*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        if (s!=session) return;
        @try { task(); } @catch (NSException *e) { (void)e;kpw_two_end(s,@"系统接口不可用",0); }
    });
}

static void kpw_two_attempt(KeyboardPrewarmSession *s) {
    if (!s.safe()) { kpw_two_end(s,@"当前不适合弹出",0);return; }
    UIWindowScene *scene=kpw_two_scene();
    id target=kpw_two_target(s.bid);
    if (!scene || !target) {
        kpw_two_log(@"begin",@"scene=%d modeFound=%d retry=%d",scene!=nil,target!=nil,s.scenes);
        if (++s.scenes<=10) kpw_two_later(s,1,^{kpw_two_attempt(s);});
        else kpw_two_end(s,scene ? @"请在系统设置启用目标键盘" : @"未取得桌面窗口",0);
        return;
    }
    // A local field in another app/window takes priority even in the startup interval.
    if (!s.safe()) { kpw_two_end(s,@"已让位",0);return; }
    s.tries++;s.shown=s.owned=s.matched=NO;
    kpw_two_log(@"begin",@"attempt=%d selected=%@",s.tries,kpw_two_cleanID(s.bid));
    for (UIWindow *w in scene.windows) if (w.isKeyWindow) { s.prior=w;break; }
    kpw_two_select(target);
    if (!kpw_two_matches(kpw_two_current(),s.bid)) kpw_two_select(target);
    kpw_two_log(@"mode",@"targetSelected=%d",kpw_two_matches(kpw_two_current(),s.bid));
    UIWindow *window=[[UIWindow alloc] initWithWindowScene:scene];
    window.frame=scene.coordinateSpace.bounds;
    window.backgroundColor=UIColor.clearColor;
    window.userInteractionEnabled=NO;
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
        if (current==session && current.field.isFirstResponder && current.window.isKeyWindow) {current.shown=YES;kpw_two_log(@"keyboard",@"didShow=1");}
    }];
    [window makeKeyAndVisible];
    kpw_two_later(s,0.2,^{
        if (!s.safe() || !window.isKeyWindow) { kpw_two_cancelVisible();return; }
        BOOL accepted=[field becomeFirstResponder];
        kpw_two_log(@"window",@"becomeFirstResponder=%d isFirstResponder=%d",accepted,field.isFirstResponder);
    });
    kpw_two_later(s,1.2,^{
        if (!s.safe() || !window.isKeyWindow) { kpw_two_cancelVisible();return; }
        if (s.shown) return;
        kpw_two_log(@"window",@"retry=1 at=1.2s");
        if (field.isFirstResponder) [field resignFirstResponder];
        if (window.isKeyWindow && s.safe()) [field becomeFirstResponder];
    });
    kpw_two_later(s,2.5,^{
        BOOL own=field.isFirstResponder && window.isKeyWindow && s.safe();
        BOOL matches=kpw_two_matches(kpw_two_current(),s.bid);
        BOOL shown=s.shown;s.owned=own;s.matched=matches;
        kpw_two_clear(s);
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
            pid_t pid=kpw_two_pid(s.path);
            kpw_two_later(s,0,^{
                kpw_two_log(@"evidence",@"keyboardShown=%d modeSwitched=%d extensionRunning=%d pid=%d",shown,matches,pid>0,pid);
                if (kpw_two_ready(own,shown,matches,pid)) { kpw_two_end(s,@"已弹出并检测到目标进程",pid);return; }
                if (pid==0 && s.tries<3 && s.safe()) {
                    kpw_two_log(@"attempt",@"retryAfter=1s");
                    kpw_two_later(s,1,^{kpw_two_attempt(s);});return;
                }
                NSString *reason=!shown ? @"未确认弹出" : !matches ? @"未切到目标键盘" : !own ? @"焦点已让出" : @"未确认进程";
                kpw_two_end(s,reason,pid);
            });
        });
    });
}
void kpw_two_launch(NSString *bid,NSString *path,BOOL (^safe)(void),void (^finish)(NSString *,int,pid_t)) {
    if (session) return;
    KeyboardPrewarmSession *s=[KeyboardPrewarmSession new];
    session=s;s.began=NSProcessInfo.processInfo.systemUptime;
    s.bid=bid;s.path=path;s.safe=safe;s.finish=finish;
    kpw_two_later(s,0,^{kpw_two_attempt(s);});
}
