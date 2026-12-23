#import <Foundation/Foundation.h>
NSData *CLXIExportPlist(NSError **error);
NSDictionary *CLXIParsePlist(NSData *data);
BOOL CLXIReadbackMatches(NSDictionary *expected);
BOOL CLXIValidateBackup(NSDictionary *values);
NSDictionary *CLXICommitSettings(NSDictionary *changes, BOOL *restart, NSError **error);
