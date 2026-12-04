#include "STMigrationBatchCore.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static unsigned checks;
#define CHECK(x) do{if(!(x)){fprintf(stderr,"BATCH_FAIL line%d %s\n",__LINE__,#x);exit(1);}checks++;}while(0)
typedef struct {
    bool captured[4],published[4],externalSource[4],externalTarget[4];
    unsigned permits,persistCalls,captureCalls,publishCalls,retractCalls,restoreCalls;
    unsigned cancelAt,persistFailAt,captureFailAt,publishFailAt,verifySourceFailAt,verifyOutputFailAt;
    unsigned sourceChecks,outputChecks;bool failAfterMutation,mutateDuringVerify;
    STBatchState diskPhase;
} Host;
static bool permit(void *raw){Host *h=raw;return ++h->permits!=h->cancelAt;}
static bool persist(void *raw,STBatchState s){Host *h=raw;h->persistCalls++;if(h->persistCalls==h->persistFailAt)return false;h->diskPhase=s;return true;}
static bool capture(void *raw,size_t i){Host *h=raw;h->captureCalls++;if(h->captureCalls==h->captureFailAt){if(h->failAfterMutation)h->captured[i]=true;return false;}if(h->externalSource[i])return false;h->captured[i]=true;return true;}
static bool verify_source(void *raw,size_t i){Host *h=raw;h->sourceChecks++;if(h->mutateDuringVerify&&h->sourceChecks==5)h->externalSource[i]=true;return h->sourceChecks!=h->verifySourceFailAt&&h->captured[i]&&!h->externalSource[i];}
static bool publish(void *raw,size_t i){Host *h=raw;h->publishCalls++;if(h->publishCalls==h->publishFailAt){if(h->failAfterMutation)h->published[i]=true;return false;}if(h->externalTarget[i])return false;h->published[i]=true;return true;}
static bool verify_output(void *raw,size_t i){Host *h=raw;return ++h->outputChecks!=h->verifyOutputFailAt&&h->published[i]&&!h->externalTarget[i];}
static bool retract(void *raw,size_t i){Host *h=raw;h->retractCalls++;if(h->externalTarget[i])return false;h->published[i]=false;return true;}
static bool restore(void *raw,size_t i){Host *h=raw;h->restoreCalls++;if(h->externalSource[i])return false;h->captured[i]=false;return true;}
static STBatchOps ops={permit,persist,capture,verify_source,publish,verify_output,retract,restore};
static void clean(Host *h){for(unsigned i=0;i<4;i++)CHECK(!h->captured[i]&&!h->published[i]);}
int main(void) {
    Host h={0};STBatchResult r=STBatchExecute(&ops,&h,4,4);CHECK(r.state==STBatchCommitted);CHECK(h.diskPhase==STBatchCommitted&&r.captureAttempts==4&&r.publishAttempts==4);
    for(unsigned i=0;i<4;i++)CHECK(h.captured[i]&&h.published[i]);
    // Resume after a published result is idempotent under callback identity checks.
    r=STBatchExecute(&ops,&h,4,4);CHECK(r.state==STBatchCommitted);
    for(unsigned stop=1;stop<=10;stop++) {
        memset(&h,0,sizeof(h));h.cancelAt=stop;r=STBatchExecute(&ops,&h,4,4);
        CHECK(r.state==STBatchCanceled||r.state==STBatchRolledBack);clean(&h);
    }
    for(unsigned i=1;i<=4;i++)for(unsigned changed=0;changed<2;changed++) {
        memset(&h,0,sizeof(h));h.captureFailAt=i;h.failAfterMutation=changed;r=STBatchExecute(&ops,&h,4,4);
        CHECK(r.state==STBatchRolledBack&&h.restoreCalls==4&&h.retractCalls==4);clean(&h);
        memset(&h,0,sizeof(h));h.publishFailAt=i;h.failAfterMutation=changed;r=STBatchExecute(&ops,&h,4,4);
        CHECK(r.state==STBatchRolledBack&&h.restoreCalls==4&&h.retractCalls==4);clean(&h);
    }
    for(unsigned i=1;i<=8;i++) {
        memset(&h,0,sizeof(h));h.verifySourceFailAt=i;r=STBatchExecute(&ops,&h,4,4);CHECK(r.state==STBatchRolledBack);clean(&h);
    }
    for(unsigned i=1;i<=4;i++) {
        memset(&h,0,sizeof(h));h.verifyOutputFailAt=i;r=STBatchExecute(&ops,&h,4,4);CHECK(r.state==STBatchRolledBack);clean(&h);
    }
    // Every checkpoint failure is explicit. Commit uncertainty never rolls back.
    for(unsigned i=1;i<=6;i++) {
        memset(&h,0,sizeof(h));h.persistFailAt=i;r=STBatchExecute(&ops,&h,4,4);
        if(i<=2){CHECK(r.state==STBatchHeld);clean(&h);}
        else if(i<6){CHECK(r.state==STBatchRolledBack);clean(&h);}
        else{CHECK(r.state==STBatchHeld&&h.restoreCalls==0&&h.retractCalls==0);for(unsigned j=0;j<4;j++)CHECK(h.published[j]&&h.captured[j]);}
    }
    memset(&h,0,sizeof(h));h.publishFailAt=2;h.failAfterMutation=true;h.externalTarget[0]=true;
    r=STBatchExecute(&ops,&h,4,4);CHECK(r.state==STBatchHeld&&h.restoreCalls==0&&r.recoveryFailures>0);CHECK(h.externalTarget[0]);
    memset(&h,0,sizeof(h));h.externalSource[2]=true;r=STBatchExecute(&ops,&h,4,4);CHECK(r.state==STBatchHeld&&h.externalSource[2]&&r.recoveryFailures>0);
    memset(&h,0,sizeof(h));h.mutateDuringVerify=true;r=STBatchExecute(&ops,&h,4,4);CHECK(r.state==STBatchHeld&&h.externalSource[0]);
    memset(&h,0,sizeof(h));h.publishFailAt=1;h.persistFailAt=5;r=STBatchExecute(&ops,&h,4,4);CHECK(r.state==STBatchHeld&&h.retractCalls==0&&h.restoreCalls==0);
    memset(&h,0,sizeof(h));h.publishFailAt=1;h.persistFailAt=6;r=STBatchExecute(&ops,&h,4,4);CHECK(r.state==STBatchHeld);clean(&h);
    memset(&h,0,sizeof(h));r=STBatchRollback(&ops,&h,4,4);CHECK(r.state==STBatchRolledBack);clean(&h);r=STBatchRollback(&ops,&h,4,4);CHECK(r.state==STBatchRolledBack);clean(&h);
    STBatchOps invalid=ops;invalid.restore=NULL;CHECK(STBatchExecute(&invalid,&h,1,1).state==STBatchInvalid);
    CHECK(STBatchExecute(&ops,&h,0,1).state==STBatchInvalid);CHECK(STBatchExecute(&ops,&h,33,1).state==STBatchInvalid);CHECK(STBatchExecute(&ops,&h,1,5).state==STBatchInvalid);
    printf("BATCH_CORE_PASS %u checks (callback model, not filesystem or iOS)\n",checks);return 0;
}
