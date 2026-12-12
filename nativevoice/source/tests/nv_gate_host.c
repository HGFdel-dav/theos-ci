/* Linux C99 host tests: include the production header, never a copy/model. */
#include "../Shared/NVGate.h"
#include <inttypes.h>
#include <stddef.h>
#include <stdio.h>

static unsigned long checks;
static unsigned long failures;
static unsigned int tests;
static const char *test_name;
static const int16_t pcm[NV_GATE_MAX_FRAME_SAMPLES] = { 0 };

static const char *status_name(NVGateStatus s)
{
    static const char *const names[] = {
        "OK", "CANCELLED", "STALE_EPOCH", "WRONG_PHASE", "SCOPE_REQUIRED",
        "TIMEOUT", "INVALID_INPUT", "FRAME_TOO_LARGE", "SAMPLE_OVERFLOW",
        "PARTIAL_NOT_COMMITTABLE", "EMPTY_RESULT", "ALREADY_DONE", "EPOCH_EXHAUSTED"
    };
    unsigned int n = (unsigned int)s;
    return n < sizeof names / sizeof names[0] ? names[n] : "UNKNOWN";
}

#define CHECK(expr) do { \
    ++checks; \
    if (!(expr)) { \
        ++failures; \
        printf("FAIL %s:%d: %s\n", test_name, __LINE__, #expr); \
    } \
} while (0)

#define STATUS(expr, expected) do { \
    NVGateStatus got_ = (expr); \
    NVGateStatus want_ = (expected); \
    ++checks; \
    if (got_ != want_) { \
        ++failures; \
        printf("FAIL %s:%d: %s got=%s expected=%s\n", \
               test_name, __LINE__, #expr, status_name(got_), status_name(want_)); \
    } \
} while (0)

static bool same(const NVGate *a, const NVGate *b)
{
    return a->phase == b->phase && a->epoch == b->epoch &&
           a->record_deadline_ms == b->record_deadline_ms &&
           a->finalize_deadline_ms == b->finalize_deadline_ms &&
           a->total_samples == b->total_samples && a->finished == b->finished &&
           a->committed == b->committed && a->previewed == b->previewed;
}

#define REJECT(g, expr, expected) do { \
    NVGate saved_ = (g); \
    STATUS((expr), (expected)); \
    CHECK(same(&(g), &saved_)); \
} while (0)

static void clean_idle(const NVGate *g)
{
    CHECK(g->phase == NV_GATE_IDLE);
    CHECK(g->record_deadline_ms == 0 && g->finalize_deadline_ms == 0);
    CHECK(g->total_samples == 0);
    CHECK(!g->finished && !g->committed && !g->previewed);
    CHECK(!nv_gate_callback_allowed(g, g->epoch));
}

/* stage 0 idle, 1 permission, 2 recording, 3 finalizing, 4 committed. */
static void fixture(NVGate *g, unsigned int stage)
{
    nv_gate_init(g);
    if (stage == 0) return;
    STATUS(nv_gate_begin(g, 100, true), NV_GATE_OK);
    if (stage == 1) return;
    STATUS(nv_gate_permission(g, g->epoch, 200, true, true), NV_GATE_OK);
    STATUS(nv_gate_push(g, g->epoch, pcm, 16), NV_GATE_OK);
    if (stage == 2) return;
    STATUS(nv_gate_finish(g, g->epoch, 300, true), NV_GATE_OK);
    if (stage == 3) return;
    STATUS(nv_gate_commit(g, g->epoch, 400, true, NV_GATE_COMMIT_FINAL), NV_GATE_OK);
}

static void stale_all(NVGate *g, uint64_t old)
{
    REJECT(*g, nv_gate_permission(g, old, 500, true, true), NV_GATE_STALE_EPOCH);
    REJECT(*g, nv_gate_push(g, old, pcm, 1), NV_GATE_STALE_EPOCH);
    REJECT(*g, nv_gate_preview(g, old, true), NV_GATE_STALE_EPOCH);
    REJECT(*g, nv_gate_finish(g, old, 500, true), NV_GATE_STALE_EPOCH);
    REJECT(*g, nv_gate_commit(g, old, 500, true, NV_GATE_COMMIT_FINAL), NV_GATE_STALE_EPOCH);
    REJECT(*g, nv_gate_cancel(g, old), NV_GATE_STALE_EPOCH);
    REJECT(*g, nv_gate_tick(g, old, 500), NV_GATE_STALE_EPOCH);
    CHECK(!nv_gate_epoch_matches(g, old));
    CHECK(!nv_gate_callback_allowed(g, old));
}

