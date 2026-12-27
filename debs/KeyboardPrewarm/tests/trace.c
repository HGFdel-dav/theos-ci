#include <assert.h>
#include <stdint.h>
#include "../Sources/KeyboardPrewarmTraceProtocol.h"
int main(void) {
    uint64_t v=kpw_two_trace_pack(KPWTraceDidAppear,KPWTraceNoCPU,255,31,0x89abcdefu,KPW_TRACE_CPU_UNKNOWN);
    assert(kpw_two_trace_valid(v));
    assert(kpw_two_trace_phase(v)==KPWTraceDidAppear);
    assert(kpw_two_trace_session(v)==255 && kpw_two_trace_episode(v)==31);
    assert(kpw_two_trace_uptime_ticks(v)==0x89abcdefu && kpw_two_trace_cpu(v)==KPW_TRACE_CPU_UNKNOWN);
    assert(kpw_two_trace_slot(0,0)==0 && kpw_two_trace_slot(1,0)==6 && kpw_two_trace_slot(2,0)==12);
    assert(kpw_two_trace_slot(3,0)==0 && kpw_two_trace_slot(31,5)<KPW_TRACE_SLOT_COUNT);
    assert(kpw_two_trace_valid(kpw_two_trace_pack(KPWTraceExtensionLoad,KPWTraceNoCPU,1,0,23,127)));
    assert(kpw_two_trace_recent(10,0));
    assert(kpw_two_trace_recent(36000,0));
    assert(!kpw_two_trace_recent(36001,0));
    assert(kpw_two_trace_recent(4,UINT32_MAX-5u));
    assert(kpw_two_trace_cpu_window_ok(1000,1010));
    assert(!kpw_two_trace_cpu_window_ok(1000,1009));
    assert(!kpw_two_trace_cpu_window_ok(1000,2200));
    assert(kpw_two_trace_cpu_window_ok(UINT32_MAX-5u,4u));
    assert(!kpw_two_trace_cpu_valid(1,0));
    assert(!kpw_two_trace_cpu_valid(5,4));
    assert(kpw_two_trace_cpu_percent(3,4)==75);
    assert(kpw_two_trace_cpu_percent(4,0)==KPW_TRACE_CPU_UNKNOWN);
    uint64_t ack=kpw_two_trace_ack_pack(65530,255,4,KPW_TRACE_ACK_ON);
    assert(kpw_two_trace_ack_is(ack,65530,255,KPW_TRACE_ACK_ON));
    assert(!kpw_two_trace_ack_is(ack,65529,255,KPW_TRACE_ACK_ON));
    assert(kpw_two_trace_ack_hooks(ack)==4 && kpw_two_trace_ack_code(ack)==KPW_TRACE_ACK_ON);
    return 0;
}
