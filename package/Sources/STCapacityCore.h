// SPDX-License-Identifier: MIT
// Monotonic config increase only. No allocation, decrease or rollback.
#ifndef ST_CAPACITY_CORE_H
#define ST_CAPACITY_CORE_H
#include "STSwapIdentityCore.h"
typedef enum { STCapNone=0,STCapPending,STCapVerified,STCapUnknown } STCapPhase;
typedef struct { STCapPhase phase;uint32_t before,after,previousAfter; } STCapRecord;
typedef enum {
    STCapInvalid=0,STCapUnchanged,STCapPlanned,STCapDecreaseDeferred,
    STCapRestoreDeferred,STCapPriorUnknown,STCapConflict,STCapCanceled,
    STCapReadFailed,STCapNotAllowed,STCapIntentFailed,STCapDispatchRefused,
    STCapResultUnknown,STCapApplied,STCapStoreFailed
} STCapState;
typedef struct { bool submitted;int result; } STCapDispatch;
typedef struct {
    bool (*observe)(void *,STSIObservation *);
    bool (*allowed)(void *,uint32_t);
    bool (*canceled)(void *);
    bool (*persist)(void *,const STCapRecord *);
    STCapDispatch (*increase)(void *,const STSIObservation *,uint32_t);
    void *context;
} STCapOps;
typedef struct {
    STCapState state;unsigned attempts;int primitiveResult;
    bool hasBefore,hasAfter,canceledAfter;
    STSIObservation before,after;
} STCapResult;
static inline bool STCapRecordValid(STCapRecord r) {
    if(r.phase==STCapNone)return !r.before&&!r.after&&!r.previousAfter;
    return r.phase>=STCapPending&&r.phase<=STCapUnknown&&r.before>=1&&r.before<r.after&&r.after<=32&&
        (!r.previousAfter||(r.previousAfter>r.before&&r.previousAfter<r.after));
}
static inline bool STCapObservationValid(const STSIObservation *v) {
    return v&&v->configAddress>=STSI_CONFIG&&v->configAddress-STSI_CONFIG<=UINT64_C(0x100000000)&&
        !((v->configAddress-STSI_CONFIG)&0x3fff)&&v->activeAddress==v->configAddress+4&&
        v->configRaw>=1&&v->configRaw<=32&&v->active<=v->configRaw&&
        v->segmentBytes&&v->segmentBytes<=(UINT64_C(128)<<20);
}
static inline STCapResult STCapRun(uint32_t requested,bool restoring,bool dry,STCapRecord old,const STCapOps *ops) {
    STCapResult r={0};r.state=STCapInvalid;
    if(!ops||!ops->observe||!ops->allowed||!ops->canceled||!ops->persist||!ops->increase||
       !STCapRecordValid(old)||(!restoring&&(requested<1||requested>32)))return r;
    if(restoring){r.state=old.phase==STCapNone?STCapUnchanged:STCapRestoreDeferred;return r;}
    if(ops->canceled(ops->context)){r.state=STCapCanceled;return r;}
    // Unknown includes a durable intent whose process exited before dispatch.
    // Neither an equal sample nor a new requested size licenses a replay.
    if(old.phase==STCapPending||old.phase==STCapUnknown){r.state=STCapPriorUnknown;return r;}
    if(!ops->observe(ops->context,&r.before)||!STCapObservationValid(&r.before)){r.state=STCapReadFailed;return r;}
    r.hasBefore=true;
    if(old.phase==STCapVerified&&r.before.configRaw!=old.after){r.state=STCapConflict;return r;}
    if(requested<r.before.configRaw){r.state=STCapDecreaseDeferred;return r;}
    if(ops->canceled(ops->context)){r.state=STCapCanceled;return r;}
    if(requested==r.before.configRaw){r.state=STCapUnchanged;return r;}
    if(dry){r.state=STCapPlanned;return r;}
    if(!ops->allowed(ops->context,requested)){r.state=STCapNotAllowed;return r;}
    STCapRecord next={STCapPending,old.phase==STCapNone?r.before.configRaw:old.before,requested,
        old.phase==STCapNone?0:old.after};
    if(!ops->persist(ops->context,&next)){r.state=STCapIntentFailed;return r;}
    STSIObservation last={0};STCapDispatch dispatch={0};
    if(!ops->canceled(ops->context)&&ops->allowed(ops->context,requested)&&
       ops->observe(ops->context,&last)&&STCapObservationValid(&last)&&
       last.configAddress==r.before.configAddress&&last.configRaw==r.before.configRaw&&
       last.segmentBytes==r.before.segmentBytes&&
       !ops->canceled(ops->context)&&ops->allowed(ops->context,requested))
        dispatch=ops->increase(ops->context,&last,requested);
    if(!dispatch.submitted) {
        // No kernel writer called: restore metadata only, keeping the previous
        // confirmed increase. Failed persistence leaves the durable intent.
        r.state=ops->persist(ops->context,&old)?STCapDispatchRefused:STCapStoreFailed;
        return r;
    }
    r.attempts=1;r.primitiveResult=dispatch.result;
    r.hasAfter=ops->observe(ops->context,&r.after)&&STCapObservationValid(&r.after);
    bool verified=dispatch.result==0&&r.hasAfter&&r.after.configRaw==requested&&
        r.after.configAddress==r.before.configAddress&&r.after.segmentBytes==r.before.segmentBytes;
    next.phase=verified?STCapVerified:STCapUnknown;
    r.canceledAfter=ops->canceled(ops->context);
    r.state=verified&&!r.canceledAfter?STCapApplied:STCapResultUnknown;
    if(!ops->persist(ops->context,&next))r.state=STCapStoreFailed;
    return r;
}
#endif
