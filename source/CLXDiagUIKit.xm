#import "CLXDiagCommon.h"
#import <objc/runtime.h>
%group CLXDiagKeyboard
%hook CopylogXKeyboardSwipeGestureHandler
- (id)initWithView:(id)view keyboardExtension:(BOOL)extension {
    CLXDiagEvent("keyboard_swipe_handler_init_before");
    id result=%orig;
    CLXDiagEvent(result ? "keyboard_swipe_handler_init_after_ok" : "keyboard_swipe_handler_init_after_nil");
    return result;
}
- (BOOL)gestureRecognizer:(id)gestureRecognizer shouldReceiveTouch:(id)touch {
    BOOL allowed=%orig;
    CLXDiagEvent(allowed ? "keyboard_swipe_touch_allowed" : "keyboard_swipe_touch_rejected");
    return allowed;
}
- (void)handleKeyboardSwipeGesture:(id)gesture {
    CLXDiagEvent("keyboard_swipe_recognized_before");
    %orig;
    CLXDiagEvent("keyboard_swipe_recognized_after");
}
%end
%hook CopylogXSystemKeyboardSwipeGestureHandler
- (id)initWithView:(id)view {
    CLXDiagEvent("system_keyboard_swipe_handler_init_before");
    id result=%orig;
    CLXDiagEvent(result ? "system_keyboard_swipe_handler_init_after_ok" : "system_keyboard_swipe_handler_init_after_nil");
    return result;
}
- (BOOL)gestureRecognizer:(id)gestureRecognizer shouldReceiveTouch:(id)touch {
    BOOL allowed=%orig;
    CLXDiagEvent(allowed ? "system_keyboard_touch_allowed" : "system_keyboard_touch_rejected");
    return allowed;
}
- (BOOL)gestureRecognizer:(id)gestureRecognizer shouldRecognizeSimultaneouslyWithGestureRecognizer:(id)other {
    BOOL allowed=%orig;
    CLXDiagEvent(allowed ? "system_keyboard_simultaneous_allowed" : "system_keyboard_simultaneous_rejected");
    return allowed;
}
- (void)handleSystemKeyboardSwipeGesture:(id)gesture {
    CLXDiagEvent("system_keyboard_swipe_recognized_before");
    %orig;
    CLXDiagEvent("system_keyboard_swipe_recognized_after");
}
%end
%end
static BOOL CLXDiagKeyboardInstalled=NO;
static NSUInteger CLXDiagKeyboardAttempts=0;
static void CLXDiagTryKeyboardHooks(void) {
    if (CLXDiagKeyboardInstalled) return;
    Class h=NSClassFromString(@"CopylogXKeyboardSwipeGestureHandler");
    Class s=NSClassFromString(@"CopylogXSystemKeyboardSwipeGestureHandler");
    if (h && s && class_getInstanceMethod(h,@selector(initWithView:keyboardExtension:)) &&
        class_getInstanceMethod(h,@selector(gestureRecognizer:shouldReceiveTouch:)) &&
        class_getInstanceMethod(h,@selector(handleKeyboardSwipeGesture:)) &&
        class_getInstanceMethod(s,@selector(initWithView:)) &&
        class_getInstanceMethod(s,@selector(gestureRecognizer:shouldReceiveTouch:)) &&
        class_getInstanceMethod(s,@selector(gestureRecognizer:shouldRecognizeSimultaneouslyWithGestureRecognizer:)) &&
        class_getInstanceMethod(s,@selector(handleSystemKeyboardSwipeGesture:))) {
        CLXDiagKeyboardInstalled=YES;
        CLXDiagLoaded();
        %init(CLXDiagKeyboard);
        return;
    }
    if (++CLXDiagKeyboardAttempts<60)
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,250*NSEC_PER_MSEC),dispatch_get_main_queue(),^{ CLXDiagTryKeyboardHooks(); });
    else CLXDiagEvent("keyboard_classes_missing_after_timeout");
}
%ctor { @autoreleasepool { dispatch_async(dispatch_get_main_queue(),^{ CLXDiagTryKeyboardHooks(); }); } }
