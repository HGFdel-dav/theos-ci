#pragma once
#include "PXWindowContinuity.h"

/* A repair surface is a full-size direct child in the verified native
 * card/carrier/canvas tree. Never use this permission to expand a parked card,
 * change a foreign view tree, or take ownership from a gesture/transition. */
typedef struct {
    bool ready;
    bool sameObjects;
    bool normalSpace;
    bool nativeExpansion;
    bool deferred;
    bool interacting;
    bool savePending;
    bool directChild;
    bool canvasIdentity;
    bool frameAtTarget;
} PXWMCanvasRepairGate;

/* Content layout can follow a live move, never a resize or an unsettled
 * gesture. continuityMove may outlive finger-up until SettleSave completes.
 * The stricter frame-write gate below still disallows ALL interactions. */
static inline bool PXWMContentSyncMayLayout(bool savePending, bool interacting, bool moving) {
    return !savePending && (!interacting || moving);
}

static inline bool PXWMCanvasGeometryMatches(PXWMRect cardBounds,
                                             PXWMRect canvasBounds,
                                             PXWMRect canvasFrame) {
    return PXWMValidRect(cardBounds) && PXWMValidRect(canvasBounds) &&
        PXWMValidRect(canvasFrame) && fabs(canvasBounds.x) <= 0.001 &&
        fabs(canvasBounds.y) <= 0.001 &&
        fabs(canvasBounds.width-cardBounds.width) <= 1 &&
        fabs(canvasBounds.height-cardBounds.height) <= 1 &&
        PXWMRectNear(canvasFrame,cardBounds,1);
}

static inline bool PXWMCanvasRepairTarget(PXWMCanvasRepairGate g,
                                          PXWMRect cardBounds,
                                          PXWMRect canvasBounds,
                                          PXWMRect canvasFrame,
                                          PXWMRect *target) {
    if (!target || !g.ready || !g.sameObjects || !g.normalSpace ||
        g.nativeExpansion || g.deferred || g.interacting || g.savePending ||
        !g.directChild || !g.canvasIdentity || !g.frameAtTarget) return false;
    /* Full-card ownership is intentionally narrower than descendant-of-card.
     * Nonzero canvas bounds/insets may belong to scrolling or a wrapper. */
    if (!PXWMValidRect(cardBounds) || cardBounds.width < 64 || cardBounds.height < 64 ||
        !PXWMValidRect(canvasBounds) || !PXWMValidRect(canvasFrame) ||
        fabs(canvasBounds.x) > 0.001 || fabs(canvasBounds.y) > 0.001 ||
        fabs(canvasFrame.x-cardBounds.x) > 1 ||
        fabs(canvasFrame.y-cardBounds.y) > 1 ||
        PXWMCanvasGeometryMatches(cardBounds,canvasBounds,canvasFrame)) return false;
    *target=cardBounds;
    return true;
}

/* A correct fit inside the WRONG (56x121) canvas is not a restored window. */
static inline bool PXWMRestoredContentMatches(bool outerMatches,
                                               bool canvasMatches,
                                               bool measured,
                                               PXWMRect content,
                                               PXWMRect expected) {
    return outerMatches && canvasMatches && measured &&
        PXWMValidRect(content) && PXWMValidRect(expected) &&
        PXWMRectNear(content,expected,1);
}
