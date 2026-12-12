/* macOS test-only fake UIKit. Real Foundation/JSON/weak refs, no iOS scheduling. */
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <objc/runtime.h>
#include <errno.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
static BOOL RectEqual(CGRect a,CGRect b){return CGRectEqualToRect(a,b);}
static BOOL PointEqual(CGPoint a,CGPoint b){return CGPointEqualToPoint(a,b);}
static BOOL gMain=YES,gFS=YES,gAgreement=YES,gDiagPresent=NO,gDiag=YES,gDefaultsThrow=NO;
static double gNow=100;
static double ReplayClock(void){return gNow;}
#define CACurrentMediaTime ReplayClock
@interface ReplayException:NSException @end
@implementation ReplayException
+ (instancetype)new{return [self exceptionWithName:@"DYYYTestException" reason:@"test" userInfo:nil];}
@end
#define NSException ReplayException
@interface ReplayThread:NSObject
+ (BOOL)isMainThread;
@end
@implementation ReplayThread
+ (BOOL)isMainThread{return gMain;}
@end
#define NSThread ReplayThread
@interface ReplayDefaults:NSObject
+ (instancetype)standardUserDefaults;
- (id)objectForKey:(NSString *)key;
- (BOOL)boolForKey:(NSString *)key;
@end
@implementation ReplayDefaults
+ (instancetype)standardUserDefaults{if(gDefaultsThrow)@throw [NSException new];static id d;if(!d)d=[self new];return d;}
- (id)objectForKey:(NSString *)key{return gDiagPresent?@(gDiag):nil;}
- (BOOL)boolForKey:(NSString *)key{return [key isEqualToString:@"DYYYUserAgreementAccepted"]?gAgreement:gFS;}
@end
#define NSUserDefaults ReplayDefaults
@class UIView,UIWindow,UIViewController;
static void (*gGetterCallback)(void);
static unsigned gCallbacks;
static void ReplayGetterCallback(void){if(gGetterCallback){void(*f)(void)=gGetterCallback;gGetterCallback=NULL;gCallbacks++;f();}}
@protocol UIViewControllerTransitionCoordinator
@property(readonly)BOOL isAnimated,isInteractive;
@property(readonly)CGAffineTransform targetTransform;
@end
@interface ReplayCoordinator:NSObject<UIViewControllerTransitionCoordinator>{@public BOOL _throw;}
@end
@implementation ReplayCoordinator
- (BOOL)isAnimated{if(_throw)@throw [NSException new];return YES;}
- (BOOL)isInteractive{return NO;}
- (CGAffineTransform)targetTransform{return CGAffineTransformIdentity;}
@end
@interface UIWindowScene:NSObject {NSInteger _orientation;}
@property NSInteger interfaceOrientation;
@end
@implementation UIWindowScene
@synthesize interfaceOrientation=_orientation;
@end
@interface UIView:NSObject {@public
 CGRect _frame,_bounds;CGPoint _center;CGAffineTransform _transform;
 __weak UIView *_superview;__weak UIWindow *_window;
 unsigned _reads,_writes,_layouts,_windowReads;BOOL _throwGetter;int _callbackAt;
}
@property CGRect frame,bounds;
@property CGPoint center;
@property CGAffineTransform transform;
@property(weak)UIView *superview;
@property(weak)UIWindow *window;
- (void)setNeedsLayout;- (void)layoutIfNeeded;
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
- (void)setNeedsLayout{_layouts++;}- (void)layoutIfNeeded{_layouts++;}
@end
@interface TTPlayerView2:UIView @end
@implementation TTPlayerView2 @end
@interface UIWindow:UIView {UIWindowScene *_scene;}
@property(strong)UIWindowScene *windowScene;
@end
@implementation UIWindow
@synthesize windowScene=_scene;
@end
@interface UIViewController:NSObject {@public UIView *_view;BOOL _throwView;}
@property(strong)UIView *viewIfLoaded;
@end
@implementation UIViewController
- (UIView *)viewIfLoaded{if(_throwView){_throwView=NO;@throw [NSException new];}return _view;}
- (void)setViewIfLoaded:(UIView *)view{_view=view;}
@end
/* Prevent the driver from touching the host's actual home or defaults. */
static NSString *ReplayHome(void){return @"/fake-home";}
#define NSHomeDirectory ReplayHome
static NSString *NSStringFromCGRect(CGRect r){return [NSString stringWithFormat:@"%g,%g,%g,%g",r.origin.x,r.origin.y,r.size.width,r.size.height];}
static NSString *NSStringFromCGPoint(CGPoint p){return [NSString stringWithFormat:@"%g,%g",p.x,p.y];}
static NSString *NSStringFromCGSize(CGSize s){return [NSString stringWithFormat:@"%g,%g",s.width,s.height];}
static NSString *NSStringFromCGAffineTransform(CGAffineTransform t){return [NSString stringWithFormat:@"%g,%g,%g,%g,%g,%g",t.a,t.b,t.c,t.d,t.tx,t.ty];}
/* REAL_STORE_HEADER */
static id gRows[4096];static unsigned gRowCount,gStoreStarts;
static BOOL gStoreStartOK=YES,gEnqueueOK=YES,gJSONThrow;
static DYYYTraceStoreStats gStoreStats;
bool DYYYTraceStoreStart(const char *dir,const char *name){gStoreStarts++;if(!gStoreStartOK)return false;gStoreStats.accepting=true;gStoreStats.ready=true;return true;}
bool DYYYTraceStoreEnqueue(const char *bytes,size_t count){
 if(!gStoreStats.accepting||!gEnqueueOK||gRowCount==4096){gStoreStats.dropped++;return false;}
 NSData *data=[NSData dataWithBytes:bytes length:count];
 NSDictionary *row=[NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
 if(!row){gStoreStats.dropped++;return false;}gRows[gRowCount++]=row;gStoreStats.accepted++;gStoreStats.written++;return true;
}
uint64_t DYYYTraceStoreDropped(void){return gStoreStats.dropped;}
bool DYYYTraceStoreReady(void){return gStoreStats.ready;}
int DYYYTraceStoreLastError(void){return gStoreStats.last_errno;}
uint64_t DYYYTraceStoreWritten(void){return gStoreStats.written;}
DYYYTraceStoreStats DYYYTraceStoreGetStats(void){return gStoreStats;}
static unsigned gOrigCalls;static BOOL gOrigThrow,gOrigDecision=YES,gOrigForward=YES;
static void OrigRect(UIView *view,NSString *operation,CGRect r);
static void OrigPoint(UIView *view,CGPoint p);
