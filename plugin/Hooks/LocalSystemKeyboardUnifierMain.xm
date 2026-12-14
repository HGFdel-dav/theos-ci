#import "LocalSystemKeyboardUnifierDiagnostics.h"
#import "LocalSystemKeyboardUnifierActivation.h"
#import <Foundation/Foundation.h>
#import <os/log.h>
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
%ctor {
    @autoreleasepool {
        os_log(OS_LOG_DEFAULT,"LKU 0.1.8: entry");
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!local_systemkeyboardunifier_notesHost()) {
                os_log_error(OS_LOG_DEFAULT,"LKU 0.1.8: host rejected");
                return;
            }
            LKUReport(LKULoad);
            static dispatch_once_t once;
            dispatch_once(&once, ^{
                NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
                for (NSString *event in @[LocalSystemKeyboardUnifierPreferencesChanged,
                       UIApplicationDidBecomeActiveNotification, UIKeyboardWillShowNotification, UIKeyboardDidShowNotification]) {
                    [center addObserverForName:event object:nil queue:NSOperationQueue.mainQueue
                                    usingBlock:^(NSNotification *note) {
                        if ([note.name isEqual:UIApplicationDidBecomeActiveNotification]) {
                            LKUReport(LKUForeground);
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
