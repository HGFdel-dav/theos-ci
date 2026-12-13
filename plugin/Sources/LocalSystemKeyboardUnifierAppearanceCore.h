#pragma once
#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>
/* UIKit-independent policy used by the real view adapter, not a duplicate model. */
typedef struct { double red,green,blue,alpha; } LKUStyleColor;
bool local_systemkeyboardunifier_parseStyleColor(const char *,LKUStyleColor *);
typedef struct { bool owned; uintptr_t native,last; } LKUStyleSlot;
typedef enum { LKU_STYLE_NONE, LKU_STYLE_APPLY, LKU_STYLE_RESTORE } LKUStyleWrite;
typedef enum { LKU_STYLE_OFF, LKU_STYLE_LIGHT, LKU_STYLE_DARK, LKU_STYLE_TEXT } LKUStyleTarget;
LKUStyleTarget local_systemkeyboardunifier_styleTarget(bool master,bool scope,bool label,bool marked,bool gradient,bool background,bool dark);
const char *local_systemkeyboardunifier_backgroundDefault(LKUStyleTarget target);
/* Native getter/setter values are retained by the Objective-C adapter. Tokens
   only express pointer identity; nil is legal and different from no snapshot. */
LKUStyleWrite local_systemkeyboardunifier_styleWrite(LKUStyleSlot *,uintptr_t current,uintptr_t wanted,bool enabled);
typedef struct { double x,y,width,height; } LKUStyleRect;
#define LKU_STYLE_PATTERN_PIXELS 131072u
#define LKU_STYLE_CACHE_PIXELS 1048576u
typedef struct { size_t pixels; } LKUStyleBudget;
/* Original setters sometimes echo our getter value. Treat that as our own value,
   not a fresh native baseline, or disabling would retain the pattern forever. */
bool local_systemkeyboardunifier_styleEcho(const LKUStyleSlot *,uintptr_t incoming);
/* Called under the adapter's one shared lock. Failure leaves the budget intact. */
bool local_systemkeyboardunifier_styleResizeBudget(LKUStyleBudget *,size_t previous,size_t wanted);
/* A pattern is bounded in both points and rendered pixels. Every output is zero
   on failure, so malformed/huge geometry cannot reuse the previous draw size. */
bool local_systemkeyboardunifier_stylePatternSize(LKUStyleRect,double scale,size_t *pixelsWide,size_t *pixelsHigh);
bool local_systemkeyboardunifier_styleTextSpan(LKUStyleRect bounds,LKUStyleRect text,double *start,double *end);

/* Per-thread bounded recursion protection for the same key, not all keys. */
typedef struct { uintptr_t keys[8]; size_t count; } LKUStyleKeyStack;
bool local_systemkeyboardunifier_styleEnterKey(LKUStyleKeyStack *,uintptr_t key);
bool local_systemkeyboardunifier_styleLeaveKey(LKUStyleKeyStack *,uintptr_t key);

/* Commit a setter result only after its getter confirms the intended value.
   copied-but-equal values use their actual identity; a failed setter cannot
   claim a later foreign value or discard an unchanged earlier ownership. */
bool local_systemkeyboardunifier_styleConfirm(LKUStyleSlot *planned,const LKUStyleSlot *previous,
 LKUStyleWrite action,uintptr_t actual,bool matches);
