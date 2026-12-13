#pragma once
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

/* ABI checks intentionally happen before installing any private method hook. */
FOUNDATION_EXPORT BOOL local_systemkeyboardunifier_methodMatches(Class cls, SEL sel, BOOL classMethod,
                                                                 const char *result, NSArray<NSString *> *args);
FOUNDATION_EXPORT BOOL local_systemkeyboardunifier_canCall(id object, SEL sel, const char *result,
                                                         NSArray<NSString *> *args);
