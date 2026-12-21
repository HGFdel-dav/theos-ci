#ifndef DYYY_CARRIER_EVIDENCE_POLICY_H
#define DYYY_CARRIER_EVIDENCE_POLICY_H
#include <stdbool.h>
#include <stddef.h>
#include <math.h>
/* Pure policy, shared by production recorder and host tests. No IO/UIKit. */
typedef enum { DYYYCEKindTree, DYYYCEKindTouch, DYYYCEKindHits, DYYYCEKindAction, DYYYCEKindCount } DYYYCEKind;
typedef struct { unsigned admitted[DYYYCEKindCount], kind_files[DYYYCEKindCount], total, files, pending, attempts; } DYYYCEBudget;
static inline const char *DYYYCEGateReason(bool main_thread, bool reading, bool in_hit,
        bool consent, bool full_screen, bool option, double elapsed) {
    if (!main_thread) return "off-main";
    if (!consent || !full_screen || !option) return "disabled";
    if (reading || in_hit) return "reentrant";
    if (!isfinite(elapsed) || elapsed < 0 || elapsed > 240.0) return "time-limit";
    return NULL;
}
static inline const char *DYYYCEBudgetReason(const DYYYCEBudget *b, DYYYCEKind kind) {
    static const unsigned limits[] = {4, 8, 12, 8};
    if (!b || (unsigned)kind >= DYYYCEKindCount) return "bad-kind";
    if (b->attempts >= 128) return "attempt-limit";
    if (b->pending >= 4) return "queue-full";
    if (b->total >= 32) return "record-limit";
    if (b->admitted[kind] >= limits[kind]) return "kind-limit";
    return NULL;
}
static inline unsigned DYYYCEKindPartLimit(DYYYCEKind kind) {
    static const unsigned limits[] = {16, 4, 8, 4};
    return (unsigned)kind < DYYYCEKindCount ? limits[kind] : 0;
}
static inline const char *DYYYCEBatchReason(const DYYYCEBudget *b, DYYYCEKind kind, unsigned parts) {
    const char *reason = DYYYCEBudgetReason(b,kind);
    if (reason) return reason;
    if (!parts || parts > 4) return "part-limit";
    unsigned maximum = DYYYCEKindPartLimit(kind);
    if (b->kind_files[kind] > maximum || parts > maximum - b->kind_files[kind]) return "kind-file-limit";
    if (b->files > 32 || parts > 32 - b->files) return "file-limit";
    return NULL;
}
static inline void DYYYCEBudgetAdmit(DYYYCEBudget *b, DYYYCEKind kind, unsigned parts) {
    ++b->admitted[kind]; ++b->total; ++b->pending; b->files += parts; b->kind_files[kind] += parts;
}
static inline void DYYYCEBudgetComplete(DYYYCEBudget *b) { if (b->pending) --b->pending; }
static inline bool DYYYCEPartSizeAllowed(size_t bytes) { return bytes > 0 && bytes <= 65536; }
#endif
