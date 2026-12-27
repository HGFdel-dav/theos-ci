#pragma once
#include <stdint.h>

#define KPW_TRACE_CONTROL "com.stobhk.keyboardprewarm.kbdtrace.control"
#define KPW_TRACE_ACK "com.stobhk.keyboardprewarm.kbdtrace.ack"
#define KPW_TRACE_EVENT_PREFIX "com.stobhk.keyboardprewarm.kbdtrace.event."
#define KPW_TRACE_ENABLED_MAGIC 0x4b50575452414345ULL
#define KPW_TRACE_ACK_ON 0x4b50574fu
#define KPW_TRACE_ACK_OFF 0x4b505746u
#define KPW_TRACE_ACK_ERROR 0x4b505745u
#define KPW_TRACE_SLOT_COUNT 18u
#define KPW_TRACE_MAGIC 0xdu
#define KPW_TRACE_SCHEMA 4u
#define KPW_TRACE_CPU_UNKNOWN 127u
#define KPW_TRACE_TIME_QUANTUM_MS 100u
#define KPW_TRACE_MAX_AGE_MS 3600000u
#define KPW_TRACE_MAX_AGE_TICKS (KPW_TRACE_MAX_AGE_MS/KPW_TRACE_TIME_QUANTUM_MS)
#define KPW_TRACE_CPU_INTERVAL_MIN_MS 1000u
#define KPW_TRACE_CPU_INTERVAL_MIN_TICKS (KPW_TRACE_CPU_INTERVAL_MIN_MS/KPW_TRACE_TIME_QUANTUM_MS)
#define KPW_TRACE_CPU_INTERVAL_MAX_TICKS 1200u

enum {
    KPWTraceWillAppear=0,
    KPWTraceDidAppear=1,
    KPWTraceWillDisappear=2,
    KPWTraceDidDisappear=3,
    KPWTraceCPU=4,
    KPWTraceExtensionLoad=5
};
enum {
    KPWTraceNoCPU=0,
    KPWTraceCPUApproximate=1,
    KPWTraceCPUIndeterminate=2,
    KPWTraceCPUUnavailable=3
};

static inline uint64_t kpw_two_trace_pack(uint8_t phase,uint8_t status,uint8_t session,uint8_t episode,uint32_t uptimeTicks,uint8_t cpu) {
    return ((uint64_t)KPW_TRACE_MAGIC<<60) |
           ((uint64_t)KPW_TRACE_SCHEMA<<57) |
           ((uint64_t)(phase&7u)<<54) |
           ((uint64_t)(status&3u)<<52) |
           ((uint64_t)(session&0xffu)<<44) |
           ((uint64_t)(episode&0x1fu)<<39) |
           ((uint64_t)uptimeTicks<<7) |
           (uint64_t)(cpu&0x7fu);
}
static inline int kpw_two_trace_valid(uint64_t v) {
    return (uint8_t)(v>>60)==KPW_TRACE_MAGIC && (uint8_t)((v>>57)&7u)==KPW_TRACE_SCHEMA &&
           ((v>>54)&7u)<=KPWTraceExtensionLoad && ((v>>52)&3u)<=KPWTraceCPUUnavailable;
}
static inline int kpw_two_trace_cpu_valid(uint64_t busy,uint64_t total) { return total>0 && busy<=total; }
static inline uint8_t kpw_two_trace_cpu_percent(uint64_t busy,uint64_t total) {
    if (!total || busy>total) return KPW_TRACE_CPU_UNKNOWN;
    uint64_t v=busy*100u/total;
    return (uint8_t)(v>100u ? 100u : v);
}
static inline uint64_t kpw_two_trace_ack_pack(uint16_t pid,uint8_t session,uint16_t hooks,uint32_t code) {
    return ((uint64_t)pid<<48)|((uint64_t)session<<40)|((uint64_t)(hooks&0xffu)<<32)|(uint64_t)code;
}
static inline int kpw_two_trace_ack_is(uint64_t ack,uint16_t pid,uint8_t session,uint32_t code) {
    return (uint16_t)(ack>>48)==pid && (uint8_t)((ack>>40)&0xffu)==session && (uint32_t)ack==code;
}
static inline uint16_t kpw_two_trace_ack_hooks(uint64_t ack) { return (uint16_t)((ack>>32)&0xffu); }
static inline uint32_t kpw_two_trace_ack_code(uint64_t ack) { return (uint32_t)ack; }
static inline uint16_t kpw_two_trace_ack_pid(uint64_t ack) { return (uint16_t)(ack>>48); }
static inline uint8_t kpw_two_trace_ack_session(uint64_t ack) { return (uint8_t)((ack>>40)&0xffu); }
static inline uint8_t kpw_two_trace_phase(uint64_t v) { return (uint8_t)((v>>54)&7u); }
static inline uint8_t kpw_two_trace_status(uint64_t v) { return (uint8_t)((v>>52)&3u); }
static inline uint8_t kpw_two_trace_session(uint64_t v) { return (uint8_t)((v>>44)&0xffu); }
static inline uint8_t kpw_two_trace_episode(uint64_t v) { return (uint8_t)((v>>39)&0x1fu); }
static inline uint32_t kpw_two_trace_uptime_ticks(uint64_t v) { return (uint32_t)((v>>7)&0xffffffffu); }
static inline uint8_t kpw_two_trace_cpu(uint64_t v) { return (uint8_t)(v&0x7fu); }
static inline uint32_t kpw_two_trace_age_ticks(uint32_t nowTicks,uint32_t thenTicks) { return nowTicks-thenTicks; }
static inline int kpw_two_trace_recent(uint32_t nowTicks,uint32_t thenTicks) {
    return kpw_two_trace_age_ticks(nowTicks,thenTicks)<=KPW_TRACE_MAX_AGE_TICKS;
}
static inline int kpw_two_trace_cpu_window_ok(uint32_t sampleTicks,uint32_t nowTicks) {
    uint32_t delta=nowTicks-sampleTicks;
    return delta>=KPW_TRACE_CPU_INTERVAL_MIN_TICKS && delta<KPW_TRACE_CPU_INTERVAL_MAX_TICKS;
}
static inline uint32_t kpw_two_trace_slot(uint8_t episode,uint8_t phase) {
    return ((uint32_t)(episode%3u)*6u+(uint32_t)phase);
}

