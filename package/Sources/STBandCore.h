// SPDX-License-Identifier: MIT
// Portable production decisions + write-ahead ordering. No native syscalls.
#pragma once
#include "STMaintenanceScanCore.h"
#include "STSafetyCore.h"
#include <errno.h>

enum { STB_MAX_PIDS=4096, STB_MAX_RECORDS=32, STB_MAX_PROTECTED=8,
       STB_MAX_MUTATIONS=8, STB_MAX_SELECTED=128, STB_MAX_PLIST_READS=128 };
// Main remains the zero/default kind for existing callers. Keyboard eligibility
// is a separate proof supplied only after validating both Info dictionaries.
typedef enum { STBKindMain=0, STBKindKeyboard=1, STBKindIneligible=2 } STBKind;
static inline bool STBTakePlistReads(unsigned *used,unsigned needed) {
    if(!used||*used>STB_MAX_PLIST_READS||needed>STB_MAX_PLIST_READS-*used)return false;
    *used+=needed;return true;
}
enum { STB_FROZEN=0x02, STB_TRACKED=0x08, STB_PUBLIC_STATES=0x7f,
       STB_APPLICATION=0x1000000, STB_APPLEDAEMON=0x20000, STB_INEXIT=4 };
typedef enum { STBNew, STBActive, STBPendingEnable, STBUncertainEnable,
    STBEnableFailed, STBNotSubmitted, STBPendingDisable, STBUncertainDisable,
    STBDisableFailed } STBPhase;
typedef enum { STBSkip, STBApply, STBClear, STBForget, STBDefer } STBAction;
typedef enum { STBReady, STBUnselected, STBExited, STBIdentityConflict,
    STBQueryFailed, STBSystem, STBExtension, STBForeground, STBAlreadyHigh,
    STBFrozen, STBTracked, STBUnknownState, STBRecorded, STBUncertain,
    STBCanceled, STBNotRoot, STBUnsupported, STBMasterOff, STBCapacity,
    STBKeyboardIdentity, STBKeyboardFlags } STBReason;
