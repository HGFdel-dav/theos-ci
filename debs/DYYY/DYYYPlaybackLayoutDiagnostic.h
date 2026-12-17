#ifndef DYYY_PLAYBACK_LAYOUT_DIAGNOSTIC_H
#define DYYY_PLAYBACK_LAYOUT_DIAGNOSTIC_H
#import <UIKit/UIKit.h>
#include "DYYYPlaybackLayoutDiagnosticCore.h"
typedef struct DYYYPlaybackDiagScope {
 struct DYYYPlaybackDiagScope *previous;
 __weak UIView *view;
 __weak UIWindow *window;
 D30Record record;
 unsigned active,slot;
} DYYYPlaybackDiagScope;
#ifdef __cplusplus
extern "C" {
#endif
/* Diagnostics never own views, change geometry or choose product branches. */
void DYYYPlaybackDiagBegin(DYYYPlaybackDiagScope *,UIView *,UIViewController *,unsigned);
void DYYYPlaybackDiagBeginControllerRole(DYYYPlaybackDiagScope *,UIViewController *,unsigned);
void DYYYPlaybackDiagBeginController(DYYYPlaybackDiagScope *,UIViewController *);
void DYYYPlaybackDiagRoute(DYYYPlaybackDiagScope *,unsigned);
void DYYYPlaybackDiagProposal(DYYYPlaybackDiagScope *,CGRect);
void DYYYPlaybackDiagForward(DYYYPlaybackDiagScope *,CGRect);
void DYYYPlaybackDiagGuideReached(DYYYPlaybackDiagScope *);
void DYYYPlaybackDiagCurrentRoute(unsigned);
void DYYYPlaybackDiagCurrentProposal(CGRect);
void DYYYPlaybackDiagFlag(unsigned);
void DYYYPlaybackDiagNative(unsigned,UIView *);
CGFloat DYYYPlaybackDiagHeight(UIView *,unsigned,CGFloat);
void DYYYPlaybackDiagBar(UIView *,unsigned);
void DYYYPlaybackDiagObserve(UIView *,unsigned);
void DYYYPlaybackDiagObserveOwned(UIView *,UIViewController *,unsigned);
BOOL DYYYPlaybackDiagCanProbeSlider(void);
void DYYYPlaybackDiagSliderValue(id,id);
void DYYYPlaybackDiagSource(NSString *);
NSString *DYYYPlaybackDiagSourceValue(NSString *);
void DYYYPlaybackDiagFinish(DYYYPlaybackDiagScope *);
void DYYYPlaybackDiagDetailSetFrame(UIView *,CGRect);
#ifdef __cplusplus
}
#endif
#endif
