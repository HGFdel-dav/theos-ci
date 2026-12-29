#pragma once
#include <stdbool.h>
#include <stdint.h>
#include <math.h>
typedef struct { double x, y, width, height; } PXVAVisibleRect;
static inline bool PXVisibleActivityRectValid(PXVAVisibleRect r) {
    return isfinite(r.x) && isfinite(r.y) && isfinite(r.width) && isfinite(r.height) &&
           r.width > 0 && r.height > 0 && isfinite(r.x + r.width) && isfinite(r.y + r.height);
}
static inline bool PXVisibleActivityClip(PXVAVisibleRect *visible, PXVAVisibleRect clip) {
    if (!visible || !PXVisibleActivityRectValid(*visible) || !PXVisibleActivityRectValid(clip)) return false;
    double left = visible->x > clip.x ? visible->x : clip.x;
    double top = visible->y > clip.y ? visible->y : clip.y;
    double vr = visible->x + visible->width, cr = clip.x + clip.width;
    double vb = visible->y + visible->height, cb = clip.y + clip.height;
    double right = vr < cr ? vr : cr, bottom = vb < cb ? vb : cb;
    if (!(right > left && bottom > top)) return false;
    *visible = (PXVAVisibleRect){left, top, right - left, bottom - top};
    return true;
}
/* This is a visible-source correction at one native call site, NOT request
 * authentication. The native C predicate accepts an application, not origin. */
enum {
    PXVAIdentity = 1u << 0, PXVABinding = 1u << 1, PXVAStable = 1u << 2,
    PXVAScenePID = 1u << 3, PXVASurface = 1u << 4, PXVAForeground = 1u << 5,
    PXVAFresh = 1u << 6, PXVAUnique = 1u << 7,
    PXVARequired = (1u << 8) - 1
};
static inline bool PXVisibleActivityDecision(bool nativeResult, bool exactCaller,
                                              bool mainThread, bool unlocked,
                                              unsigned evidence) {
    return nativeResult || (exactCaller && mainThread && unlocked &&
                             (evidence & PXVARequired) == PXVARequired);
}
static inline bool PXVisibleActivityFresh(uint64_t expectedSerial, uint64_t serial,
                                          uint64_t expectedGeneration, uint64_t generation,
                                          bool locallyStable, bool sameBridge, bool sameCanvas) {
    return expectedSerial != 0 && expectedSerial == serial && expectedGeneration == generation &&
           locallyStable && sameBridge && sameCanvas;
}
/* Exact system build and executable interval, independent of ASLR slide. */
static inline bool PXVisibleActivityTargetRange(uintptr_t target, uintptr_t caller,
                                                uintptr_t base, uintptr_t start,
                                                uintptr_t end) {
    if (!base || start > end || end - start < 24 || target < start || caller < start)
        return false;
    return target <= end - 24 && caller <= end - 24 &&
           target - base == 0x11ed4c && caller - base == 0x131bdc;
}
