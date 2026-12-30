#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include "PXWindowSourceLayout.h"
static unsigned checks;
#define NEED(x) do { checks++; if (!(x)) { fprintf(stderr,"FAIL line=%d: %s\n",__LINE__,#x); exit(1); } } while(0)
static void source_roundtrip(void) {
    PXWMSourceLayoutState s={0};
    NEED(PXWMSourceLayoutObserve(&s,390,844,true));
    uint64_t initial=s.version;
    NEED(s.known && !s.pending && !PXWMSourceLayoutReserve(&s));
    NEED(PXWMSourceLayoutObserve(&s,844,390,false));
    uint64_t old=PXWMSourceLayoutReserve(&s); NEED(old && old!=initial);
    NEED(!PXWMSourceLayoutObserve(&s,844,390,false)); NEED(s.queued==old);
    NEED(PXWMSourceLayoutObserve(&s,390,844,false));
    uint64_t latest=s.version; NEED(latest!=old && latest!=initial);
    NEED(!PXWMSourceLayoutTake(&s,old)); NEED(!s.queued && s.pending);
    uint64_t next=PXWMSourceLayoutReserve(&s); NEED(next==latest);
    PXWMSourceLayoutRetire(&s,old); NEED(s.queued==next && s.pending);
    NEED(PXWMSourceLayoutTake(&s,next)); PXWMSourceLayoutRetire(&s,next);
    NEED(!s.pending && !s.queued); NEED(!PXWMSourceLayoutObserve(&s,390,844,false));
    NEED(!PXWMSourceLayoutReserve(&s));
    NEED(PXWMSourceLayoutObserve(&s,390,845,false)); NEED(s.pending);
}
static void invalid_sources(void) {
    const double bad[]={0,-1,NAN,INFINITY,-INFINITY};
    for(unsigned i=0;i<sizeof(bad)/sizeof(bad[0]);i++) for(unsigned axis=0;axis<2;axis++) {
        PXWMSourceLayoutState s={0}; PXWMSourceLayoutObserve(&s,390,844,false);
        uint64_t old=PXWMSourceLayoutReserve(&s);
        NEED(PXWMSourceLayoutObserve(&s,axis?390:bad[i],axis?bad[i]:844,false));
        NEED(!s.known && !s.pending); NEED(!PXWMSourceLayoutTake(&s,old));
        NEED(!PXWMSourceLayoutReserve(&s));
        NEED(PXWMSourceLayoutObserve(&s,390,844,false)); NEED(s.version!=old && s.pending);
    }
}
static void stale_and_busy(void) {
    PXWMSourceLayoutState s={0}; PXWMSourceLayoutObserve(&s,390,844,false);
    s.busy=true; NEED(!PXWMSourceLayoutReserve(&s)); NEED(s.pending);
    s.busy=false; uint64_t ticket=PXWMSourceLayoutReserve(&s); NEED(ticket);
    NEED(!PXWMSourceLayoutTake(&s,ticket+1)); NEED(s.queued==ticket);
    PXWMSourceLayoutRetire(&s,ticket+1); NEED(s.pending && s.queued==ticket);
    NEED(PXWMSourceLayoutTake(&s,ticket)); PXWMSourceLayoutRetire(&s,ticket);
    s.busy=true; NEED(PXWMSourceLayoutObserve(&s,844,390,false));
    NEED(s.pending && !PXWMSourceLayoutReserve(&s));
    s.busy=false; NEED(PXWMSourceLayoutReserve(&s)==s.version);
    NEED(!PXWMSourceSizeSame(390,844,844,390));
    NEED(PXWMSourceSizeSame(390,844,390.001,844.001));
    NEED(!PXWMSourceSizeSame(400.001,400,400,400.001));
    NEED(!PXWMSourceLayoutTake(NULL,1)); NEED(!PXWMSourceLayoutReserve(NULL));
    NEED(!PXWMSourceLayoutObserve(NULL,390,844,false));
}
static void bounded_nested_followup(void) {
    PXWMSourceLayoutState s={0};
    NEED(PXWMSourceLayoutObserve(&s,390,844,true));
    NEED(PXWMSourceLayoutObserve(&s,844,390,false));
    uint64_t ticket=PXWMSourceLayoutReserve(&s); NEED(PXWMSourceLayoutTake(&s,ticket));
    PXWMSourceLayoutRetire(&s,ticket); s.busy=true;
    NEED(PXWMSourceLayoutObserve(&s,390,845,false)); NEED(!PXWMSourceLayoutReserve(&s));
    s.busy=false; NEED(PXWMSourceLayoutFollowup(&s,ticket)); NEED(s.followups==0);
    uint64_t follow=PXWMSourceLayoutReserve(&s); NEED(PXWMSourceLayoutTake(&s,follow));
    PXWMSourceLayoutRetire(&s,follow); s.busy=true;
    NEED(PXWMSourceLayoutObserve(&s,844,391,false));
    s.busy=false; NEED(!PXWMSourceLayoutFollowup(&s,follow)); NEED(s.pending && !s.queued);
    NEED(!PXWMSourceLayoutObserve(&s,844,391,false)); NEED(s.followups==0);
    NEED(PXWMSourceLayoutObserve(&s,390,846,false)); NEED(s.followups==1);
}
static void finite_event_sequences(void) {
    PXWMSourceLayoutState s={0};
    for(unsigned i=0;i<2048;i++) {
        double w=i%2?844:390,h=i%2?390:844;
        NEED(PXWMSourceLayoutObserve(&s,w,h,false)); uint64_t version=s.version;
        for(unsigned duplicate=0;duplicate<3;duplicate++) {
            NEED(!PXWMSourceLayoutObserve(&s,w,h,false)); NEED(s.version==version);
        }
        uint64_t ticket=PXWMSourceLayoutReserve(&s); NEED(ticket==version);
        NEED(!PXWMSourceLayoutReserve(&s)); NEED(PXWMSourceLayoutTake(&s,ticket));
        PXWMSourceLayoutRetire(&s,ticket); NEED(!s.pending && !s.queued);
    }
}
int main(void) {
    source_roundtrip(); invalid_sources(); stale_and_busy(); bounded_nested_followup(); finite_event_sequences();
    printf("SOURCE_LAYOUT_PASS checks=%u\n",checks); return 0;
}
