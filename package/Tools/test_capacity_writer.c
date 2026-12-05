// Host C fixture for the verbatim production narrow writer; no real library.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "STCapacityCore.h"
static void *gLibrary=(void *)1;
static STSIObservation live;
static bool permitted[2],cancelled,symbol;
static STSIState observeState;
static unsigned permissions,observations,resolutions,writes,checks,cases;
static uint64_t writtenAddress;static uint32_t writtenValue;static int primitiveReturn;
#define T(x,label) do{checks++;if(!(x)){fprintf(stderr,"CAP_WRITER_FAIL %s\n",label);exit(73);}}while(0)
static bool STPolicyCapacityIncreaseAllowed(uint32_t files) {(void)files;unsigned n=permissions++;return permitted[n?1:0];}
static bool STPolicyCanceled(void){return cancelled;}
static STSIState STLocateSwapObserve(STSIObservation *v){observations++;*v=live;return observeState;}
static int write32(uint64_t a,uint32_t n){writes++;writtenAddress=a;writtenValue=n;return primitiveReturn;}
static void *fakeDlsym(void *h,const char *name){resolutions++;T(h==gLibrary&&!strcmp(name,"kwrite32"),"exact-symbol-abi");return symbol?(void *)write32:NULL;}
#define dlsym fakeDlsym
#include "CapacityWriter.inc"
static STSIObservation reset(void) {
    cases++;gLibrary=(void *)1;memset(&live,0,sizeof(live));live.configAddress=STSI_CONFIG+0x4000;
    live.activeAddress=live.configAddress+4;live.configRaw=5;live.active=3;live.segmentBytes=65536;
    permitted[0]=permitted[1]=symbol=true;cancelled=false;observeState=STSIOK;
    permissions=observations=resolutions=writes=0;writtenAddress=0;writtenValue=0;primitiveReturn=0;return live;
}
static void refused(STSIObservation *v,uint32_t n,const char *label) {
    STCapDispatch r=STKernelIncreaseSwapConfig(v,n);T(!r.submitted&&!writes,label);
}
int main(void) {
    STSIObservation v=reset();STCapDispatch r=STKernelIncreaseSwapConfig(&v,8);
    T(r.submitted&&r.result==0&&writes==1&&writtenAddress==v.configAddress&&writtenValue==8,"one-exact-write");
    T(permissions==2&&observations==1&&resolutions==1,"checks-before-write");
    v=reset();primitiveReturn=-1;r=STKernelIncreaseSwapConfig(&v,8);
    T(r.submitted&&r.result==-1&&writes==1,"failure-still-submitted");
    v=reset();gLibrary=NULL;refused(&v,8,"no-library");T(!permissions&&!observations&&!resolutions,"no-init-fallback");
    v=reset();refused(NULL,8,"null-observation");
    v=reset();refused(&v,33,"upper-bound");
    v=reset();refused(&v,5,"same-refused");
    v=reset();refused(&v,4,"decrease-refused");
    v=reset();refused(&v,0,"zero-refused");
    v=reset();permitted[0]=false;refused(&v,8,"initial-permission");T(!resolutions&&!observations,"permission-before-library");
    v=reset();symbol=false;refused(&v,8,"no-symbol");T(!observations,"no-alternate-write");
    v=reset();permitted[1]=false;refused(&v,8,"final-permission");
    v=reset();cancelled=true;refused(&v,8,"cancel-refused");
    for(int i=STSITarget;i<=STSIValues;i++){v=reset();observeState=(STSIState)i;refused(&v,8,"identity-refused");}
    v=reset();live.configRaw=6;refused(&v,8,"current-config-changed");
    v=reset();live.configAddress+=0x4000;live.activeAddress+=0x4000;refused(&v,8,"current-address-changed");
    v=reset();live.segmentBytes*=2;refused(&v,8,"current-segment-changed");
    v=reset();live.active=6;refused(&v,8,"current-overconfigured");
    v=reset();v.active=6;refused(&v,8,"expected-overconfigured");
    v=reset();v.configRaw=0;refused(&v,8,"raw-zero");
    v=reset();v.configAddress++;refused(&v,8,"unaligned-address");
    printf("CAP_WRITER_PASS %u scenarios %u assertions; VERBATIM_WRITER_FAKE_IO\n",cases,checks);return 0;
}
