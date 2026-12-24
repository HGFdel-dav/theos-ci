#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// Read-only, process-lifetime discovery. Failure never selects the real mobile home.
FOUNDATION_EXPORT NSString * _Nullable CLXIResolveRoot(NSError * _Nullable * _Nullable error);
NS_ASSUME_NONNULL_END