static void null_and_init(void)
{
    NVGate g;
    nv_gate_init(NULL);
    nv_gate_init(&g);
    clean_idle(&g);
    CHECK(nv_gate_epoch(&g) == 0 && nv_gate_phase(&g) == NV_GATE_IDLE);
    CHECK(nv_gate_epoch(NULL) == 0 && nv_gate_phase(NULL) == NV_GATE_IDLE);
    CHECK(!nv_gate_epoch_matches(NULL, 0));
    CHECK(!nv_gate_callback_allowed(NULL, 0));
    STATUS(nv_gate_invalidate(NULL), NV_GATE_INVALID_INPUT);
    STATUS(nv_gate_begin(NULL, 0, true), NV_GATE_INVALID_INPUT);
    STATUS(nv_gate_permission(NULL, 0, 0, true, true), NV_GATE_INVALID_INPUT);
    STATUS(nv_gate_push(NULL, 0, pcm, 1), NV_GATE_INVALID_INPUT);
    STATUS(nv_gate_preview(NULL, 0, true), NV_GATE_INVALID_INPUT);
    STATUS(nv_gate_finish(NULL, 0, 0, true), NV_GATE_INVALID_INPUT);
    STATUS(nv_gate_commit(NULL, 0, 0, true, NV_GATE_COMMIT_FINAL), NV_GATE_INVALID_INPUT);
    STATUS(nv_gate_cancel(NULL, 0), NV_GATE_INVALID_INPUT);
    STATUS(nv_gate_tick(NULL, 0, 0), NV_GATE_INVALID_INPUT);
}

static void successful_round(void)
{
    NVGate g;
    uint64_t e;
    fixture(&g, 1);
    e = g.epoch;
    CHECK(e == 1 && nv_gate_phase(&g) == NV_GATE_PERMISSION);
    CHECK(nv_gate_callback_allowed(&g, e));
    STATUS(nv_gate_permission(&g, e, 125, true, true), NV_GATE_OK);
    CHECK(g.record_deadline_ms == 60125 && g.finalize_deadline_ms == 0);
    STATUS(nv_gate_push(&g, e, pcm, 3200), NV_GATE_OK);
    STATUS(nv_gate_preview(&g, e, true), NV_GATE_OK);
    STATUS(nv_gate_preview(&g, e, true), NV_GATE_OK);
    CHECK(g.previewed && !g.committed && g.total_samples == 3200);
    STATUS(nv_gate_finish(&g, e, 200, true), NV_GATE_OK);
    CHECK(g.finished && g.phase == NV_GATE_FINALIZING);
    CHECK(g.finalize_deadline_ms == 15200);
    STATUS(nv_gate_preview(&g, e, true), NV_GATE_OK);
    REJECT(g, nv_gate_finish(&g, e, 201, true), NV_GATE_ALREADY_DONE);
    REJECT(g, nv_gate_commit(&g, e, 201, true, NV_GATE_COMMIT_PARTIAL), NV_GATE_PARTIAL_NOT_COMMITTABLE);
    REJECT(g, nv_gate_commit(&g, e, 201, true, (NVGateCommitKind)99), NV_GATE_PARTIAL_NOT_COMMITTABLE);
    STATUS(nv_gate_commit(&g, e, 15199, true, NV_GATE_COMMIT_FINAL), NV_GATE_OK);
    CHECK(g.committed && g.finished && g.total_samples == 3200);
    REJECT(g, nv_gate_finish(&g, e, 15201, true), NV_GATE_ALREADY_DONE);
    REJECT(g, nv_gate_commit(&g, e, 15201, true, NV_GATE_COMMIT_FINAL), NV_GATE_ALREADY_DONE);
    REJECT(g, nv_gate_preview(&g, e, true), NV_GATE_ALREADY_DONE);
    REJECT(g, nv_gate_cancel(&g, e), NV_GATE_ALREADY_DONE);
    STATUS(nv_gate_tick(&g, e, 999999), NV_GATE_OK);
    CHECK(g.committed);
    /* Explicit lifecycle retirement, not an implicit post-commit reset. */
    STATUS(nv_gate_invalidate(&g), NV_GATE_CANCELLED);
    clean_idle(&g);
    STATUS(nv_gate_begin(&g, 1000000, true), NV_GATE_OK);
    stale_all(&g, e);
}

