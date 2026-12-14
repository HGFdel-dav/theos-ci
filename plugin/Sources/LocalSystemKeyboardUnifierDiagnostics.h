#pragma once
#include <stdint.h>
#include <stdbool.h>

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
    LKUSnapshotReady, LKUFileAbsent
} LKUDiagEvent;

// Fold only receipts, never infer execution from a Settings write.
typedef struct {
    uint64_t revision, flags;
    int error;
    bool runtime, keyboard, saved;
} LKUHistory;
static inline bool LKUMatched(LKUHistory h,uint64_t current){
    return current && h.revision==current && !h.error;
}
static inline void LKUFold(LKUHistory *h,unsigned code,uint64_t rev,uint64_t current){
    if(code>LKUFileAbsent)return;
    if(code==LKUConfigSaved){h->saved=rev && rev==current; return;}
    h->runtime=true;
    if(code==LKULoad || code==LKUForeground || code==LKUNotice){
        h->revision=0; h->flags=0; h->error=0; h->keyboard=false; return;
    }
    if(code==LKUKeyboardShown)h->keyboard=true;
    if(code==LKUPathError || code==LKUReadError || code==LKUSchemaError || code==LKUFileAbsent){
        h->revision=0; h->flags=0; h->error=(int)code; return;
    }
    if(code==LKUSnapshotReady){
        if(h->revision!=rev)h->flags=0;
        h->revision=rev; h->error=0; return;
    }
    if(rev && rev==h->revision && rev==current)h->flags|=UINT64_C(1)<<code;
}
#ifdef __cplusplus
extern "C" {
#endif
void LKUAcknowledge(uint64_t revision);
int LKUHealth(void);
int LKUStorage(void);
void LKUReport(LKUDiagEvent event);
#ifdef __cplusplus
}
#endif

