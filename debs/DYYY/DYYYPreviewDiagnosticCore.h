#ifndef DYYY_PREVIEW_DIAGNOSTIC_CORE_H
#define DYYY_PREVIEW_DIAGNOSTIC_CORE_H
/* Pure C, fixed-size diagnostic data. No object, pointer identity or UI storage. */
#include <stdint.h>
#include <stddef.h>
#include <stdio.h>
#include <string.h>
#include <math.h>
#include <limits.h>

enum {
    DYYY_PREVIEW_DIAG_MAX_BATCHES=24, DYYY_PREVIEW_DIAG_MAX_ROOTS=8,
    DYYY_PREVIEW_DIAG_MAX_PENDING=2, DYYY_PREVIEW_DIAG_LINE_CAP=1024,
    DYYY_PREVIEW_DIAG_CLASS_CAP=48
};
typedef enum {
    DYYYPreviewReasonNone=0, DYYYPreviewReasonAccepted=1,
    DYYYPreviewReasonStateMissing=100, DYYYPreviewReasonApplying, DYYYPreviewReasonPageMismatch,
    DYYYPreviewReasonStrip=200, DYYYPreviewReasonParentMissing, DYYYPreviewReasonRootMismatch,
    DYYYPreviewReasonOwnerMismatch, DYYYPreviewReasonPreClass, DYYYPreviewReasonController,
    DYYYPreviewReasonAnchorWindow, DYYYPreviewReasonAnchorClass, DYYYPreviewReasonPageMissing,
    DYYYPreviewReasonPageWindow, DYYYPreviewReasonAncestorWindow, DYYYPreviewReasonHidden,
    DYYYPreviewReasonAlpha, DYYYPreviewReasonTransformA, DYYYPreviewReasonTransformD,
    DYYYPreviewReasonScaleA, DYYYPreviewReasonScaleD, DYYYPreviewReasonTransformB,
    DYYYPreviewReasonTransformC, DYYYPreviewReasonTranslateX, DYYYPreviewReasonTranslateY,
    DYYYPreviewReasonAncestorScroll, DYYYPreviewReasonNoStack, DYYYPreviewReasonDepthOrDetached,
    DYYYPreviewReasonPlayer=300, DYYYPreviewReasonLive, DYYYPreviewReasonScroll,
    DYYYPreviewReasonNodeWindow, DYYYPreviewReasonNodeLimit, DYYYPreviewReasonChildParent,
    DYYYPreviewReasonNoForegroundWidth, DYYYPreviewReasonNoForegroundHeight, DYYYPreviewReasonBoundsInvalid,
    DYYYPreviewReasonAdjustedInvalid=400, DYYYPreviewReasonOutsideWindow,
    DYYYPreviewReasonMidline, DYYYPreviewReasonScreenBottom,
    DYYYPreviewReasonGroupLimit=500, DYYYPreviewReasonCenterX, DYYYPreviewReasonCenterY
} DYYYPreviewDiagReason;
enum {
    DYYYPreviewMaskRootClass=1u<<0, DYYYPreviewMaskParentClass=1u<<1,
    DYYYPreviewMaskSuperClass=1u<<2,
    DYYYPreviewMaskRootBounds=1u<<8, DYYYPreviewMaskRootWindow=1u<<9,
    DYYYPreviewMaskForeground=1u<<10, DYYYPreviewMaskAdjusted=1u<<11,
    DYYYPreviewMaskNodes=1u<<16, DYYYPreviewMaskHits=1u<<17,
    DYYYPreviewMaskAncestors=1u<<18, DYYYPreviewMaskSamplingError=1u<<24
};
enum { DYYYPreviewGeoRootBounds=0, DYYYPreviewGeoRootWindow=1,
       DYYYPreviewGeoForeground=2, DYYYPreviewGeoAdjusted=3 };
