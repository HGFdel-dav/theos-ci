#pragma once
#include <stdbool.h>
// Pure policy, shared with host tests. I/O errors are never an empty install.
typedef enum { CLXIStop=0, CLXIFirst, CLXIMerge } CLXIStart;
static inline CLXIStart CLXIClassify(bool confirmed, bool valid, bool current,
                                    bool diskOK, bool diskEmpty, bool primaryEqual,
                                    bool pathEqual, bool stable) {
    if (!confirmed || !valid || !current || !diskOK || !primaryEqual || !pathEqual || !stable)
        return CLXIStop;
    return diskEmpty ? CLXIFirst : CLXIMerge;
}
static inline bool CLXICanUndo(bool attempted, bool current, bool fileIsNew,
                               bool writerIsNew, bool primaryKnown) {
    return attempted && current && fileIsNew && writerIsNew && primaryKnown;
}
static inline bool CLXICanReport(bool syncOK, bool current, bool diskMatches,
                                 bool primaryMatches, bool writerMatches) {
    return syncOK && current && diskMatches && primaryMatches && writerMatches;
}
static inline bool CLXIKeepHigherLimit(long long saved, long long current) {
    return saved < current;
}
