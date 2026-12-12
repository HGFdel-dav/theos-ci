// Host replay only; Foundation/CoreGraphics do not provide UIKit timing or display.
#ifdef __APPLE__
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <objc/runtime.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
typedef struct {CGFloat top,left,bottom,right;} UIEdgeInsets;
static const UIEdgeInsets UIEdgeInsetsZero={0,0,0,0};
static BOOL UIEdgeInsetsEqualToEdgeInsets(UIEdgeInsets a,UIEdgeInsets b){return a.top==b.top&&a.left==b.left&&a.bottom==b.bottom&&a.right==b.right;}
#else
// Test adapters only: GNU Objective-C host, no UIKit / iOS execution.
#include <objc/runtime.h>
#include <objc/message.h>
#include <objc/NXConstStr.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
typedef double CGFloat; typedef unsigned long NSUInteger; typedef long NSInteger;
typedef struct {CGFloat x,y;} CGPoint;
typedef struct {CGFloat width,height;} CGSize;
typedef struct {CGPoint origin;CGSize size;} CGRect;
typedef struct {CGFloat a,b,c,d,tx,ty;} CGAffineTransform;
typedef struct {CGFloat top,left,bottom,right;} UIEdgeInsets;
static const CGPoint CGPointZero={0,0}; static const CGSize CGSizeZero={0,0};
static const CGRect CGRectZero={{0,0},{0,0}},CGRectNull={{INFINITY,INFINITY},{0,0}};
static const CGAffineTransform CGAffineTransformIdentity={1,0,0,1,0,0};
static const UIEdgeInsets UIEdgeInsetsZero={0,0,0,0};
#define MAX(a,b) ((a)>(b)?(a):(b))
#define MIN(a,b) ((a)<(b)?(a):(b))
static CGPoint CGPointMake(double a,double b){return (CGPoint){a,b};}
static CGSize CGSizeMake(double a,double b){return (CGSize){a,b};}
static CGRect CGRectMake(double a,double b,double c,double d){return (CGRect){{a,b},{c,d}};}
static double CGRectGetMaxX(CGRect r){return r.origin.x+r.size.width;}
static double CGRectGetMaxY(CGRect r){return r.origin.y+r.size.height;}
static double CGRectGetMinY(CGRect r){return r.origin.y;}
static double CGRectGetMidY(CGRect r){return r.origin.y+r.size.height/2;}
static double CGRectGetMidX(CGRect r){return r.origin.x+r.size.width/2;}
static BOOL CGRectIsNull(CGRect r){return isinf(r.origin.x);}
static BOOL CGRectIsEmpty(CGRect r){return r.size.width<=0||r.size.height<=0||CGRectIsNull(r);}
static BOOL CGRectEqualToRect(CGRect a,CGRect b){return a.origin.x==b.origin.x&&a.origin.y==b.origin.y&&a.size.width==b.size.width&&a.size.height==b.size.height;}
static BOOL CGRectIntersectsRect(CGRect a,CGRect b){return !CGRectIsEmpty(a)&&!CGRectIsEmpty(b)&&a.origin.x<b.origin.x+b.size.width&&b.origin.x<a.origin.x+a.size.width&&a.origin.y<b.origin.y+b.size.height&&b.origin.y<a.origin.y+a.size.height;}
static BOOL CGSizeEqualToSize(CGSize a,CGSize b){return a.width==b.width&&a.height==b.height;}
static BOOL UIEdgeInsetsEqualToEdgeInsets(UIEdgeInsets a,UIEdgeInsets b){return a.top==b.top&&a.left==b.left&&a.bottom==b.bottom&&a.right==b.right;}
static BOOL CGAffineTransformIsIdentity(CGAffineTransform t){return t.a==1&&t.b==0&&t.c==0&&t.d==1&&t.tx==0&&t.ty==0;}
#endif
typedef NSInteger UIInterfaceOrientation;
static BOOL UIInterfaceOrientationIsLandscape(NSInteger n){return n==3||n==4;}
@class UIView,UIViewController,UIWindow,DYYYFullscreenPlayerState;
#ifndef __APPLE__
@interface NSObject:Object
+ (id)new; + (Class)class; - (BOOL)isKindOfClass:(Class)c; - (BOOL)respondsToSelector:(SEL)s;
@end
@implementation NSObject
+ (id)new{return class_createInstance(self,0);} + (Class)class{return self;}
- (BOOL)isKindOfClass:(Class)c{for(Class k=object_getClass(self);k;k=class_getSuperclass(k))if(k==c)return YES;return NO;}
- (BOOL)respondsToSelector:(SEL)s{return class_respondsToSelector(object_getClass(self),s);}
@end
@compatibility_alias NSString NXConstantString;
@interface ReplayString:NXConstantString
+ (id)fromCString:(const char *)s;
@end
@implementation ReplayString
+ (id)fromCString:(const char *)s {ReplayString *v=class_createInstance(self,0);v->c_string=strdup(s);v->len=(unsigned)strlen(s);return v;}
@end
#include <stdarg.h>
@interface NXConstantString(ReplayFormatting)
- (BOOL)isEqualToString:(NSString *)s;
+ (id)stringWithFormat:(NSString *)format,...;
@end
@implementation NXConstantString(ReplayFormatting)
- (BOOL)isEqualToString:(NSString *)s {return s&&strcmp([self cString],[s cString])==0;}
+ (id)stringWithFormat:(NSString *)f,... {
 va_list ap;va_start(ap,f);id rect=va_arg(ap,id);int enabled=va_arg(ap,int),blur=va_arg(ap,int);va_end(ap);
 char b[512];snprintf(b,sizeof(b),"%s/%d/%d",[rect cString],enabled,blur);return [ReplayString fromCString:b];
}
@end
static NSString *NSStringFromCGRect(CGRect r){char b[256];snprintf(b,sizeof(b),"%.9g,%.9g,%.9g,%.9g",r.origin.x,r.origin.y,r.size.width,r.size.height);return [ReplayString fromCString:b];}
typedef struct {NSUInteger state;id *itemsPtr;NSUInteger *mutationsPtr;NSUInteger extra[5];} NSFastEnumerationState;
@interface NSArray:NSObject { @public id _items[32];NSUInteger _count,_mutation; }
+ (id)arrayWithObjects:(const id[])o count:(NSUInteger)n;
- (void)addObject:(id)o;
- (NSArray *)allObjects;
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)s objects:(id *)buffer count:(NSUInteger)n;
@end
@implementation NSArray
+ (id)arrayWithObjects:(const id[])o count:(NSUInteger)n {NSArray *a=[self new];a->_count=n;for(NSUInteger i=0;i<n;i++)a->_items[i]=o[i];return a;}
- (void)addObject:(id)o{for(NSUInteger i=0;i<_count;i++)if(_items[i]==o)return;if(o&&_count<32)_items[_count++]=o;}
- (NSArray *)allObjects{return self;}
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)s objects:(id *)b count:(NSUInteger)n {if(s->state)return 0;s->state=1;s->itemsPtr=_items;s->mutationsPtr=&_mutation;return _count;}
@end
#else
static NSString *NSStringFromCGRect(CGRect r){return [NSString stringWithFormat:@"%.9g,%.9g,%.9g,%.9g",r.origin.x,r.origin.y,r.size.width,r.size.height];}
@interface NSArray(ReplayObjects)
- (NSArray *)allObjects;
@end
@implementation NSArray(ReplayObjects)
- (NSArray *)allObjects{return self;}
@end
#endif
#ifndef __APPLE__
static Class NSClassFromString(NSString *s){return objc_getClass([s cString]);}
#endif
static id ReplayCollection(void){
#ifdef __APPLE__
 return [NSMutableArray new];
#else
 return [NSArray new];
#endif
}

