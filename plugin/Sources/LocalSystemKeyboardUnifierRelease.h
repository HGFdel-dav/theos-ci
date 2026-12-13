#pragma once
#include "LocalSystemKeyboardUnifierGesture.h"
/* Per-release, synchronous and main-thread only. No letters or typed text stored. */
typedef enum { LKU_RELEASE_PASS, LKU_RELEASE_SYMBOL, LKU_RELEASE_TAP } LKUReleaseRoute;
typedef struct {
 uint64_t gesture;
 uintptr_t keyIdentity;
 int index;
 LKUReleaseRoute route;
 bool closed;
} LKURelease;
LKUReleaseRoute local_systemkeyboardunifier_releaseBegin(LKURelease *,const LKUTracker *,LKUAction committed,uintptr_t key,bool live,bool tapFeedback,double now);
LKUReleaseRoute local_systemkeyboardunifier_releaseTake(LKURelease *,uint64_t gesture,uintptr_t key,unsigned letter,uint64_t flags,bool live);
void local_systemkeyboardunifier_releaseClose(LKURelease *);
LKUReleaseRoute local_systemkeyboardunifier_releaseEnd(const LKUTracker *,LKUReleaseRoute pending,LKUAction committed,uintptr_t key,bool live,bool feedback,double now,LKURelease *);
/* Haptics alone observe displacement but never defer/claim native drag events. */
LKUMoveRoute local_systemkeyboardunifier_releaseMove(LKUTracker *,LKUContext,LKUResult,double x,double y,double now);