typedef struct {
    bool exists, sameIdentity, thirdParty, mainApp, target, root, canceled;
    bool enabled, selected, master, capacity;
    int queryError, priority;
    uint32_t state;
    STBPhase phase;
    STBKind kind;
    bool keyboardIdentity, application;
} STBInput;
static inline bool STBEligible(STBInput v) {
    if(v.kind==STBKindMain)return v.mainApp;
    return v.kind==STBKindKeyboard&&!v.mainApp&&v.keyboardIdentity&&v.application;
}
typedef struct { STBAction action; STBReason reason; } STBDecision;
static inline STBDecision STBDecide(STBInput v) {
#define STB_DECIDE(a,r) return (STBDecision){a,r}
    if(!v.target)STB_DECIDE(STBDefer,STBUnsupported);
    if(v.canceled)STB_DECIDE(STBDefer,STBCanceled);
    if(!v.root)STB_DECIDE(STBDefer,STBNotRoot);
    if(v.queryError==ESRCH)STB_DECIDE(STBForget,STBExited);
    if(!v.sameIdentity)STB_DECIDE(STBDefer,STBIdentityConflict);
    if(v.queryError)STB_DECIDE(STBDefer,STBQueryFailed);
    if(!v.exists)STB_DECIDE(STBDefer,STBQueryFailed);
    if(v.state&~STB_PUBLIC_STATES)STB_DECIDE(STBDefer,STBUnknownState);
    if(v.kind==STBKindKeyboard) {
        if(!v.keyboardIdentity||v.mainApp)STB_DECIDE(STBDefer,STBKeyboardIdentity);
        if(!v.application)STB_DECIDE(STBDefer,STBKeyboardFlags);
    }
    if(!v.thirdParty)STB_DECIDE(STBSkip,STBSystem);
    if(v.kind==STBKindMain) { if(!v.mainApp)STB_DECIDE(STBSkip,STBExtension); }
    else if(!STBEligible(v))STB_DECIDE(STBSkip,STBExtension);
    if(v.state&STB_FROZEN)STB_DECIDE(STBDefer,STBFrozen);
    if(v.state&STB_TRACKED)STB_DECIDE(STBDefer,STBTracked);
    if(v.phase==STBPendingDisable||v.phase==STBUncertainDisable||v.phase==STBDisableFailed)
        STB_DECIDE(STBDefer,STBUncertain); // no automatic repeat of a clear
    if(v.phase!=STBNew) {
        if(v.phase==STBEnableFailed||v.phase==STBNotSubmitted)
            STB_DECIDE(STBSkip,STBRecorded); // retain until exit, no periodic retry
        if(!v.enabled||!v.selected||!v.master)STB_DECIDE(STBClear,STBReady);
        if(v.phase!=STBActive)STB_DECIDE(STBDefer,STBUncertain);
        STB_DECIDE(STBSkip,STBRecorded);
    }
    if(!v.enabled||!v.selected)STB_DECIDE(STBSkip,STBUnselected);
    if(!v.master)STB_DECIDE(STBSkip,STBMasterOff);
    if(v.priority>=10)STB_DECIDE(STBSkip,STBForeground);
    if(v.priority<0||v.priority>ST_PRIORITY_MAX)STB_DECIDE(STBDefer,STBQueryFailed);
    if(v.priority>=ST_PROTECT_PRIORITY)STB_DECIDE(STBSkip,STBAlreadyHigh);
    if(!v.capacity)STB_DECIDE(STBDefer,STBCapacity);
    STB_DECIDE(STBApply,STBReady);
#undef STB_DECIDE
}
static inline const char *STBReasonName(STBReason reason) {
    static const char *const names[]={"ready","unselected","exited","identity-conflict",
        "query-failed","system","extension","foreground","already-high","frozen",
        "tracked","unknown-state","recorded-no-refresh","uncertain-no-replay",
        "canceled","root-required","target-unsupported","master-off","capacity",
        "keyboard-identity-unsupported","keyboard-application-flag-unsupported"};
    return (unsigned)reason<sizeof(names)/sizeof(*names)?names[reason]:"invalid";
}
static inline const char *STBErrorName(int error) {
    switch(error) {
        case 0:return "ok";case ESRCH:return "exited";
        case EPERM:case EACCES:return "permission-denied";
        case ESTALE:return "identity-conflict";case EPROTO:return "abi-or-query-invalid";
        case ECANCELED:return "canceled";case ENOTSUP:return "unsupported";
        case EBUSY:return "state-deferred";default:return "query-or-native-error";
    }
}
typedef struct {
    int (*check)(void *, bool); // recheck identity/state/permission, before AND after save
    bool (*saveIntent)(void *, bool);
    int (*submit)(void *, uint32_t, uint32_t); // native adapter supplies NULL,0
    int (*observe)(void *); // identity + query even when submit returned an error
    void *context;
} STBCallbacks;
typedef struct { bool intentSaved, attempted, accepted; int error, observationError; } STBRunResult;
// Native ESRCH alone is NOT proof that the observed PID generation exited.
static inline int STBReceiptError(STBRunResult r) {
    if(r.attempted&&r.error==ESRCH&&r.observationError!=ESRCH)
        return r.observationError ? r.observationError : EAGAIN;
    return r.error ? r.error : r.observationError;
}
static inline bool STBClearStillRequested(bool master,bool selected) {
    return !master || !selected;
}
static inline STBRunResult STBRun(const STBCallbacks *q,bool enable,bool dryRun) {
    STBRunResult r={false,false,false,EINVAL,0};
    if(!q||!q->check||!q->saveIntent||!q->submit||!q->observe)return r;
    r.error=q->check(q->context,enable);if(r.error||dryRun)return r;
    if(!q->saveIntent(q->context,enable)){r.error=EIO;return r;}
    r.intentSaved=true;
    r.error=q->check(q->context,enable);if(r.error)return r;
    r.attempted=true;r.error=q->submit(q->context,enable?14u:15u,enable?1u:0u);
    r.accepted=r.error==0;r.observationError=q->observe(q->context);
    return r;
}
