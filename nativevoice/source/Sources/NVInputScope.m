#import "NVInputScope.h"
#import <objc/runtime.h>

// Retained by the editor, but never retains the round or any document content.
@interface NVScopeLink : NSObject
@property(atomic, weak) NVInputScope *scope;
@end
@implementation NVScopeLink
@end
static char NVScopeAssociation;

@interface NVInputScope ()
@property(nonatomic, weak) UIResponder<UITextInput> *target;
@property(nonatomic, weak) UIWindow *window;
@property(nonatomic) NSInteger startOffset, endOffset, documentLength;
@property(atomic) BOOL invalidated;
@end

static UIView *NVFindResponder(UIView *view) {
    if (view.isFirstResponder) return view;
    for (UIView *child in view.subviews) {
        UIView *found = NVFindResponder(child);
        if (found) return found;
    }
    return nil;
}

@implementation NVInputScope
+ (void)invalidateTarget:(id)target {
    NVScopeLink *link = objc_getAssociatedObject(target, &NVScopeAssociation);
    link.scope.invalidated = YES;
}
+ (instancetype)capture {
    if (!NSThread.isMainThread || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return nil;
    UIWindow *window = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (scene.activationState != UISceneActivationStateForegroundActive || ![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *candidate in ((UIWindowScene *)scene).windows) if (candidate.isKeyWindow) window = candidate;
    }
    UIView *view = NVFindResponder(window);
    // First candidate deliberately excludes unknown custom/remote editors and WebKit.
    if (![view isKindOfClass:UITextView.class] && ![view isKindOfClass:UITextField.class]) return nil;
    id<UITextInput, UITextInputTraits> input = (id)view;
    if (input.isSecureTextEntry || !input.selectedTextRange || input.markedTextRange) return nil;
    NVInputScope *scope = [self new];
    scope.target = (id)view; scope.window = window;
    scope.startOffset = [input offsetFromPosition:input.beginningOfDocument toPosition:input.selectedTextRange.start];
    scope.endOffset = [input offsetFromPosition:input.beginningOfDocument toPosition:input.selectedTextRange.end];
    scope.documentLength = [input offsetFromPosition:input.beginningOfDocument toPosition:input.endOfDocument];
    if (scope.startOffset < 0 || scope.startOffset != scope.endOffset || scope.documentLength < scope.endOffset) return nil;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:scope selector:@selector(changed:) name:UITextViewTextDidChangeNotification object:view];
    if ([view isKindOfClass:UITextView.class]) {
        // A textStorage edit can change characters without a public setText: call.
        [center addObserver:scope selector:@selector(changed:) name:NSTextStorageDidProcessEditingNotification
                     object:((UITextView *)view).textStorage];
    }
    NVScopeLink *link = [NVScopeLink new]; link.scope = scope;
    objc_setAssociatedObject(view, &NVScopeAssociation, link, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [center addObserver:scope selector:@selector(changed:) name:UITextFieldTextDidChangeNotification object:view];
    [center addObserver:scope selector:@selector(changed:) name:UITextViewTextDidEndEditingNotification object:view];
    [center addObserver:scope selector:@selector(changed:) name:UITextFieldTextDidEndEditingNotification object:view];
    return scope;
}
- (void)changed:(NSNotification *)notification { self.invalidated = YES; }
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (BOOL)isCurrent {
    if (!NSThread.isMainThread || self.invalidated) return NO;
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) { self.invalidated = YES; return NO; }
    UIView *view = (id)self.target;
    id<UITextInput, UITextInputTraits> input = (id)view;
    if (!view || !view.isFirstResponder || view.window != self.window || !self.window.isKeyWindow || input.isSecureTextEntry || input.markedTextRange) {
        self.invalidated = YES; return NO;
    }
    UITextRange *range = input.selectedTextRange;
    BOOL current = range && [input offsetFromPosition:input.beginningOfDocument toPosition:range.start] == self.startOffset &&
        [input offsetFromPosition:input.beginningOfDocument toPosition:range.end] == self.endOffset &&
        [input offsetFromPosition:input.beginningOfDocument toPosition:input.endOfDocument] == self.documentLength;
    if (!current) self.invalidated = YES;
    return current;
}
- (BOOL)insertFinalText:(NSString *)text {
    if (![self isCurrent] || !text.length || text.length > 8192) return NO;
    // Consume BEFORE sending UIKit's public input call (which may reenter hooks).
    self.invalidated = YES;
    [(id<UIKeyInput>)self.target insertText:text];
    return YES;
}
@end
