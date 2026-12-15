#ifndef DYYY_PREVIEW_DIAGNOSTIC_H
#define DYYY_PREVIEW_DIAGNOSTIC_H
#include "DYYYPreviewDiagnosticCore.h"
#ifndef DYYY_PREVIEW_DIAGNOSTIC_TEST
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "DYYYRotationTrace.h"
#import "DYYYUtils.h"
#include <time.h>
#endif
/* TEST callers supply UIKit/Foundation/runtime declarations before this header.
   Only transport, clock and switch are injected; sampling and encoding are real. */
typedef struct DYYYPreviewDiagScope {
    struct DYYYPreviewDiagScope *previous;
    DYYYPreviewDiagBatch batch;
    DYYYPreviewDiagRecord *record;
    unsigned reserved;
} DYYYPreviewDiagScope;
static _Thread_local DYYYPreviewDiagScope *gDYYYPreviewDiagCurrent;
/* Reserve/reset and switch checks run on main; utility atomically releases pending. */
static DYYYPreviewDiagBudget gDYYYPreviewDiagBudget;
#ifdef DYYY_PREVIEW_DIAGNOSTIC_TEST
static int gDYYYPreviewDiagTestEnabled, gDYYYPreviewDiagTestMainThread=1;
static double gDYYYPreviewDiagTestTime;
static unsigned gDYYYPreviewDiagTestFault;
static void (*gDYYYPreviewDiagTestSink)(const DYYYPreviewDiagBatch *,const DYYYPreviewDiagRecord *,const char *);
static void (*gDYYYPreviewDiagTestEnqueue)(DYYYPreviewDiagBatch);
static void (*gDYYYPreviewDiagTestWork)(DYYYPreviewDiagBatch);
static inline void DYYYPreviewDiagFault(unsigned bit) {
    if (gDYYYPreviewDiagTestFault&bit) @throw [NSException new];
}
#else
static inline void DYYYPreviewDiagFault(unsigned bit) { (void)bit; }
#endif
static inline DYYYPreviewDiagScope *DYYYPreviewDiagCurrent(void) { return gDYYYPreviewDiagCurrent; }
static inline int DYYYPreviewDiagEnabled(void) {
    DYYYPreviewDiagFault(1);
#ifdef DYYY_PREVIEW_DIAGNOSTIC_TEST
    return gDYYYPreviewDiagTestMainThread && gDYYYPreviewDiagTestEnabled;
#else
    return DYYYRotationTraceEnabled();
#endif
}
static inline void DYYYPreviewDiagEnter(DYYYPreviewDiagScope *s) {
    /* Always mask outer scope, even for OFF, off-main and exhausted nested calls. */
    s->previous=gDYYYPreviewDiagCurrent;s->reserved=0;s->record=NULL;
    gDYYYPreviewDiagCurrent=NULL;
    @try {
        if (!DYYYPreviewDiagEnabled()) return;
        unsigned id=0;
        if (!DYYYPreviewDiagReserve(&gDYYYPreviewDiagBudget,&id)) return;
        s->reserved=1;memset(&s->batch,0,sizeof(s->batch));s->batch.batch_id=id;
#ifdef DYYY_PREVIEW_DIAGNOSTIC_TEST
        double t=gDYYYPreviewDiagTestTime;
#else
        struct timespec ts;
        double t=clock_gettime(CLOCK_MONOTONIC,&ts)==0?(double)ts.tv_sec+(double)ts.tv_nsec/1e9:NAN;
#endif
        if (isfinite(t) && t>=0) {s->batch.sample_time=t;s->batch.time_valid=1;}
        gDYYYPreviewDiagCurrent=s;
    } @catch (__unused NSException *e) {
        if (s->reserved) DYYYPreviewDiagRelease(&gDYYYPreviewDiagBudget);
        s->reserved=0;
    }
}
/* Utility stage: only fixed scalars/bytes; no switch, clock or UIKit access. */
static inline void DYYYPreviewDiagOutput(DYYYPreviewDiagBatch batch) {
    @try {
        DYYYPreviewDiagFault(8);
#ifndef DYYY_PREVIEW_DIAGNOSTIC_TEST
        char message[DYYY_PREVIEW_DIAG_MAX_ROOTS*DYYY_PREVIEW_DIAG_LINE_CAP];size_t used=0;
#endif
        for (unsigned i=0;i<batch.root_count && i<DYYY_PREVIEW_DIAG_MAX_ROOTS;i++) {
            char line[DYYY_PREVIEW_DIAG_LINE_CAP];
            size_t n=DYYYPreviewDiagFormat(&batch,&batch.records[i],line,sizeof(line));
#ifdef DYYY_PREVIEW_DIAGNOSTIC_TEST
            (void)n;
            if (gDYYYPreviewDiagTestSink) gDYYYPreviewDiagTestSink(&batch,&batch.records[i],line);
#else
            if (n) {memcpy(message+used,line,n);used+=n;message[used++]='\n';}
#endif
        }
#ifndef DYYY_PREVIEW_DIAGNOSTIC_TEST
        if (used) {message[used-1]=0;DYYYNSLog(@"%s",message);}
#endif
    } @catch (__unused NSException *e) {
        /* Only collection/transport exceptions are swallowed, never product calls. */
    } @finally { DYYYPreviewDiagRelease(&gDYYYPreviewDiagBudget); }
}
static inline void DYYYPreviewDiagDeliver(DYYYPreviewDiagBatch batch) {
    unsigned handedOff=0;
    @try {
        /* Recheck on main before moving the immutable value copy to utility.
           A switch OFF before this checkpoint cancels pending output. */
        if (!DYYYPreviewDiagEnabled()) return;
#ifdef DYYY_PREVIEW_DIAGNOSTIC_TEST
        if (gDYYYPreviewDiagTestWork) gDYYYPreviewDiagTestWork(batch);
        else DYYYPreviewDiagOutput(batch);
#else
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0), ^{ DYYYPreviewDiagOutput(batch); });
#endif
        handedOff=1;
    } @catch (__unused NSException *e) {}
    @finally { if (!handedOff) DYYYPreviewDiagRelease(&gDYYYPreviewDiagBudget); }
}
static inline void DYYYPreviewDiagLeave(DYYYPreviewDiagScope *s) {
    /* Restore before clock/switch/transport callbacks: exceptions and reentry
       cannot leak a stack pointer or overwrite the suspended outer record. */
    gDYYYPreviewDiagCurrent=s->previous;
    if (!s->reserved) return;
    s->reserved=0;
    @try {
        if (!s->batch.root_count || !DYYYPreviewDiagEnabled()) {
            DYYYPreviewDiagRelease(&gDYYYPreviewDiagBudget);return;
        }
        DYYYPreviewDiagFault(4);
        DYYYPreviewDiagBatch copy=s->batch;
#ifdef DYYY_PREVIEW_DIAGNOSTIC_TEST
        if (gDYYYPreviewDiagTestEnqueue) gDYYYPreviewDiagTestEnqueue(copy);
        else DYYYPreviewDiagDeliver(copy);
#else
        dispatch_async(dispatch_get_main_queue(), ^{ DYYYPreviewDiagDeliver(copy); });
#endif
    } @catch (__unused NSException *e) { DYYYPreviewDiagRelease(&gDYYYPreviewDiagBudget); }
}
static inline void DYYYPreviewDiagRoot(UIView *root, UIView *parent) {
    DYYYPreviewDiagScope *s=gDYYYPreviewDiagCurrent;
    if (!s) return;
    s->record=NULL;
    if (s->batch.roots_seen<UINT_MAX) s->batch.roots_seen++;
    if (s->batch.root_count>=DYYY_PREVIEW_DIAG_MAX_ROOTS) return;
    DYYYPreviewDiagRecord *r=&s->batch.records[s->batch.root_count++];
    r->root_index=s->batch.roots_seen;s->record=r;
    /* Do not let diagnostic getters or their nested helper calls write reasons. */
    gDYYYPreviewDiagCurrent=NULL;
    @try {
        DYYYPreviewDiagFault(2);
        Class cls=object_getClass(root),pcls=object_getClass(parent);
        if (cls) {
            DYYYPreviewDiagCopyClass(r->root_class,class_getName(cls));r->mask|=DYYYPreviewMaskRootClass;
            Class super=class_getSuperclass(cls);
            if (super) {DYYYPreviewDiagCopyClass(r->super_class,class_getName(super));r->mask|=DYYYPreviewMaskSuperClass;}
        }
        if (pcls) {DYYYPreviewDiagCopyClass(r->parent_class,class_getName(pcls));r->mask|=DYYYPreviewMaskParentClass;}
        CGRect b=root.bounds;
        DYYYPreviewDiagGeometry(r,DYYYPreviewGeoRootBounds,b.origin.x,b.origin.y,b.size.width,b.size.height);
        UIWindow *window=root.window;
        if (window) {
            CGRect q=[root convertRect:b toView:window];
            DYYYPreviewDiagGeometry(r,DYYYPreviewGeoRootWindow,q.origin.x,q.origin.y,q.size.width,q.size.height);
        }
    } @catch (__unused NSException *e) {r->mask|=DYYYPreviewMaskSamplingError;}
    @finally { gDYYYPreviewDiagCurrent=s; }
}
static inline BOOL DYYYPreviewDiagReject(BOOL condition, unsigned reason) {
    DYYYPreviewDiagScope *s=gDYYYPreviewDiagCurrent;
    if (condition && s) DYYYPreviewDiagFirst(s->record,reason);
    return condition;
}
static inline void DYYYPreviewDiagMark(unsigned reason) {
    DYYYPreviewDiagScope *s=gDYYYPreviewDiagCurrent;
    if (s) DYYYPreviewDiagFirst(s->record,reason);
}
static inline void DYYYPreviewDiagEndRoots(void) {
    if (gDYYYPreviewDiagCurrent) gDYYYPreviewDiagCurrent->record=NULL;
}
static inline void DYYYPreviewDiagAncestor(void) {
    DYYYPreviewDiagScope *s=gDYYYPreviewDiagCurrent;
    if (s && s->record) {s->record->mask|=DYYYPreviewMaskAncestors;if(s->record->ancestor_steps<24)s->record->ancestor_steps++;}
}
static inline void DYYYPreviewDiagNodesBegin(void) {
    DYYYPreviewDiagScope *s=gDYYYPreviewDiagCurrent;
    if (s && s->record) {s->record->mask|=DYYYPreviewMaskNodes|DYYYPreviewMaskHits;s->record->queued_nodes=1;}
}
static inline void DYYYPreviewDiagNode(void) {
    DYYYPreviewDiagScope *s=gDYYYPreviewDiagCurrent;
    if (s && s->record && s->record->nodes<32) s->record->nodes++;
}
static inline void DYYYPreviewDiagQueued(void) {
    DYYYPreviewDiagScope *s=gDYYYPreviewDiagCurrent;
    if (s && s->record && s->record->queued_nodes<32) s->record->queued_nodes++;
}
static inline void DYYYPreviewDiagForeground(int hit) {
    DYYYPreviewDiagScope *s=gDYYYPreviewDiagCurrent;
    if (s && s->record) {
        unsigned *n=hit?&s->record->foreground_hits:&s->record->foreground_candidates;
        if (*n<32) (*n)++;
    }
}
static inline CGRect DYYYPreviewDiagRect(CGRect value, unsigned slot) {
    DYYYPreviewDiagScope *s=gDYYYPreviewDiagCurrent;
    if (s) DYYYPreviewDiagGeometry(s->record,slot,value.origin.x,value.origin.y,value.size.width,value.size.height);
    return value;
}
#ifdef DYYY_PREVIEW_DIAGNOSTIC_TEST
static inline void DYYYPreviewDiagTestReset(void) {
    /* Never reset outstanding copies or an active stack-owned context. */
    if (gDYYYPreviewDiagCurrent || __atomic_load_n(&gDYYYPreviewDiagBudget.pending,__ATOMIC_ACQUIRE)) return;
    memset(&gDYYYPreviewDiagBudget,0,sizeof(gDYYYPreviewDiagBudget));
    gDYYYPreviewDiagTestEnabled=0;gDYYYPreviewDiagTestMainThread=1;gDYYYPreviewDiagTestTime=0;
    gDYYYPreviewDiagTestFault=0;gDYYYPreviewDiagTestSink=NULL;gDYYYPreviewDiagTestEnqueue=NULL;gDYYYPreviewDiagTestWork=NULL;
}
#endif
#endif
