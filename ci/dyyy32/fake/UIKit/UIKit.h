#ifndef DYYY_HOST_FAKE_UIKIT_H
#define DYYY_HOST_FAKE_UIKIT_H
#include <Foundation/Foundation.h>
typedef double CGFloat;
typedef struct { CGFloat x,y; } CGPoint;
typedef struct { CGFloat width,height; } CGSize;
typedef struct { CGPoint origin; CGSize size; } CGRect;
typedef struct { CGFloat a,b,c,d,tx,ty; } CGAffineTransform;
static inline CGPoint CGPointMake(CGFloat x, CGFloat y){CGPoint p={x,y};return p;}
static inline CGFloat CGRectGetMidY(CGRect r){return r.origin.y+r.size.height/2.0;}
static inline BOOL CGAffineTransformIsIdentity(CGAffineTransform t){return t.a==1&&t.d==1&&t.b==0&&t.c==0&&t.tx==0&&t.ty==0;}
@class UIView, UIWindow, UIViewController, UIEvent;
@interface UIResponder : NSObject
@property(nonatomic,readonly) UIResponder *nextResponder;
@end
@interface UIView : UIResponder
@property(nonatomic) BOOL hidden;
@property(nonatomic) CGFloat alpha;
@property(nonatomic) CGAffineTransform transform;
@property(nonatomic) CGRect frame;
@property(nonatomic) CGRect bounds;
@property(nonatomic,readonly) UIWindow *window;
@property(nonatomic) UIView *superview;
@property(nonatomic,copy) NSArray<UIView *> *subviews;
- (CGRect)convertRect:(CGRect)rect toView:(UIView *)view;
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event;
@end
@interface UIWindow : UIView
@end
@interface UIScrollView : UIView
@end
@interface UIViewController : UIResponder
@property(nonatomic,readonly) UIView *viewIfLoaded;
@property(nonatomic,readonly) UIViewController *parentViewController;
@end
typedef void *dispatch_queue_t;
typedef void (^dispatch_block_t)(void);
void dispatch_async(dispatch_queue_t queue, dispatch_block_t block);
dispatch_queue_t dispatch_get_main_queue(void);
extern Class object_getClass(id object);
extern const char *class_getName(Class cls);
extern Class class_getSuperclass(Class cls);
#endif
