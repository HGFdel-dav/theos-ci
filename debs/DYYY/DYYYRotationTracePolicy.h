#ifndef DYYY_ROTATION_TRACE_POLICY_H
#define DYYY_ROTATION_TRACE_POLICY_H
#include <stdint.h>
#include <stdbool.h>
#include <math.h>
#define DYYY_TRACE_EPOCH_MAX 8u
#define DYYY_TRACE_GEOMETRY_MAX 48u
#define DYYY_TRACE_CONTROL_MAX 8u
#define DYYY_TRACE_EPOCH_SECONDS 15.0
/* Owned only by the UI thread. Disk and old lifetime probe counters are independent. */
typedef struct {
    uint64_t epoch, sequence;
    double started;
    unsigned geometry, control, epochs;
    bool active, completion_seen;
} DYYYTraceEpoch;
static inline bool DYYYTraceEpochLive(const DYYYTraceEpoch *s,double now) {
    return s && s->active && isfinite(now) && now>=s->started && now-s->started<=DYYY_TRACE_EPOCH_SECONDS;
}
static inline uint64_t DYYYTraceEpochBegin(DYYYTraceEpoch *s,double now) {
    if (!s || !isfinite(now) || now<0 || s->epochs>=DYYY_TRACE_EPOCH_MAX) return 0;
    s->epoch++;s->epochs++;s->started=now;s->geometry=0;s->control=0;s->active=true;s->completion_seen=false;
    return s->epoch;
}
/* Reserve a whole setter pair plus its optional forwarding record before reading views. */
static inline bool DYYYTraceEpochTake(DYYYTraceEpoch *s,double now,unsigned count,bool control) {
    if (!count || !DYYYTraceEpochLive(s,now)) return false;
    unsigned *used=control?&s->control:&s->geometry;
    unsigned limit=control?DYYY_TRACE_CONTROL_MAX:DYYY_TRACE_GEOMETRY_MAX;
    if (*used>limit || count>limit-*used) return false;
    *used+=count;return true;
}
static inline void DYYYTraceEpochEnd(DYYYTraceEpoch *s,uint64_t epoch) {
    if (s && s->epoch==epoch) s->active=false;
}
#endif
