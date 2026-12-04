#define _GNU_SOURCE 1
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include <stdint.h>
#include "STSafetyCore.h"
static int cases;
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}cases++;}while(0)
typedef struct {uint64_t v[4];int reads,writes,rollbacks,permitCalls;int readFailAt,writeFailAt,permissionFailsAt;bool failChanged,rollbackFail,thirdParty,finalConflict;} Host;
static bool rd(void *r,uint64_t a,unsigned w,uint64_t *v) {
    Host *h=r;(void)w;h->reads++;if(h->readFailAt==h->reads)return false;
    if(a<4||a>16||a%4)return false;
    if(h->finalConflict&&h->writes==2&&h->reads==7)h->v[0]=777;
    *v=h->v[a/4-1];return true;
}
static bool wr(void *r,uint64_t a,unsigned w,uint64_t v,bool rollback) {
    Host *h=r;(void)w;
    if(rollback){h->rollbacks++;if(h->rollbackFail)return false;h->v[a/4-1]=v;return true;}
    h->writes++;
    if(h->writeFailAt==h->writes) {
        if(h->failChanged)h->v[a/4-1]=v;
        if(h->thirdParty)h->v[a/4-1]=999;
        return false;
    }
    h->v[a/4-1]=v;return true;
}
static bool permit(void *r){Host *h=r;h->permitCalls++;return h->permissionFailsAt!=h->permitCalls;}
static Host initial(void){Host h={0};h.v[0]=10;h.v[1]=20;return h;}
int main(void) {
    CHECK(STCoreTarget("iPhone13,2","19F77",15,5));
    CHECK(!STCoreTarget("iPhone12,1","19F77",15,5));
    CHECK(!STCoreTarget("iPhone13,2","19F77",16,0));
    CHECK(!STCoreTarget("iPhone13,2","19G71",15,5));
    CHECK(!STCoreTarget(NULL,"19F77",15,5));
    CHECK(STCoreRange(100,10,100,10));CHECK(!STCoreRange(100,10,99,1));
    CHECK(!STCoreRange(100,10,110,1));CHECK(!STCoreRange(100,10,100,0));
    CHECK(STCoreKernelAddress(0xfffffff007004000ULL));CHECK(!STCoreKernelAddress(0x0000000100000000ULL));
    uint64_t words[11]={0x21000000,0xfffffff007004000ULL,0xfffffff028004000ULL,0xfffffff000000000ULL,0x200000000ULL,0x800000000ULL,0x100000000ULL,0,0,0,0};
    STCoreConstants out;CHECK(STCoreConstantsDecode(words,11,&out)&&out.layout==2);
    uint64_t now[11]={words[0],words[1],0,0,words[2],words[3],words[4],words[5],words[6],0,0};
    CHECK(STCoreConstantsDecode(now,11,&out)&&out.layout==3);now[4]++;CHECK(!STCoreConstantsDecode(now,11,&out));
    CHECK(!STCoreConstantsDecode(words,10,&out));
    STTxOp ops[]={{4,10,11,4},{8,20,21,4}};Host h=initial();
    STTxResult r=STCoreTransaction(ops,2,rd,wr,permit,&h,true);
    CHECK(r.state==STTxDryRun&&h.writes==0&&h.permitCalls==0);
    h=initial();r=STCoreTransaction(ops,2,rd,wr,permit,&h,false);
    CHECK(r.state==STTxOK&&r.changed==2&&h.v[0]==11&&h.v[1]==21);
    h=initial();h.v[1]=99;r=STCoreTransaction(ops,2,rd,wr,permit,&h,false);
    CHECK(r.state==STTxPreflight&&h.writes==0);
    h=initial();h.readFailAt=2;r=STCoreTransaction(ops,2,rd,wr,permit,&h,false);
    CHECK(r.state==STTxPreflight&&h.writes==0);
    h=initial();h.writeFailAt=2;r=STCoreTransaction(ops,2,rd,wr,permit,&h,false);
    CHECK(r.state==STTxRolledBack&&h.v[0]==10&&h.v[1]==20);
    h=initial();h.writeFailAt=2;h.failChanged=true;r=STCoreTransaction(ops,2,rd,wr,permit,&h,false);
    CHECK(r.state==STTxRolledBack&&h.v[0]==10&&h.v[1]==20&&h.rollbacks==2);
    h=initial();h.writeFailAt=2;h.thirdParty=true;r=STCoreTransaction(ops,2,rd,wr,permit,&h,false);
    CHECK(r.state==STTxUncertain&&h.v[0]==10&&h.v[1]==999&&r.rollbackFailures==1);
    h=initial();h.writeFailAt=2;h.rollbackFail=true;r=STCoreTransaction(ops,2,rd,wr,permit,&h,false);
    CHECK(r.state==STTxUncertain&&h.v[0]==11&&r.rollbackFailures==1);
    for(int cancel=1;cancel<=5;cancel++) {
        h=initial();h.permissionFailsAt=cancel;r=STCoreTransaction(ops,2,rd,wr,permit,&h,false);
        CHECK(r.state!=STTxOK&&h.v[0]==10&&h.v[1]==20);
    }
    h=initial();h.finalConflict=true;r=STCoreTransaction(ops,2,rd,wr,permit,&h,false);
    CHECK(r.state==STTxUncertain&&h.v[0]==777&&h.v[1]==20);
    STTxOp same[]={{4,10,10,4}};h=initial();r=STCoreTransaction(same,1,rd,wr,permit,&h,false);
    CHECK(r.state==STTxOK&&h.writes==0);
    STTxOp invalid[]={{4,0,1,8}};CHECK(!STTxOpsValid(invalid,1));
    invalid[0]=(STTxOp){4,0,UINT64_MAX,4};CHECK(!STTxOpsValid(invalid,1));
    invalid[0]=(STTxOp){UINT64_MAX-3,0,1,4};CHECK(!STTxOpsValid(invalid,1));
    STTxOp overlap[]={{8,0,1,8},{12,0,1,4}};CHECK(!STTxOpsValid(overlap,2));
    CHECK(!STTxOpsValid(ops,0));CHECK(!STTxOpsValid(ops,ST_TX_MAX+1));
    printf("SAFETY_CORE_PASS %d checks (host callbacks, not iOS syscalls)\n",cases);return 0;
}
