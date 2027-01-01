#pragma once
#include <math.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

/* Codes are about the application *checked*, never a request, account or window.
 * Keep in sync with the offline reader. Do not persist strings or their hashes. */
enum { PXVADUnknown = 0, PXVADReader, PXVADBicycle, PXVADChat, PXVADOther, PXVADGroups };
enum { PXVADInitial = 0, PXVADLater, PXVADAccepted, PXVADLanes };

/* Exact whole identifier, ASCII case only; no substring, locale or Unicode folding. */
static inline unsigned PXVADClassify(const uint16_t *units, size_t count) {
    if (!units || !count) return PXVADUnknown;
    static const char *const ids[] = {
        "m.qidian.qdreaderappstore", "com.jingyao.easybike", "com.tencent.mqq"
    };
    for (unsigned i = 0; i < sizeof(ids) / sizeof(ids[0]); ++i) {
        const char *p = ids[i];
        size_t j = 0;
        for (; j < count && p[j]; ++j) {
            uint16_t c = units[j];
            if (c >= 'A' && c <= 'Z') c += 'a' - 'A';
            if (c != (unsigned char)p[j]) break;
        }
        if (j == count && !p[j]) return PXVADReader + i;
    }
    return PXVADOther;
}

/* Main thread only. Three independent clocks per group. A success, a later
 * failure or another app cannot consume the first identity failure's slot.
 * This bounds attempts, not writes. No delayed jobs, backfill or raw keys. */
typedef struct { double next[PXVADGroups][PXVADLanes]; } PXVADBudget;
static inline bool PXVADTake(PXVADBudget *budget, unsigned group, unsigned reason,
                             bool accepted, double now) {
    if (!budget || group >= PXVADGroups || reason > 8 || (accepted && reason) ||
        !isfinite(now) || now < 0) return false;
    unsigned lane = accepted ? PXVADAccepted : (reason == 1 ? PXVADInitial : PXVADLater);
    double *next = &budget->next[group][lane];
    if (now < *next) return false;
    double gap = lane == PXVADInitial ? 1.0 : (lane == PXVADLater ? 5.0 : 10.0);
    *next = now + (group == PXVADOther ? 10.0 : gap);
    return true;
}
