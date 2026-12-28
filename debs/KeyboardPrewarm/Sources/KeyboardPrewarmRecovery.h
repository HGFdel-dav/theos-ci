#pragma once
// Main-queue state, using systemUptime. Never infer NORMAL from elapsed time.
typedef struct {
    int elevated;       // Dispatch WARN/CRITICAL needs an explicit all-clear.
    int unconfirmed;    // A memory warning, not a thermal event, arms recovery.
    double memoryUntil;
    double heatUntil;
} KPWRecovery;

static inline void kpw_two_memoryWarning(KPWRecovery *r,double now,int dispatchWarning) {
    if (dispatchWarning) r->elevated=1;
    r->unconfirmed=1;
    r->memoryUntil=now+180;
}
static inline int kpw_two_normal(KPWRecovery *r,double now) {
    if (!r->unconfirmed) return 0;
    r->unconfirmed=0;
    if (!r->elevated && now>=r->memoryUntil) return 0;
    r->elevated=0;
    r->memoryUntil=now+30;
    return 1;
}
static inline void kpw_two_thermalWarning(KPWRecovery *r,double now) {
    r->heatUntil=now+180;
}
static inline int kpw_two_unsafe(const KPWRecovery *r,double now,int hot) {
    return hot || r->elevated || now<r->memoryUntil || now<r->heatUntil;
}
static inline double kpw_two_preflightDelay(double now,int blocked,double memoryUntil,double heatUntil,
                                             double quietUntil,double limitUntil) {
    if (blocked) return -1;
    double due=now+0.25;
    if (due<memoryUntil) due=memoryUntil;
    if (due<heatUntil) due=heatUntil;
    if (due<quietUntil) due=quietUntil;
    if (due<limitUntil) due=limitUntil;
    return due-now>30.0 ? -1 : due-now;
}
// -1 waits for another external event. A pending request survives an interruption.
// The idle settle interval runs concurrently with (not after) the other gates.
static inline double kpw_two_due(const KPWRecovery *r,double now,int pending,int busy,
                                 double throttle,double probe,double quiet) {
    if (busy || r->elevated) return -1;
    double due=now+3;
    if (due<quiet) due=quiet;
    if (due<r->memoryUntil) due=r->memoryUntil;
    if (due<r->heatUntil) due=r->heatUntil;
    if (due<throttle) due=throttle;
    if (due<probe) due=probe;
    if (!pending && due>now+3) return -1;
    return due;
}
