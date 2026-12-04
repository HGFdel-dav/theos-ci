// Included after the verbatim ST_BUDGET_FLOW_C from production STProbe.m.
// Callback model only: no syscalls or Apple runtime.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static unsigned checks, scenarios;
#define CHECK(x) do {checks++;if(!(x)){fprintf(stderr,"BUDGET_FLOW_FAIL line %d %s\n",__LINE__,#x);exit(1);}}while(0)
typedef struct {
    STBudgetSnapshot samples[3];int errors[3];
    int reads,claims,writes,cancelChecks,cancelAt,claimError,writeError;
    bool spent;
} Fixture;
static int rd(void *ctx,STBudgetSnapshot *value) {
    Fixture *f=ctx;int n=f->reads++;CHECK(n<3);*value=f->samples[n];return f->errors[n];
}
static int claim(void *ctx,bool yes) {
    Fixture *f=ctx;f->claims++;CHECK(yes);
    if(f->claimError)return f->claimError;
    if(f->spent)return EALREADY;
    f->spent=true;return 0;
}
static bool canceled(void *ctx) {Fixture *f=ctx;return ++f->cancelChecks==f->cancelAt;}
static int wr(void *ctx) {Fixture *f=ctx;f->writes++;CHECK(f->writes<=1);return f->writeError;}
static Fixture fresh(void) {
    Fixture f={0};f.samples[0]=(STBudgetSnapshot){1,7,0,100};
    f.samples[1]=f.samples[0];f.samples[2]=(STBudgetSnapshot){1,8,64,100};return f;
}
static STBudgetOps ops={rd,claim,canceled,wr};
static STBudgetResult execute(Fixture *f,bool renew,bool yes,bool dry) {
    scenarios++;return STBudgetExecute(&ops,f,renew,yes,dry);
}
static void state(STBudgetResult r,const char *name) {CHECK(!strcmp(r.state,name));}
int main(void) {
    Fixture f=fresh();STBudgetResult r=execute(&f,false,false,false);
    state(r,"eligible_for_manual_attempt_permission_unverified");CHECK(!f.writes&&!f.claims&&f.reads==1);
    f=fresh();r=execute(&f,true,false,true);CHECK(!f.writes&&!f.claims&&f.reads==1);CHECK(r.error==0);
    f=fresh();r=execute(&f,true,false,false);state(r,"confirmation_required");CHECK(r.error==EPERM&&!f.claims&&!f.writes);
    const int readErrors[]={ENOENT,ENOTDIR,EPERM,EACCES,EPROTO,EAGAIN,EIO,ENOMEM};
    const char *readStates[]={"interface_missing","interface_missing","read_denied","read_denied","width_or_value_invalid","window_changed_during_read","read_failed","read_failed"};
    for(unsigned i=0;i<sizeof(readErrors)/sizeof(readErrors[0]);i++) {
        f=fresh();f.errors[0]=readErrors[i];r=execute(&f,true,true,false);state(r,readStates[i]);CHECK(!f.claims&&!f.writes&&r.error==readErrors[i]);
    }
    for(unsigned n=0;n<3;n++) {
        f=fresh();if(n==0)f.samples[0].enabled=0;if(n==1)f.samples[0].multiplier=99;if(n==2)f.samples[0].remaining=1;
        r=execute(&f,true,true,false);CHECK(!f.claims&&!f.writes);state(r,n==0?"freeze_disabled":n==1?"multiplier_not_100":"budget_already_available");
    }
    for(int at=1;at<=3;at++) {
        f=fresh();f.cancelAt=at;r=execute(&f,true,true,false);state(r,"canceled_before_submission");CHECK(!f.writes&&r.error==ECANCELED);CHECK(r.claimConsumed==(at==3));
    }
    const int claimErrors[]={EPERM,ENOTSUP,EBUSY,EALREADY,ECANCELED};
    for(unsigned i=0;i<5;i++) {
        f=fresh();f.claimError=claimErrors[i];r=execute(&f,true,true,false);CHECK(f.claims==1&&!f.writes&&r.error==claimErrors[i]);
        state(r,claimErrors[i]==EALREADY?"attempt_already_claimed":claimErrors[i]==ECANCELED?"canceled_before_submission":"policy_refused");
    }
    for(unsigned n=0;n<5;n++) {
        f=fresh();if(n==0)f.samples[1].enabled=0;if(n==1)f.samples[1].multiplier=99;if(n==2)f.samples[1].remaining=1;if(n==3)f.samples[1].interval=8;if(n==4)f.errors[1]=EIO;
        r=execute(&f,true,true,false);CHECK(f.claims==1&&!f.writes&&r.claimConsumed);state(r,n==4?"read_failed":"precondition_changed");
    }
    f=fresh();r=execute(&f,true,true,false);state(r,"new_window_budget_observed");CHECK(f.reads==3&&f.writes==1&&r.writeAttempts==1&&r.claimConsumed&&r.error==0);
    f=fresh();f.samples[2].remaining=0;r=execute(&f,true,true,false);state(r,"new_window_no_budget_observed");CHECK(f.writes==1);
    for(unsigned n=0;n<4;n++) {
        f=fresh();if(n==0)f.samples[2].enabled=0;if(n==1)f.samples[2].multiplier=99;if(n==2)f.samples[2].interval=7;if(n==3)f.samples[2].interval=9;
        r=execute(&f,true,true,false);state(r,"window_change_unconfirmed_no_retry");CHECK(f.writes==1);
    }
    f=fresh();f.errors[2]=EIO;r=execute(&f,true,true,false);state(r,"readback_unknown_no_retry");CHECK(f.writes==1&&r.readbackError==EIO);
    const int writeErrors[]={EPERM,EACCES,EINVAL,ENOTSUP,EINTR,EIO};
    for(unsigned n=0;n<6;n++) {
        f=fresh();f.writeError=writeErrors[n];r=execute(&f,true,true,false);CHECK(f.writes==1&&f.reads==3&&r.error==writeErrors[n]);
        state(r,n<2?"write_denied_no_retry":n<4?"write_refused_no_retry":"write_outcome_unknown_no_retry");
    }
    f=fresh();f.cancelAt=4;r=execute(&f,true,true,false);state(r,"new_window_budget_observed");CHECK(f.writes==1&&r.canceledAfterSubmission);
    f=fresh();f.spent=true;r=execute(&f,true,true,false);state(r,"attempt_already_claimed");CHECK(!f.writes);
    f=fresh();f.samples[0].interval=UINT32_MAX;f.samples[1].interval=UINT32_MAX;f.samples[2].interval=0;
    r=execute(&f,true,true,false);state(r,"new_window_budget_observed");CHECK(f.writes==1);
    r=STBudgetExecute(NULL,NULL,true,true,false);state(r,"invalid_request");CHECK(r.error==EINVAL);
    printf("BUDGET_FLOW_PASS %u assertions %u scenarios; PRODUCTION_FLOW_CALLBACKS_NOT_DEVICE\n",checks,scenarios);
    return 0;
}
