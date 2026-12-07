// Production portable headers, not Objective-C/native permissions or device IO.
#include "STBandCore.h"
#include "STKeyboardPathCore.h"
#include <stdio.h>
#include <stdlib.h>
#include <limits.h>
static unsigned checks;
#define T(x,label) do{checks++;if(!(x)){fprintf(stderr,"KEYBOARD_CORE_FAIL %s\n",label);exit(1);}}while(0)
static STBInput keyboard(void){STBInput v={0};v.exists=v.sameIdentity=v.thirdParty=v.target=v.root=true;v.enabled=v.selected=v.master=v.capacity=true;v.kind=STBKindKeyboard;v.keyboardIdentity=v.application=true;return v;}
static void decision(void){
    STBInput v=keyboard();T(STBDecide(v).action==STBApply,"keyboard-eligible");
#define D(field,value,act,label) do{v=keyboard();v.field=value;T(STBDecide(v).action==act,label);}while(0)
    D(keyboardIdentity,false,STBDefer,"identity-required");D(application,false,STBDefer,"application-required");
    D(mainApp,true,STBDefer,"not-main-disguised");D(kind,STBKindIneligible,STBSkip,"other-kind");
    D(thirdParty,false,STBSkip,"system");D(state,STB_FROZEN,STBDefer,"frozen");D(state,STB_TRACKED,STBDefer,"tracked");
    D(state,128,STBDefer,"unknown-state");D(priority,10,STBSkip,"foreground");D(priority,4,STBSkip,"already-high");
    D(root,false,STBDefer,"root");D(target,false,STBDefer,"target");D(canceled,true,STBDefer,"cancel");
    D(selected,false,STBSkip,"independent-selection");D(enabled,false,STBSkip,"disabled");D(master,false,STBSkip,"master");
    D(capacity,false,STBDefer,"shared-capacity");D(sameIdentity,false,STBDefer,"changed-identity");D(queryError,EPERM,STBDefer,"permission");
    D(queryError,ESRCH,STBForget,"confirmed-exit");
#undef D
    v=keyboard();v.phase=STBActive;T(STBDecide(v).action==STBSkip,"no-repeat-active");
    v.selected=false;T(STBDecide(v).action==STBClear,"deselection-clear");v.selected=true;v.enabled=false;T(STBDecide(v).action==STBClear,"master-clear");
    const STBPhase unknown[]={STBPendingEnable,STBUncertainEnable,STBPendingDisable,STBUncertainDisable,STBDisableFailed};
    for(unsigned i=0;i<sizeof(unknown)/sizeof(*unknown);i++){v=keyboard();v.phase=unknown[i];T(STBDecide(v).action==STBDefer,"unknown-no-replay");}
    v=keyboard();v.kind=STBKindMain;v.mainApp=true;v.keyboardIdentity=v.application=false;T(STBDecide(v).action==STBApply,"legacy-main-default");
    unsigned reads=0;T(STBTakePlistReads(&reads,2)&&reads==2,"two-plists");reads=127;T(!STBTakePlistReads(&reads,2)&&reads==127,"plist-budget-refuse");
    T(STBTakePlistReads(&reads,1)&&reads==128,"plist-budget-edge");T(!STBTakePlistReads(&reads,1)&&reads==128,"plist-budget-full");
    reads=UINT_MAX;T(!STBTakePlistReads(&reads,2)&&reads==UINT_MAX,"plist-no-overflow");T(!STBTakePlistReads(NULL,1),"plist-null");
}
typedef struct {int checks,saves,submits,observes,failCheck;bool saveOK;char order[8];unsigned pos;} IO;
static void mark(IO*f,char c){f->order[f->pos++]=c;f->order[f->pos]=0;}
static int check(void*p,bool en){(void)en;IO*f=p;mark(f,'c');return ++f->checks==f->failCheck?ECANCELED:0;}
static bool save(void*p,bool en){(void)en;IO*f=p;mark(f,'s');f->saves++;return f->saveOK;}
static int submit(void*p,uint32_t c,uint32_t g){IO*f=p;mark(f,'w');f->submits++;T((c==14&&g==1)||(c==15&&g==0),"exact-command");return 0;}
static int observe(void*p){IO*f=p;mark(f,'o');f->observes++;return 0;}
static STBRunResult run(IO*f,bool en){STBCallbacks q={check,save,submit,observe,f};return STBRun(&q,en,false);}
static void ordering(void){IO f={.saveOK=true};STBRunResult r=run(&f,true);T(r.accepted&&!strcmp(f.order,"cscwo"),"ordered-enable");
    f=(IO){.saveOK=true};r=run(&f,false);T(r.accepted&&!strcmp(f.order,"cscwo"),"ordered-clear");
    f=(IO){.saveOK=true,.failCheck=2};r=run(&f,true);T(!r.attempted&&r.intentSaved&&!f.submits&&!strcmp(f.order,"csc"),"cancel-after-intent");
    f=(IO){.saveOK=false};r=run(&f,true);T(!r.attempted&&!f.submits&&!strcmp(f.order,"cs"),"failed-intent-no-submit");
}
static void paths(void){
    const char*prefixes[]={"/var/containers/Bundle/Application/","/private/var/containers/Bundle/Application/","/rootfs/var/containers/Bundle/Application/","/rootfs/private/var/containers/Bundle/Application/"};
    const char*tail="11111111-1111-1111-1111-111111111111/A.app/PlugIns/K.appex/keyboard";char p[4096];STKPParts parts;
    for(unsigned i=0;i<4;i++){snprintf(p,sizeof(p),"%s%s",prefixes[i],tail);T(STKPClassify(p,&parts)==STKPKeyboard,"supported-prefix");T(!strcmp(p+parts.parentLength,"/PlugIns/K.appex/keyboard")&&!strcmp(p+parts.extensionLength,"/keyboard"),"parts-exact");T(STBPClassify(p)!=STBPMain,"not-main");}
    const char*bad[]={"bad/A.app/PlugIns/K.appex/k","11111111-1111-1111-1111-111111111111/A.app/k","11111111-1111-1111-1111-111111111111/A.app/Plugins/K.appex/k","11111111-1111-1111-1111-111111111111/A.app/PlugIns/K.bundle/k","11111111-1111-1111-1111-111111111111/A.app/PlugIns/K.appex/a/k","11111111-1111-1111-1111-111111111111/A.app//PlugIns/K.appex/k","11111111-1111-1111-1111-111111111111/A.app/../K.appex/k","11111111-1111-1111-1111-111111111111/A.app/PlugIns/K.appex/","11111111-1111-1111-1111-111111111111/A.app/PlugIns/K.appex/.."};
    for(unsigned i=0;i<sizeof(bad)/sizeof(*bad);i++){snprintf(p,sizeof(p),"%s%s",prefixes[0],bad[i]);T(STKPClassify(p,&parts)!=STKPKeyboard,"invalid-path");T(!parts.parentLength&&!parts.extensionLength,"invalid-parts-zero");}
    T(STKPClassify(NULL,&parts)!=STKPKeyboard,"null-path");memset(p,'a',sizeof(p));p[0]='/';T(STKPClassify(p,&parts)!=STKPKeyboard,"overlength-path");
}
int main(void){decision();ordering();paths();printf("KEYBOARD_CORE_PASS %u assertions; host-only\n",checks);return 0;}
