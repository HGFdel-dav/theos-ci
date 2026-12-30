#pragma once
#include <stdbool.h>
#include <stdint.h>
#include <math.h>

/* Source events are not gestures, orientation slots, or persistent memory.
 * Their monotonically changing ticket distinguishes A -> B -> A, and an old
 * callback may retire only its own queued ticket. No timers; a genuinely new
 * nested size can receive at most one follow-up, never an unbounded chain. */
typedef struct {
    double width, height;
    uint64_t version, queued;
    unsigned followups;
    bool known, pending, busy;
} PXWMSourceLayoutState;

static inline bool PXWMSourceSizeValid(double width, double height) {
    return isfinite(width) && isfinite(height) && width > 0 && height > 0;
}
static inline bool PXWMSourceSizeSame(double aw, double ah, double bw, double bh) {
    return PXWMSourceSizeValid(aw,ah) && PXWMSourceSizeValid(bw,bh) &&
        (aw>ah)==(bw>bh) && fabs(aw-bw)<0.01 && fabs(ah-bh)<0.01;
}
static inline bool PXWMSourceLayoutObserve(PXWMSourceLayoutState *state,
                                          double width,double height,bool alreadyLaidOut) {
    if (!state) return false;
    bool valid=PXWMSourceSizeValid(width,height);
    if (state->known==valid && (!valid ||
        PXWMSourceSizeSame(state->width,state->height,width,height))) return false;
    if (++state->version==0) ++state->version;
    state->known=valid;
    state->width=valid ? width : 0;
    state->height=valid ? height : 0;
    state->pending=valid && !alreadyLaidOut;
    if (!valid) state->followups=0;
    else if (!state->busy) state->followups=1;
    return true;
}
static inline uint64_t PXWMSourceLayoutReserve(PXWMSourceLayoutState *state) {
    if (!state || !state->known || !state->pending || state->busy || state->queued) return 0;
    state->queued=state->version;
    return state->queued;
}
static inline bool PXWMSourceLayoutTake(PXWMSourceLayoutState *state,uint64_t ticket) {
    if (!state || !ticket || state->queued!=ticket) return false;
    state->queued=0;
    return state->known && state->pending && state->version==ticket && !state->busy;
}
static inline void PXWMSourceLayoutRetire(PXWMSourceLayoutState *state,uint64_t ticket) {
    if (!state) return;
    if (state->queued==ticket) state->queued=0;
    if (state->version==ticket) state->pending=false;
}
static inline bool PXWMSourceLayoutFollowup(PXWMSourceLayoutState *state,uint64_t completed) {
    if (!state || state->busy || !state->known || !state->pending ||
        state->version==completed || !state->followups) return false;
    state->followups--;
    return true;
}
