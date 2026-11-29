// Portable only: no service constructor, AudioToolbox, socket or actual audio.
#include "CaptureDiagnostics.h"
#include "RequestPolicy.h"
#include <cassert>
#include <cstdio>
int main() {
    using namespace MSHFCaptureDiagnostics;
    Counters c{};
    for (unsigned i=0; i<kCount; ++i) {
        assert(c.values[i].load()==0);
        c.Hit(static_cast<Event>(i));
        assert(c.values[i].load()==1);
    }
    auto &n=c.values[static_cast<unsigned>(Event::RenderCallback)];
    n.store(UINT32_MAX-1); c.Hit(Event::RenderCallback);
    assert(n.load()==UINT32_MAX);
    c.Hit(Event::RenderCallback); assert(n.load()==UINT32_MAX);
    uint8_t packet[1024]{};
    MSHFEncodeHeader(packet,MSHFMessageTypeHealthRequest,0,11,22,1);
    MSHFPacketHeader h{};
    assert(MSHFDecodeHeader(packet,32,&h));
    using namespace MSHFRequestPolicy;
    assert(Classify(h,22)==Action::Health);
    h.serverInstanceID=0; assert(Classify(h,22)==Action::Reject);
    h.serverInstanceID=23; assert(Classify(h,22)==Action::Reject);
    h.serverInstanceID=22; h.clientSessionID=0; assert(Classify(h,22)==Action::Reject);
    h.clientSessionID=11; h.sequence=0; assert(Classify(h,22)==Action::Reject);
    h.sequence=1; h.payloadLength=1; assert(Classify(h,22)==Action::Reject);
    h.payloadLength=0; h.type=MSHFMessageTypeHealthResponse;
    assert(Classify(h,22)==Action::Reject);
    h.type=MSHFMessageTypeUnsubscribe;
    assert(Classify(h,22)==Action::Unsubscribe);
    h.type=MSHFMessageTypeSubscribe; h.payloadLength=8;
    assert(Classify(h,22)==Action::Subscribe);
    puts("PASS: all event IDs, saturation, health decode/policy, legacy requests; no audio/socket");
}
