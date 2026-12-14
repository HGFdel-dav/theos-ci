#import "LocalSystemKeyboardUnifierDiagnostics.h"
#import "LocalSystemKeyboardUnifierActivation.h"
#import <Foundation/Foundation.h>
#import <os/log.h>
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import "LocalSystemKeyboardUnifierRuntime.h"
#import "LocalSystemKeyboardUnifierAppearance.h"
#import "LocalSystemKeyboardUnifierConfig.h"
#import "LocalSystemKeyboardUnifierConstants.h"

// A test build can ship executable code without certifying device behavior.
#if LOCAL_SYSTEMKEYBOARDUNIFIER_RUNTIME_ENABLED != 1
#error The Notes candidate must include the runtime implementation
#endif
static BOOL local_systemkeyboardunifier_notesHost(void) {
    NSBundle *bundle = NSBundle.mainBundle;
    NSOperatingSystemVersion os = NSProcessInfo.processInfo.operatingSystemVersion;
    return [bundle.bundleIdentifier isEqualToString:@"com.apple.mobilenotes"] &&
           [bundle.bundlePath.pathExtension isEqualToString:@"app"] &&
           os.majorVersion == 15 && os.minorVersion == 5;
}
static void local_systemkeyboardunifier_activateIfNeeded(void) {
    static LKUProbeBudget styles,labels,backdrops;
    if (!NSThread.isMainThread || !local_systemkeyboardunifier_notesHost()) return;
    BOOL enabled=[[LocalSystemKeyboardUnifierConfig local_systemkeyboardunifier_shared] local_systemkeyboardunifier_isEnabled];
    if(enabled)local_systemkeyboardunifier_installKeyboardHooks();
    if (LKUProbeBegin(&styles,enabled)) {
        BOOL appearance=local_systemkeyboardunifier_installAppearance();
        if (LKUProbeFinish(&styles,!appearance)) LKUReport(LKURetryLimit);
    }
    if (LKUProbeBegin(&labels,enabled)) {
        BOOL candidates=local_systemkeyboardunifier_installViewAppearance(YES);
        if (LKUProbeFinish(&labels,!candidates)) LKUReport(LKURetryLimit);
    }
    if (LKUProbeBegin(&backdrops,enabled)) {
        BOOL backgrounds=local_systemkeyboardunifier_installViewAppearance(NO);
        if (LKUProbeFinish(&backdrops,!backgrounds)) LKUReport(LKURetryLimit);
    }
}
// Diagnostic build only. No keyboard input, file I/O or preference dependency.
static NSString *LKUStartupText(void){
    NSString *status=@"正在读取";
    switch(LKUHealth()){
        case LKUEnabled:status=@"总开关已开";break;
        case LKUDisabled:status=@"总开关已关";break;
        case LKUFileAbsent:status=@"未找到配置";break;
        case LKUPathError:status=@"路径不可用";break;
        case LKUReadError:status=@"读取失败";break;
        case LKUSchemaError:status=@"配置无效";break;
    }
    return [NSString stringWithFormat:@"键盘 0.1.9 已启动 · %@%@",status,LKUStorage()<0?@" · 记录写入失败":@""];
}
static void LKUStartupHint(unsigned attempt){
    static BOOL displayed;
    if(displayed || !NSThread.isMainThread || !local_systemkeyboardunifier_notesHost())return;
    UIApplication *app=UIApplication.sharedApplication;
    if(app.applicationState!=UIApplicationStateActive)return;
    for(UIScene *scene in app.connectedScenes){
        if(scene.activationState!=UISceneActivationStateForegroundActive||![scene isKindOfClass:UIWindowScene.class])continue;
        for(UIWindow *w in ((UIWindowScene *)scene).windows){
            if(!w.isKeyWindow || w.hidden || w.windowLevel!=UIWindowLevelNormal || w.bounds.size.width<200)continue;
            displayed=YES;
            UILabel *hint=[[UILabel alloc] initWithFrame:CGRectMake(12,w.safeAreaInsets.top+6,w.bounds.size.width-24,34)];
            hint.autoresizingMask=UIViewAutoresizingFlexibleWidth;
            hint.userInteractionEnabled=NO;
            hint.textAlignment=NSTextAlignmentCenter;
            hint.backgroundColor=[UIColor colorWithWhite:0.12 alpha:0.94];hint.textColor=UIColor.whiteColor;
            hint.font=[UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
            hint.adjustsFontSizeToFitWidth=YES;hint.minimumScaleFactor=0.7;
            hint.layer.cornerRadius=10;hint.clipsToBounds=YES;
            hint.text=LKUStartupText();[w addSubview:hint];
            for(unsigned ms=500;ms<=4500;ms+=500){
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)ms*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
                    if(ms==4500 || app.applicationState!=UIApplicationStateActive)[hint removeFromSuperview];
                    else if(hint.superview)hint.text=LKUStartupText();
                });
            }
            return;
        }
    }
    if(attempt<6)dispatch_after(dispatch_time(DISPATCH_TIME_NOW,250*NSEC_PER_MSEC),dispatch_get_main_queue(),^{LKUStartupHint(attempt+1);});
}
%ctor {
    @autoreleasepool {
        os_log(OS_LOG_DEFAULT,"LKU 0.1.9: entry");
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!local_systemkeyboardunifier_notesHost()) {
                os_log_error(OS_LOG_DEFAULT,"LKU 0.1.9: host rejected");
                return;
            }
            LKUStartupHint(0); LKUReport(LKULoad);
            static dispatch_once_t once;
            dispatch_once(&once, ^{
                NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
                for (NSString *event in @[LocalSystemKeyboardUnifierPreferencesChanged,
                       UIApplicationDidBecomeActiveNotification, UIKeyboardWillShowNotification, UIKeyboardDidShowNotification]) {
                    [center addObserverForName:event object:nil queue:NSOperationQueue.mainQueue
                                    usingBlock:^(NSNotification *note) {
                        if ([note.name isEqual:UIApplicationDidBecomeActiveNotification]) {
                            LKUStartupHint(0); LKUReport(LKUForeground);
                            [[LocalSystemKeyboardUnifierConfig local_systemkeyboardunifier_shared] local_systemkeyboardunifier_refreshAsync];
                        } else if ([note.name isEqual:UIKeyboardDidShowNotification]) {
                            LKUReport(LKUKeyboardShown);
                        }
                        local_systemkeyboardunifier_activateIfNeeded();
                    }];
                }
                local_systemkeyboardunifier_activateIfNeeded();
            });
        });
    }
}
