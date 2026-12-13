#include "LocalSystemKeyboardUnifierRelease.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <string.h>
#define begin(r,t,a,k,live,feedback,now) local_systemkeyboardunifier_releaseEnd(t,PASS,a,k,live,feedback,now,r)
#define take local_systemkeyboardunifier_releaseTake
#define closeRelease local_systemkeyboardunifier_releaseClose
#define step local_systemkeyboardunifier_step
#define PASS LKU_RELEASE_PASS
#define SYM LKU_RELEASE_SYMBOL
#define TAP LKU_RELEASE_TAP
static const LKUContext c={1,2,3,4,true,true,false,true};
static LKUTracker swipe(int k){
 LKUSettings s;local_systemkeyboardunifier_defaults(&s);s.enabled=true;s.symbols_enabled=true;
 LKUTracker t={0};
 assert(step(&t,&s,c,LKU_DOWN_EVENT,7,k,100,100,0).decision==LKU_TRACK);
 assert(step(&t,&s,c,LKU_MOVE_EVENT,7,k,100,76,50).decision==LKU_PREVIEW);
 assert(local_systemkeyboardunifier_claim(&t,c,7));
 assert(step(&t,&s,c,LKU_UP_EVENT,7,k,100,72,90).decision==LKU_PROPOSE);
 assert(local_systemkeyboardunifier_commit(&t,c,7)==LKU_SYMBOL);
 assert(local_systemkeyboardunifier_commit(&t,c,7)==LKU_NATIVE);
 return t;
}
static LKUTracker tap(double x,double time){
 LKUSettings s;local_systemkeyboardunifier_defaults(&s);s.enabled=true;
 LKUTracker t={0};assert(step(&t,&s,c,LKU_DOWN_EVENT,7,16,0,0,0).decision==LKU_TRACK);
 assert(step(&t,&s,c,LKU_UP_EVENT,7,16,x,0,time).decision==LKU_PASS);return t;
}
int main(void){
 unsigned groups=0;
 for(int k=0;k<26;k++){
  LKUTracker t=swipe(k);
  for(unsigned i=0;i<2;i++){
   LKURelease r={0};assert(begin(&r,&t,LKU_SYMBOL,11,true,i,90)==SYM);
   assert(take(&r,7,11,(i?'A':'a')+k,0,true)==SYM);
   assert(take(&r,7,11,'A'+k,0,true)==PASS);
   assert(begin(&r,&t,LKU_SYMBOL,11,true,true,90)==PASS);
  }
  printf("%c:%s\n",'A'+k,local_systemkeyboardunifier_symbol(k));groups++;
 }
 LKUTracker t=swipe(16);
 for(int i=0;i<7;i++){
  LKURelease r={0};assert(begin(&r,&t,LKU_SYMBOL,11,true,false,90)==SYM);
  if(i==6)closeRelease(&r);
  assert(take(&r,i==0?8:7,i==1?22:11,i==2?'w':i==5?0:'q',i==3?UINT64_C(1)<<40:0,i!=4)==PASS);
  assert(take(&r,7,11,'q',0,true)==PASS);groups++;
 }
 for(int i=0;i<9;i++){
  LKUTracker v=t;LKURelease r={0};
  if(i==0)v.owner=1;
  if(i==1)v.direction=LKU_DOWN;
  if(i==2)v.snapshot.symbols_enabled=false;
  if(i==3){v.snapshot.optional_enabled=true;v.snapshot.actions[16][LKU_UP]=LKU_TEXT;}
  if(i==4)v.phase=1;
  assert(begin(&r,&v,i==5?LKU_TEXT:LKU_SYMBOL,i==6?0:11,i!=7,true,i==8?NAN:90)==PASS);groups++;
 }
 for(int i=0;i<6;i++){
  LKUTracker v=tap(i==1?8:7,i==2?550:65);LKURelease r={0};
  if(i==3)local_systemkeyboardunifier_giveToNative(&v);
  if(i==4)closeRelease(&r);
  assert(begin(&r,&v,LKU_NATIVE,11,true,i!=5,v.last_ms)==(i?PASS:TAP));
  assert(take(&r,7,11,'q',0,true)==(i?PASS:TAP));
  assert(take(&r,7,11,'q',0,true)==PASS);groups++;
 }
 /* Real production step/move/up chain with haptics-only settings. */
 LKUSettings passive;local_systemkeyboardunifier_defaults(&passive);passive.enabled=true;
 LKUTracker pt={0};
 assert(step(&pt,&passive,c,LKU_DOWN_EVENT,9,16,0,0,0).decision==LKU_TRACK);
 LKUResult motion=step(&pt,&passive,c,LKU_MOVE_EVENT,9,16,1,1,30);
 assert(local_systemkeyboardunifier_releaseMove(&pt,c,motion,1,1,30)==LKU_FORWARD);
 assert(step(&pt,&passive,c,LKU_UP_EVENT,9,16,1,1,65).decision==LKU_PASS);
 LKURelease passiveRelease={0};
 assert(begin(&passiveRelease,&pt,LKU_NATIVE,11,true,true,65)==TAP);
 assert(take(&passiveRelease,9,11,'q',0,true)==TAP);groups++;
 /* All gesture configurations keep the existing native/custom move policy. */
 for(unsigned settings=1;settings<8;settings++){
  LKUSettings opts=passive;opts.symbols_enabled=settings&1;opts.optional_enabled=settings&2;opts.dismiss_down=settings&4;
  opts.actions[16][LKU_UP]=LKU_TEXT;
  LKUTracker v={0};assert(step(&v,&opts,c,LKU_DOWN_EVENT,15,16,0,0,0).decision==LKU_TRACK);
  LKUResult mr=step(&v,&opts,c,LKU_MOVE_EVENT,15,16,1,-1,30);LKUTracker original=v;
  LKUMoveRoute baseline=local_systemkeyboardunifier_routeMove(&original,c,mr,1,-1,30);
  assert(local_systemkeyboardunifier_releaseMove(&v,c,mr,1,-1,30)==baseline);
  assert(!memcmp(&v,&original,sizeof(v)));groups++;
 }
 /* Cancel/handoff/long hold/overslop never request a tap haptic. */
 for(unsigned scenario=0;scenario<4;scenario++){
  LKUTracker v={0};assert(step(&v,&passive,c,LKU_DOWN_EVENT,16,16,0,0,0).decision==LKU_TRACK);
  double dx=scenario==3?8:1,time=scenario==2?550:65;
  LKUResult mr=step(&v,&passive,c,LKU_MOVE_EVENT,16,16,dx,0,30);
  LKUTracker saved=v;
  assert(local_systemkeyboardunifier_releaseMove(&v,c,mr,dx,0,30)==LKU_FORWARD);
  assert(!memcmp(&v,&saved,sizeof(v)));
  if(scenario==0)assert(step(&v,&passive,c,LKU_CANCEL_EVENT,16,16,dx,0,time).decision==LKU_ABORT);
  if(scenario==1)local_systemkeyboardunifier_giveToNative(&v);
  step(&v,&passive,c,LKU_UP_EVENT,16,16,dx,0,time);
  LKURelease r={0};assert(begin(&r,&v,LKU_NATIVE,11,true,true,time)==PASS);groups++;
 }
 /* Repeated same-key touches are separate, and a closed old one never revives. */
 LKURelease old={0};LKUTracker first=swipe(16);
 assert(begin(&old,&first,LKU_SYMBOL,11,true,false,90)==SYM);closeRelease(&old);
 LKURelease next={0};LKUTracker second=swipe(16);second.gesture_id=8;
 assert(begin(&next,&second,LKU_SYMBOL,11,true,false,90)==SYM);
 assert(take(&old,7,11,'q',0,true)==PASS&&take(&next,8,11,'q',0,true)==SYM);groups++;
 LKURelease noEvent={0};assert(begin(&noEvent,&first,LKU_SYMBOL,11,true,false,90)==SYM);closeRelease(&noEvent);
 assert(take(&noEvent,7,11,'q',0,true)==PASS);
 LKURelease pending={0};assert(local_systemkeyboardunifier_releaseEnd(&first,LKU_RELEASE_TAP,LKU_NATIVE,11,true,true,90,&pending)==LKU_RELEASE_TAP&&pending.gesture==0);groups++;
 assert(begin(NULL,&first,LKU_SYMBOL,11,true,false,90)==PASS&&take(NULL,7,11,'q',0,true)==PASS);groups++;
 assert(groups==63);printf("PASS release %u groups, host policy only\n",groups);return 0;
}
