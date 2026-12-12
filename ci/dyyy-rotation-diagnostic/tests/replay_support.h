/* Test-only GNU libobjc adapters. No UIKit/Foundation library or real JSON. */
#include <objc/runtime.h>
#include <objc/message.h>
#include <objc/NXConstStr.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdarg.h>
#include <math.h>
#include <errno.h>
#undef YES
#undef NO
#define YES __objc_yes
#define NO __objc_no
#define __unused __attribute__((unused))
#define FOUNDATION_EXPORT extern
#define NS_ASSUME_NONNULL_BEGIN
#define NS_ASSUME_NONNULL_END
#define OBJC_ASSOCIATION_RETAIN_NONATOMIC 1
#define MAX(a,b) ((a)>(b)?(a):(b))
#define MIN(a,b) ((a)<(b)?(a):(b))
typedef double CGFloat;
typedef unsigned long NSUInteger;
typedef long NSInteger;
typedef struct { double x,y; } CGPoint;
typedef struct { double width,height; } CGSize;
typedef struct { CGPoint origin; CGSize size; } CGRect;
typedef struct { double a,b,c,d,tx,ty; } CGAffineTransform;
static const CGSize CGSizeZero={0,0};
static const CGAffineTransform CGAffineTransformIdentity={1,0,0,1,0,0};
static CGRect CGRectMake(double x,double y,double w,double h){return (CGRect){{x,y},{w,h}};}
static BOOL CGAffineTransformIsIdentity(CGAffineTransform t){return t.a==1&&t.d==1&&!t.b&&!t.c&&!t.tx&&!t.ty;}
static BOOL RectEqual(CGRect a,CGRect b){return memcmp(&a,&b,sizeof(a))==0;}
static BOOL PointEqual(CGPoint a,CGPoint b){return a.x==b.x&&a.y==b.y;}
@interface NSObject:Object
+ (id)new; + (Class)class; - (Class)class;
- (BOOL)isKindOfClass:(Class)c; - (BOOL)respondsToSelector:(SEL)s;
@end
@implementation NSObject
+ (id)new{return class_createInstance(self,0);}
+ (Class)class{return self;} - (Class)class{return object_getClass(self);}
- (BOOL)isKindOfClass:(Class)c{for(Class k=object_getClass(self);k;k=class_getSuperclass(k))if(k==c)return YES;return NO;}
- (BOOL)respondsToSelector:(SEL)s{return class_respondsToSelector(object_getClass(self),s);}
@end
@compatibility_alias NSString NXConstantString;
@interface ReplayString:NXConstantString
+ (id)fromCString:(const char *)s;
@end
@implementation ReplayString
+ (id)fromCString:(const char *)s{ReplayString *x=class_createInstance(self,0);x->c_string=strdup(s);x->len=strlen(s);return x;}
@end
@interface NXConstantString(Replay)
@property(readonly)const char *UTF8String;
@property(readonly)const char *fileSystemRepresentation;
+ (id)stringWithFormat:(NSString *)f,...;
- (id)stringByAppendingPathComponent:(NSString *)p;
- (id)substringToIndex:(NSUInteger)i;
- (BOOL)isEqualToString:(NSString *)s;
@end
@implementation NXConstantString(Replay)
- (const char *)UTF8String{return [self cString];}
- (const char *)fileSystemRepresentation{return [self cString];}
- (BOOL)isEqualToString:(NSString *)s{return s&&strcmp([self cString],[s cString])==0;}
- (id)substringToIndex:(NSUInteger)n{char b[1024];size_t z=MIN(n,1023);memcpy(b,[self cString],z);b[z]=0;return [ReplayString fromCString:b];}
- (id)stringByAppendingPathComponent:(NSString *)p{char b[2048];snprintf(b,sizeof(b),"%s/%s",[self cString],[p cString]);return [ReplayString fromCString:b];}
+ (id)stringWithFormat:(NSString *)f,...{
 char b[2048]={0},part[256];size_t z=0;const char *s=[f cString];va_list a;va_start(a,f);
 while(*s&&z<sizeof(b)-1){
  if(*s!='%'){b[z++]=*s++;continue;}s++;part[0]=0;
  if(*s=='@'){id o=va_arg(a,id);snprintf(part,sizeof(part),"%s",o?[o cString]:"nil");s++;}
  else if(*s=='p'){snprintf(part,sizeof(part),"%p",va_arg(a,void *));s++;}
  else if(*s=='d'){snprintf(part,sizeof(part),"%d",va_arg(a,int));s++;}
  else if(!strncmp(s,"llu",3)){snprintf(part,sizeof(part),"%llu",va_arg(a,unsigned long long));s+=3;}
  else {part[0]='?';part[1]=0;if(*s)s++;}
  size_t n=strlen(part);if(n>sizeof(b)-1-z)n=sizeof(b)-1-z;memcpy(b+z,part,n);z+=n;
 }va_end(a);b[z]=0;return [ReplayString fromCString:b];
}
@end
@interface NSNumber:NSObject { @public double _n; unsigned long long _u; }
+ (id)numberWithBool:(BOOL)x; + (id)numberWithInt:(int)x;
+ (id)numberWithInteger:(NSInteger)x;
+ (id)numberWithLong:(long)x; + (id)numberWithUnsignedLong:(unsigned long)x;
+ (id)numberWithUnsignedLongLong:(unsigned long long)x; + (id)numberWithDouble:(double)x;
- (BOOL)boolValue; - (NSInteger)integerValue; - (unsigned long long)unsignedLongLongValue;
@end
@implementation NSNumber
+ (id)numberWithDouble:(double)x{NSNumber *n=[self new];n->_n=x;n->_u=x;return n;}
+ (id)numberWithUnsignedLongLong:(unsigned long long)x{NSNumber *n=[self numberWithDouble:x];n->_u=x;return n;}
+ (id)numberWithBool:(BOOL)x{return [self numberWithDouble:x];}
+ (id)numberWithInt:(int)x{return [self numberWithDouble:x];}
+ (id)numberWithLong:(long)x{return [self numberWithDouble:x];}
+ (id)numberWithInteger:(NSInteger)x{return [self numberWithDouble:x];}
+ (id)numberWithUnsignedLong:(unsigned long)x{return [self numberWithUnsignedLongLong:x];}
- (BOOL)boolValue{return _n!=0;} - (NSInteger)integerValue{return _n;}
- (unsigned long long)unsignedLongLongValue{return _u;}
@end
@interface NSDictionary:NSObject { @public id _keys[64],_values[64];NSUInteger _count; }
+ (id)dictionaryWithObjects:(const id[])v forKeys:(const id[])k count:(NSUInteger)n;
- (id)objectForKeyedSubscript:(id)k; - (id)objectForKey:(id)k; - (id)mutableCopy;
@end
@interface NSMutableDictionary:NSDictionary
- (void)setObject:(id)v forKeyedSubscript:(id)k;
- (void)addEntriesFromDictionary:(NSDictionary *)d;
@end
@implementation NSDictionary
+ (id)dictionaryWithObjects:(const id[])v forKeys:(const id[])k count:(NSUInteger)n{NSDictionary *d=[self new];if(n>64)abort();d->_count=n;for(unsigned i=0;i<n;i++){d->_keys[i]=k[i];d->_values[i]=v[i];}return d;}
- (id)objectForKeyedSubscript:(id)k{for(unsigned i=0;i<_count;i++)if([_keys[i] isEqualToString:k])return _values[i];return nil;}
- (id)objectForKey:(id)k{return [self objectForKeyedSubscript:k];}
- (id)mutableCopy{NSMutableDictionary *d=[NSMutableDictionary new];[d addEntriesFromDictionary:self];return d;}
@end
@implementation NSMutableDictionary
- (void)setObject:(id)v forKeyedSubscript:(id)k{if(!v||!k)@throw [NSObject new];for(unsigned i=0;i<_count;i++)if([_keys[i] isEqualToString:k]){_values[i]=v;return;}if(_count>=64)abort();_keys[_count]=k;_values[_count++]=v;}
- (void)addEntriesFromDictionary:(NSDictionary *)d{for(unsigned i=0;i<d->_count;i++)[self setObject:d->_values[i] forKeyedSubscript:d->_keys[i]];}
@end
@interface NSNull:NSObject
+ (id)null;
@end
@implementation NSNull
+ (id)null{static id n;if(!n)n=[self new];return n;}
@end
@interface NSException:NSObject @end
@implementation NSException @end
static BOOL gMain=YES,gFS=YES,gAgreement=YES,gDiagPresent=NO,gDiag=YES,gDefaultsThrow=NO;
static double gNow=100;
static double CACurrentMediaTime(void){return gNow;}
@interface NSThread:NSObject
+ (BOOL)isMainThread;
@end
@implementation NSThread
+ (BOOL)isMainThread{return gMain;}
@end
@interface NSUserDefaults:NSObject
+ (id)standardUserDefaults; - (id)objectForKey:(NSString *)k; - (BOOL)boolForKey:(NSString *)k;
@end
@implementation NSUserDefaults
+ (id)standardUserDefaults{if(gDefaultsThrow)@throw [NSException new];static id d;if(!d)d=[self new];return d;}
- (id)objectForKey:(NSString *)k{return gDiagPresent?[NSNumber numberWithBool:gDiag]:nil;}
- (BOOL)boolForKey:(NSString *)k{return [k isEqualToString:@"DYYYUserAgreementAccepted"]?gAgreement:gFS;}
@end
@class UIView,UIWindow,UIViewController;
static void (*gGetterCallback)(void);
static unsigned gCallbacks;
static void ReplayGetterCallback(void){if(gGetterCallback){void (*f)(void)=gGetterCallback;gGetterCallback=NULL;gCallbacks++;f();}}
@protocol UIViewControllerTransitionCoordinator
@property(readonly)BOOL isAnimated,isInteractive;
@property(readonly)CGAffineTransform targetTransform;
@end
@interface ReplayCoordinator:NSObject<UIViewControllerTransitionCoordinator> { @public BOOL _throw; }
@end
@implementation ReplayCoordinator
- (BOOL)isAnimated{if(_throw)@throw [NSException new];return YES;}
- (BOOL)isInteractive{return NO;}
- (CGAffineTransform)targetTransform{return CGAffineTransformIdentity;}
@end
@interface UIWindowScene:NSObject { @public NSInteger _orientation; }
@property NSInteger interfaceOrientation;
@end
@implementation UIWindowScene
@synthesize interfaceOrientation=_orientation;
@end
@interface UIView:NSObject { @public
 CGRect _frame,_bounds;CGPoint _center;CGAffineTransform _transform;
 UIView *_superview;UIWindow *_window;
 unsigned _reads,_writes,_layouts,_windowReads;BOOL _throwGetter;int _callbackAt;
}
@property CGRect frame,bounds; @property CGPoint center;
@property CGAffineTransform transform;
@property(assign)UIView *superview;
@property(assign)UIWindow *window;
- (void)setNeedsLayout; - (void)layoutIfNeeded;
@end
@implementation UIView
- (void)read:(int)slot{_reads++;if(_throwGetter){_throwGetter=NO;@throw [NSException new];}if(!_callbackAt||slot==_callbackAt)ReplayGetterCallback();}
- (CGRect)frame{[self read:1];return _frame;}
- (CGRect)bounds{[self read:2];return _bounds;}
- (CGPoint)center{[self read:3];return _center;}
- (CGAffineTransform)transform{[self read:4];return _transform;}
- (UIView *)superview{return _superview;}
- (UIWindow *)window{_windowReads++;return _window;}
- (void)setFrame:(CGRect)r{_writes++;_frame=r;}
- (void)setBounds:(CGRect)r{_writes++;_bounds=r;}
- (void)setCenter:(CGPoint)p{_writes++;_center=p;}
- (void)setTransform:(CGAffineTransform)t{_writes++;_transform=t;}
- (void)setSuperview:(UIView *)v{_superview=v;}
- (void)setWindow:(UIWindow *)v{_window=v;}
- (void)setNeedsLayout{_layouts++;} - (void)layoutIfNeeded{_layouts++;}
@end
@interface TTPlayerView2:UIView @end
@implementation TTPlayerView2 @end
@interface UIWindow:UIView { UIWindowScene *_scene; }
@property(assign)UIWindowScene *windowScene;
@end
@implementation UIWindow
@synthesize windowScene=_scene;
@end
@interface UIViewController:NSObject { @public UIView *_view;BOOL _throwView; }
@property(assign)UIView *viewIfLoaded;
@end
@implementation UIViewController
- (UIView *)viewIfLoaded{if(_throwView){_throwView=NO;@throw [NSException new];}return _view;}
- (void)setViewIfLoaded:(UIView *)v{_view=v;}
@end
static NSString *NSHomeDirectory(void){return @"/fake-home";}
static Class NSClassFromString(NSString *s){return objc_getClass([s cString]);}
static NSString *NSStringFromClass(Class c){return [ReplayString fromCString:class_getName(c)];}
static NSString *NSStringFromCGRect(CGRect r){char b[256];snprintf(b,sizeof(b),"%g,%g,%g,%g",r.origin.x,r.origin.y,r.size.width,r.size.height);return [ReplayString fromCString:b];}
static NSString *NSStringFromCGPoint(CGPoint p){char b[128];snprintf(b,sizeof(b),"%g,%g",p.x,p.y);return [ReplayString fromCString:b];}
static NSString *NSStringFromCGSize(CGSize p){char b[128];snprintf(b,sizeof(b),"%g,%g",p.width,p.height);return [ReplayString fromCString:b];}
static NSString *NSStringFromCGAffineTransform(CGAffineTransform t){char b[256];snprintf(b,sizeof(b),"%g,%g,%g,%g,%g,%g",t.a,t.b,t.c,t.d,t.tx,t.ty);return [ReplayString fromCString:b];}
typedef struct { id o;const void *k;id v; } ReplayAssoc;
static ReplayAssoc gAssociations[128];static unsigned gAssociationCount;
static id objc_getAssociatedObject(id o,const void *k){for(unsigned i=0;i<gAssociationCount;i++)if(gAssociations[i].o==o&&gAssociations[i].k==k)return gAssociations[i].v;return nil;}
static void objc_setAssociatedObject(id o,const void *k,id v,uintptr_t policy){for(unsigned i=0;i<gAssociationCount;i++)if(gAssociations[i].o==o&&gAssociations[i].k==k){gAssociations[i].v=v;return;}if(gAssociationCount==128)abort();gAssociations[gAssociationCount++]=(ReplayAssoc){o,k,v};}
/* REAL_STORE_HEADER */
/* Fake serialization stores a retained-by-process event object handle. Does not test JSON. */
@interface NSData:NSObject { @public id _event; }
@property(readonly)NSUInteger length; @property(readonly)const void *bytes;
@end
@implementation NSData
- (NSUInteger)length{return sizeof(id);}
- (const void *)bytes{return &_event;}
@end
static BOOL gJSONThrow;
@interface NSJSONSerialization:NSObject
+ (NSData *)dataWithJSONObject:(id)o options:(NSUInteger)n error:(id *)error;
@end
@implementation NSJSONSerialization
+ (NSData *)dataWithJSONObject:(id)o options:(NSUInteger)n error:(id *)error{if(gJSONThrow)@throw [NSException new];NSData *d=[NSData new];d->_event=o;return d;}
@end
static id gRows[4096];static unsigned gRowCount,gStoreStarts;
static BOOL gStoreStartOK=YES,gEnqueueOK=YES;
static DYYYTraceStoreStats gStoreStats;
bool DYYYTraceStoreStart(const char *dir,const char *name){gStoreStarts++;if(!gStoreStartOK)return false;gStoreStats.accepting=true;gStoreStats.ready=true;return true;}
bool DYYYTraceStoreEnqueue(const char *b,size_t n){if(n!=sizeof(id)||!gStoreStats.accepting||!gEnqueueOK||gRowCount==4096){gStoreStats.dropped++;return false;}id row;memcpy(&row,b,sizeof(row));gRows[gRowCount++]=row;gStoreStats.accepted++;gStoreStats.written++;return true;}
uint64_t DYYYTraceStoreDropped(void){return gStoreStats.dropped;}
bool DYYYTraceStoreReady(void){return gStoreStats.ready;}
int DYYYTraceStoreLastError(void){return gStoreStats.last_errno;}
uint64_t DYYYTraceStoreWritten(void){return gStoreStats.written;}
DYYYTraceStoreStats DYYYTraceStoreGetStats(void){return gStoreStats;}
static unsigned gOrigCalls;static BOOL gOrigThrow,gOrigDecision=YES,gOrigForward=YES;
static void OrigRect(UIView *view,NSString *operation,CGRect r);
static void OrigPoint(UIView *view,CGPoint p);