typedef struct {
    unsigned root_index, reason, category, mask;
    unsigned nodes, queued_nodes, foreground_candidates, foreground_hits, ancestor_steps;
    char root_class[DYYY_PREVIEW_DIAG_CLASS_CAP];
    char parent_class[DYYY_PREVIEW_DIAG_CLASS_CAP];
    char super_class[DYYY_PREVIEW_DIAG_CLASS_CAP];
    double geometry[4][4];
} DYYYPreviewDiagRecord;
typedef struct {
    unsigned batch_id, root_count, roots_seen, time_valid;
    double sample_time;
    DYYYPreviewDiagRecord records[DYYY_PREVIEW_DIAG_MAX_ROOTS];
} DYYYPreviewDiagBatch;
typedef struct { unsigned batches, pending; } DYYYPreviewDiagBudget;

/* Reservations are main-thread-only; release may finish on the utility queue. */
static inline int DYYYPreviewDiagReserve(DYYYPreviewDiagBudget *b, unsigned *batch_id) {
    if (!b || b->batches>=DYYY_PREVIEW_DIAG_MAX_BATCHES ||
        __atomic_load_n(&b->pending,__ATOMIC_ACQUIRE)>=DYYY_PREVIEW_DIAG_MAX_PENDING) return 0;
    b->batches++; __atomic_fetch_add(&b->pending,1,__ATOMIC_ACQ_REL);
    if (batch_id) *batch_id=b->batches;
    return 1;
}
static inline void DYYYPreviewDiagRelease(DYYYPreviewDiagBudget *b) {
    if (!b) return;
    unsigned n=__atomic_load_n(&b->pending,__ATOMIC_ACQUIRE);
    while (n && !__atomic_compare_exchange_n(&b->pending,&n,n-1,0,__ATOMIC_ACQ_REL,__ATOMIC_ACQUIRE)) {}
}
static inline void DYYYPreviewDiagFirst(DYYYPreviewDiagRecord *r, unsigned reason) {
    if (!r || r->reason || !reason) return;
    r->reason=reason; r->category=reason/100;
}
static inline void DYYYPreviewDiagCopyClass(char *dst, const char *src) {
    size_t i=0;
    if (src) for (;i<DYYY_PREVIEW_DIAG_CLASS_CAP-1 && src[i];i++) {
        unsigned char c=(unsigned char)src[i];
        dst[i]=((c>='A'&&c<='Z')||(c>='a'&&c<='z')||(c>='0'&&c<='9')||c=='_'||c=='.'||c=='$')?(char)c:'_';
    }
    dst[i]=0;
}
static inline void DYYYPreviewDiagGeometry(DYYYPreviewDiagRecord *r, unsigned slot,
                                           double x,double y,double w,double h) {
    if (!r || slot>=4) return;
    r->mask &= ~(1u<<(8+slot));
    if (!isfinite(x)||!isfinite(y)||!isfinite(w)||!isfinite(h)) return;
    r->geometry[slot][0]=x;r->geometry[slot][1]=y;r->geometry[slot][2]=w;r->geometry[slot][3]=h;
    r->mask |= 1u<<(8+slot);
}
static inline const char *DYYYPreviewDiagReasonName(unsigned reason) {
#define DYYY_PD_NAME(x,s) case DYYYPreviewReason##x: return s
    switch (reason) {
    DYYY_PD_NAME(None,"unfinished"); DYYY_PD_NAME(Accepted,"accepted");
    DYYY_PD_NAME(StateMissing,"state-missing");DYYY_PD_NAME(Applying,"applying");DYYY_PD_NAME(PageMismatch,"page-mismatch");
    DYYY_PD_NAME(Strip,"no-strip");DYYY_PD_NAME(ParentMissing,"parent-missing");DYYY_PD_NAME(RootMismatch,"outer-root-mismatch");
    DYYY_PD_NAME(OwnerMismatch,"owner-mismatch");DYYY_PD_NAME(PreClass,"pre-class-missing");DYYY_PD_NAME(Controller,"controller-kind");
    DYYY_PD_NAME(AnchorWindow,"anchor-window");DYYY_PD_NAME(AnchorClass,"anchor-kind");DYYY_PD_NAME(PageMissing,"page-missing");
    DYYY_PD_NAME(PageWindow,"page-window");DYYY_PD_NAME(AncestorWindow,"ancestor-window");DYYY_PD_NAME(Hidden,"ancestor-hidden");
    DYYY_PD_NAME(Alpha,"ancestor-alpha");DYYY_PD_NAME(TransformA,"transform-a-finite");DYYY_PD_NAME(TransformD,"transform-d-finite");
    DYYY_PD_NAME(ScaleA,"transform-a-positive");DYYY_PD_NAME(ScaleD,"transform-d-positive");DYYY_PD_NAME(TransformB,"transform-b");
    DYYY_PD_NAME(TransformC,"transform-c");DYYY_PD_NAME(TranslateX,"translate-x");DYYY_PD_NAME(TranslateY,"translate-y");
    DYYY_PD_NAME(AncestorScroll,"ancestor-scroll");DYYY_PD_NAME(NoStack,"no-stack");DYYY_PD_NAME(DepthOrDetached,"depth-or-detached");
    DYYY_PD_NAME(Player,"player");DYYY_PD_NAME(Live,"live-container");DYYY_PD_NAME(Scroll,"scroll");DYYY_PD_NAME(NodeWindow,"node-window");
    DYYY_PD_NAME(NodeLimit,"node-limit-32");DYYY_PD_NAME(ChildParent,"child-parent");DYYY_PD_NAME(NoForegroundWidth,"no-foreground-width");
    DYYY_PD_NAME(NoForegroundHeight,"no-foreground-height");DYYY_PD_NAME(BoundsInvalid,"bounds-invalid");
    DYYY_PD_NAME(AdjustedInvalid,"adjusted-invalid");DYYY_PD_NAME(OutsideWindow,"outside-window");
    DYYY_PD_NAME(Midline,"cross-midline");DYYY_PD_NAME(ScreenBottom,"below-screen");
    DYYY_PD_NAME(GroupLimit,"group-limit-8");DYYY_PD_NAME(CenterX,"center-x");DYYY_PD_NAME(CenterY,"center-y");
    default:return "unknown";
    }
#undef DYYY_PD_NAME
}
/* Fixed precision and clamping keep even adversarial finite doubles bounded. */
static inline double DYYYPreviewDiagPrintNumber(double v) {
    return !isfinite(v)?0:(v>10000000?10000000:(v< -10000000? -10000000:v));
}
static inline size_t DYYYPreviewDiagFormat(const DYYYPreviewDiagBatch *b, const DYYYPreviewDiagRecord *r,
                                          char *out, size_t cap) {
    if (!out || !cap) return 0;
    out[0]=0;
    if (!b || !r) return 0;
    if (cap>DYYY_PREVIEW_DIAG_LINE_CAP) cap=DYYY_PREVIEW_DIAG_LINE_CAP;
    char geo[4][72];
    for (unsigned i=0;i<4;i++) {
        if (!(r->mask&(1u<<(8+i)))) { memcpy(geo[i],"?",2);continue; }
        snprintf(geo[i],sizeof(geo[i]),"%.1f,%.1f,%.1f,%.1f",
            DYYYPreviewDiagPrintNumber(r->geometry[i][0]),DYYYPreviewDiagPrintNumber(r->geometry[i][1]),
            DYYYPreviewDiagPrintNumber(r->geometry[i][2]),DYYYPreviewDiagPrintNumber(r->geometry[i][3]));
    }
    int n=snprintf(out,cap,
        "[DYYYPreviewReject] v=41.1.28 batch=%u root=%u seen=%u tmask=%u t=%.3f category=%u reason=%s code=%u mask=%08x class=%.*s parent=%.*s super=%.*s nodes=%u queued=%u candidates=%u hits=%u depth=%u rb=%s rw=%s fg=%s adjusted=%s",
        b->batch_id,r->root_index,b->roots_seen,b->time_valid,
        b->time_valid?DYYYPreviewDiagPrintNumber(b->sample_time):0,r->category,DYYYPreviewDiagReasonName(r->reason),r->reason,r->mask,
        DYYY_PREVIEW_DIAG_CLASS_CAP-1,r->root_class,DYYY_PREVIEW_DIAG_CLASS_CAP-1,r->parent_class,
        DYYY_PREVIEW_DIAG_CLASS_CAP-1,r->super_class,r->nodes,r->queued_nodes,r->foreground_candidates,
        r->foreground_hits,r->ancestor_steps,geo[0],geo[1],geo[2],geo[3]);
    return n<0?0:((size_t)n<cap?(size_t)n:cap-1);
}
#endif
