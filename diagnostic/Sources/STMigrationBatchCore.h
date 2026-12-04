// SPDX-License-Identifier: MIT
#pragma once
#include <stdbool.h>
#include <stddef.h>
typedef enum {
    STBatchPrepared,STBatchCapturing,STBatchCaptured,STBatchPublishing,
    STBatchVerifying,STBatchCommitted,STBatchRollingBack,STBatchRolledBack,
    STBatchHeld,STBatchCanceled,STBatchInvalid
} STBatchState;
typedef struct {
    bool (*permit)(void *);
    bool (*persist)(void *,STBatchState);
    bool (*capture)(void *,size_t);
    bool (*verify_capture)(void *,size_t);
    bool (*publish)(void *,size_t);
    bool (*verify_output)(void *,size_t);
    bool (*retract)(void *,size_t);
    bool (*restore)(void *,size_t);
} STBatchOps;
typedef struct {STBatchState state;size_t captureAttempts,publishAttempts,recoveryFailures;} STBatchResult;
static inline bool STBatchValid(const STBatchOps *o,size_t sources,size_t targets) {
    return o&&sources&&sources<=32&&targets&&targets<=4&&o->permit&&o->persist&&o->capture&&
        o->verify_capture&&o->publish&&o->verify_output&&o->retract&&o->restore;
}
// Failed callbacks may have changed files. Recovery therefore checks EVERY
// output and source, including the failed and not-yet-attempted ones. Adapter
// must implement idempotent identity/readback checks, never an unconditional
// deletion or restoration. Rollback is allowed after consent was withdrawn.
static inline STBatchResult STBatchRollback(const STBatchOps *o,void *ctx,size_t sources,size_t targets) {
    STBatchResult r={STBatchInvalid,0,0,0};if(!STBatchValid(o,sources,targets))return r;
    r.state=STBatchHeld;
    if(!o->persist(ctx,STBatchRollingBack))return r;
    for(size_t i=targets;i;i--)if(!o->retract(ctx,i-1))r.recoveryFailures++;
    if(r.recoveryFailures)return r; // Never restore sources into a conflicting output name.
    for(size_t i=sources;i;i--)if(!o->restore(ctx,i-1))r.recoveryFailures++;
    if(r.recoveryFailures||!o->persist(ctx,STBatchRolledBack))return r;
    r.state=STBatchRolledBack;return r;
}
static inline STBatchResult STBatchExecute(const STBatchOps *o,void *ctx,size_t sources,size_t targets) {
    STBatchResult r={STBatchInvalid,0,0,0};if(!STBatchValid(o,sources,targets))return r;
    r.state=STBatchHeld;
    if(!o->permit(ctx)){r.state=STBatchCanceled;return r;}
    if(!o->persist(ctx,STBatchPrepared)||!o->persist(ctx,STBatchCapturing))return r;
    for(size_t i=0;i<sources;i++) {
        if(!o->permit(ctx))goto rollback;
        r.captureAttempts++;
        if(!o->capture(ctx,i))goto rollback;
    }
    for(size_t i=0;i<sources;i++)if(!o->verify_capture(ctx,i))goto rollback;
    if(!o->persist(ctx,STBatchCaptured)||!o->persist(ctx,STBatchPublishing))goto rollback;
    for(size_t i=0;i<targets;i++) {
        if(!o->permit(ctx))goto rollback;
        r.publishAttempts++;
        if(!o->publish(ctx,i))goto rollback;
    }
    if(!o->persist(ctx,STBatchVerifying))goto rollback;
    for(size_t i=0;i<targets;i++)if(!o->verify_output(ctx,i))goto rollback;
    // Open old fds and recreated legacy names can invalidate an initially good
    // capture after publishing. Do not seal the batch without checking again.
    for(size_t i=0;i<sources;i++)if(!o->verify_capture(ctx,i))goto rollback;
    if(!o->permit(ctx))goto rollback;
    // If receipt durability is uncertain, keep all objects and ask recovery to
    // inspect disk. A failed persist is NOT permission to undo a possible commit.
    if(!o->persist(ctx,STBatchCommitted))return r;
    r.state=STBatchCommitted;return r;
rollback: {
    STBatchResult back=STBatchRollback(o,ctx,sources,targets);
    back.captureAttempts=r.captureAttempts;back.publishAttempts=r.publishAttempts;return back;
}}
