#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
NS_ASSUME_NONNULL_BEGIN
// Scope contains no document text and has no persistence or clipboard fallback.
@interface NVInputScope : NSObject
@property(nonatomic, weak, readonly) UIResponder<UITextInput> *target;
+ (nullable instancetype)capture;
// Called before supported UIKit mutators; sticky invalidation, never reads text.
+ (void)invalidateTarget:(id)target;
- (BOOL)isCurrent;
- (BOOL)insertFinalText:(NSString *)text;
@end
NS_ASSUME_NONNULL_END
