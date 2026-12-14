#pragma once

#import <Foundation/Foundation.h>

@interface LocalSystemKeyboardUnifierConfig : NSObject
+ (instancetype)local_systemkeyboardunifier_shared;
- (BOOL)local_systemkeyboardunifier_isEnabled;
- (BOOL)local_systemkeyboardunifier_boolForKey:(NSString *)key defaultValue:(BOOL)defaultValue;
- (id)local_systemkeyboardunifier_valueForKey:(NSString *)key defaultValue:(id)defaultValue;
- (void)local_systemkeyboardunifier_reload;
- (NSDictionary *)local_systemkeyboardunifier_snapshot;
- (void)local_systemkeyboardunifier_refreshAsync;
@end
