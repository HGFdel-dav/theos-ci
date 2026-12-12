#import <UIKit/UIKit.h>
#include <stdint.h>
NS_ASSUME_NONNULL_BEGIN
#ifdef __cplusplus
extern "C" {
#endif
/* All APIs fail closed for tracing only. They never change layout or retain a view. */
FOUNDATION_EXPORT BOOL DYYYRotationTraceEnabled(void);
FOUNDATION_EXPORT BOOL DYYYRotationTraceActive(void);
FOUNDATION_EXPORT uint64_t DYYYRotationTraceBegin(UIViewController *controller,CGSize target,id<UIViewControllerTransitionCoordinator> _Nullable coordinator);
FOUNDATION_EXPORT void DYYYRotationTraceBound(UIViewController *controller,uint64_t epoch,BOOL accepted);
FOUNDATION_EXPORT void DYYYRotationTraceEnd(UIViewController * _Nullable controller,uint64_t epoch,BOOL cancelled);
FOUNDATION_EXPORT void DYYYRotationTraceLeave(UIViewController *controller);
FOUNDATION_EXPORT void DYYYRotationTraceContainer(UIView *container,UIView * _Nullable media,NSString *phase,NSInteger orientation);
FOUNDATION_EXPORT uint64_t DYYYRotationTraceBefore(UIView *view,NSString *operation,CGRect proposal);
FOUNDATION_EXPORT void DYYYRotationTraceAfter(UIView *view,uint64_t ticket,BOOL returned);
/* Only a matching TTPlayerView2 setter's thread-local ticket can observe this. */
FOUNDATION_EXPORT void DYYYRotationTraceForward(UIView *view,NSString *operation,CGRect outgoing,NSString *reason);
FOUNDATION_EXPORT CGRect DYYYRotationTraceRect(UIView *view,NSString *operation,CGRect outgoing,NSString *reason);
FOUNDATION_EXPORT CGPoint DYYYRotationTracePoint(UIView *view,CGPoint outgoing,NSString *reason);
#ifdef __cplusplus
}
#endif
NS_ASSUME_NONNULL_END
