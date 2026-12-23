#import "CLXDiagCommon.h"
#import <objc/runtime.h>
@interface NSObject (CLXDiagCopylogXManagerReadOnly)
- (id)preferences;
@end
%group CLXDiagManager
%hook CopylogXManager
- (void)showPanel {
    CLXDiagEvent("manager_showPanel_before");
    %orig;
    CLXDiagEvent("manager_showPanel_after");
}
- (void)togglePanel {
    CLXDiagEvent("manager_togglePanel_before");
    %orig;
    CLXDiagEvent("manager_togglePanel_after");
}
- (void)reloadPreferences {
    CLXDiagEvent("manager_reloadPreferences_before");
    %orig;
    CLXDiagManagerState([(id)self respondsToSelector:@selector(preferences)] ? [(id)self preferences] : nil);
    CLXDiagEvent("manager_reloadPreferences_after");
}
- (void)reloadActivationMethods {
    CLXDiagEvent("manager_reloadActivation_before");
    %orig;
    CLXDiagEvent("manager_reloadActivation_after");
}
%end
%hook CopylogXClipboardStore
- (void)reloadPreferences {
    CLXDiagEvent("clipboard_store_reload_before");
    %orig;
    CLXDiagEvent("clipboard_store_reload_after");
}
%end
%end
static BOOL CLXDiagSpringboardInstalled=NO;
static NSUInteger CLXDiagSpringboardAttempts=0;
static void CLXDiagTrySpringboardHooks(void) {
    if (CLXDiagSpringboardInstalled) return;
    Class manager=NSClassFromString(@"CopylogXManager");
    Class store=NSClassFromString(@"CopylogXClipboardStore");
    if (manager && store && class_getInstanceMethod(manager,@selector(reloadPreferences)) &&
        class_getInstanceMethod(manager,@selector(showPanel)) && class_getInstanceMethod(manager,@selector(togglePanel)) &&
        class_getInstanceMethod(manager,@selector(reloadActivationMethods)) &&
        class_getInstanceMethod(store,@selector(reloadPreferences))) {
        CLXDiagSpringboardInstalled=YES;
        CLXDiagLoaded();
        %init(CLXDiagManager);
        return;
    }
    if (++CLXDiagSpringboardAttempts<60)
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,250*NSEC_PER_MSEC),dispatch_get_main_queue(),^{ CLXDiagTrySpringboardHooks(); });
    else CLXDiagEvent("manager_classes_missing_after_timeout");
}
%ctor { @autoreleasepool { dispatch_async(dispatch_get_main_queue(),^{ CLXDiagTrySpringboardHooks(); }); } }
