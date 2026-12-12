/* Test declarations only, not an iOS SDK. Never link or ship in the tweak. */
#ifndef DYYY_TEST_UIKIT
#define DYYY_TEST_UIKIT
#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>
/* Test fallbacks must not replace definitions supplied by the host SDK. */
#ifndef __unused
#define __unused __attribute__((unused))
#endif
#ifndef FOUNDATION_EXPORT
#define FOUNDATION_EXPORT extern
#endif
#ifndef NS_ASSUME_NONNULL_BEGIN
#define NS_ASSUME_NONNULL_BEGIN
#endif
#ifndef NS_ASSUME_NONNULL_END
#define NS_ASSUME_NONNULL_END
#endif
#ifndef nil
#define nil ((id)0)
#endif
#ifndef YES
#define YES __objc_yes
#endif
#ifndef NO
#define NO __objc_no
#endif
#ifndef NSJSONWritingSortedKeys
#define NSJSONWritingSortedKeys 2
#endif
#ifndef NS_ENUM
#define NS_ENUM(_t,_n) enum _n:_t _n;enum _n:_t
#endif
typedef signed char BOOL;
typedef unsigned long NSUInteger;
typedef long NSInteger;
typedef double NSTimeInterval;
typedef double CGFloat;
typedef struct{CGFloat x,y;}CGPoint;
typedef struct{CGFloat width,height;}CGSize;
typedef struct{CGPoint origin;CGSize size;}CGRect;
typedef struct{CGFloat a,b,c,d,tx,ty;}CGAffineTransform;
static const CGSize CGSizeZero={0,0};
static const CGAffineTransform CGAffineTransformIdentity={1,0,0,1,0,0};
static inline BOOL CGAffineTransformIsIdentity(CGAffineTransform t){return t.a==1&&t.d==1&&t.b==0&&t.c==0&&t.tx==0&&t.ty==0;}
@class NSString,NSNumber,NSException,NSData,NSDictionary,NSMutableDictionary,NSArray,UIView,UIWindow,UIViewController;
@protocol NSObject @end
__attribute__((objc_root_class)) @interface NSObject<NSObject>
+ (id)new;+ (Class)class;- (Class)class;- (BOOL)isKindOfClass:(Class)c;- (BOOL)respondsToSelector:(SEL)s;
@end
@interface NSString:NSObject
@property(readonly)NSUInteger length;
@property(readonly)const char *UTF8String;
@property(readonly)const char *fileSystemRepresentation;
+ (instancetype)stringWithFormat:(NSString *)s,...;
- (NSString *)stringByAppendingPathComponent:(NSString *)p;
- (NSString *)substringToIndex:(NSUInteger)i;
- (BOOL)isEqualToString:(NSString *)s;
@end
@interface NSNumber:NSObject
+ (NSNumber *)numberWithBool:(BOOL)v;+ (NSNumber *)numberWithInt:(int)v;
+ (NSNumber *)numberWithInteger:(NSInteger)v;
+ (NSNumber *)numberWithLong:(long)v;+ (NSNumber *)numberWithUnsignedLong:(unsigned long)v;
+ (NSNumber *)numberWithUnsignedLongLong:(unsigned long long)v;+ (NSNumber *)numberWithDouble:(double)v;
@property(readonly)NSInteger integerValue;- (BOOL)boolValue;
@end
@interface NSDictionary<KeyType,ObjectType>:NSObject
+ (instancetype)dictionaryWithObjects:(const id[])o forKeys:(const id[])k count:(NSUInteger)n;
- (ObjectType)objectForKeyedSubscript:(KeyType)k;
- (id)mutableCopy;
@end
@interface NSMutableDictionary<KeyType,ObjectType>:NSDictionary<KeyType,ObjectType>
- (void)setObject:(ObjectType)o forKeyedSubscript:(KeyType)k;
- (void)addEntriesFromDictionary:(NSDictionary *)d;
@end
@interface NSNull:NSObject
+ (instancetype)null;
@end
@interface NSUserDefaults:NSObject
+ (instancetype)standardUserDefaults;
- (id)objectForKey:(NSString *)key;
- (BOOL)boolForKey:(NSString *)key;
@end
@interface NSThread:NSObject
+ (BOOL)isMainThread;
@end
@interface NSData:NSObject
@property(readonly)NSUInteger length;
@property(readonly)const void *bytes;
@end
@interface NSException:NSObject @end
@interface NSJSONSerialization:NSObject
+ (NSData *)dataWithJSONObject:(id)o options:(NSUInteger)opts error:(id __autoreleasing *)error;
@end
@interface UIWindowScene:NSObject
@property(nonatomic)NSInteger interfaceOrientation;
@end
@interface UIView:NSObject
@property(nonatomic)CGRect frame,bounds;
@property(nonatomic)CGPoint center;
@property(nonatomic)CGAffineTransform transform;
@property(nonatomic,weak)UIView *superview;
@property(nonatomic,weak)UIWindow *window;
@end
@interface UIWindow:UIView
@property(nonatomic,strong)UIWindowScene *windowScene;
@end
@protocol UIViewControllerTransitionCoordinatorContext<NSObject>
@property(readonly)BOOL isAnimated,isInteractive,isCancelled;
@property(readonly)CGAffineTransform targetTransform;
@end
@protocol UIViewControllerTransitionCoordinator<UIViewControllerTransitionCoordinatorContext>
- (BOOL)animateAlongsideTransition:(void(^)(id<UIViewControllerTransitionCoordinatorContext>))animation completion:(void(^)(id<UIViewControllerTransitionCoordinatorContext>))completion;
@end
@interface UIViewController:NSObject
@property(nonatomic,strong)UIView *viewIfLoaded;
- (void)viewWillTransitionToSize:(CGSize)s withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)c;
- (void)viewDidDisappear:(BOOL)animated;
@end
extern NSString *NSHomeDirectory(void);
extern NSString *NSStringFromClass(Class cls);
extern Class NSClassFromString(NSString *s);
extern NSString *NSStringFromCGRect(CGRect r);
extern NSString *NSStringFromCGPoint(CGPoint p);
extern NSString *NSStringFromCGSize(CGSize s);
extern NSString *NSStringFromCGAffineTransform(CGAffineTransform t);
extern double CACurrentMediaTime(void);
extern id objc_getAssociatedObject(id o,const void *key);
extern void objc_setAssociatedObject(id o,const void *key,id v,uintptr_t policy);
#ifndef OBJC_ASSOCIATION_RETAIN_NONATOMIC
#define OBJC_ASSOCIATION_RETAIN_NONATOMIC 1
#endif
#endif
