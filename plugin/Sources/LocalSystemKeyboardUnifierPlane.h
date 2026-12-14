#pragma once
#include <stdbool.h>
#include <stdint.h>
#include "LocalSystemKeyboardUnifierGesture.h"
#define LKU_LETTERS_MASK ((UINT32_C(1)<<26)-1u)
typedef struct { double x,y,width,height; } LKUBox;
typedef struct {
 LKUBox frames[26]; uint32_t mask; uint64_t generation;
} LKUPlaneSnapshot;
/* False = invalid or unchanged. A different key object at the same index
   invalidates the whole generation. Identity checks are done by the adapter. */
bool local_systemkeyboardunifier_observeKey(LKUPlaneSnapshot *,int,LKUBox,bool sameObject);
bool local_systemkeyboardunifier_validPlane(const LKUPlaneSnapshot *,LKUBox viewport);
uint32_t local_systemkeyboardunifier_hints(const LKUPlaneSnapshot *,LKUBox,const LKUSettings *);
uint32_t local_systemkeyboardunifier_visibleHints(const LKUPlaneSnapshot *,LKUBox,const LKUSettings *);
