/* Apple Foundation/ARC only; deterministic UI fields, NOT UIKit. */
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#if !defined(__APPLE__) || !__has_feature(objc_arc)
#error "Resource native host requires Apple Foundation and ARC"
#endif
#define DYYY_RESOURCE_NATIVE 1
@interface UIView : NSObject
@property(nonatomic, weak) UIView *superview;
@property(nonatomic, copy) NSString *accessibilityLabel;
@property(nonatomic, readonly) NSUInteger layoutRequests;
- (void)setNeedsLayout;
@end
@implementation UIView {
    NSUInteger _needs;
}
- (NSUInteger)layoutRequests { return _needs; }
- (void)setNeedsLayout { _needs++; }
@end
@interface AWENormalModeTabBar : UIView @end
@implementation AWENormalModeTabBar @end
@interface UILabel : UIView
@property(nonatomic, copy) NSString *text;
@property(nonatomic, readonly) NSUInteger writes;
@end
@implementation UILabel {
    NSString *_text;
    NSUInteger _writes;
}
- (NSString *)text { return _text; }
- (void)setText:(NSString *)text { _text = [text copy]; _writes++; }
- (NSUInteger)writes { return _writes; }
@end
static NSString *values[4];
/* Route only defaults lookup to deterministic configured values. NSString,
   NSObject, associated-object copying and weak references remain real. */
@interface DYYYHostDefaults : NSObject
+ (instancetype)standardUserDefaults;
- (id)objectForKey:(NSString *)key;
@end
@implementation DYYYHostDefaults
+ (instancetype)standardUserDefaults {
    static DYYYHostDefaults *defaults;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ defaults = [self new]; });
    return defaults;
}
- (id)objectForKey:(NSString *)key {
    NSArray<NSString *> *keys = @[@"DYYYIndexTitle", @"DYYYFriendsTitle", @"DYYYMsgTitle", @"DYYYSelfTitle"];
    NSUInteger index = [keys indexOfObject:key];
    return index == NSNotFound ? nil : values[index];
}
@end
#define NSUserDefaults DYYYHostDefaults
static unsigned checks, failures;
#define CHECK(x,label) do { checks++; if (!(x)) { failures++; fprintf(stderr,"FAIL %s line=%d\n",label,__LINE__); } } while(0)