static void permission_denied_and_cancel(void)
{
    NVGate g;
    uint64_t e;
    unsigned int stage;
    fixture(&g, 1);
    e = g.epoch;
    STATUS(nv_gate_permission(&g, e, 200, false, true), NV_GATE_CANCELLED);
    CHECK(g.epoch == e + 1);
    clean_idle(&g);
    stale_all(&g, e);
    STATUS(nv_gate_begin(&g, 300, true), NV_GATE_OK);
    stale_all(&g, e);
    for (stage = 1; stage <= 3; ++stage) {
        fixture(&g, stage);
        e = g.epoch;
        STATUS(nv_gate_preview(&g, e, true), stage == 1 ? NV_GATE_WRONG_PHASE : NV_GATE_OK);
        STATUS(nv_gate_cancel(&g, e), NV_GATE_CANCELLED);
        CHECK(g.epoch == e + 1);
        clean_idle(&g);
        REJECT(g, nv_gate_cancel(&g, g.epoch), NV_GATE_WRONG_PHASE);
        stale_all(&g, e);
        STATUS(nv_gate_begin(&g, 500, true), NV_GATE_OK);
        stale_all(&g, e);
    }
}

static void wrong_phases(void)
{
    NVGate g;
    unsigned int stage;
    for (stage = 0; stage <= 4; ++stage) {
        uint64_t e;
        fixture(&g, stage);
        e = g.epoch;
        if (stage != 0)
            REJECT(g, nv_gate_begin(&g, 500, true), NV_GATE_WRONG_PHASE);
        if (stage != 1)
            REJECT(g, nv_gate_permission(&g, e, 500, true, true), NV_GATE_WRONG_PHASE);
        if (stage != 2)
            REJECT(g, nv_gate_push(&g, e, pcm, 1), NV_GATE_WRONG_PHASE);
        if (stage < 2)
            REJECT(g, nv_gate_preview(&g, e, true), NV_GATE_WRONG_PHASE);
        if (stage < 2)
            REJECT(g, nv_gate_finish(&g, e, 500, true), NV_GATE_WRONG_PHASE);
        if (stage < 3)
            REJECT(g, nv_gate_commit(&g, e, 500, true, NV_GATE_COMMIT_FINAL), NV_GATE_WRONG_PHASE);
        if (stage == 0)
            REJECT(g, nv_gate_cancel(&g, e), NV_GATE_WRONG_PHASE);
        if (stage == 0)
            REJECT(g, nv_gate_tick(&g, e, 500), NV_GATE_WRONG_PHASE);
    }
}

static void sample_limits(void)
{
    NVGate g;
    uint64_t e;
    unsigned int i;
    CHECK(NV_GATE_SAMPLE_RATE_HZ == 16000);
    CHECK(NV_GATE_MAX_FRAME_SAMPLES == 16000);
    CHECK(NV_GATE_MAX_SAMPLES == 960000);
    fixture(&g, 1);
    e = g.epoch;
    STATUS(nv_gate_permission(&g, e, 200, true, true), NV_GATE_OK);
    REJECT(g, nv_gate_push(&g, e, pcm, 0), NV_GATE_INVALID_INPUT);
    REJECT(g, nv_gate_push(&g, e, NULL, 0), NV_GATE_INVALID_INPUT);
    REJECT(g, nv_gate_push(&g, e, NULL, 1), NV_GATE_INVALID_INPUT);
    REJECT(g, nv_gate_push(&g, e, pcm, 16001), NV_GATE_FRAME_TOO_LARGE);
    REJECT(g, nv_gate_push(&g, e, pcm, UINT32_MAX), NV_GATE_FRAME_TOO_LARGE);
    for (i = 0; i < 59; ++i) {
        STATUS(nv_gate_push(&g, e, pcm, 16000), NV_GATE_OK);
        CHECK(g.total_samples == (i + 1) * UINT32_C(16000));
    }
    STATUS(nv_gate_push(&g, e, pcm, 15999), NV_GATE_OK);
    CHECK(g.total_samples == 959999);
    REJECT(g, nv_gate_push(&g, e, pcm, 2), NV_GATE_SAMPLE_OVERFLOW);
    STATUS(nv_gate_push(&g, e, pcm, 1), NV_GATE_OK);
    CHECK(g.total_samples == 960000);
    REJECT(g, nv_gate_push(&g, e, pcm, 1), NV_GATE_SAMPLE_OVERFLOW);
    REJECT(g, nv_gate_push(&g, e, pcm, 16000), NV_GATE_SAMPLE_OVERFLOW);
    STATUS(nv_gate_finish(&g, e, 300, true), NV_GATE_OK);
    STATUS(nv_gate_commit(&g, e, 400, true, NV_GATE_COMMIT_FINAL), NV_GATE_OK);
    fixture(&g, 1);
    STATUS(nv_gate_permission(&g, g.epoch, 200, true, true), NV_GATE_OK);
    for (i = 0; i < 60; ++i)
        STATUS(nv_gate_push(&g, g.epoch, pcm, 16000), NV_GATE_OK);
    CHECK(g.total_samples == 960000);
    REJECT(g, nv_gate_push(&g, g.epoch, pcm, 1), NV_GATE_SAMPLE_OVERFLOW);
}

