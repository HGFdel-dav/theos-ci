#pragma once
#include <stdbool.h>
#include <stdint.h>
#include <limits.h>

/* Main-queue policy. A transaction token alone does not identify a retry.
 * Tickets prevent a second poll chain in the SAME attempt. No timers here. */
typedef struct {
    uint64_t epoch, nextTicket, pendingTicket, nextHost, hostRequest;
    bool active, waiting;
} PXCloneOpenAttempt;
static inline void PXCloneOpenAttemptStop(PXCloneOpenAttempt *s) {
    if (!s) return;
    s->active = s->waiting = false;
    s->pendingTicket = s->hostRequest = 0;
}
static inline uint64_t PXCloneOpenAttemptBegin(PXCloneOpenAttempt *s, bool waiting) {
    PXCloneOpenAttemptStop(s);
    if (!s || s->epoch == UINT64_MAX) return 0; /* fail closed, never wrap */
    ++s->epoch;
    s->waiting = waiting;
    s->active = !waiting;
    return s->epoch;
}
static inline bool PXCloneOpenAttemptCurrent(const PXCloneOpenAttempt *s, uint64_t epoch) {
    return s && epoch && s->epoch == epoch && s->active;
}
static inline uint64_t PXCloneOpenAttemptHost(PXCloneOpenAttempt *s, uint64_t epoch) {
    if (!PXCloneOpenAttemptCurrent(s, epoch) || s->nextHost == UINT64_MAX) return 0;
    s->hostRequest = ++s->nextHost;
    return s->hostRequest;
}
static inline bool PXCloneOpenAttemptHostCurrent(const PXCloneOpenAttempt *s, uint64_t epoch, uint64_t request) {
    return PXCloneOpenAttemptCurrent(s, epoch) && request && s->hostRequest == request;
}
static inline bool PXCloneOpenAttemptWaiting(const PXCloneOpenAttempt *s, uint64_t epoch) {
    return s && epoch && s->epoch == epoch && s->waiting && !s->active;
}
static inline bool PXCloneOpenAttemptActivate(PXCloneOpenAttempt *s, uint64_t epoch) {
    if (!PXCloneOpenAttemptWaiting(s, epoch)) return false;
    s->waiting = false; s->active = true;
    return true;
}
static inline uint64_t PXCloneOpenAttemptQueue(PXCloneOpenAttempt *s, uint64_t epoch) {
    if (!PXCloneOpenAttemptCurrent(s, epoch) || s->pendingTicket || s->nextTicket == UINT64_MAX) return 0;
    s->pendingTicket = ++s->nextTicket;
    return s->pendingTicket;
}
static inline bool PXCloneOpenAttemptConsume(PXCloneOpenAttempt *s, uint64_t epoch, uint64_t ticket) {
    if (!PXCloneOpenAttemptCurrent(s, epoch) || !ticket || s->pendingTicket != ticket) return false;
    s->pendingTicket = 0;
    return true;
}
