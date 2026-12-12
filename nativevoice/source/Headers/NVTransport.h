#ifndef NV_TRANSPORT_H
#define NV_TRANSPORT_H
#include <stdint.h>
#include <stddef.h>
#ifdef __cplusplus
extern "C" {
#endif

/* ABI v1. All input is mono 16000-Hz signed int16 PCM, host endian.
 * Callback kind: 0 whole-so-far partial, 1 final (may be empty), 2 error,
 * 3 closed (empty string, EXACTLY ONCE, LAST callback; release ctx here).
 * UTF-8 C string is borrowed only for the duration of the callback.
 * Callbacks are serialized on a background worker, NEVER under transport locks.
 * Callback must not throw/unwind/longjmp, block indefinitely, or free ctx early.
 * Reentrant push/finish/cancel are permitted; do not wait for closed in callback.
 * start(0 callback, ctx) / failure returns 0: ctx was NOT taken, NO callback.
 * Nonzero start takes ctx until closed; no inline/synchronous callback from start.
 * A worker callback MAY race start's return; parent must use its epoch guard.
 * Only one live session; its slot remains busy until the closed callback returns.
 */
uint64_t nv_transport_start(void (*cb)(void *ctx, int kind, const char *utf8), void *ctx);

/* Returns 0 on success; whole push accepted or none.
 * -1 invalid/stale token, -2 bad pointer/length, -3 finishing/cancelled/closed,
 * -4 full queue (NO acceptance; no internal resend), -5 internal/unwind,
 * -6 > 960000 accepted samples (60s PCM).
 * len is SAMPLE COUNT (not bytes), <= 20480 (64*320).
 * len==0 allows NULL and succeeds only on a currently accepting session.
 * len>0 requires non-NULL, int16 alignment, no address wrap, valid readable
 * allocation for len samples throughout this synchronous call; copied on success.
 * Unmapped/dangling pointers are caller UB and cannot be validated by this ABI.
 * Queue capacity includes unfinished 320-sample frame; never silently drops PCM.
 */
int nv_transport_push(uint64_t token, const int16_t *samples, size_t len);

/* 0 = finish requested (idempotent before closed). Stops acceptance, flushes
 * queued PCM, pads at most one incomplete frame with zeros, sends end + bounded
 * final polls; no more than 15s from FIRST finish, within 60s total from start.
 * Same -1/-3/-5 codes; no network or final callback is performed inline here.
 */
int nv_transport_finish(uint64_t token);

/* Idempotent nonblocking cancellation: clears queued/staged PCM, marks cancelled,
 * aborts the worker (including any pending connect/send/recv/final wait).
 * Does not wait for finish, send end/tail audio, or gracefully close WSS.
 * An already running callback may finish; ctx is valid until asynchronous closed.
 * Already transmitted packets cannot be recalled. After closed, no callbacks.
 */
void nv_transport_cancel(uint64_t token);

#ifdef __cplusplus
}
#endif
#endif
