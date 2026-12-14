#include <assert.h>
#include <stdio.h>
#include "LocalSystemKeyboardUnifierActivation.h"
int main(void){
 for(unsigned m=0;m<64;m++){
  LKURoutes p=LKURoutePlan(m);
  assert(p.draw==((m&7)==7));assert(p.gestures==((m&15)==15));
  assert(p.swipe==((m&31)==31));assert(p.feedback==((m&31)==31));assert(p.hold==((m&47)==47));
 }
 LKUProbeBudget b={0};LKURegistration r={0};
 assert(!LKUProbeBegin(&b,false)&&!b.probes);
 for(int i=0;i<8;i++){
  assert(LKUProbeBegin(&b,true));assert(!LKUProbeBegin(&b,true));
  assert(LKUReserve(&r,1,i>=3)==(i==3));
  if(i==3)LKUConfirm(&r,1,true);
  assert(LKUReserve(&r,2,true)==(i==0));LKUConfirm(&r,2,false);
  assert(r.ready==(unsigned)(i>=3));
  assert(LKUProbeFinish(&b,true)==(i==7));
 }
 assert(!LKUProbeBegin(&b,true));assert(r.sent==3&&r.ready==1);
 puts("PASS 64 capability combinations; late, duplicate, partial, disabled, nested and bounded registration");
}
