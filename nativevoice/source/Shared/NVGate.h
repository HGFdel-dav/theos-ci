#ifndef NV_GATE_H
#define NV_GATE_H

/*
 * NativeVoice local gate.
 *
 * C99-only, header-only state machine.  It deliberately owns no Objective-C,
 * Foundation, audio buffer, text, cursor, or persistence data.  The parent
 * controller owns those objects and must pass scope_valid at each boundary.
 *
 * A round is identified by epoch.  begin() creates a new epoch; cancel() also
 * advances it.  Every asynchronous permission/audio/final-result callback must
 * carry the epoch it was created with.  A stale epoch is rejected without
 * changing state.
 */

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define NV_GATE_SAMPLE_RATE_HZ       UINT32_C(16000)
#define NV_GATE_RECORD_SECONDS       UINT32_C(60)
#define NV_GATE_RECORD_WINDOW_MS     UINT64_C(60000)
#define NV_GATE_FINALIZE_WINDOW_MS   UINT64_C(15000)
#define NV_GATE_MAX_SAMPLES          (NV_GATE_SAMPLE_RATE_HZ * NV_GATE_RECORD_SECONDS)
/* One second is the largest accepted host frame; callers may push less. */
#define NV_GATE_MAX_FRAME_SAMPLES    NV_GATE_SAMPLE_RATE_HZ

#ifndef UINT64_MAX
#define NV_GATE_UINT64_MAX UINT64_C(18446744073709551615)
#else
#define NV_GATE_UINT64_MAX UINT64_MAX
#endif

typedef enum NVGatePhase {
    NV_GATE_IDLE = 0,
    NV_GATE_PERMISSION = 1,
    NV_GATE_RECORDING = 2,
    NV_GATE_FINALIZING = 3
} NVGatePhase;

typedef enum NVGateStatus {
    NV_GATE_OK = 0,
    NV_GATE_CANCELLED = 1,
    NV_GATE_STALE_EPOCH = 2,
    NV_GATE_WRONG_PHASE = 3,
    NV_GATE_SCOPE_REQUIRED = 4,
    NV_GATE_TIMEOUT = 5,
    NV_GATE_INVALID_INPUT = 6,
    NV_GATE_FRAME_TOO_LARGE = 7,
    NV_GATE_SAMPLE_OVERFLOW = 8,
    NV_GATE_PARTIAL_NOT_COMMITTABLE = 9,
    NV_GATE_EMPTY_RESULT = 10,
    NV_GATE_ALREADY_DONE = 11,
    NV_GATE_EPOCH_EXHAUSTED = 12
} NVGateStatus;

typedef enum NVGateCommitKind {
    /* Preview is intentionally never a commit. */
    NV_GATE_COMMIT_PARTIAL = 0,
    NV_GATE_COMMIT_FINAL = 1
} NVGateCommitKind;

typedef struct NVGate {
    NVGatePhase phase;
    uint64_t epoch;
    uint64_t record_deadline_ms;
    uint64_t finalize_deadline_ms;
    uint32_t total_samples;
    bool finished;
    bool committed;
    bool previewed;
} NVGate;

static inline uint64_t nv_gate_add_ms(uint64_t now_ms, uint64_t delta_ms)
{
    if (NV_GATE_UINT64_MAX - now_ms < delta_ms) {
        return NV_GATE_UINT64_MAX;
    }
    return now_ms + delta_ms;
}

static inline bool nv_gate_due(uint64_t now_ms, uint64_t deadline_ms)
{
    return now_ms >= deadline_ms;
}

static inline void nv_gate_init(NVGate *gate)
{
    if (gate == (NVGate *)0) {
        return;
    }
    gate->phase = NV_GATE_IDLE;
    gate->epoch = UINT64_C(0);
    gate->record_deadline_ms = UINT64_C(0);
    gate->finalize_deadline_ms = UINT64_C(0);
    gate->total_samples = UINT32_C(0);
    gate->finished = false;
    gate->committed = false;
    gate->previewed = false;
}

static inline uint64_t nv_gate_epoch(const NVGate *gate)
{
    return gate == (const NVGate *)0 ? UINT64_C(0) : gate->epoch;
}

static inline NVGatePhase nv_gate_phase(const NVGate *gate)
{
    return gate == (const NVGate *)0 ? NV_GATE_IDLE : gate->phase;
}

static inline bool nv_gate_epoch_matches(const NVGate *gate, uint64_t epoch)
{
    return gate != (const NVGate *)0 && gate->phase != NV_GATE_IDLE &&
           gate->epoch == epoch;
}

/* Permission/audio callbacks may be delivered only for this live round. */
static inline bool nv_gate_callback_allowed(const NVGate *gate, uint64_t epoch)
{
    return nv_gate_epoch_matches(gate, epoch);
}

