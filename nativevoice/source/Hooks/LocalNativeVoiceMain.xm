#import <UIKit/UIKit.h>
#import "NVController.h"
#import "NVInputScope.h"

#if LocalNativeVoice_STRIP_LOGS
#define NSLog(...) ((void)0)
#define syslog(...) ((void)0)
#endif

%group NVNotesOnly
%hook UIApplication
- (void)sendEvent:(UIEvent *)event {
    [[NVController shared] handleEvent:event];
    %orig;
}
%end

// Public UIKit signatures from the fixed 15.5 SDK. Always forward unchanged;
// these hooks only mark a captured target stale, never inspect text arguments.
%hook UITextView
- (void)setText:(NSString *)text { [NVInputScope invalidateTarget:self]; %orig; }
- (void)setAttributedText:(NSAttributedString *)text { [NVInputScope invalidateTarget:self]; %orig; }
- (void)setSelectedTextRange:(UITextRange *)range { [NVInputScope invalidateTarget:self]; %orig; }
- (void)setSelectedRange:(NSRange)range { [NVInputScope invalidateTarget:self]; %orig; }
- (void)insertText:(NSString *)text { [NVInputScope invalidateTarget:self]; %orig; }
- (void)deleteBackward { [NVInputScope invalidateTarget:self]; %orig; }
- (void)replaceRange:(UITextRange *)range withText:(NSString *)text { [NVInputScope invalidateTarget:self]; %orig; }
- (void)setMarkedText:(NSString *)text selectedRange:(NSRange)range { [NVInputScope invalidateTarget:self]; %orig; }
- (void)unmarkText { [NVInputScope invalidateTarget:self]; %orig; }
%end
%hook UITextField
- (void)setText:(NSString *)text { [NVInputScope invalidateTarget:self]; %orig; }
- (void)setAttributedText:(NSAttributedString *)text { [NVInputScope invalidateTarget:self]; %orig; }
- (void)setSelectedTextRange:(UITextRange *)range { [NVInputScope invalidateTarget:self]; %orig; }
- (void)insertText:(NSString *)text { [NVInputScope invalidateTarget:self]; %orig; }
- (void)deleteBackward { [NVInputScope invalidateTarget:self]; %orig; }
- (void)replaceRange:(UITextRange *)range withText:(NSString *)text { [NVInputScope invalidateTarget:self]; %orig; }
- (void)setMarkedText:(NSString *)text selectedRange:(NSRange)range { [NVInputScope invalidateTarget:self]; %orig; }
- (void)unmarkText { [NVInputScope invalidateTarget:self]; %orig; }
%end
%end

%ctor {
    @autoreleasepool {
        if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.mobilenotes"]) return;
        %init(NVNotesOnly);
        dispatch_async(dispatch_get_main_queue(), ^{ [NVController shared]; });
    }
}
