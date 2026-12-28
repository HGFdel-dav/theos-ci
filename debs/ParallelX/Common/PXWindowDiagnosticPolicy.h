#pragma once
#include <stdbool.h>
#include <stdint.h>
#include <math.h>

enum { PXWMDiagnosticRecentLimit=256, PXWMDiagnosticIncidentLimit=4,
       PXWMDiagnosticInputLimit=64, PXWMDiagnosticInputBytes=96*1024,
       PXWMDiagnosticBeforeLimit=12, PXWMDiagnosticAfterLimit=12,
       PXWMEdgeTraceSampleLimit=300, PXWMEdgeTraceDurationMs=2500,
       PXWMEdgeTraceLogInterval=12, PXWMDiagnosticEdgeTraceLimit=4,
       PXWMDiagnosticReasonLimit=24, PXWMDiagnosticArchiveBytes=512*1024 };
typedef enum {
    PXWMReasonNone=0, PXWMReasonInactive, PXWMReasonRestoring, PXWMReasonBinding,
    PXWMReasonGeometry, PXWMReasonDisabled, PXWMReasonEpoch, PXWMReasonGeneration,
    PXWMReasonIdentity, PXWMReasonDirection, PXWMReasonReference, PXWMReasonTransient,
    PXWMReasonQueued, PXWMReasonSyncing, PXWMReasonNoLayout, PXWMReasonResize,
    PXWMReasonNoHost, PXWMReasonHostTree, PXWMReasonNoSourceMethod,
    PXWMReasonSourceException, PXWMReasonSourceSize, PXWMReasonConvertedRect,
    PXWMReasonBudget, PXWMReasonChangedTarget, PXWMReasonNoCard,
    PXWMReasonCancelled, PXWMReasonSavePending, PXWMReasonNotMeasured,
    PXWMReasonDiagnosticLimit, PXWMReasonInteracting
} PXWMDiagnosticReason;
typedef enum { PXWMLaneArm=0,PXWMLaneReady,PXWMLaneContent,PXWMLaneQueue,
    PXWMLaneCallback,PXWMLaneReconcile,PXWMLaneFirstFrame,PXWMLaneCount } PXWMDiagnosticLane;
typedef struct { uint64_t generation; uint64_t seen[PXWMLaneCount]; unsigned count; bool limitReported; } PXWMDiagnosticGate;
/* A transition is recorded once per lane/reason/generation. Normal per-frame
 * fast paths never allocate a dictionary or write a diagnostic on their own. */
static inline bool PXWMDiagnosticShouldRecord(PXWMDiagnosticGate *gate,
        uint64_t generation,unsigned lane,unsigned reason) {
    if (!gate || lane>=PXWMLaneCount || !reason || reason>=63) return false;
    if (gate->generation!=generation) *gate=(PXWMDiagnosticGate){.generation=generation};
    uint64_t bit=UINT64_C(1)<<reason;
    if ((gate->seen[lane]&bit) || gate->count>=PXWMDiagnosticReasonLimit) return false;
    gate->seen[lane]|=bit; gate->count++; return true;
}
/* Flag schema 1: host-side observations only. A missing getter is unknown,
 * never a negative observation. No flags describe a remote frame or pixels. */
enum {
    PXWHSurfaceKnown=1u<<0, PXWHSurface=1u<<1, PXWHForegroundKnown=1u<<2,
    PXWHForeground=1u<<3, PXWHScene=1u<<4, PXWHHost=1u<<5,
    PXWHCanvasWindow=1u<<6, PXWHHostWindow=1u<<7, PXWHSameWindow=1u<<8,
    PXWHInCanvas=1u<<9, PXWHVisible=1u<<10, PXWHIntersects=1u<<11,
    PXWHHostLayer=1u<<12, PXWHCanvasLayer=1u<<13, PXWHCard=1u<<14,
    PXWHBounds=1u<<15, PXWHInteracting=1u<<16, PXWHParking=1u<<17,
    PXWHOwner=1u<<18, PXWHError=1u<<19, PXWHIntersectionKnown=1u<<20,
    PXWHCardWindow=1u<<21,
    PXWHHostPath=PXWHHost|PXWHHostWindow|PXWHSameWindow|PXWHInCanvas,
    PXWHAnchor=PXWHOwner|PXWHCard|PXWHCanvasWindow|PXWHCardWindow,
    PXWHBaseline=1, PXWHChange=2, PXWHHeartbeat=3, PXWHClose=4,
    PXWHBegin=5, PXWHEnd=6, PXWHPark=7, PXWHExpand=8, PXWHLayout=9,
    PXWMHostCheckStride=12, PXWMHostContextLimit=4,
    PXWHPeriodSeconds=5, PXWHHeartbeatSeconds=60, PXWHWritesPerMinute=12
};
typedef struct {
    uint64_t epoch, serial, generation;
    unsigned flags, checks, dropped, writes, lastObserved, pendingLoss;
    double lastCheck, lastWrite, maxGap, bucketStart, missingSince;
    bool known, confirmed, lastStable, everAttached, everSurface;
    unsigned lastStableFlags;
} PXWMHostGate;
typedef struct {
    unsigned reason, previous, checks, dropped, lossMask;
    bool previousKnown, lost, confirmed, newlyConfirmed;
    double maxGap;
    uint64_t previousGeneration;
} PXWMHostRecord;

/* One rolling state per live open. Generation is captured fresh per observation,
 * never by an old delayed layout. Only a previously attached path that is still
 * absent on a later stable check can request an incident archive slot. */
