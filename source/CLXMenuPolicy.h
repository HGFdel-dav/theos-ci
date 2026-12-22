#pragma once
#include <stddef.h>
// Classify the existing, unmodified root. Never separate a footer from its row.
typedef enum { CLXOther, CLXGroup, CLXActivation, CLXDeveloper, CLXDuplicate } CLXKind;
static inline size_t CLXInsertion(const CLXKind *k, size_t count) {
    if (!k || count < 4 || count > 128) return 0;
    size_t act=0, dev=0;
    for (size_t i=0; i<count; ++i) {
        if (k[i]==CLXDuplicate) return 0;
        if (k[i]==CLXActivation) {
            if (act || !i || k[i-1]!=CLXGroup) return 0;
            act=i;
        }
        if (k[i]==CLXDeveloper) {
            if (dev || !i || k[i-1]!=CLXGroup) return 0;
            dev=i;
        }
    }
    return act && dev==act+2 && dev+1==count ? dev-1 : 0;
}
