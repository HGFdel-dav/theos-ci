#pragma once
/* Pure policy expressions: interpreted offline; compiled only by approved CI. */
static inline int kpw_two_host_allow(int enabled,int spent,int active,int fresh,int timely,int safe,int target,int clear,int sameWindow) {
    return enabled && !spent && active && fresh && timely && safe && target && clear && sameWindow;
}
static inline int kpw_two_host_ticket(unsigned expected,unsigned current) {
    return expected == current;
}
static inline int kpw_two_host_timely(double expected,double now) {
    return now >= expected && now - expected <= 0.075;
}
static inline int kpw_two_host_fresh(double readAt,double now) {
    return now >= readAt && now - readAt <= 0.250;
}
