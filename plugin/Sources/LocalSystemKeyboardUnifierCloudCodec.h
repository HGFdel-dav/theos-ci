#pragma once
#import <Foundation/Foundation.h>
#import "LocalSystemKeyboardUnifierCloudCore.h"
/* Builds/decodes protocol values only. No request is sent by this class. */
@interface LocalSystemKeyboardUnifierCloudCodec : NSObject
+ (NSString *)local_systemkeyboardunifier_query:(NSString *)input;
+ (NSURLRequest *)local_systemkeyboardunifier_requestForProvider:(NSString *)provider query:(NSString *)query;
+ (NSString *)local_systemkeyboardunifier_wordForProvider:(NSString *)provider data:(NSData *)data;
@end
