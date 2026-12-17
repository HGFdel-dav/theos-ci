#ifndef DYYY_HOST_FAKE_FOUNDATION_H
#define DYYY_HOST_FAKE_FOUNDATION_H
#include <stddef.h>
#include <stdint.h>
typedef unsigned long NSUInteger;
typedef signed char BOOL;
#ifndef __unused
#define __unused __attribute__((unused))
#endif
#ifndef YES
#define YES ((BOOL)1)
#define NO ((BOOL)0)
#endif
#ifndef nil
#define nil ((id)0)
#endif
typedef struct objc_class *Class;
@protocol NSFastEnumeration;
struct NSFastEnumerationState { unsigned long state; __unsafe_unretained id *itemsPtr; unsigned long *mutationsPtr; unsigned long extra[5]; };
@protocol NSFastEnumeration
- (NSUInteger)countByEnumeratingWithState:(struct NSFastEnumerationState *)state objects:(id *)buffer count:(NSUInteger)len;
@end
__attribute__((objc_root_class))
@interface NSObject
+ (Class)class;
+ (id)alloc;
- (id)init;
- (BOOL)isKindOfClass:(Class)cls;
@end
@interface NSString : NSObject
- (BOOL)isEqualToString:(NSString *)other;
@end
@interface NSArray<__covariant ObjectType> : NSObject <NSFastEnumeration>
@property(nonatomic,readonly) NSUInteger count;
@end
@interface NSException : NSObject
@end
@interface NSThread : NSObject
+ (BOOL)isMainThread;
@end
#endif
