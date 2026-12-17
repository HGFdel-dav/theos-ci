#include "DYYYPlaybackLayoutDiagnostic.h"
void dyyy_api_smoke(UIView *v, UIViewController *vc, NSString *s, id obj) {
    DYYYPlaybackDiagScope scope = {0};
    CGRect rect = {{0,0},{1,1}};
    DYYYPlaybackDiagBegin(&scope,v,vc,1);
    DYYYPlaybackDiagBeginControllerRole(&scope,vc,1);
    DYYYPlaybackDiagBeginController(&scope,vc);
    DYYYPlaybackDiagRoute(&scope,1);
    DYYYPlaybackDiagProposal(&scope,rect);
    DYYYPlaybackDiagForward(&scope,rect);
    DYYYPlaybackDiagGuideReached(&scope);
    DYYYPlaybackDiagCurrentRoute(1);
    DYYYPlaybackDiagCurrentProposal(rect);
    DYYYPlaybackDiagFlag(1);
    DYYYPlaybackDiagNative(1,v);
    (void)DYYYPlaybackDiagHeight(v,1,1);
    DYYYPlaybackDiagBar(v,1);
    DYYYPlaybackDiagObserve(v,1);
    DYYYPlaybackDiagObserveOwned(v,vc,1);
    DYYYPlaybackDiagSliderValue(obj,obj);
    DYYYPlaybackDiagSource(s);
    DYYYPlaybackDiagFinish(&scope);
}
