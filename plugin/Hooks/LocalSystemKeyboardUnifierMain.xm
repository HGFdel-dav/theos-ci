#import <Foundation/Foundation.h>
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
    static BOOL started;
    if (!NSThread.isMainThread || started || !local_systemkeyboardunifier_notesHost()) return;
    if (![[LocalSystemKeyboardUnifierConfig local_systemkeyboardunifier_shared] local_systemkeyboardunifier_isEnabled]) return;
    if (!NSClassFromString(@"UIKeyboardLayoutStar") || !NSClassFromString(@"UIKeyboardImpl")) return;
    started = YES;
    local_systemkeyboardunifier_installKeyboardHooks();
    local_systemkeyboardunifier_installAppearance();
}
%ctor {
    @autoreleasepool {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!local_systemkeyboardunifier_notesHost()) return;
            static dispatch_once_t once;
            dispatch_once(&once, ^{
                NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
                for (NSString *event in @[LocalSystemKeyboardUnifierPreferencesChanged,
                       UIApplicationDidBecomeActiveNotification, UIKeyboardWillShowNotification]) {
                    [center addObserverForName:event object:nil queue:NSOperationQueue.mainQueue
                                    usingBlock:^(NSNotification *note) {
                        local_systemkeyboardunifier_activateIfNeeded();
                    }];
                }
                local_systemkeyboardunifier_activateIfNeeded();
            });
        });
    }
}
