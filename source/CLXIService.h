#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
@interface CLXIService : NSObject
+ (nullable NSData *)clx_backup_encryptedBackupWithPassword:(NSString *)password error:(NSError **)error;
+ (nullable NSDictionary *)clx_backup_payloadFromBackupData:(NSData *)data password:(NSString *)password error:(NSError **)error;
+ (nullable NSDictionary *)clx_backup_restorePayload:(NSDictionary *)payload restart:(BOOL *)restart error:(NSError **)error;
@end
NS_ASSUME_NONNULL_END
