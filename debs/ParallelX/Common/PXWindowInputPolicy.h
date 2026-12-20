#pragma once
#include <stdbool.h>
#include <stdint.h>
#include <math.h>
/* Only passive diagnostics. No time here controls application startup. */
enum { PXInputRateLimit=2, PXInputRateWindowSeconds=60 };
typedef struct { double start; unsigned used, suppressed; bool initialized; } PXInputRate;
static inline bool PXInputRateTake(PXInputRate *r,double now) {
    if (!r || !isfinite(now) || now<0) return false;
    if (!r->initialized || now<r->start || now-r->start>=PXInputRateWindowSeconds) {
        r->start=now;r->used=0;r->initialized=true;
    }
    if (r->used>=PXInputRateLimit) { if(r->suppressed<65535)r->suppressed++;return false; }
    r->used++;return true;
}
/* Phase bits match public UITouchPhase values. Sample a beginning (or one
 * orphan moved boundary after enabling), then its final end/cancel. Intermediate
 * moved/stationary events never spend a slot or construct a state dictionary.
 * Two admitted sequences per fixed minute; no lifetime stop that would blind a
 * long-lived window. The independent disk ring supplies the total size bound. */
typedef struct { bool open, selected; unsigned suppressedMoves; } PXInputBoundary;
static inline bool PXInputBoundaryTake(PXInputBoundary *g,PXInputRate *r,
                                       unsigned phases,double now) {
    if (!g || !r || !isfinite(now) || now<0 || !phases || (phases&~31u)) return false;
    bool began=(phases&1u)!=0, moved=(phases&2u)!=0;
    bool terminal=(phases&24u)!=0 && !(phases&7u);
    if (terminal) {
        bool selected=g->open ? g->selected : PXInputRateTake(r,now);
        g->open=false;g->selected=false;
        return selected;
    }
    if ((began || moved) && !g->open) {
        g->open=true;g->selected=PXInputRateTake(r,now);
        return g->selected;
    }
    if (moved && g->suppressedMoves<65535)g->suppressedMoves++;
    return false;
}
static inline bool PXInputScopeCurrent(bool registered,bool exactWindow,bool exactCanvas,
                                      bool exactBundle,uint64_t observedSerial,uint64_t currentSerial) {
    return registered && exactWindow && exactCanvas && exactBundle && observedSerial &&
           observedSerial==currentSerial;
}
static inline bool PXInputSameGeneration(uint64_t scheduled,uint64_t current,bool registered) {
    return registered && scheduled && scheduled==current;
}
static inline double PXInputMilliseconds(double start,double end) {
    return isfinite(start)&&isfinite(end)&&start>=0&&end>=start ? (end-start)*1000 : -1;
}