static void empty_and_partial(void)
{
    NVGate g;
    fixture(&g, 1);
    STATUS(nv_gate_permission(&g, g.epoch, 200, true, true), NV_GATE_OK);
    STATUS(nv_gate_preview(&g, g.epoch, true), NV_GATE_OK);
    STATUS(nv_gate_finish(&g, g.epoch, 300, true), NV_GATE_OK);
    CHECK(g.total_samples == 0 && g.previewed && !g.committed);
    REJECT(g, nv_gate_commit(&g, g.epoch, 400, true, NV_GATE_COMMIT_PARTIAL), NV_GATE_PARTIAL_NOT_COMMITTABLE);
    REJECT(g, nv_gate_commit(&g, g.epoch, 400, true, NV_GATE_COMMIT_FINAL), NV_GATE_EMPTY_RESULT);
    REJECT(g, nv_gate_push(&g, g.epoch, pcm, 1), NV_GATE_WRONG_PHASE);
    STATUS(nv_gate_cancel(&g, g.epoch), NV_GATE_CANCELLED);
    clean_idle(&g);
}

static void exact_deadlines(void)
{
    NVGate g;
    unsigned int which, offset;
    CHECK(NV_GATE_RECORD_WINDOW_MS == UINT64_C(60000));
    CHECK(NV_GATE_FINALIZE_WINDOW_MS == UINT64_C(15000));
    for (which = 0; which < 4; ++which) {
        for (offset = 0; offset < 3; ++offset) {
            uint64_t e, deadline, now;
            NVGateStatus r;
            fixture(&g, which >= 2 ? 3 : 2);
            e = g.epoch;
            deadline = which >= 2 ? g.finalize_deadline_ms : g.record_deadline_ms;
            CHECK(deadline == (which >= 2 ? UINT64_C(15300) : UINT64_C(60200)));
            now = deadline - 1 + offset;
            if (which == 0) r = nv_gate_finish(&g, e, now, true);
            else if (which == 2) r = nv_gate_commit(&g, e, now, true, NV_GATE_COMMIT_FINAL);
            else r = nv_gate_tick(&g, e, now);
            STATUS(r, offset == 0 ? NV_GATE_OK : NV_GATE_TIMEOUT);
            if (offset != 0) {
                CHECK(g.epoch == e + 1);
                clean_idle(&g);
                stale_all(&g, e);
            }
        }
    }
    CHECK(!nv_gate_due(999, 1000));
    CHECK(nv_gate_due(1000, 1000) && nv_gate_due(1001, 1000));
}

