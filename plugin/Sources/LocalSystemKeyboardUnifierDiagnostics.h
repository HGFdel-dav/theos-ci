#pragma once

// The existing gesture engine owns LKUEvent. Keep this ABI distinct.
typedef enum {
    LKULoad = 0, LKUConfigOK, LKUPathError, LKUReadError, LKUSchemaError,
    LKUEnabled, LKUDisabled, LKUSymbolsOn, LKUSymbolsOff, LKUNotice,
    LKUForeground, LKUKeyboardShown, LKULayoutMissing, LKULayoutReady,
    LKULayoutHit, LKURenderMissing, LKURenderReady, LKURenderHit,
    LKUTouchMissing, LKUTouchReady, LKUEventMissing, LKUEventReady,
    LKUHoldMissing, LKUHoldReady, LKUAppearanceMissing, LKUAppearanceReady,
    LKURetryLimit, LKUInputSkipped, LKUPlaneSkipped, LKUQwerty,
    LKUGeometryMissing, LKUOverlayAttached, LKUGestureReady, LKUHapticReady,
    LKUGestureOff, LKUHapticOff, LKUFactoryMissing, LKUFactoryHit,
    LKUViewMissing, LKUViewReady, LKUConfigSaved,
    LKUSnapshotReady
} LKUDiagEvent;

#ifdef __cplusplus
extern "C" {
#endif
void LKUReport(LKUDiagEvent event);
#ifdef __cplusplus
}
#endif

