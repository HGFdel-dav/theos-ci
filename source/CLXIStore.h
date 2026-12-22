#import <Foundation/Foundation.h>
NSDictionary *CLXIReadSettings(NSError **error);
BOOL CLXIReadbackMatches(NSDictionary *expected);
BOOL CLXIValidateBackup(NSDictionary *values);
NSDictionary *CLXICommitSettings(NSDictionary *changes, BOOL *restart, NSError **error);
