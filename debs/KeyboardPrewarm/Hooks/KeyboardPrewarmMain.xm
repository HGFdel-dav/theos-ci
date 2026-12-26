#import "KeyboardPrewarmPrivate.h"
%ctor {
    @autoreleasepool {
        dispatch_async(dispatch_get_main_queue(), ^{
            if ([NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"] &&
                [NSProcessInfo.processInfo.processName isEqualToString:@"SpringBoard"]) kpw_two_start();
        });
    }
}
