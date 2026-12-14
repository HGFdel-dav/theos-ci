#include <assert.h>
#include "LocalSystemKeyboardUnifierAppearanceCore.h"
#include <stdio.h>
#include "LocalSystemKeyboardUnifierActivation.h"
#include "LocalSystemKeyboardUnifierRecovery.h"
static void recovery(void){
 for(unsigned mask=0;mask<16;mask++){
  LKUReadState a=LKUClassify(mask&1,mask&2,mask&4,mask&8);
  assert(a==(!(mask&1)?LKUNoPath:!(mask&2)?LKUNoRead:!(mask&4)?LKUBadData:mask&8?LKUOn:LKUOff));
  for(unsigned i=0;i<12;i++){
   unsigned delay=LKUDelayMS(a,i);
   assert(delay==((mask&3)!=3?(i==0?300:i==1?1000:i==2?2500:0):0));
  }
 }
 assert(LKUCanResolve(0,0)&&!LKUCanResolve(.05,.15)&&LKUCanResolve(.30,.15));
 assert(LKUCurrentReload(1,1)&&!LKUCurrentReload(2,1)&&!LKUCurrentReload(0,0));
 for(unsigned ready=0;ready<=4;ready++){
  LKUProbeBudget b={0};unsigned step=0;
  for(;;){
   bool ok=step>=ready;
   LKUReadState result=LKUClassify(ok,ok,ok,true);
   bool start=LKUProbeBegin(&b,result==LKUOn);
   assert(start==ok);
   if(!LKUDelayMS(result,step))break;
   step++;
  }
  assert(b.probes==(ready<4?1U:0U));
 }
 puts("PASS recovery: 16 input combinations, first/late/persistent failure, old timer rejected, activation budget");
}
int main(void){
 recovery();
 for(unsigned m=0;m<64;m++){
  LKURoutes p=LKURoutePlan(m);
  assert(p.draw==((m&7)==7));assert(p.gestures==((m&8)!=0));
  assert(p.swipe==((m&24)==24));assert(p.feedback==((m&24)==24));assert(p.hold==((m&40)==40));
  assert(local_systemkeyboardunifier_styleTarget(true,true,false,false,false,true,true)==LKU_STYLE_DARK);
  assert(local_systemkeyboardunifier_styleTarget(true,true,true,true,true,false,false)==LKU_STYLE_TEXT);
  assert(local_systemkeyboardunifier_styleTarget(false,true,true,true,true,true,false)==LKU_STYLE_OFF);
  assert(local_systemkeyboardunifier_styleTarget(true,false,false,false,false,true,true)==LKU_STYLE_OFF);
 }
 LKURoutes noRender=LKURoutePlan(LKUTouches|LKUEvents);
 assert(noRender.feedback&&noRender.swipe&&!noRender.draw);
 for(unsigned bits=0;bits<32;bits++){
  LKUSessionKind kind=LKUPickSession(bits&1,bits&2,bits&4,bits&8,bits&16);
  if((bits&3)!=3)assert(kind==LKUSkip);
  else if((bits&24)==24)assert(kind==LKUInteractive);
  else assert(kind==((bits&4)?LKUPassive:LKUSkip));
 }
 LKUProbeBudget independent={0};
 assert(LKUProbeBegin(&independent,true));
 assert(!LKUProbeFinish(&independent,false));
 assert(independent.complete&&!LKUProbeBegin(&independent,true));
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