static BOOL gMain=YES,gFS=YES,gComment=NO,gBlur=NO;
static BOOL DYYYGetBool(NSString *s){const char *c=[s cString];return strstr(c,"CommentBlur")?gBlur:gFS;}
@interface ReplayThread:NSObject
+ (BOOL)isMainThread;
@end
@implementation ReplayThread
+ (BOOL)isMainThread{return gMain;}
@end
#define NSThread ReplayThread
@interface UIWindowScene:NSObject { NSInteger _orientation; }
@property NSInteger interfaceOrientation;
@end
@implementation UIWindowScene
@synthesize interfaceOrientation=_orientation;
@end
@protocol UIViewControllerTransitionCoordinator
@property(readonly) CGAffineTransform targetTransform;
@end
@interface Transition:NSObject<UIViewControllerTransitionCoordinator> {CGAffineTransform _target;}
@property CGAffineTransform targetTransform;
@end
@implementation Transition
@synthesize targetTransform=_target;
@end
@interface UIView:NSObject {
 @public CGRect _frame,_bounds; CGPoint _center; CGAffineTransform _transform;
 UIView *_superview; UIWindow *_window; UIViewController *_controller;
 NSUInteger _writes,_reentry,_origCalls,_needsLayout; BOOL _reenter,_throwWrite,_hidden;
}
@property CGRect frame; @property CGRect bounds; @property CGPoint center;
@property CGAffineTransform transform; @property(assign) UIView *superview;
@property(assign) UIWindow *window; @property(assign) UIViewController *testController;
@property BOOL hidden;
- (BOOL)isDescendantOfView:(UIView *)v;
- (CGRect)convertRect:(CGRect)r toView:(UIView *)v;
- (CGRect)convertRect:(CGRect)r fromView:(UIView *)v;
- (void)setNeedsLayout;
@end
@interface UIWindow:UIView { UIEdgeInsets _safe; UIWindowScene *_scene; }
@property UIEdgeInsets safeAreaInsets; @property(assign) UIWindowScene *windowScene;
@end
@interface UIViewController:NSObject {
 UIView *_view; UIViewController *_parent; id<UIViewControllerTransitionCoordinator> _transition;
 BOOL _eligible,_recommended,_image; UIView *_content,*_bar; NSString *_refer;
}
@property(assign) UIView *viewIfLoaded; @property(assign) UIViewController *parentViewController;
@property(assign) id<UIViewControllerTransitionCoordinator> transitionCoordinator;
@property BOOL eligible; @property BOOL recommended; @property BOOL image;
@property(assign) UIView *contentView; @property(assign) UIView *activeBottomBar; @property(assign) NSString *referString;
@end
@implementation UIViewController
@synthesize viewIfLoaded=_view,parentViewController=_parent,transitionCoordinator=_transition,eligible=_eligible,recommended=_recommended,image=_image,contentView=_content,activeBottomBar=_bar,referString=_refer;
@end
@compatibility_alias AWEDPlayerViewController_Merge UIViewController;
@compatibility_alias AWEAwemeDetailTableViewController UIViewController;
@implementation UIWindow
@synthesize safeAreaInsets=_safe,windowScene=_scene;
@end
static UIWindow *gActiveWindow;
@interface DYYYUtils:NSObject
+ (UIWindow *)getActiveWindow;
+ (UIViewController *)firstAvailableViewControllerFromView:(UIView *)v;
@end
@implementation DYYYUtils
+ (UIWindow *)getActiveWindow{return gActiveWindow;}
+ (UIViewController *)firstAvailableViewControllerFromView:(UIView *)v {
 for(NSUInteger i=0;v&&i<32;i++,v=v.superview)if(v.testController)return v.testController;
 return nil;
}
@end
#ifndef __APPLE__
// GNU runtime does not implement Apple associated objects; this map is test-only.
typedef struct {id object;SEL selector;id value;} TestAssoc;
static TestAssoc gAssoc[2048];static NSUInteger gAssocCount;
static id objc_getAssociatedObject(id o,SEL s) {
 if(!o)return nil;
 for(NSUInteger i=0;i<gAssocCount;i++)if(gAssoc[i].object==o&&sel_isEqual(gAssoc[i].selector,s))return gAssoc[i].value;
 return nil;
}
static void objc_setAssociatedObject(id o,SEL s,id value,int policy) {
 for(NSUInteger i=0;i<gAssocCount;i++)if(gAssoc[i].object==o&&sel_isEqual(gAssoc[i].selector,s)){gAssoc[i].value=value;return;}
 if(gAssocCount>=2048)abort();gAssoc[gAssocCount++]=(TestAssoc){o,s,value};
}
#define OBJC_ASSOCIATION_RETAIN_NONATOMIC 1
#define OBJC_ASSOCIATION_COPY_NONATOMIC 3
#endif
static NSArray *gInteractions,*gTabBars,*gPlayers;
// Production geometry, state and coordinator method declarations are generated below.
/* PRODUCTION_CLASSES */
/* PRODUCTION_METHODS */
@implementation UIView
@synthesize bounds=_bounds,center=_center,transform=_transform,superview=_superview,window=_window,testController=_controller;
- (CGRect)frame{return _frame;}
- (void)setFrame:(CGRect)r {
 _writes++;
 if(_throwWrite){_throwWrite=NO;@throw [NSObject new];}
 // Self-applied table mutations still go through the real production frame interceptor.
 r=[DYYYFullscreenCoordinator frameForInteractionView:self proposed:r];
 _frame=r;_bounds.size=r.size;_center=CGPointMake(CGRectGetMidX(r),CGRectGetMidY(r));
 if(_reenter&&!_reentry){_reentry++;_origCalls++;[DYYYFullscreenCoordinator layoutFeedTable:self bottomBarHeight:83];_reentry--;}
}
- (BOOL)isDescendantOfView:(UIView *)other {
 for(UIView *p=self;p;p=p.superview)if(p==other)return YES;return NO;
}
- (void)setNeedsLayout{_needsLayout++;}
- (BOOL)hidden{return _hidden;} - (void)setHidden:(BOOL)v{_hidden=v;}
- (CGRect)convertRect:(CGRect)r toView:(UIView *)other {
 for(UIView *v=self;v&&v.superview;v=v.superview){r.origin.x+=v.frame.origin.x-v.bounds.origin.x;r.origin.y+=v.frame.origin.y-v.bounds.origin.y;}
 for(UIView *v=other;v&&v.superview;v=v.superview){r.origin.x-=v.frame.origin.x-v.bounds.origin.x;r.origin.y-=v.frame.origin.y-v.bounds.origin.y;}
 return r;
}
- (CGRect)convertRect:(CGRect)r fromView:(UIView *)other{return [other convertRect:r toView:self];}
@end
static NSUInteger checks,failures;
#define CHECK(condition,label) do{checks++;if(!(condition)){failures++;fprintf(stderr,"FAIL %s line=%d\n",label,__LINE__);}}while(0)
static UIView *MakeView(CGRect r,UIView *parent,UIWindow *win) {
 UIView *v=[UIView new];v->_frame=r;v->_bounds=(CGRect){CGPointZero,r.size};v.transform=CGAffineTransformIdentity;
 v.superview=parent;v.window=win;return v;
}
static UIWindow *MakeWindow(double w,double h) {
 UIWindow *v=[UIWindow new];v->_frame=CGRectMake(0,0,w,h);v->_bounds=v->_frame;v.transform=CGAffineTransformIdentity;v.window=v;
 v.safeAreaInsets=(UIEdgeInsets){47,0,34,0};v.windowScene=[UIWindowScene new];v.windowScene.interfaceOrientation=w>h?3:1;gActiveWindow=v;return v;
}
static UIViewController *MakeController(UIView *v) {
 UIViewController *c=[UIViewController new];c.viewIfLoaded=v;c.eligible=YES;c.recommended=YES;v.testController=c;return c;
}
static void SeedClosed(UIView *v,DYYYFullscreenPlayerState *s,double height) {
 s.layoutWindow=v.window;s.layoutWindowSize=v.window.bounds.size;s.layoutSafeArea=v.window.safeAreaInsets;
 s.closedInteractionSize=CGSizeMake(v.frame.size.width,height);s.closedInteractionParent=v.superview;
 s.closedInteractionParentBounds=v.superview.bounds;s.normalWindow=v.window;
}
