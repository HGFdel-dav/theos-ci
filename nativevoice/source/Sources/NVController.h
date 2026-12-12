#import <UIKit/UIKit.h>
@interface NVController : NSObject
+ (instancetype)shared;
- (void)handleEvent:(UIEvent *)event;
@end
