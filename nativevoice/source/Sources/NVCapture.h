#import <Foundation/Foundation.h>
#include <stdint.h>
NS_ASSUME_NONNULL_BEGIN
// Foreground-only, single-use capture candidate. Never bypasses permission or edits host Info.plist.
// start/finish/cancel are main-thread operations; failures and finish completion return on main.
// cancel is idempotent and never drains/sends EOS; finish waits for accepted PCM first.
@interface NVCapture : NSObject
- (BOOL)startPCM:(BOOL (^)(const int16_t *, NSUInteger))pcm
           error:(void (^)(NSString *))failure;
- (void)finish:(void (^)(BOOL drained))completion;
- (void)cancel;
@end
NS_ASSUME_NONNULL_END
