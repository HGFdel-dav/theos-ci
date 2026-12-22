#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// Read-only, process-lifetime discovery. Failure never selects the real mobile home.
FOUNDATION_EXPORT NSString * _Nullable SXBResolveRoot(NSError * _Nullable * _Nullable error);
FOUNDATION_EXPORT NSArray<NSString *> *SXBRelativeTargets(void);
// Private state, relative to <resolved root>/var/mobile; never an archive target.
FOUNDATION_EXPORT NSString *SXBStateRelativePath(void);

NS_ASSUME_NONNULL_END
