#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
FOUNDATION_EXPORT NSString * const SXBStoreErrorDomain;
typedef NS_ENUM(NSInteger, SXBStoreErrorCode) {
    SXBStoreErrorInvalidArchive = 1,
    SXBStoreErrorFilesystem = 2,
    SXBStoreErrorLimit = 3,
    SXBStoreErrorInterrupted = 4,
    SXBStoreErrorBusy = 5,
    SXBStoreErrorRestoreRolledBack = 6,
    SXBStoreErrorRollbackIncomplete = 7
};

/// Synchronous API: call I/O methods off the main thread. No notifications are sent.
/// init, readArchiveAtURL, latestSafetyArchiveURL and hasInterruptedRestore never write.
@interface SXBStore : NSObject
- (instancetype)initWithMobileRoot:(NSString *)mobileRoot NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
- (nullable NSDictionary *)readArchiveAtURL:(NSURL *)url error:(NSError **)error;
- (nullable NSURL *)exportArchiveWithError:(NSError **)error;
- (BOOL)restoreArchive:(NSDictionary *)archive error:(NSError **)error;
- (BOOL)hasInterruptedRestore;
- (BOOL)recoverInterruptedRestoreWithError:(NSError **)error;
- (nullable NSURL *)latestSafetyArchiveURL;
+ (NSString *)summaryForArchive:(NSDictionary *)archive;
@end
NS_ASSUME_NONNULL_END
