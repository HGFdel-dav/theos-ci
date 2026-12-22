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
typedef NS_ENUM(NSInteger, SXBRestoreStatus) {
    SXBStatusUnavailable = -1, SXBStatusClear = 0, SXBStatusInterrupted = 1
};
@interface SXBStore : NSObject
- (SXBRestoreStatus)restoreStatusWithError:(NSError **)error;
- (nullable NSDictionary *)readArchiveAtURL:(NSURL *)url error:(NSError **)error;
- (nullable NSURL *)exportArchiveWithError:(NSError **)error;
- (BOOL)restoreArchive:(NSDictionary *)archive error:(NSError **)error;
- (BOOL)recoverInterruptedRestoreWithError:(NSError **)error;
+ (NSString *)summaryForArchive:(NSDictionary *)archive;
@end
NS_ASSUME_NONNULL_END
