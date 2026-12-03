#pragma once
/* Pre-open decision only. A missing process is never permission to discard a
 * window. The ordinary account/exit/open-completion gates still run afterwards. */
typedef struct { unsigned own, other, unknown; } PXOldSplitCounts;
typedef enum { PXOldSplitWait, PXOldSplitReuse, PXOldSplitNoShell,
               PXOldSplitCloseExact, PXOldSplitSwitchLive } PXOldSplitAction;
static inline PXOldSplitAction PXOldSplitPlan(PXOldSplitCounts c, unsigned processes,
                                             int sameAccount, int exactLiveHost) {
    if (c.unknown || c.own > 1) return PXOldSplitWait;
    if (processes && sameAccount && (!c.own || exactLiveHost)) return PXOldSplitReuse;
    if (processes) return PXOldSplitSwitchLive;
    return c.own ? PXOldSplitCloseExact : PXOldSplitNoShell;
}
static inline int PXOldSplitReleased(PXOldSplitCounts c, int exactIssued, int oldWindowGone) {
    return !c.own && !c.unknown && (!exactIssued || oldWindowGone);
}
