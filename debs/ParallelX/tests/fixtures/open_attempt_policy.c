#include "../../Common/PXCloneOpenAttempt.h"
#include <assert.h>
#include <stdio.h>
static unsigned checks;
#define CHECK(x) do { ++checks; if (!(x)) { fprintf(stderr,"OPEN_ATTEMPT_FAIL line=%d %s\n",__LINE__,#x); return 73; } } while (0)
int main(void) {
    PXCloneOpenAttempt s = {0};
    uint64_t a = PXCloneOpenAttemptBegin(&s, false);
    CHECK(a == 1 && PXCloneOpenAttemptCurrent(&s,a));
    uint64_t old = PXCloneOpenAttemptQueue(&s,a);
    CHECK(old && !PXCloneOpenAttemptQueue(&s,a)); /* duplicate chain refused */
    CHECK(PXCloneOpenAttemptConsume(&s,a,old));
    CHECK(!PXCloneOpenAttemptConsume(&s,a,old)); /* duplicate callback */
    old = PXCloneOpenAttemptQueue(&s,a);
    uint64_t b = PXCloneOpenAttemptBegin(&s,true);
    CHECK(b != a && PXCloneOpenAttemptWaiting(&s,b));
    CHECK(!PXCloneOpenAttemptCurrent(&s,b)); /* 900ms wait never counts */
    CHECK(!PXCloneOpenAttemptConsume(&s,a,old));
    CHECK(!PXCloneOpenAttemptQueue(&s,a) && !PXCloneOpenAttemptQueue(&s,b));
    CHECK(!PXCloneOpenAttemptActivate(&s,a)); /* stale delayed reopen */
    CHECK(PXCloneOpenAttemptActivate(&s,b));
    CHECK(!PXCloneOpenAttemptActivate(&s,b)); /* delayed reopen once */
    uint64_t live = PXCloneOpenAttemptQueue(&s,b);
    CHECK(live && !PXCloneOpenAttemptConsume(&s,a,old));
    CHECK(s.pendingTicket == live); /* old timer cannot clear new ticket */
    CHECK(PXCloneOpenAttemptConsume(&s,b,live));
    CHECK(!PXCloneOpenAttemptCurrent(&s,a)); /* same bridge, late completion */
    /* Early synchronous completion/retry: original open then tries to poll a. */
    CHECK(!PXCloneOpenAttemptQueue(&s,a));
    for (unsigned i=0;i<100;i++) {
        uint64_t t=PXCloneOpenAttemptQueue(&s,b);
        CHECK(t && !PXCloneOpenAttemptQueue(&s,b));
        CHECK(PXCloneOpenAttemptConsume(&s,b,t));
        CHECK(!PXCloneOpenAttemptConsume(&s,b,t));
    }
    uint64_t host1=PXCloneOpenAttemptHost(&s,b);
    uint64_t host2=PXCloneOpenAttemptHost(&s,b);
    CHECK(host1 && host2 && host1!=host2);
    CHECK(!PXCloneOpenAttemptHostCurrent(&s,b,host1));
    CHECK(PXCloneOpenAttemptHostCurrent(&s,b,host2));
    CHECK(!PXCloneOpenAttemptHostCurrent(&s,a,host2));
    live=PXCloneOpenAttemptQueue(&s,b);
    PXCloneOpenAttemptStop(&s); /* success/failure/account change/new target */
    CHECK(!PXCloneOpenAttemptConsume(&s,b,live));
    CHECK(!PXCloneOpenAttemptCurrent(&s,b));
    CHECK(!PXCloneOpenAttemptQueue(&s,b));
    uint64_t c=PXCloneOpenAttemptBegin(&s,true);
    PXCloneOpenAttemptStop(&s); /* cancel while waiting */
    CHECK(!PXCloneOpenAttemptActivate(&s,c));
    CHECK(!PXCloneOpenAttemptWaiting(&s,c));
    s.epoch=UINT64_MAX;
    CHECK(!PXCloneOpenAttemptBegin(&s,false) && !s.active && !s.waiting);
    s.epoch=4; s.nextTicket=UINT64_MAX;
    c=PXCloneOpenAttemptBegin(&s,false);
    CHECK(c==5 && !PXCloneOpenAttemptQueue(&s,c));
    CHECK(!PXCloneOpenAttemptQueue(NULL,c));
    CHECK(!PXCloneOpenAttemptConsume(NULL,c,1));
    CHECK(!PXCloneOpenAttemptBegin(NULL,false));
    printf("open_attempt_policy_checks=%u\n",checks);
    return 0;
}
