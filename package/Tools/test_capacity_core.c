/* Host-only tests: callbacks model effects, never reimplement STCapRun. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef ST_CAP_TEST_HEADER
#include ST_CAP_TEST_HEADER
#else
#include "../Sources/STCapacityCore.h"
#endif

typedef struct { char op; unsigned nth; char side; char action; uint64_t value; } Event;
typedef struct {
    STSIObservation live;
    STCapRecord durable, saved[8];
    bool savedOK[8], cancel, permit, submitted, change;
    int result;
    unsigned counts[256], failObserve, failPersist, writes;
    Event events[8]; unsigned eventCount;
    char trace[512];
} Fake;
static const char *name, *only;
static unsigned scenarios, assertions, failures;
static char failedTags[8192];
static void expect(bool ok,const char *tag,int line) {
    assertions++;
    if(ok)return;
    failures++;
    fprintf(stderr,"FAIL %s:%s line=%d\n",name,tag,line);
    size_t n=strlen(failedTags);
    if(n+strlen(name)+strlen(tag)+8<sizeof(failedTags))
        (void)snprintf(failedTags+n,sizeof(failedTags)-n,"%s\"%s:%s\"",n?",":"",name,tag);
}
#define T(tag,expr) expect((expr),(tag),__LINE__)
static bool start(const char *s) {
    if(only&&strcmp(only,s))return false;
    name=s;scenarios++;return true;
}
static bool sameRecord(STCapRecord a,STCapRecord b) {
    return a.phase==b.phase&&a.before==b.before&&a.after==b.after&&a.previousAfter==b.previousAfter;
}
static STCapRecord none(void) { STCapRecord r={STCapNone,0,0,0};return r; }
static STCapRecord rec(STCapPhase p,uint32_t b,uint32_t a,uint32_t prev) {
    STCapRecord r={p,b,a,prev};return r;
}
static Fake fresh(uint32_t raw,STCapRecord record) {
    Fake f={0};f.live.configAddress=STSI_CONFIG;f.live.activeAddress=STSI_CONFIG+4;
    f.live.configRaw=raw;f.live.configEffective=raw?raw:5;f.live.active=2;
    f.live.segmentBytes=UINT64_C(4)<<20;f.durable=record;
    f.permit=true;f.submitted=true;f.change=true;return f;
}
static void event(Fake *f,char op,unsigned nth,char side,char action,uint64_t value) {
    T("event-capacity",f->eventCount<8);
    if(f->eventCount<8)f->events[f->eventCount++]=(Event){op,nth,side,action,value};
}
static void phase(Fake *f,char op,unsigned nth,char side) {
    for(unsigned i=0;i<f->eventCount;i++) {
        Event e=f->events[i];if(e.op!=op||e.nth!=nth||e.side!=side)continue;
        switch(e.action) {
        case 'c':f->cancel=true;break;
        case 'a':f->permit=false;break;
        case 'r':f->live.configRaw=(uint32_t)e.value;break;
        case 'n':f->live.active=(uint32_t)e.value;break;
        case 's':f->live.segmentBytes=e.value;break;
        case 'd':f->live.configAddress+=e.value;f->live.activeAddress+=e.value;break;
        case 'x':f->live.activeAddress+=e.value;break;
        default:T("known-event",false);break;
        }
    }
}
static unsigned enter(Fake *f,char op) {
    unsigned n=++f->counts[(unsigned char)op];size_t len=strlen(f->trace);
    (void)snprintf(f->trace+len,sizeof(f->trace)-len,"%s%c%u",len?" ":"",op,n);
    phase(f,op,n,'B');return n;
}
static bool observe(void *p,STSIObservation *v) {
    Fake *f=p;unsigned n=enter(f,'O');bool ok=n!=f->failObserve;
    if(ok)*v=f->live;
    phase(f,'O',n,'E');return ok;
}
static bool allowed(void *p,uint32_t requested) {
    Fake *f=p;unsigned n=enter(f,'A');(void)requested;bool ok=f->permit;
    phase(f,'A',n,'E');return ok;
}
static bool canceled(void *p) {
    Fake *f=p;unsigned n=enter(f,'C');bool value=f->cancel;
    phase(f,'C',n,'E');return value;
}
static bool persist(void *p,const STCapRecord *r) {
    Fake *f=p;unsigned n=enter(f,'P');bool ok=!(f->failPersist&(1u<<n));
    T("save-capacity",n<=8);
    if(n<=8){f->saved[n-1]=*r;f->savedOK[n-1]=ok;}
    if(ok)f->durable=*r;
    phase(f,'P',n,'E');return ok;
}
static STCapDispatch increase(void *p,const STSIObservation *v,uint32_t requested) {
    Fake *f=p;unsigned n=enter(f,'W');
    T("writer-observed-current",v->configAddress==f->live.configAddress&&v->configRaw==f->live.configRaw);
    if(f->submitted){f->writes++;if(f->change)f->live.configRaw=requested;}
    phase(f,'W',n,'E');return (STCapDispatch){f->submitted,f->result};
}
static STCapOps ops(Fake *f) { return (STCapOps){observe,allowed,canceled,persist,increase,f}; }
static const char *normal="C1 O1 C2 A1 P1 C3 A2 O2 C4 A3 W1 O3 C5 P2";
static STCapResult run(Fake *f,STCapRecord old,uint32_t requested,bool restore,bool dry,
                       STCapState expected,const char *trace,unsigned writes,STCapRecord durable) {
    STCapOps o=ops(f);STCapResult r=STCapRun(requested,restore,dry,old,&o);
    T("state",r.state==expected);T("sequence",!strcmp(f->trace,trace));
    T("kernel-writes",f->writes==writes);T("durable",sameRecord(f->durable,durable));
    T("attempts",r.attempts==writes);
    if(r.state!=expected||strcmp(f->trace,trace))
        fprintf(stderr,"DETAIL %s state=%d expected=%d trace=%s\n",name,(int)r.state,(int)expected,f->trace);
    return r;
}
static void success_and_gates(void) {
    if(start("first-increase")) {
        Fake f=fresh(5,none());STCapResult r=run(&f,none(),8,false,false,STCapApplied,normal,1,rec(STCapVerified,5,8,0));
        T("intent",sameRecord(f.saved[0],rec(STCapPending,5,8,0)));
        T("confirmed",sameRecord(f.saved[1],rec(STCapVerified,5,8,0)));
        T("samples",r.hasBefore&&r.hasAfter&&r.before.configRaw==5&&r.after.configRaw==8);
        T("result",r.primitiveResult==0&&!r.canceledAfter&&f.live.configRaw==8);
    }
    if(start("second-increase")) {
        STCapRecord old=rec(STCapVerified,5,8,0);Fake f=fresh(8,old);
        run(&f,old,12,false,false,STCapApplied,normal,1,rec(STCapVerified,5,12,8));
        T("original-before",f.saved[0].before==5&&f.saved[1].before==5);
        T("previous-after",f.saved[0].previousAfter==8&&f.saved[1].previousAfter==8);
    }
    if(start("third-increase")) {
        STCapRecord old=rec(STCapVerified,5,12,8);Fake f=fresh(12,old);
        run(&f,old,32,false,false,STCapApplied,normal,1,rec(STCapVerified,5,32,12));
        T("intent",sameRecord(f.saved[0],rec(STCapPending,5,32,12)));
    }
    if(start("same-none")) {
        Fake f=fresh(5,none());run(&f,none(),5,false,false,STCapUnchanged,"C1 O1 C2",0,none());
        T("no-save",f.counts['P']==0);
    }
    if(start("same-verified")) {
        STCapRecord old=rec(STCapVerified,5,8,0);Fake f=fresh(8,old);
        run(&f,old,8,false,false,STCapUnchanged,"C1 O1 C2",0,old);
    }
    if(start("decrease")) {
        Fake f=fresh(8,none());run(&f,none(),5,false,false,STCapDecreaseDeferred,"C1 O1",0,none());
        T("no-save",f.counts['P']==0);T("no-writer",f.counts['W']==0);
    }
    if(start("decrease-verified")) {
        STCapRecord old=rec(STCapVerified,5,8,0);Fake f=fresh(8,old);
        run(&f,old,4,false,false,STCapDecreaseDeferred,"C1 O1",0,old);
    }
    if(start("external-value")) {
        STCapRecord old=rec(STCapVerified,5,8,0);Fake f=fresh(9,old);
        run(&f,old,12,false,false,STCapConflict,"C1 O1",0,old);
    }
    if(start("external-equal-request")) {
        STCapRecord old=rec(STCapVerified,5,8,0);Fake f=fresh(9,old);
        run(&f,old,9,false,false,STCapConflict,"C1 O1",0,old);
    }
}
static void prior_and_restore(void) {
    char label[100];
    for(unsigned p=STCapPending;p<=STCapUnknown;p++) {
        if(p==STCapVerified)continue;
        const uint32_t currents[]={5,8,9}, requests[]={4,8,12};
        for(unsigned c=0;c<3;c++)for(unsigned q=0;q<3;q++) {
            (void)snprintf(label,sizeof(label),"prior-%s-current%u-request%u",p==STCapPending?"pending":"unknown",currents[c],requests[q]);
            if(!start(label))continue;
            STCapRecord old=rec((STCapPhase)p,5,8,0);Fake f=fresh(currents[c],old);
            run(&f,old,requests[q],false,false,STCapPriorUnknown,"C1",0,old);
            T("no-replay",f.counts['W']==0&&f.counts['P']==0&&f.counts['O']==0);
        }
    }
    for(unsigned p=STCapNone;p<=STCapUnknown;p++) {
        (void)snprintf(label,sizeof(label),"restore-phase%u",p);if(!start(label))continue;
        STCapRecord old=p?rec((STCapPhase)p,5,8,0):none();Fake f=fresh(8,old);
        run(&f,old,0,true,false,p?STCapRestoreDeferred:STCapUnchanged,"",0,old);
        T("no-save",f.counts['P']==0);
    }
    if(start("dry-increase")) {
        Fake f=fresh(5,none());f.permit=false;
        run(&f,none(),8,false,true,STCapPlanned,"C1 O1 C2",0,none());
        T("no-save-or-writer",f.counts['P']==0&&f.counts['W']==0);
    }
    if(start("dry-unknown")) {
        STCapRecord old=rec(STCapUnknown,5,8,0);Fake f=fresh(8,old);
        run(&f,old,12,false,true,STCapPriorUnknown,"C1",0,old);
    }
    if(start("dry-decrease")) {
        Fake f=fresh(8,none());run(&f,none(),4,false,true,STCapDecreaseDeferred,"C1 O1",0,none());
    }
}
static void invalid_inputs(void) {
    char label[80];const uint32_t values[]={0,33,UINT32_MAX};
    for(unsigned i=0;i<3;i++) {
        (void)snprintf(label,sizeof(label),"invalid-request-%u",values[i]);if(!start(label))continue;
        Fake f=fresh(5,none());run(&f,none(),values[i],false,false,STCapInvalid,"",0,none());
    }
    const STCapRecord records[]={
        {STCapNone,1,0,0},{STCapNone,0,1,0},{STCapNone,0,0,1},
        {(STCapPhase)-1,5,8,0},{(STCapPhase)4,5,8,0},
        {STCapPending,0,8,0},{STCapVerified,8,8,0},{STCapUnknown,9,8,0},
        {STCapVerified,5,33,0},{STCapPending,5,8,5},{STCapPending,5,8,8},
        {STCapUnknown,5,8,9},{STCapVerified,UINT32_MAX,8,0}
    };
    for(unsigned i=0;i<sizeof(records)/sizeof(records[0]);i++) {
        (void)snprintf(label,sizeof(label),"corrupt-record-%u",i);if(!start(label))continue;
        Fake f=fresh(8,records[i]);run(&f,records[i],12,false,false,STCapInvalid,"",0,records[i]);
    }
    for(unsigned i=0;i<6;i++) {
        (void)snprintf(label,sizeof(label),"missing-op-%u",i);if(!start(label))continue;
        Fake f=fresh(5,none());STCapOps o=ops(&f);
        if(i==0)o.observe=NULL;
        if(i==1)o.allowed=NULL;
        if(i==2)o.canceled=NULL;
        if(i==3)o.persist=NULL;
        if(i==4)o.increase=NULL;
        STCapResult r=STCapRun(8,false,false,none(),i==5?NULL:&o);
        T("state",r.state==STCapInvalid);T("no-callback",!f.trace[0]);
    }
    const char *obsNames[]={"raw-zero","raw33","raw-max","count-over-config","address-low","address-slide-large","address-unaligned","active-address","segment-zero","segment-large"};
    for(unsigned i=0;i<10;i++) {
        if(!start(obsNames[i]))continue;
        Fake f=fresh(5,none());
        switch(i) {
        case 0:f.live.configRaw=0;f.live.configEffective=5;break;
        case 1:f.live.configRaw=33;break;
        case 2:f.live.configRaw=UINT32_MAX;break;
        case 3:f.live.active=6;break;
        case 4:f.live.configAddress=STSI_CONFIG-0x4000;break;
        case 5:f.live.configAddress=STSI_CONFIG+UINT64_C(0x100004000);break;
        case 6:f.live.configAddress=STSI_CONFIG+1;break;
        case 7:f.live.activeAddress++;break;
        case 8:f.live.segmentBytes=0;break;
        default:f.live.segmentBytes=(UINT64_C(128)<<20)+1;break;
        }
        if(i>=4&&i<=6)f.live.activeAddress=f.live.configAddress+4;
        STCapResult r=run(&f,none(),8,false,false,STCapReadFailed,"C1 O1",0,none());
        T("untrusted-before",!r.hasBefore);T("no-save",f.counts['P']==0);
    }
    if(start("observation-boundaries")) {
        Fake f=fresh(1,none());f.live.active=1;f.live.segmentBytes=UINT64_C(128)<<20;
        f.live.configAddress=STSI_CONFIG+UINT64_C(0x100000000);f.live.activeAddress=f.live.configAddress+4;
        run(&f,none(),32,false,false,STCapApplied,normal,1,rec(STCapVerified,1,32,0));
    }
    if(start("initial-read-fails")) {
        Fake f=fresh(5,none());f.failObserve=1;
        run(&f,none(),8,false,false,STCapReadFailed,"C1 O1",0,none());
    }
}
static void cancel_and_authorization(void) {
    struct CancelCase { const char *name;char op;unsigned n;char side;STCapState state;const char *trace;unsigned writes; };
    const struct CancelCase cases[]={
        {"cancel-initial",'C',1,'B',STCapCanceled,"C1",0},
        {"cancel-observe-before",'O',1,'B',STCapCanceled,"C1 O1 C2",0},
        {"cancel-observe-after",'O',1,'E',STCapCanceled,"C1 O1 C2",0},
        {"cancel-before-intent",'A',1,'E',STCapDispatchRefused,"C1 O1 C2 A1 P1 C3 P2",0},
        {"cancel-intent-before",'P',1,'B',STCapDispatchRefused,"C1 O1 C2 A1 P1 C3 P2",0},
        {"cancel-intent-after",'P',1,'E',STCapDispatchRefused,"C1 O1 C2 A1 P1 C3 P2",0},
        {"cancel-prewrite-observe-before",'O',2,'B',STCapDispatchRefused,"C1 O1 C2 A1 P1 C3 A2 O2 C4 P2",0},
        {"cancel-prewrite-observe-after",'O',2,'E',STCapDispatchRefused,"C1 O1 C2 A1 P1 C3 A2 O2 C4 P2",0},
        {"cancel-write-after",'W',1,'E',STCapResultUnknown,NULL,1},
        {"cancel-readback-before",'O',3,'B',STCapResultUnknown,NULL,1},
        {"cancel-readback-after",'O',3,'E',STCapResultUnknown,NULL,1}
    };
    for(unsigned i=0;i<sizeof(cases)/sizeof(cases[0]);i++) {
        const struct CancelCase *c=&cases[i];if(!start(c->name))continue;
        Fake f=fresh(5,none());event(&f,c->op,c->n,c->side,'c',0);
        STCapResult r=run(&f,none(),8,false,false,c->state,c->trace?c->trace:normal,c->writes,
                          c->writes?rec(STCapVerified,5,8,0):none());
        T("no-kernel-rollback",f.live.configRaw==(c->writes?8u:5u));
        if(c->writes)T("canceled-after",r.canceledAfter&&r.hasAfter);
        else T("writer-not-called",f.counts['W']==0);
    }
    if(start("authorization-initial")) {
        Fake f=fresh(5,none());f.permit=false;
        run(&f,none(),8,false,false,STCapNotAllowed,"C1 O1 C2 A1",0,none());
    }
    if(start("authorization-after-intent")) {
        Fake f=fresh(5,none());event(&f,'P',1,'E','a',0);
        run(&f,none(),8,false,false,STCapDispatchRefused,"C1 O1 C2 A1 P1 C3 A2 P2",0,none());
        T("metadata-restored",sameRecord(f.saved[1],none()));
    }
    if(start("authorization-after-reobserve")) {
        Fake f=fresh(5,none());event(&f,'O',2,'E','a',0);
        run(&f,none(),8,false,false,STCapDispatchRefused,"C1 O1 C2 A1 P1 C3 A2 O2 C4 A3 P2",0,none());
    }
}
static void persistence_and_writer(void) {
    if(start("intent-save-fails")) {
        Fake f=fresh(5,none());f.failPersist=1u<<1;
        run(&f,none(),8,false,false,STCapIntentFailed,"C1 O1 C2 A1 P1",0,none());
        T("writer-not-called",f.counts['W']==0);T("intent-attempted",f.saved[0].phase==STCapPending&&!f.savedOK[0]);
    }
    if(start("completion-save-fails")) {
        Fake f=fresh(5,none());f.failPersist=1u<<2;
        STCapResult r=run(&f,none(),8,false,false,STCapStoreFailed,normal,1,rec(STCapPending,5,8,0));
        T("not-success",r.state!=STCapApplied);T("no-rollback",f.live.configRaw==8);
        T("verified-not-durable",f.saved[1].phase==STCapVerified&&!f.savedOK[1]);
    }
    if(start("writer-refuses")) {
        STCapRecord old=rec(STCapVerified,5,8,0);Fake f=fresh(8,old);f.submitted=false;f.result=-9;
        run(&f,old,12,false,false,STCapDispatchRefused,"C1 O1 C2 A1 P1 C3 A2 O2 C4 A3 W1 P2",0,old);
        T("metadata-only",sameRecord(f.saved[0],rec(STCapPending,5,12,8))&&sameRecord(f.saved[1],old));
        T("no-rollback-writer",f.counts['W']==1&&f.live.configRaw==8);
    }
    if(start("refusal-restore-save-fails")) {
        STCapRecord old=rec(STCapVerified,5,8,0);Fake f=fresh(8,old);f.submitted=false;f.failPersist=1u<<2;
        run(&f,old,12,false,false,STCapStoreFailed,"C1 O1 C2 A1 P1 C3 A2 O2 C4 A3 W1 P2",0,rec(STCapPending,5,12,8));
        T("no-rollback-writer",f.counts['W']==1&&f.live.configRaw==8);
    }
    if(start("cancellation-restore-save-fails")) {
        Fake f=fresh(5,none());f.failPersist=1u<<2;event(&f,'P',1,'E','c',0);
        run(&f,none(),8,false,false,STCapStoreFailed,"C1 O1 C2 A1 P1 C3 P2",0,rec(STCapPending,5,8,0));
    }
    if(start("writer-error-value-changed")) {
        Fake f=fresh(5,none());f.result=-7;
        STCapResult r=run(&f,none(),8,false,false,STCapResultUnknown,normal,1,rec(STCapUnknown,5,8,0));
        T("error-kept",r.primitiveResult==-7);T("changed-not-success",r.hasAfter&&f.live.configRaw==8);
        T("one-shot",f.counts['W']==1);
    }
    if(start("writer-error-value-unchanged")) {
        Fake f=fresh(5,none());f.result=-7;f.change=false;
        run(&f,none(),8,false,false,STCapResultUnknown,normal,1,rec(STCapUnknown,5,8,0));
        T("one-shot",f.counts['W']==1&&f.live.configRaw==5);
    }
    if(start("unknown-save-fails")) {
        Fake f=fresh(5,none());f.result=-7;f.failPersist=1u<<2;
        run(&f,none(),8,false,false,STCapStoreFailed,normal,1,rec(STCapPending,5,8,0));
        T("unknown-attempted",f.saved[1].phase==STCapUnknown&&!f.savedOK[1]);
    }
    if(start("failed-result-not-replayed")) {
        Fake f=fresh(5,none());f.result=-7;
        run(&f,none(),8,false,false,STCapResultUnknown,normal,1,rec(STCapUnknown,5,8,0));
        STCapRecord saved=f.durable;Fake restart=fresh(f.live.configRaw,saved);
        run(&restart,saved,8,false,false,STCapPriorUnknown,"C1",0,saved);
        T("restart-no-replay",restart.counts['W']==0&&restart.counts['P']==0);
    }
    if(start("failed-store-not-replayed")) {
        Fake f=fresh(5,none());f.failPersist=1u<<2;
        run(&f,none(),8,false,false,STCapStoreFailed,normal,1,rec(STCapPending,5,8,0));
        STCapRecord saved=f.durable;Fake restart=fresh(f.live.configRaw,saved);
        run(&restart,saved,12,false,false,STCapPriorUnknown,"C1",0,saved);
    }
}
static void changed_observations(void) {
    struct ChangeCase { const char *name;char action;uint64_t value; };
    const struct ChangeCase cases[]={
        {"value",'r',7},{"address",'d',0x4000},{"segment",'s',UINT64_C(8)<<20},
        {"count",'n',33},{"raw-zero",'r',0},{"active-address",'x',1},
        {"segment-zero",'s',0},{"segment-large",'s',(UINT64_C(128)<<20)+1}
    };
    char label[80];
    for(unsigned i=0;i<sizeof(cases)/sizeof(cases[0]);i++) {
        (void)snprintf(label,sizeof(label),"prewrite-%s",cases[i].name);if(!start(label))continue;
        Fake f=fresh(5,none());event(&f,'O',2,'B',cases[i].action,cases[i].value);
        run(&f,none(),8,false,false,STCapDispatchRefused,"C1 O1 C2 A1 P1 C3 A2 O2 P2",0,none());
        T("no-writer",f.counts['W']==0);T("metadata-restored",sameRecord(f.saved[1],none()));
    }
    if(start("prewrite-read-fails")) {
        Fake f=fresh(5,none());f.failObserve=2;
        run(&f,none(),8,false,false,STCapDispatchRefused,"C1 O1 C2 A1 P1 C3 A2 O2 P2",0,none());
    }
    for(unsigned i=0;i<sizeof(cases)/sizeof(cases[0]);i++) {
        (void)snprintf(label,sizeof(label),"readback-%s",cases[i].name);if(!start(label))continue;
        Fake f=fresh(5,none());event(&f,'O',3,'B',cases[i].action,cases[i].value);
        STCapResult r=run(&f,none(),8,false,false,STCapResultUnknown,normal,1,rec(STCapUnknown,5,8,0));
        T("no-success",r.state!=STCapApplied);T("no-rollback-or-retry",f.counts['W']==1);
        T("after-validity",r.hasAfter==(i<3));
    }
    if(start("readback-loss")) {
        Fake f=fresh(5,none());f.failObserve=3;
        STCapResult r=run(&f,none(),8,false,false,STCapResultUnknown,normal,1,rec(STCapUnknown,5,8,0));
        T("no-after",!r.hasAfter);T("no-rollback",f.live.configRaw==8&&f.counts['W']==1);
    }
    if(start("readback-no-change")) {
        Fake f=fresh(5,none());f.change=false;
        run(&f,none(),8,false,false,STCapResultUnknown,normal,1,rec(STCapUnknown,5,8,0));
        T("one-attempt-only",f.counts['W']==1);
    }
    if(start("active-valid-change")) {
        Fake f=fresh(5,none());event(&f,'O',2,'B','n',5);event(&f,'O',3,'B','n',8);
        run(&f,none(),8,false,false,STCapApplied,normal,1,rec(STCapVerified,5,8,0));
    }
}
int main(int argc,char **argv) {
    if(argc>2){fprintf(stderr,"usage: %s [exact-scenario]\n",argv[0]);return 2;}
    only=argc==2?argv[1]:NULL;
    success_and_gates();prior_and_restore();invalid_inputs();cancel_and_authorization();
    persistence_and_writer();changed_observations();
    if(!scenarios){fprintf(stderr,"unknown scenario\n");return 2;}
    printf("{\"scenarios\":%u,\"assertions\":%u,\"failures\":%u,\"result\":\"%s\",\"failure_tags\":[%s]}\n",
           scenarios,assertions,failures,failures?"FAIL":"PASS",failedTags);
    return failures?1:0;
}
