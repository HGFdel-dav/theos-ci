// Verbatim production read adapter under Linux; a bounded fake primitive only.
#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>
#include <stdio.h>
#include <string.h>
#include <errno.h>
#include <stdlib.h>
typedef bool BOOL;
#define YES true
#define NO false
static unsigned calls,checks;static size_t sizes[8];static uint64_t addresses[8];
static int failAt,rawCode;
static int fakeRead(uint64_t address,void *buffer,size_t n) {
    calls++;if(calls<=8){sizes[calls-1]=n;addresses[calls-1]=address;}
    if((int)calls==failAt)return rawCode;
    memset(buffer,0x5a,n);return 0;
}
static int (*gReadBuffer)(uint64_t,void *,size_t)=fakeRead;
#include "KernelReadDetailed.inc"
#define T(x,label) do{checks++;if(!(x)){fprintf(stderr,"READ_DIAG_FAIL %s\n",label);return 74;}}while(0)
static void reset(void){calls=0;failAt=0;rawCode=0;gReadBuffer=fakeRead;memset(sizes,0,sizeof(sizes));}
int main(void) {
    unsigned char buffer[8192]={0};int result=99;
    reset();T(STKernelReadBufferDetailed(0x1ffe,buffer,4098,&result),"cross-page-success");
    T(calls==2&&sizes[0]==2&&sizes[1]==4096&&addresses[1]==0x2000&&result==0,"page-boundary");
    reset();failAt=1;rawCode=-31;T(!STKernelReadBufferDetailed(0x1ffe,buffer,4098,&result),"first-failure");
    T(calls==1&&result==-31,"raw-error-preserved");
    reset();failAt=2;rawCode=17;T(!STKernelReadBufferDetailed(0x1ffe,buffer,4098,&result),"second-failure");
    T(calls==2&&result==17,"positive-code-preserved");
    reset();T(!STKernelReadBufferDetailed(UINT64_MAX-1,buffer,4,&result)&&calls==0&&result==EINVAL,"overflow-refused");
    T(!STKernelReadBufferDetailed(0x1000,buffer,0,&result)&&calls==0,"zero-refused");
    T(!STKernelReadBufferDetailed(0x1000,NULL,8,&result)&&calls==0,"null-refused");
    T(!STKernelReadBufferDetailed(0x1000,buffer,0x1000001,&result)&&calls==0,"oversize-refused");
    reset();gReadBuffer=NULL;T(!STKernelReadBufferDetailed(0x1000,buffer,8,&result)&&calls==0,"unloaded-refused");
    reset();T(STKernelReadBufferDetailed(0x1000,buffer,8,&result)&&result==0,"stale-code-cleared");
    reset();T(STKernelReadBufferDetailed(0x1000,buffer,8,NULL)&&calls==1,"optional-code-compatible");
    printf("READ_DIAG_PASS %u checks VERBATIM_ADAPTER_FAKE_PRIMITIVE\n",checks);return 0;
}
