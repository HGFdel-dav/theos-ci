// SPDX-License-Identifier: MIT
// Synthetic callbacks exercise the production portable core; no Apple syscalls.
#include "../Sources/STBandCore.h"
#include <stdio.h>
#include <assert.h>
static unsigned assertions;
#define CHECK(v) do {assert(v);assertions++;} while(0)
static STBInput ordinary(void) {
    STBInput v={0};v.exists=v.sameIdentity=v.thirdParty=v.mainApp=v.target=v.root=true;
    v.enabled=v.selected=v.master=v.capacity=true;v.priority=0;v.phase=STBNew;return v;
}
static void decisions(void) {
    STBInput v=ordinary();CHECK(STBDecide(v).action==STBApply);
#define CASE(field,value,action,reason) do{v=ordinary();v.field=(value);STBDecision d=STBDecide(v);CHECK(d.action==(action));CHECK(d.reason==(reason));}while(0)
    /* Deliberately avoid a macro parameter named action/reason in field access. */
#undef CASE
#define CASE(field,value,want,why) do{v=ordinary();v.field=(value);STBDecision d=STBDecide(v);CHECK(d.action==(want));CHECK(d.reason==(why));}while(0)
    CASE(priority,10,STBSkip,STBForeground);CASE(priority,4,STBSkip,STBAlreadyHigh);
    CASE(thirdParty,false,STBSkip,STBSystem);CASE(mainApp,false,STBSkip,STBExtension);
    CASE(state,STB_FROZEN,STBDefer,STBFrozen);CASE(state,STB_TRACKED,STBDefer,STBTracked);
    CASE(state,0x80,STBDefer,STBUnknownState);CASE(canceled,true,STBDefer,STBCanceled);
    CASE(selected,false,STBSkip,STBUnselected);CASE(enabled,false,STBSkip,STBUnselected);
    CASE(master,false,STBSkip,STBMasterOff);CASE(root,false,STBDefer,STBNotRoot);
    CASE(target,false,STBDefer,STBUnsupported);CASE(capacity,false,STBDefer,STBCapacity);
    CASE(sameIdentity,false,STBDefer,STBIdentityConflict);CASE(queryError,EPERM,STBDefer,STBQueryFailed);
    CASE(queryError,EIO,STBDefer,STBQueryFailed);CASE(queryError,ESRCH,STBForget,STBExited);
#undef CASE
    v=ordinary();v.phase=STBActive;CHECK(STBDecide(v).action==STBSkip);
    v.selected=false;CHECK(STBDecide(v).action==STBClear);
    v.selected=true;v.enabled=false;CHECK(STBDecide(v).action==STBClear);
    v.enabled=true;v.master=false;CHECK(STBDecide(v).action==STBClear);
    v.priority=10;CHECK(STBDecide(v).action==STBClear); // clear is non-immediate
    v.state=STB_FROZEN;CHECK(STBDecide(v).action==STBDefer);
    v.state=0;v.sameIdentity=false;CHECK(STBDecide(v).action==STBDefer);
    v=ordinary();v.phase=STBPendingEnable;CHECK(STBDecide(v).reason==STBUncertain);
    v.enabled=false;CHECK(STBDecide(v).action==STBClear); // read first, may clear
    v.phase=STBUncertainEnable;CHECK(STBDecide(v).action==STBClear);
    v.phase=STBPendingDisable;CHECK(STBDecide(v).action==STBDefer);
    v.phase=STBUncertainDisable;CHECK(STBDecide(v).action==STBDefer);
    v.phase=STBDisableFailed;CHECK(STBDecide(v).action==STBDefer);
    v.phase=STBEnableFailed;CHECK(STBDecide(v).action==STBSkip);
    v.phase=STBNotSubmitted;CHECK(STBDecide(v).action==STBSkip);
    STMProcBSDInfo a={0},b={0};a.pid=b.pid=42;a.startSeconds=b.startSeconds=9;
    CHECK(STMProcessIdentity(a,b));b.startMicros=1;CHECK(!STMProcessIdentity(a,b));
    b=a;b.startSeconds++;CHECK(!STMProcessIdentity(a,b));b=a;b.pid++;CHECK(!STMProcessIdentity(a,b));
    CHECK(!strcmp(STBErrorName(EPERM),"permission-denied"));CHECK(!strcmp(STBErrorName(EACCES),"permission-denied"));
}
typedef struct {int checks,saves,writes,reads,failCheck,error,post;bool saveOK,saved;uint32_t cmd,flags;} Fake;
static int check(void *p,bool enable) {Fake *f=p;(void)enable;f->checks++;return f->checks==f->failCheck?ECANCELED:0;}
static bool save(void *p,bool enable) {Fake *f=p;(void)enable;f->saves++;f->saved=f->saveOK;return f->saveOK;}
static int submit(void *p,uint32_t c,uint32_t g) {Fake *f=p;CHECK(f->saved);CHECK(f->checks==2);f->writes++;f->cmd=c;f->flags=g;return f->error;}
static int observe(void *p) {Fake *f=p;f->reads++;return f->post;}
static STBRunResult run(Fake *f,bool enable,bool dry) {STBCallbacks q={check,save,submit,observe,f};return STBRun(&q,enable,dry);}
static void ordering(void) {
    Fake f={.saveOK=true};STBRunResult r=run(&f,true,false);
    CHECK(r.accepted&&r.attempted&&r.intentSaved);CHECK(f.cmd==14&&f.flags==1&&f.writes==1&&f.reads==1);
    f=(Fake){.saveOK=true};r=run(&f,false,false);CHECK(r.accepted);CHECK(f.cmd==15&&f.flags==0&&f.reads==1);
    f=(Fake){0};r=run(&f,true,false);CHECK(!r.attempted&&!r.intentSaved);CHECK(!f.writes&&!f.reads&&f.saves==1);
    f=(Fake){.saveOK=true,.failCheck=1};r=run(&f,true,false);CHECK(!r.attempted&&!f.saves&&!f.writes);
    f=(Fake){.saveOK=true,.failCheck=2};r=run(&f,true,false);CHECK(!r.attempted&&r.intentSaved&&!f.writes);
    f=(Fake){.saveOK=true};r=run(&f,true,true);CHECK(!r.attempted&&!r.intentSaved&&!f.saves&&!f.writes);
    const int errors[]={EPERM,EACCES,ESRCH,EINVAL,EIO,EINTR,ENOTSUP,EPROTO};
    for(size_t i=0;i<sizeof(errors)/sizeof(*errors);i++) {
        f=(Fake){.saveOK=true,.error=errors[i]};r=run(&f,true,false);
        CHECK(r.attempted&&!r.accepted&&r.error==errors[i]);CHECK(f.writes==1&&f.reads==1);
    }
    f=(Fake){.saveOK=true,.post=ESTALE};r=run(&f,true,false);CHECK(r.accepted&&r.observationError==ESTALE);CHECK(f.writes==1); // no compensation of reused PID
    f=(Fake){.saveOK=true,.post=EBUSY};r=run(&f,false,false);CHECK(r.accepted&&r.observationError==EBUSY&&f.writes==1);
    f=(Fake){.saveOK=true,.post=ESRCH};r=run(&f,true,false);CHECK(r.observationError==ESRCH&&f.writes==1);
    const int observed[]={ESTALE,EIO,0,ESRCH};
    const int classified[]={ESTALE,EIO,EAGAIN,ESRCH};
    for(unsigned enable=0;enable<2;enable++) {
        for(unsigned i=0;i<4;i++) {
            f=(Fake){.saveOK=true,.error=ESRCH,.post=observed[i]};r=run(&f,enable!=0,false);
            CHECK(STBReceiptError(r)==classified[i]);CHECK(f.writes==1&&f.reads==1);
        }
    }
    CHECK(!STBClearStillRequested(true,true));CHECK(STBClearStillRequested(false,true));
    CHECK(STBClearStillRequested(true,false));CHECK(STBClearStillRequested(false,false));
    CHECK(STBRun(NULL,true,false).error==EINVAL);
}
int main(void) {decisions();ordering();printf("STBand portable: %u assertions passed; Apple syscalls NOT executed\n",assertions);return 0;}