static void saturated_times(void)
{
    const uint64_t max = NV_GATE_UINT64_MAX;
    NVGate g;
    unsigned int i;
    CHECK(nv_gate_add_ms(0, 0) == 0);
    CHECK(nv_gate_add_ms(max, 0) == max);
    CHECK(nv_gate_add_ms(max, 1) == max);
    CHECK(nv_gate_add_ms(max - 60000, 60000) == max);
    CHECK(nv_gate_add_ms(max - 59999, 60000) == max);
    CHECK(nv_gate_add_ms(1, max) == max);
    for (i = 0; i < 3; ++i) {
        uint64_t now = i == 0 ? max - 60000 : (i == 1 ? max - 1 : max);
        uint64_t e;
        fixture(&g, 1);
        e = g.epoch;
        STATUS(nv_gate_permission(&g, e, now, true, true), NV_GATE_OK);
        CHECK(g.record_deadline_ms == max);
        if (now < max) STATUS(nv_gate_tick(&g, e, max - 1), NV_GATE_OK);
        STATUS(nv_gate_tick(&g, e, max), NV_GATE_TIMEOUT);
        clean_idle(&g);
    }
    for (i = 0; i < 2; ++i) {
        fixture(&g, 1);
        STATUS(nv_gate_permission(&g, g.epoch, max - 30000, true, true), NV_GATE_OK);
        STATUS(nv_gate_push(&g, g.epoch, pcm, 1), NV_GATE_OK);
        STATUS(nv_gate_finish(&g, g.epoch, max - 14000, true), NV_GATE_OK);
        CHECK(g.finalize_deadline_ms == max);
        STATUS(nv_gate_commit(&g, g.epoch, i == 0 ? max - 1 : max, true,
                              NV_GATE_COMMIT_FINAL), i == 0 ? NV_GATE_OK : NV_GATE_TIMEOUT);
        if (i != 0) clean_idle(&g);
    }
}

static void exhausted_epochs(void)
{
    NVGate g;
    unsigned int i;
    const uint64_t max = NV_GATE_UINT64_MAX;
    nv_gate_init(&g);
    g.epoch = max;
    REJECT(g, nv_gate_begin(&g, 100, true), NV_GATE_EPOCH_EXHAUSTED);
    for (i = 0; i < 3; ++i) {
        STATUS(nv_gate_invalidate(&g), NV_GATE_EPOCH_EXHAUSTED);
        CHECK(g.epoch == max);
        clean_idle(&g);
    }
    for (i = 0; i < 3; ++i) {
        nv_gate_init(&g);
        g.epoch = max - 1;
        STATUS(nv_gate_begin(&g, 100, true), NV_GATE_OK);
        CHECK(g.epoch == max);
        if (i == 0) STATUS(nv_gate_cancel(&g, max), NV_GATE_EPOCH_EXHAUSTED);
        else if (i == 1)
            STATUS(nv_gate_permission(&g, max, 200, false, true), NV_GATE_EPOCH_EXHAUSTED);
        else {
            STATUS(nv_gate_permission(&g, max, 200, true, true), NV_GATE_OK);
            STATUS(nv_gate_tick(&g, max, 60200), NV_GATE_TIMEOUT);
        }
        CHECK(g.epoch == max);
        clean_idle(&g);
        REJECT(g, nv_gate_begin(&g, 300, true), NV_GATE_EPOCH_EXHAUSTED);
        stale_all(&g, max - 1);
        CHECK(!nv_gate_callback_allowed(&g, max));
    }
}

static void scope_rejection_contract(void)
{
    NVGate g;
    fixture(&g, 0);
    REJECT(g, nv_gate_begin(&g, 100, false), NV_GATE_SCOPE_REQUIRED);
    fixture(&g, 1);
    STATUS(nv_gate_permission(&g, g.epoch, 250, true, false), NV_GATE_SCOPE_REQUIRED);
    CHECK(!g.committed);
    fixture(&g, 1);
    STATUS(nv_gate_permission(&g, g.epoch, 250, false, false), NV_GATE_SCOPE_REQUIRED);
    CHECK(!g.committed);
    fixture(&g, 2);
    STATUS(nv_gate_preview(&g, g.epoch, false), NV_GATE_SCOPE_REQUIRED);
    CHECK(!g.committed);
    fixture(&g, 2);
    STATUS(nv_gate_finish(&g, g.epoch, 350, false), NV_GATE_SCOPE_REQUIRED);
    CHECK(!g.committed);
    fixture(&g, 3);
    STATUS(nv_gate_preview(&g, g.epoch, false), NV_GATE_SCOPE_REQUIRED);
    CHECK(!g.committed);
    fixture(&g, 3);
    STATUS(nv_gate_commit(&g, g.epoch, 450, false, NV_GATE_COMMIT_FINAL), NV_GATE_SCOPE_REQUIRED);
    CHECK(!g.committed);
}

/* Product safety requirement: losing focus must retire the epoch, not merely
 * block one call. The parent may implement this externally; these deliberately
 * failing regressions expose that NVGate itself does not currently enforce it.
 * Ordinary scope tests check rejection; these also require epoch retirement.
 */