/* Invalidate the active round.  The old epoch can never be used again. */
static inline NVGateStatus nv_gate_invalidate(NVGate *gate)
{
    if (gate == (NVGate *)0) {
        return NV_GATE_INVALID_INPUT;
    }
    if (gate->epoch == NV_GATE_UINT64_MAX) {
        /* Safe fail-closed terminal state: no later round can be started. */
        gate->phase = NV_GATE_IDLE;
        gate->record_deadline_ms = UINT64_C(0);
        gate->finalize_deadline_ms = UINT64_C(0);
        gate->total_samples = UINT32_C(0);
        gate->finished = false;
        gate->committed = false;
        gate->previewed = false;
        return NV_GATE_EPOCH_EXHAUSTED;
    }
    gate->epoch += UINT64_C(1);
    gate->phase = NV_GATE_IDLE;
    gate->record_deadline_ms = UINT64_C(0);
    gate->finalize_deadline_ms = UINT64_C(0);
    gate->total_samples = UINT32_C(0);
    gate->finished = false;
    gate->committed = false;
    gate->previewed = false;
    return NV_GATE_CANCELLED;
}

/* Start a round.  scope_valid is supplied by the parent controller. */
static inline NVGateStatus nv_gate_begin(NVGate *gate, uint64_t now_ms,
                                          bool scope_valid)
{
    (void)now_ms;
    if (gate == (NVGate *)0) {
        return NV_GATE_INVALID_INPUT;
    }
    if (!scope_valid) {
        /* Focus loss is sticky: returning focus cannot revive this epoch. */
        if (gate->phase != NV_GATE_IDLE) (void)nv_gate_invalidate(gate);
        return NV_GATE_SCOPE_REQUIRED;
    }
    if (gate->phase != NV_GATE_IDLE) {
        return NV_GATE_WRONG_PHASE;
    }
    if (gate->epoch == NV_GATE_UINT64_MAX) {
        return NV_GATE_EPOCH_EXHAUSTED;
    }
    gate->epoch += UINT64_C(1);
    gate->phase = NV_GATE_PERMISSION;
    gate->record_deadline_ms = UINT64_C(0);
    gate->finalize_deadline_ms = UINT64_C(0);
    gate->total_samples = UINT32_C(0);
    gate->finished = false;
    gate->committed = false;
    gate->previewed = false;
    return NV_GATE_OK;
}

/* Complete the permission step using the epoch captured by the request. */
static inline NVGateStatus nv_gate_permission(NVGate *gate, uint64_t epoch,
                                               uint64_t now_ms, bool granted,
                                               bool scope_valid)
{
    if (gate == (NVGate *)0) {
        return NV_GATE_INVALID_INPUT;
    }
    if (gate->epoch != epoch) {
        return NV_GATE_STALE_EPOCH;
    }
    if (gate->phase != NV_GATE_PERMISSION) {
        return NV_GATE_WRONG_PHASE;
    }
    if (!scope_valid) {
        /* Focus loss is sticky: returning focus cannot revive this epoch. */
        if (gate->phase != NV_GATE_IDLE) (void)nv_gate_invalidate(gate);
        return NV_GATE_SCOPE_REQUIRED;
    }
    if (!granted) {
        return nv_gate_invalidate(gate);
    }
    gate->phase = NV_GATE_RECORDING;
    gate->record_deadline_ms = nv_gate_add_ms(now_ms,
                                               NV_GATE_RECORD_WINDOW_MS);
    gate->finalize_deadline_ms = UINT64_C(0);
    return NV_GATE_OK;
}

/* Push metadata for an audio frame; the parent retains/owns the actual PCM. */
static inline NVGateStatus nv_gate_push(NVGate *gate, uint64_t epoch,
                                         const void *samples,
                                         uint32_t sample_count)
{
    if (gate == (NVGate *)0) {
        return NV_GATE_INVALID_INPUT;
    }
    if (gate->epoch != epoch) {
        return NV_GATE_STALE_EPOCH;
    }
    if (gate->phase != NV_GATE_RECORDING) {
        return NV_GATE_WRONG_PHASE;
    }
    if (samples == (const void *)0 || sample_count == UINT32_C(0)) {
        return NV_GATE_INVALID_INPUT;
    }
    if (sample_count > NV_GATE_MAX_FRAME_SAMPLES) {
        return NV_GATE_FRAME_TOO_LARGE;
    }
    if (gate->total_samples > NV_GATE_MAX_SAMPLES - sample_count) {
        return NV_GATE_SAMPLE_OVERFLOW;
    }
    gate->total_samples += sample_count;
    return NV_GATE_OK;
}

/* Partial data can be displayed by the parent, but this never commits it. */
static inline NVGateStatus nv_gate_preview(NVGate *gate, uint64_t epoch,
                                            bool scope_valid)
{
    if (gate == (NVGate *)0) {
        return NV_GATE_INVALID_INPUT;
    }
    if (gate->epoch != epoch) {
        return NV_GATE_STALE_EPOCH;
    }
    if (gate->phase != NV_GATE_RECORDING && gate->phase != NV_GATE_FINALIZING) {
        return NV_GATE_WRONG_PHASE;
    }
    if (!scope_valid) {
        /* Focus loss is sticky: returning focus cannot revive this epoch. */
        if (gate->phase != NV_GATE_IDLE) (void)nv_gate_invalidate(gate);
        return NV_GATE_SCOPE_REQUIRED;
    }
    if (gate->committed) {
        return NV_GATE_ALREADY_DONE;
    }
    gate->previewed = true;
    return NV_GATE_OK;
}

