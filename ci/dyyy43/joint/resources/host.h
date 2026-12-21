#include <objc/runtime.h>
#include <objc/message.h>
#include <objc/NXConstStr.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
typedef unsigned long NSUInteger;
typedef long NSInteger;
@interface NSObject:Object
+ (id)new; + (Class)class; - (Class)class;
- (BOOL)isKindOfClass:(Class)c;
@end
@implementation NSObject
+ (id)new { return class_createInstance(self,0); }
+ (Class)class { return self; }
- (Class)class { return object_getClass(self); }
- (BOOL)isKindOfClass:(Class)c { for(Class k=object_getClass(self);k;k=class_getSuperclass(k))if(k==c)return YES;return NO; }
@end
@compatibility_alias NSString NXConstantString;
@interface NXConstantString(Host)
+ (Class)class;
- (BOOL)isEqualToString:(NSString *)s; - (BOOL)isKindOfClass:(Class)c;
@end
@implementation NXConstantString(Host)
+ (Class)class { return self; }
- (BOOL)isEqualToString:(NSString *)s { return s && strcmp([self cString],[s cString])==0; }
- (BOOL)isKindOfClass:(Class)c { return c==objc_getClass("NXConstantString"); }
@end
static Class NSClassFromString(NSString *s){return objc_getClass([s cString]);}
typedef struct {id object;const void *key;id value;} Assoc;
static Assoc associated[64];static unsigned nAssoc;
enum {OBJC_ASSOCIATION_COPY_NONATOMIC=3};
static id objc_getAssociatedObject(id o,const void *key){for(unsigned i=0;i<nAssoc;i++)if(associated[i].object==o&&associated[i].key==key)return associated[i].value;return nil;}
static void objc_setAssociatedObject(id o,const void *key,id value,unsigned policy){(void)policy;for(unsigned i=0;i<nAssoc;i++)if(associated[i].object==o&&associated[i].key==key){associated[i].value=value;return;}if(nAssoc>=64)abort();associated[nAssoc++]=(Assoc){o,key,value};}
@interface UIView:NSObject {UIView *_parent;NSString *_identity;NSUInteger _needs;}
@property(assign) UIView *superview;
@property(assign) NSString *accessibilityLabel;
@property(readonly) NSUInteger layoutRequests;
- (void)setNeedsLayout;
@end
@implementation UIView
@synthesize superview=_parent,accessibilityLabel=_identity;
- (NSUInteger)layoutRequests{return _needs;}
- (void)setNeedsLayout{_needs++;}
@end
@interface AWENormalModeTabBar:UIView @end
@implementation AWENormalModeTabBar @end
@interface UILabel:UIView {NSString *_text;NSUInteger _writes;}
@property(assign) NSString *text;
@property(readonly) NSUInteger writes;
@end
@implementation UILabel
- (NSString *)text{return _text;}
- (void)setText:(NSString *)s{_text=s;_writes++;}
- (NSUInteger)writes{return _writes;}
@end
static NSString *values[4];
@interface NSUserDefaults:NSObject
+ (id)standardUserDefaults;- (id)objectForKey:(NSString *)key;
@end
@implementation NSUserDefaults
+ (id)standardUserDefaults{static id x;if(!x)x=[self new];return x;}
- (id)objectForKey:(NSString *)key{const char *keys[]={"DYYYIndexTitle","DYYYFriendsTitle","DYYYMsgTitle","DYYYSelfTitle"};for(unsigned i=0;i<4;i++)if(strcmp([key cString],keys[i])==0)return values[i];return nil;}
@end
static unsigned checks,failures;
#define CHECK(x,label) do {checks++;if(!(x)){failures++;fprintf(stderr,"FAIL %s line=%d\n",label,__LINE__);}}while(0)