static void focus_loss(unsigned int boundary)
{
    NVGate g;
    uint64_t e;
    NVGateStatus r, retry;
    static const char *const names[] = {
        "permission", "preview-recording", "finish", "preview-finalizing", "commit"
    };
    fixture(&g, boundary == 0 ? 1 : (boundary < 3 ? 2 : 3));
    e = g.epoch;
    if (boundary == 0) r = nv_gate_permission(&g, e, 250, true, false);
    else if (boundary == 1 || boundary == 3) r = nv_gate_preview(&g, e, false);
    else if (boundary == 2) r = nv_gate_finish(&g, e, 350, false);
    else r = nv_gate_commit(&g, e, 450, false, NV_GATE_COMMIT_FINAL);
    STATUS(r, NV_GATE_SCOPE_REQUIRED);
    printf("WITNESS focus=%s epoch=%" PRIu64 " status=%s phase=%d callback_allowed=%d\n",
           names[boundary], e, status_name(r), (int)g.phase,
           (int)nv_gate_callback_allowed(&g, e));
    CHECK(g.phase == NV_GATE_IDLE);
    CHECK(!nv_gate_callback_allowed(&g, e));
    /* Mimic a delayed old callback after focus has returned, with the OLD e. */
    if (boundary == 0) (void)nv_gate_permission(&g, e, 500, true, true);
    if (boundary < 3) {
        (void)nv_gate_push(&g, e, pcm, 1);
        (void)nv_gate_finish(&g, e, 1000, true);
    }
    retry = nv_gate_commit(&g, e, 1001, true, NV_GATE_COMMIT_FINAL);
    printf("WITNESS resume=%s old_epoch=%" PRIu64 " commit=%s committed=%d\n",
           names[boundary], e, status_name(retry), (int)g.committed);
    STATUS(retry, NV_GATE_STALE_EPOCH);
    CHECK(!g.committed);
}

static void focus_permission(void) { focus_loss(0); }
static void focus_record_preview(void) { focus_loss(1); }
static void focus_finish(void) { focus_loss(2); }
static void focus_final_preview(void) { focus_loss(3); }
static void focus_commit(void) { focus_loss(4); }

static uint32_t random_u32(uint32_t *state)
{
    uint32_t x = *state;
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    *state = x;
    return x;
}

static void invariant(const NVGate *g)
{
    CHECK(g->phase >= NV_GATE_IDLE && g->phase <= NV_GATE_FINALIZING);
    CHECK(g->total_samples <= NV_GATE_MAX_SAMPLES);
    CHECK(!g->committed || (g->finished && g->total_samples > 0));
    CHECK(!g->finished || g->phase == NV_GATE_FINALIZING);
    CHECK(!g->previewed || g->phase == NV_GATE_RECORDING || g->phase == NV_GATE_FINALIZING);
    if (g->phase == NV_GATE_IDLE || g->phase == NV_GATE_PERMISSION) {
        CHECK(g->total_samples == 0 && !g->finished && !g->committed && !g->previewed);
        CHECK(g->record_deadline_ms == 0 && g->finalize_deadline_ms == 0);
    }
    if (g->phase == NV_GATE_RECORDING) {
        CHECK(!g->finished && !g->committed && g->finalize_deadline_ms == 0);
    }
    CHECK(nv_gate_callback_allowed(g, g->epoch) == (g->phase != NV_GATE_IDLE));
}

