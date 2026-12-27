#ifndef PX_WINDOW_VISIBILITY_POLICY_H
#define PX_WINDOW_VISIBILITY_POLICY_H

#include <stdbool.h>

typedef enum PXWMVisibilityPlan {
    PXWMVisibilityKeep = 0,
    PXWMVisibilityReport = 1,
    PXWMVisibilityRemoveReport = 2,
} PXWMVisibilityPlan;

/* Report an external scene only after an exact current binding has produced a
 * foreground, fully attached scene surface in an actually reduced window.
 * Transitions and temporarily missing surfaces keep the prior state: they are
 * not evidence that a visible mini-window was dismissed. An explicit park or
 * full-screen handoff removes only a report this adapter owns. */
static inline PXWMVisibilityPlan PXWMVisibilityDecide(
    bool currentBinding, bool transitioning, bool surfaceAttached,
    bool reducedWindow, bool sceneMatches, bool sceneForeground,
    bool fullscreenHandoff, bool reportedByThisAdapter) {
    if (fullscreenHandoff)
        return reportedByThisAdapter ? PXWMVisibilityRemoveReport : PXWMVisibilityKeep;
    if (!currentBinding || transitioning || !surfaceAttached) return PXWMVisibilityKeep;
    if (!reducedWindow || !sceneMatches || !sceneForeground)
        return reportedByThisAdapter ? PXWMVisibilityRemoveReport : PXWMVisibilityKeep;
    return reportedByThisAdapter ? PXWMVisibilityKeep : PXWMVisibilityReport;
}

static inline bool PXWMVisibilityManagerClassAllowed(bool baseClassFound, bool displayClassFound,
                                                      bool instanceIsBase, bool instanceIsDisplay) {
    return (baseClassFound && instanceIsBase) || (displayClassFound && instanceIsDisplay);
}

#endif
