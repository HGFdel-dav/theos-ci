#import <UIKit/UIKit.h>
#include <stdint.h>
#if defined(DYYY_LIVE_PREVIEW_DIAGNOSTICS) && DYYY_LIVE_PREVIEW_DIAGNOSTICS && defined(__ENVIRONMENT_IPHONE_OS_VERSION_MIN_REQUIRED__)
#define DYYY_PP_ENABLED 1
#ifdef __cplusplus
extern "C" {
#endif
FOUNDATION_EXPORT uint64_t DYYYPPBegin(UIView *view,const char *operation);
FOUNDATION_EXPORT void DYYYPPStage(UIView *view,uint64_t ticket,const char *stage);
FOUNDATION_EXPORT void DYYYPPEnd(UIView *view,uint64_t ticket);
FOUNDATION_EXPORT void DYYYPPBindStage(UIView *cell,id model,BOOL reuse,const char *stage);
FOUNDATION_EXPORT void DYYYPPBoundary(UIView *view,const char *stage);
FOUNDATION_EXPORT void DYYYPPStageEvent(const char *event,UIView *view,UIView *other,CGRect rect,double a,double b);
FOUNDATION_EXPORT void DYYYPPMark(const char *event,UIView *view,UIView *other,CGRect rect,double a,double b);
FOUNDATION_EXPORT void DYYYPPAction(UIControl *control,SEL action,id target,const char *stage);
FOUNDATION_EXPORT void DYYYPPTouch(UIWindow *window,UIEvent *event,const char *stage);
FOUNDATION_EXPORT void DYYYPPLifecycle(UIView *view,const char *stage);
FOUNDATION_EXPORT void DYYYCarrierEvidenceSetPage(UIView *page);
FOUNDATION_EXPORT void DYYYCarrierEvidenceTree(UIView *root,UIView *page,const char *reason);
FOUNDATION_EXPORT void DYYYCarrierEvidenceTouchBegin(UIWindow *window,UIEvent *event);
FOUNDATION_EXPORT void DYYYCarrierEvidenceTouchEnd(UIWindow *window,UIEvent *event);
FOUNDATION_EXPORT void DYYYCarrierEvidenceHitTest(UIView *view,CGPoint point,UIEvent *event,UIView *hit);
FOUNDATION_EXPORT void DYYYCarrierEvidenceAction(UIControl *control,SEL action,id target,const char *stage);
#ifdef __cplusplus
}
#endif
#define DYYY_PP_BEGIN(view,op) uint64_t dyyyPPTicket=DYYYPPBegin((UIView *)(view),op)
#define DYYY_PP_NATIVE(view) DYYYPPStage((UIView *)(view),dyyyPPTicket,"after-native")
#define DYYY_PP_END(view) DYYYPPEnd((UIView *)(view),dyyyPPTicket)
#define DYYY_PP_BIND_STAGE(cell,model,reuse,stage) DYYYPPBindStage((UIView *)(cell),model,reuse,stage)
#define DYYY_PP_BOUNDARY(view,stage) DYYYPPBoundary((UIView *)(view),stage)
#define DYYY_PP_STAGE_EVENT(event,view,other,rect,a,b) DYYYPPStageEvent(event,(UIView *)(view),(UIView *)(other),rect,a,b)
#define DYYY_PP_MARK(event,view,other,rect,a,b) DYYYPPMark(event,(UIView *)(view),(UIView *)(other),rect,a,b)
#else
#define DYYY_PP_ENABLED 0
#define DYYY_PP_BEGIN(view,op) do {} while(0)
#define DYYY_PP_NATIVE(view) do {} while(0)
#define DYYY_PP_END(view) do {} while(0)
#define DYYY_PP_BIND_STAGE(cell,model,reuse,stage) do {} while(0)
#define DYYY_PP_BOUNDARY(view,stage) do {} while(0)
#define DYYY_PP_STAGE_EVENT(event,view,other,rect,a,b) do {} while(0)
#define DYYY_PP_MARK(event,view,other,rect,a,b) do {} while(0)
static inline void DYYYPPAction(UIControl *control,SEL action,id target,const char *stage) {(void)control;(void)action;(void)target;(void)stage;}
static inline void DYYYPPTouch(UIWindow *window,UIEvent *event,const char *stage) {(void)window;(void)event;(void)stage;}
static inline void DYYYPPLifecycle(UIView *view,const char *stage) {(void)view;(void)stage;}
static inline void DYYYCarrierEvidenceSetPage(UIView *page) {(void)page;}
static inline void DYYYCarrierEvidenceTree(UIView *root,UIView *page,const char *reason) {(void)root;(void)page;(void)reason;}
static inline void DYYYCarrierEvidenceTouchBegin(UIWindow *window,UIEvent *event) {(void)window;(void)event;}
static inline void DYYYCarrierEvidenceTouchEnd(UIWindow *window,UIEvent *event) {(void)window;(void)event;}
static inline void DYYYCarrierEvidenceHitTest(UIView *view,CGPoint point,UIEvent *event,UIView *hit) {(void)view;(void)point;(void)event;(void)hit;}
static inline void DYYYCarrierEvidenceAction(UIControl *control,SEL action,id target,const char *stage) {(void)control;(void)action;(void)target;(void)stage;}
#endif