// Use the same decision in the report and in the protocol tests. The load
// marker bounds a session, even when it is too old to be a displayed row.
enum { KPWTraceSkip=0, KPWTraceShow=1, KPWTraceExpired=2 };
static inline int kpw_two_trace_report_item(uint32_t now,uint64_t ack,
                                            const uint64_t slots[KPW_TRACE_SLOT_COUNT],uint32_t i) {
    if (i>=KPW_TRACE_SLOT_COUNT) return KPWTraceSkip;
    uint32_t code=kpw_two_trace_ack_code(ack);
    uint8_t session=kpw_two_trace_ack_session(ack);
    if (!kpw_two_trace_ack_pid(ack) || !session ||
        (code!=KPW_TRACE_ACK_ON && code!=KPW_TRACE_ACK_OFF)) return KPWTraceSkip;
    uint32_t loadSlot=kpw_two_trace_slot(0,KPWTraceExtensionLoad);
    uint64_t load=slots[loadSlot];
    if (!kpw_two_trace_valid(load) || kpw_two_trace_session(load)!=session ||
        kpw_two_trace_phase(load)!=KPWTraceExtensionLoad || kpw_two_trace_episode(load)!=0 ||
        kpw_two_trace_status(load)!=KPWTraceNoCPU || kpw_two_trace_cpu(load)!=KPW_TRACE_CPU_UNKNOWN)
        return KPWTraceSkip;
    uint32_t startAge=kpw_two_trace_age_ticks(now,kpw_two_trace_uptime_ticks(load));
    // Unsigned subtraction handles wrap. Reject future/ambiguous markers.
    if (startAge>0x7fffffffu) return KPWTraceSkip;
    uint64_t raw=slots[i];
    if (!kpw_two_trace_valid(raw) || kpw_two_trace_session(raw)!=session) return KPWTraceSkip;
    uint8_t phase=kpw_two_trace_phase(raw),episode=kpw_two_trace_episode(raw);
    if (i!=kpw_two_trace_slot(episode,phase) ||
        (phase==KPWTraceExtensionLoad ? episode!=0 : episode==0)) return KPWTraceSkip;
    uint32_t stamp=kpw_two_trace_uptime_ticks(raw);
    if (kpw_two_trace_age_ticks(now,stamp)>startAge) return KPWTraceSkip;
    if (!kpw_two_trace_recent(now,stamp)) return i==loadSlot ? KPWTraceSkip : KPWTraceExpired;
    return KPWTraceShow;
}
