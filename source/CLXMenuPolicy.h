#pragma once
#include <stddef.h>
// Classify the existing, unmodified root. Never separate a footer from its row.
typedef enum { CLXOther, CLXGroup, CLXActivation, CLXDeveloper, CLXDuplicate } CLXKind;
static inline size_t CLXInsertion(const CLXKind *k, size_t count) {
    if (!k || count != 12) return 0;
    // Only the stock six sections. Append within the activation section;
    // do not insert a section or move any original section/row index.
    for (size_t i=0; i<count; i+=2) {
        if (k[i]!=CLXGroup) return 0;
        CLXKind expected = i==8 ? CLXActivation : i==10 ? CLXDeveloper : CLXOther;
        if (k[i+1]!=expected) return 0;
    }
    return 10;
}