static void randomized_invariants(void)
{
    static const uint32_t seeds[] = {
        UINT32_C(0x12345678), UINT32_C(0x9e3779b9),
        UINT32_C(0x31415926), UINT32_C(0xc001d00d)
    };
    unsigned int seed;
    for (seed = 0; seed < sizeof seeds / sizeof seeds[0]; ++seed) {
        NVGate g;
        uint64_t now = seed == 3 ? NV_GATE_UINT64_MAX - 100000 : 0;
        uint32_t rng = seeds[seed];
        unsigned int step, finishes = 0, commits = 0, accepted[9] = { 0 };
        nv_gate_init(&g);
        for (step = 0; step < 25000; ++step) {
            NVGate before = g;
            uint32_t x = random_u32(&rng);
            unsigned int op = x % 12;
            uint64_t e = ((x >> 4) & 7) ? g.epoch : g.epoch - UINT64_C(1);
            static const uint32_t count_options[] = { 0, 1, 16000, 16001, UINT32_MAX };
            uint32_t count = count_options[(x >> 16) % 5];
            bool scope = ((x >> 7) & 3) != 0;
            NVGateCommitKind kind = (x & 512) ? NV_GATE_COMMIT_FINAL : NV_GATE_COMMIT_PARTIAL;
            NVGateStatus r;
            const void *samples = ((x >> 11) & 7) ? (const void *)pcm : NULL;
            if (op == 9) op = 1;
            if (op >= 10) op = 2;
            now = nv_gate_add_ms(now, random_u32(&rng) % 1000);
            if ((x & 255) == 0 && g.phase >= NV_GATE_RECORDING) {
                uint64_t deadline = g.phase == NV_GATE_RECORDING ?
                    g.record_deadline_ms : g.finalize_deadline_ms;
                if (deadline > now) now = deadline;
            }
            switch (op) {
            case 0: r = nv_gate_begin(&g, now, scope); break;
            case 1: r = nv_gate_permission(&g, e, now, (x & 512) != 0, scope); break;
            case 2: r = nv_gate_push(&g, e, samples, count); break;
            case 3: r = nv_gate_preview(&g, e, scope); break;
            case 4: r = nv_gate_finish(&g, e, now, scope); break;
            case 5: r = nv_gate_commit(&g, e, now, scope, kind); break;
            case 6: r = nv_gate_cancel(&g, e); break;
            case 7: r = nv_gate_tick(&g, e, now); break;
            default: r = nv_gate_invalidate(&g); break;
            }
            CHECK(g.epoch >= before.epoch);
            if (op > 0 && op < 8 && e != before.epoch) {
                STATUS(r, NV_GATE_STALE_EPOCH);
                CHECK(same(&g, &before));
            }
            if (r != NV_GATE_OK && r != NV_GATE_CANCELLED &&
                r != NV_GATE_TIMEOUT && r != NV_GATE_EPOCH_EXHAUSTED &&
                r != NV_GATE_SCOPE_REQUIRED)
                CHECK(same(&g, &before));
            if (r == NV_GATE_OK) ++accepted[op];
            if (g.epoch != before.epoch) { finishes = 0; commits = 0; }
            if (r == NV_GATE_OK && op == 2)
                CHECK(g.total_samples == before.total_samples + count);
            if (r == NV_GATE_OK && op == 4) {
                ++finishes;
                CHECK(finishes == 1 && scope && now < before.record_deadline_ms);
            }
            if (r == NV_GATE_OK && op == 5) {
                ++commits;
                CHECK(commits == 1 && finishes == 1 && scope && kind == NV_GATE_COMMIT_FINAL);
                CHECK(!before.committed && now < before.finalize_deadline_ms);
            }
            invariant(&g);
        }
        printf("RANDOM seed=0x%08" PRIx32 " steps=25000 accepted_push=%u finish=%u commit=%u\n",
               seeds[seed], accepted[2], accepted[4], accepted[5]);
    }
}

static void run(const char *name, void (*test)(void))
{
    unsigned long before = failures;
    test_name = name;
    ++tests;
    test();
    printf("%s %s\n", failures == before ? "PASS" : "FAIL", name);
}

int main(void)
{
    puts("NativeVoice real NVGate.h host tests (C99)");
    run("null_and_init", null_and_init);
    run("successful_round", successful_round);
    run("permission_denied_and_cancel", permission_denied_and_cancel);
    run("wrong_phases", wrong_phases);
    run("sample_limits", sample_limits);
    run("empty_and_partial", empty_and_partial);
    run("exact_deadlines", exact_deadlines);
    run("saturated_times", saturated_times);
    run("exhausted_epochs", exhausted_epochs);
    run("scope_rejection_contract", scope_rejection_contract);
    run("randomized_invariants", randomized_invariants);
    run("focus_permission_invalidates", focus_permission);
    run("focus_record_preview_invalidates", focus_record_preview);
    run("focus_finish_invalidates", focus_finish);
    run("focus_final_preview_invalidates", focus_final_preview);
    run("focus_commit_invalidates", focus_commit);
    printf("SUMMARY tests=%u checks=%lu failures=%lu result=%s\n", tests, checks,
           failures, failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
