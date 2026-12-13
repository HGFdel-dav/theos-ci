#pragma once
#import <UIKit/UIKit.h>
#import "LocalSystemKeyboardUnifierGesture.h"
FOUNDATION_EXPORT void local_systemkeyboardunifier_installKeyboardHooks(void);
FOUNDATION_EXPORT BOOL local_systemkeyboardunifier_canPerformAction(LKUAction action, id keyboard, id field, UIView *layout, id key, NSString *text, BOOL (^isCurrent)(void));
FOUNDATION_EXPORT BOOL local_systemkeyboardunifier_sendAction(LKUAction action, id keyboard, id field, UIView *layout, id key, id executionContext, NSString *text, BOOL (^isCurrent)(void));
