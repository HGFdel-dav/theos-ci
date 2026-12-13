#import <Foundation/Foundation.h>
#import "LocalSystemKeyboardUnifierRuntime.h"
#import "LocalSystemKeyboardUnifierAppearance.h"
// Deliberately no TUIKBGraphSerialization or GesturesEnabled overrides.
%ctor {
    @autoreleasepool {
        if (![[NSProcessInfo processInfo].processName isEqualToString:@"kbd"]) {
            local_systemkeyboardunifier_installKeyboardHooks();
            local_systemkeyboardunifier_installAppearance();
        }
    }
}