/* Finish exactly once and open the 15-second finalization window. */
static inline NVGateStatus nv_gate_finish(NVGate *gate, uint64_t epoch,
                                           uint64_t now_ms, bool scope_valid)
{
    if (gate == (NVGate *)0) {
        return NV_GATE_INVALID_INPUT;
    }
    if (gate->epoch != epoch) {
        return NV_GATE_STALE_EPOCH;
    }
    if (gate->phase != NV_GATE_RECORDING) {
        return gate->finished ? NV_GATE_ALREADY_DONE : NV_GATE_WRONG_PHASE;
    }
    if (!scope_valid) {
        /* Focus loss is sticky: returning focus cannot revive this epoch. */
        if (gate->phase != NV_GATE_IDLE) (void)nv_gate_invalidate(gate);
        return NV_GATE_SCOPE_REQUIRED;
    }
    if (nv_gate_due(now_ms, gate->record_deadline_ms)) {
        (void)nv_gate_invalidate(gate);
        return NV_GATE_TIMEOUT;
    }
    gate->phase = NV_GATE_FINALIZING;
    gate->finished = true;
    gate->finalize_deadline_ms = nv_gate_add_ms(now_ms,
                                                 NV_GATE_FINALIZE_WINDOW_MS);
    return NV_GATE_OK;
}

/* Commit one complete result.  PARTIAL is always rejected. */
static inline NVGateStatus nv_gate_commit(NVGate *gate, uint64_t epoch,
                                           uint64_t now_ms, bool scope_valid,
                                           NVGateCommitKind kind)
{
    if (gate == (NVGate *)0) {
        return NV_GATE_INVALID_INPUT;
    }
    if (gate->epoch != epoch) {
        return NV_GATE_STALE_EPOCH;
    }
    if (gate->phase != NV_GATE_FINALIZING) {
        return NV_GATE_WRONG_PHASE;
    }
    if (gate->committed) {
        return NV_GATE_ALREADY_DONE;
    }
    if (!scope_valid) {
        /* Focus loss is sticky: returning focus cannot revive this epoch. */
        if (gate->phase != NV_GATE_IDLE) (void)nv_gate_invalidate(gate);
        return NV_GATE_SCOPE_REQUIRED;
    }
    if (nv_gate_due(now_ms, gate->finalize_deadline_ms)) {
        (void)nv_gate_invalidate(gate);
        return NV_GATE_TIMEOUT;
    }
    if (kind != NV_GATE_COMMIT_FINAL) {
        return NV_GATE_PARTIAL_NOT_COMMITTABLE;
    }
    if (gate->total_samples == UINT32_C(0)) {
        return NV_GATE_EMPTY_RESULT;
    }
    gate->committed = true;
    return NV_GATE_OK;
}

/* Cancel only the epoch named by the caller; stale callbacks cannot cancel a new round. */
static inline NVGateStatus nv_gate_cancel(NVGate *gate, uint64_t epoch)
{
    if (gate == (NVGate *)0) {
        return NV_GATE_INVALID_INPUT;
    }
    if (gate->epoch != epoch) {
        return NV_GATE_STALE_EPOCH;
    }
    if (gate->phase == NV_GATE_IDLE) {
        return NV_GATE_WRONG_PHASE;
    }
    if (gate->committed) {
        return NV_GATE_ALREADY_DONE;
    }
    return nv_gate_invalidate(gate);
}

/* Enforce both deadlines without accepting an audio/final callback afterward. */
static inline NVGateStatus nv_gate_tick(NVGate *gate, uint64_t epoch,
                                         uint64_t now_ms)
{
    if (gate == (NVGate *)0) {
        return NV_GATE_INVALID_INPUT;
    }
    if (gate->epoch != epoch) {
        return NV_GATE_STALE_EPOCH;
    }
    if (gate->phase == NV_GATE_RECORDING &&
        nv_gate_due(now_ms, gate->record_deadline_ms)) {
        (void)nv_gate_invalidate(gate);
        return NV_GATE_TIMEOUT;
    }
    if (gate->phase == NV_GATE_FINALIZING && !gate->committed &&
        nv_gate_due(now_ms, gate->finalize_deadline_ms)) {
        (void)nv_gate_invalidate(gate);
        return NV_GATE_TIMEOUT;
    }
    return gate->phase == NV_GATE_IDLE ? NV_GATE_WRONG_PHASE : NV_GATE_OK;
}

#ifdef __cplusplus
}
#endif

#endif /* NV_GATE_H */
