#include "LocalSystemKeyboardUnifierGesture.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
static LKUContext ctx(void){return (LKUContext){1,2,3,4,true,true,false,true};}
static LKUSettings config(void){LKUSettings s;local_systemkeyboardunifier_defaults(&s);s.enabled=true;s.symbols_enabled=true;return s;}
static void down(LKUTracker *t,LKUSettings *s){local_systemkeyboardunifier_initTracker(t);assert(local_systemkeyboardunifier_step(t,s,ctx(),LKU_DOWN_EVENT,1,16,100,100,0).decision==LKU_TRACK);}
static LKUMoveRoute move(LKUTracker *t,LKUSettings *s,double x,double y,double ms,bool available){
 LKUResult r=local_systemkeyboardunifier_step(t,s,ctx(),LKU_MOVE_EVENT,1,16,x,y,ms);
 if(r.decision==LKU_PREVIEW&&available&&local_systemkeyboardunifier_claim(t,ctx(),1))return LKU_CONSUME;
 return local_systemkeyboardunifier_routeMove(t,ctx(),r,x,y,ms);
}
int main(void){unsigned g=0;LKUTracker t;LKUSettings s=config();LKUResult r;
 down(&t,&s);assert(move(&t,&s,100,99,10,true)==LKU_DEFER);assert(move(&t,&s,100,90,25,true)==LKU_DEFER);assert(move(&t,&s,100,77,45,true)==LKU_CONSUME);r=local_systemkeyboardunifier_step(&t,&s,ctx(),LKU_UP_EVENT,1,16,100,70,60);assert(r.decision==LKU_PROPOSE&&local_systemkeyboardunifier_commit(&t,ctx(),1)==LKU_SYMBOL);assert(local_systemkeyboardunifier_commit(&t,ctx(),1)==LKU_NATIVE);g++;
 down(&t,&s);assert(move(&t,&s,101,99,10,true)==LKU_DEFER);r=local_systemkeyboardunifier_step(&t,&s,ctx(),LKU_UP_EVENT,1,16,100,100,60);assert(r.decision==LKU_PASS&&!r.consume_native);g++;
 down(&t,&s);assert(move(&t,&s,100,90,121,true)==LKU_FORWARD);assert(move(&t,&s,100,65,160,true)==LKU_FORWARD);assert(t.owner==1);g++;
 down(&t,&s);assert(move(&t,&s,110,100,10,true)==LKU_FORWARD);assert(move(&t,&s,100,65,20,true)==LKU_FORWARD);g++;
 down(&t,&s);assert(move(&t,&s,100,110,10,true)==LKU_FORWARD);g++;
 down(&t,&s);assert(move(&t,&s,115,85,10,true)==LKU_FORWARD);g++;
 down(&t,&s);assert(move(&t,&s,100,77,45,false)==LKU_FORWARD);assert(t.owner==1);assert(move(&t,&s,100,70,50,true)==LKU_FORWARD);g++;
 down(&t,&s);assert(move(&t,&s,100,70,10,true)==LKU_CONSUME);assert(move(&t,&s,100,100,20,true)==LKU_CONSUME);r=local_systemkeyboardunifier_step(&t,&s,ctx(),LKU_UP_EVENT,1,16,100,100,30);assert(r.decision==LKU_ABORT&&r.consume_native);g++;
 down(&t,&s);assert(move(&t,&s,100,70,10,true)==LKU_CONSUME);r=local_systemkeyboardunifier_step(&t,&s,ctx(),LKU_CANCEL_EVENT,1,16,100,70,20);assert(local_systemkeyboardunifier_routeMove(&t,ctx(),r,100,70,20)==LKU_CONSUME);assert(local_systemkeyboardunifier_commit(&t,ctx(),1)==LKU_NATIVE);g++;
 down(&t,&s);assert(move(&t,&s,101,99,10,true)==LKU_DEFER);LKUContext bad=ctx();bad.session_epoch++;r=local_systemkeyboardunifier_step(&t,&s,bad,LKU_MOVE_EVENT,1,16,100,90,20);assert(local_systemkeyboardunifier_routeMove(&t,bad,r,100,90,20)==LKU_FORWARD);assert(local_systemkeyboardunifier_commit(&t,ctx(),1)==LKU_NATIVE);g++;
 s=config();s.symbols_enabled=false;down(&t,&s);assert(move(&t,&s,101,99,10,true)==LKU_FORWARD);g++;
 s=config();s.symbols_enabled=false;s.optional_enabled=true;s.actions[16][LKU_LEFT]=LKU_COPY;down(&t,&s);assert(move(&t,&s,91,100,10,true)==LKU_DEFER);assert(move(&t,&s,70,100,20,true)==LKU_CONSUME);g++;
 s=config();s.threshold=8;down(&t,&s);assert(move(&t,&s,100,95,10,true)==LKU_DEFER);assert(move(&t,&s,100,92,20,true)==LKU_CONSUME);g++;
 s=config();s.threshold=80;down(&t,&s);assert(move(&t,&s,100,21,120,true)==LKU_DEFER);assert(move(&t,&s,100,20,121,true)==LKU_CONSUME);g++;
 s=config();down(&t,&s);assert(move(&t,&s,100,90,120,true)==LKU_DEFER);assert(move(&t,&s,100,90,120.001,true)==LKU_FORWARD);g++;
 s=config();down(&t,&s);r=local_systemkeyboardunifier_step(&t,&s,ctx(),LKU_MOVE_EVENT,1,16,100,99,10);assert(local_systemkeyboardunifier_routeMove(&t,ctx(),r,NAN,99,10)==LKU_FORWARD);assert(local_systemkeyboardunifier_routeMove(NULL,ctx(),r,100,99,10)==LKU_FORWARD);g++;
 s=config();s.optional_enabled=true;s.actions[16][LKU_HOLD]=LKU_MENU;down(&t,&s);
 assert(move(&t,&s,101,100,150,true)==LKU_DEFER);assert(move(&t,&s,101,101,540,true)==LKU_DEFER);
 assert(move(&t,&s,101,101,550,true)==LKU_CONSUME);r=local_systemkeyboardunifier_step(&t,&s,ctx(),LKU_UP_EVENT,1,16,101,101,600);
 assert(r.action==LKU_MENU&&local_systemkeyboardunifier_commit(&t,ctx(),1)==LKU_MENU);g++;
 s=config();s.optional_enabled=true;s.actions[16][LKU_HOLD]=LKU_MENU;down(&t,&s);
 assert(move(&t,&s,100,108,150,true)==LKU_FORWARD);assert(move(&t,&s,100,100,600,true)==LKU_FORWARD);g++;
 s=config();s.optional_enabled=true;s.actions[16][LKU_HOLD]=LKU_DICTATION;down(&t,&s);
 assert(move(&t,&s,101,100,150,true)==LKU_FORWARD);g++;
 s=config();s.optional_enabled=true;s.actions[16][LKU_HOLD]=LKU_MENU;s.hold_ms=1500;down(&t,&s);
 assert(move(&t,&s,101,100,1499,true)==LKU_DEFER);assert(move(&t,&s,101,100,1500,true)==LKU_CONSUME);g++;
 s=config();s.optional_enabled=true;s.actions[16][LKU_HOLD]=LKU_MENU;down(&t,&s);
 assert(local_systemkeyboardunifier_waitForHold(&t,ctx(),0));assert(local_systemkeyboardunifier_waitForHold(&t,ctx(),549));assert(!local_systemkeyboardunifier_waitForHold(&t,ctx(),550));
 bad=ctx();bad.session_epoch++;assert(!local_systemkeyboardunifier_waitForHold(&t,bad,100));
 local_systemkeyboardunifier_step(&t,&s,ctx(),LKU_CANCEL_EVENT,1,16,100,100,100);assert(!local_systemkeyboardunifier_waitForHold(&t,ctx(),200));g++;
 s=config();s.optional_enabled=true;s.actions[16][LKU_HOLD]=LKU_MENU;down(&t,&s);
 assert(move(&t,&s,100,70,10,true)==LKU_CONSUME);assert(!local_systemkeyboardunifier_waitForHold(&t,ctx(),500));g++;
 s=config();down(&t,&s);unsigned calls=0;
 if(local_systemkeyboardunifier_holdFallback(&t,false))calls++;
 assert(t.owner==1&&calls==0);if(local_systemkeyboardunifier_holdFallback(&t,true))calls++;
 assert(calls==1);assert(!local_systemkeyboardunifier_holdFallback(NULL,true));g++;
 s=config();down(&t,&s);assert(move(&t,&s,100,70,10,true)==LKU_CONSUME);
 assert(!local_systemkeyboardunifier_holdFallback(&t,false));assert(!local_systemkeyboardunifier_holdFallback(&t,true));assert(t.owner==2);g++;
 printf("PASS move routing %u scenario groups; actual step/claim/route combined, host only\n",g);return 0;
}
