#include "DYYYPlaybackLayoutDiagnostic.h"
extern "C" void dyyy_cpp_api_smoke(UIView *view, UIViewController *controller) {
    DYYYPlaybackDiagScope scope = {};
    DYYYPlaybackDiagBegin(&scope, view, controller, 1);
    DYYYPlaybackDiagFinish(&scope);
}
