#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// The caller owns the returned directory fd. Never reconstruct var/mobile.
FOUNDATION_EXPORT int SXBOpenMobile(NSString * _Nullable * _Nullable canonical,
                                    NSError * _Nullable * _Nullable error);
FOUNDATION_EXPORT NSArray<NSString *> *SXBRelativeTargets(void);
// Private state, relative to the verified mobile directory; never an archive target.
FOUNDATION_EXPORT NSString *SXBStateRelativePath(void);

NS_ASSUME_NONNULL_END