static inline PXWMHostRecord PXWMHostStep(PXWMHostGate *g, uint64_t epoch, uint64_t serial,
        uint64_t generation, double now, unsigned flags, unsigned boundary) {
    PXWMHostRecord r={0};
    if (!g || !epoch || !serial || !isfinite(now) || now<0) return r;
    if (g->epoch!=epoch || g->serial!=serial)
        *g=(PXWMHostGate){.epoch=epoch,.serial=serial,.bucketStart=now};
    if (g->known && now<g->lastCheck) return r;
    if (g->known) g->maxGap=fmax(g->maxGap,now-g->lastCheck);
    g->lastCheck=now;
    if (g->checks<65535) ++g->checks;
    if (now-g->bucketStart>=60) { g->bucketStart=now; g->writes=0; }
    bool priorStable=g->known && g->lastStable;
    unsigned priorFlags=g->lastStableFlags;
    g->lastObserved=flags;
    bool stable=(flags&PXWHAnchor)==PXWHAnchor &&
        !(flags&(PXWHInteracting|PXWHParking|PXWHError)) && boundary!=PXWHClose &&
        boundary!=PXWHPark && boundary!=PXWHExpand;
    bool attached=(flags&PXWHHostPath)==PXWHHostPath;
    bool surfaceKnown=(flags&PXWHSurfaceKnown)!=0;
    bool surfaceUp=surfaceKnown && (flags&PXWHSurface)!=0;
    bool surfaceDown=surfaceKnown && !surfaceUp;
    unsigned pendingBefore=g->pendingLoss;
    bool hadPath=g->everAttached || (priorStable && (priorFlags&PXWHHostPath)==PXWHHostPath);
    unsigned lost=g->pendingLoss;
    if (stable) {
        if (attached) { g->everAttached=true; lost&=~(1u|4u); }
        else if (hadPath) lost|=1u;
        else lost|=4u; // stable host path absent since this open; not evidence pixels are blank
        if (surfaceUp) { g->everSurface=true; lost&=~2u; }
        else if (surfaceDown) lost|=2u; // known absent surface; also a host-side proxy only
        if (!lost) { g->missingSince=now; g->confirmed=false; }
        else if (lost!=pendingBefore) { g->missingSince=now; g->confirmed=false; }
        g->pendingLoss=lost;
        g->lastStable=true; g->lastStableFlags=flags;
    }
    bool confirmed=lost && (g->confirmed || (stable && now-g->missingSince>=3));
    bool newlyConfirmed=confirmed && !g->confirmed;
    bool changed=g->known && flags!=g->flags;
    bool lossStarted=(lost & ~pendingBefore)!=0;
    if (boundary==PXWHLayout && !changed && !lossStarted && !confirmed) boundary=0;
    unsigned reason=boundary ? boundary : !g->known ? PXWHBaseline :
        (changed || lossStarted || newlyConfirmed) ? PXWHChange : now-g->lastWrite>=PXWHHeartbeatSeconds ? PXWHHeartbeat : 0;
    if (!reason) return r;
    if (reason!=PXWHClose && g->writes>=PXWHWritesPerMinute) {
        if (g->dropped<65535) ++g->dropped;
        return r;
    }
    r=(PXWMHostRecord){reason,g->flags,g->checks,g->dropped,lost,g->known,lost!=0,confirmed,newlyConfirmed,g->maxGap,g->generation};
    if (newlyConfirmed) g->confirmed=true;
    g->generation=generation; g->lastWrite=now; g->known=true; g->flags=flags;
    ++g->writes; g->checks=0; g->dropped=0; g->maxGap=0;
    return r;
}
static inline bool PXWMEdgeTraceMaySample(unsigned samples,double elapsedMs) {
    return samples<PXWMEdgeTraceSampleLimit && isfinite(elapsedMs) && elapsedMs>=0 &&
           elapsedMs<PXWMEdgeTraceDurationMs;
}
static inline bool PXWMEdgeTraceMismatch(double delta,double tolerance) {
    return isfinite(delta) && isfinite(tolerance) && delta>=0 && tolerance>=0 && delta>tolerance;
}
static inline bool PXWMDiagnosticMayAppendAfter(unsigned count,double started,double now) {
    return count<PXWMDiagnosticAfterLimit && isfinite(started) && isfinite(now) &&
           now>=started && now-started<=120;
}
enum { PXWMEdgeTraceReasonDuration=1, PXWMEdgeTraceReasonSampleCap=2,
       PXWMEdgeTraceReasonReplaced=3, PXWMEdgeTraceReasonWindowClosed=4,
       PXWMEdgeTraceReasonDisabled=5, PXWMEdgeTraceReasonInvalidContext=6 };
typedef enum { PXWMDiagnosticUnknown=0,PXWMDiagnosticVerified=1,
    PXWMDiagnosticLockFailed=2,PXWMDiagnosticRecentReadFailed=3,
    PXWMDiagnosticArchiveReadFailed=4,PXWMDiagnosticRecentWriteFailed=5,
    PXWMDiagnosticArchiveWriteFailed=6,PXWMDiagnosticArchiveSizeFailed=7,
    PXWMDiagnosticRecentReadbackFailed=8,PXWMDiagnosticArchiveReadbackFailed=9 } PXWMDiagnosticIOState;
static inline uint64_t PXWMDiagnosticPackStatus(unsigned current,unsigned lastFailure,
                                               unsigned errorCode,unsigned failures) {
    return (uint64_t)(current&255)|((uint64_t)(lastFailure&255)<<8)|
           ((uint64_t)(errorCode&65535)<<16)|((uint64_t)(failures>65535?65535:failures)<<32);
}
