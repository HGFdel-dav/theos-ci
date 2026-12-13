#pragma once
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
/* Restricted grammar for the six pinned rime-ice source tables. No YAML execution.
   Strings are borrowed only during callback. A null reading requires resolution,
   never insertion as an empty pronunciation. Caller must stage privately and
   discard every emitted row on any error, digest mismatch or cancellation. */
typedef struct {
 const char *word, *reading;
 uint32_t weight; bool weighted;
} LKURimeRow;
typedef struct { uint32_t lines,rows,unresolved,weighted; uint64_t bytes; } LKURimeStats;
typedef enum { LKU_RIME_OK, LKU_RIME_BAD, LKU_RIME_LIMIT, LKU_RIME_CANCEL, LKU_RIME_IO } LKURimeStatus;
typedef bool (*LKURimeSink)(void *,const LKURimeRow *);
LKURimeStatus local_systemkeyboardunifier_rimeRead(FILE *in,const char *expectedName,
 LKURimeSink sink,void *context,LKURimeStats *stats);
