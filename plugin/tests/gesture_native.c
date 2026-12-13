#include "LocalSystemKeyboardUnifierGesture.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <string.h>
static unsigned groups=0;
static LKUContext ctx(void){return (LKUContext){11,22,33,44,true,true,false,true};}
static LKUSettings settings(void){LKUSettings s;local_systemkeyboardunifier_defaults(&s);s.enabled=true;s.symbols_enabled=true;return s;}
static LKUResult start(LKUTracker *t,LKUSettings *s,LKUContext c,uint64_t id){local_systemkeyboardunifier_initTracker(t);return local_systemkeyboardunifier_step(t,s,c,LKU_DOWN_EVENT,id,16,100,100,10);}
static LKUResult end(LKUTracker *t,LKUSettings *s,LKUContext c,double x,double y,double ms){return local_systemkeyboardunifier_step(t,s,c,LKU_UP_EVENT,t->gesture_id,16,x,y,ms);}
int main(void){
 LKUTracker t;LKUSettings s=settings();LKUContext c=ctx();LKUResult r;
 assert(local_systemkeyboardunifier_validateSettings(&s));groups++;
 start(&t,&s,c,1);r=end(&t,&s,c,101,99,80);assert(r.decision==LKU_PASS&&!r.consume_native);groups++;
 start(&t,&s,c,2);r=end(&t,&s,c,100,70,80);assert(r.decision==LKU_PROPOSE&&r.action==LKU_SYMBOL&&r.direction==LKU_UP);assert(local_systemkeyboardunifier_commit(&t,c,2)==LKU_SYMBOL);assert(local_systemkeyboardunifier_commit(&t,c,2)==LKU_NATIVE);groups++;
 r=end(&t,&s,c,100,70,81);assert(r.decision==LKU_PASS);groups++;
 for(int d=0;d<4;d++){s=settings();s.optional_enabled=true;s.actions[16][d]=LKU_COPY;start(&t,&s,c,3);r=end(&t,&s,c,100+(d==LKU_RIGHT?35:d==LKU_LEFT?-35:0),100+(d==LKU_UP?-35:d==LKU_DOWN?35:0),90);assert(r.action==LKU_COPY&&r.direction==d);assert(local_systemkeyboardunifier_commit(&t,c,3)==LKU_COPY);}groups++;
 s=settings();s.optional_enabled=true;s.actions[16][LKU_HOLD]=LKU_MENU;start(&t,&s,c,4);r=end(&t,&s,c,102,101,600);assert(r.action==LKU_MENU);assert(local_systemkeyboardunifier_commit(&t,c,4)==LKU_MENU);groups++;
 start(&t,&s,c,5);local_systemkeyboardunifier_step(&t,&s,c,LKU_MOVE_EVENT,5,16,120,100,50);r=end(&t,&s,c,100,100,600);assert(r.action==LKU_NATIVE);groups++;
 start(&t,&s,c,6);r=local_systemkeyboardunifier_step(&t,&s,c,LKU_CANCEL_EVENT,6,16,0,0,60);assert(r.decision==LKU_ABORT);r=end(&t,&s,c,100,60,100);assert(r.action==LKU_NATIVE);groups++;
 start(&t,&s,c,7);r=end(&t,&s,c,70,70,90);assert(r.action==LKU_NATIVE);groups++;
 start(&t,&s,c,8);r=local_systemkeyboardunifier_step(&t,&s,c,LKU_MOVE_EVENT,8,16,100,70,50);assert(r.decision==LKU_PREVIEW&&!r.consume_native);r=end(&t,&s,c,100,100,100);assert(r.action==LKU_NATIVE);groups++;
 for(int field=0;field<8;field++){LKUContext bad=c;switch(field){case 0:bad.field++;break;case 1:bad.layout++;break;case 2:bad.settings_epoch++;break;case 3:bad.focus=false;break;case 4:bad.secure=true;break;case 5:bad.system_keyboard=false;break;case 6:bad.qwerty=false;break;default:bad.field=0;}
 start(&t,&s,c,9);r=end(&t,&s,bad,100,60,90);assert(r.decision==LKU_ABORT);assert(local_systemkeyboardunifier_commit(&t,c,9)==LKU_NATIVE);
 start(&t,&s,c,10);r=end(&t,&s,c,100,60,90);assert(r.decision==LKU_PROPOSE);assert(local_systemkeyboardunifier_commit(&t,bad,10)==LKU_NATIVE);assert(local_systemkeyboardunifier_commit(&t,c,10)==LKU_NATIVE);}groups++;
 for(int n=0;n<4;n++){LKUContext bad=c;switch(n){case 0:bad.secure=true;break;case 1:bad.focus=false;break;case 2:bad.qwerty=false;break;default:bad.system_keyboard=false;}
 r=start(&t,&s,bad,11);assert(r.decision==LKU_ABORT);}groups++;
 s=settings();s.enabled=false;r=start(&t,&s,c,12);assert(r.decision==LKU_PASS);groups++;
 s=settings();start(&t,&s,c,13);s.enabled=false;r=end(&t,&s,c,100,60,90);assert(r.decision==LKU_ABORT);groups++;
 s=settings();s.symbols_enabled=false;start(&t,&s,c,14);r=end(&t,&s,c,100,60,90);assert(r.action==LKU_NATIVE);groups++;
 s=settings();s.optional_enabled=false;s.actions[16][LKU_UP]=LKU_COPY;start(&t,&s,c,15);r=end(&t,&s,c,100,60,90);assert(r.action==LKU_SYMBOL);groups++;
 s=settings();s.dismiss_down=true;start(&t,&s,c,16);r=end(&t,&s,c,100,140,90);assert(r.action==LKU_DISMISS_KEYBOARD);groups++;
 s.optional_enabled=true;s.actions[16][LKU_DOWN]=LKU_MENU;start(&t,&s,c,17);r=end(&t,&s,c,100,140,90);assert(r.action==LKU_MENU);groups++;
 s=settings();start(&t,&s,c,18);r=end(&t,&s,c,100,79,90);assert(r.action==LKU_NATIVE);groups++;
 start(&t,&s,c,19);r=end(&t,&s,c,100,78,90);assert(r.action==LKU_SYMBOL);groups++;
 start(&t,&s,c,20);r=end(&t,&s,c,100,60,5);assert(r.decision==LKU_ABORT);groups++;
 start(&t,&s,c,21);r=end(&t,&s,c,100,60,11000);assert(r.decision==LKU_ABORT);groups++;
 start(&t,&s,c,22);r=end(&t,&s,c,NAN,60,90);assert(r.decision==LKU_ABORT);groups++;
 start(&t,&s,c,23);r=local_systemkeyboardunifier_step(&t,&s,c,LKU_UP_EVENT,24,16,100,60,90);assert(r.decision==LKU_ABORT);groups++;
 start(&t,&s,c,24);r=local_systemkeyboardunifier_step(&t,&s,c,LKU_UP_EVENT,24,15,100,60,90);assert(r.decision==LKU_ABORT);groups++;
 start(&t,&s,c,25);r=local_systemkeyboardunifier_step(&t,&s,c,LKU_DOWN_EVENT,26,16,100,100,30);assert(r.decision==LKU_ABORT);r=end(&t,&s,c,100,60,90);assert(r.action==LKU_NATIVE);groups++;
 start(&t,&s,c,26);r=end(&t,&s,c,100,60,90);assert(local_systemkeyboardunifier_commit(&t,c,26)==LKU_SYMBOL);r=local_systemkeyboardunifier_step(&t,&s,c,LKU_DOWN_EVENT,26,16,100,100,100);assert(r.decision==LKU_PASS);groups++;
 start(&t,&s,c,27);r=end(&t,&s,c,100,60,90);assert(local_systemkeyboardunifier_commit(&t,c,28)==LKU_NATIVE);groups++;
 s=settings();start(&t,&s,c,28);s.optional_enabled=true;s.actions[16][LKU_UP]=LKU_COPY;r=end(&t,&s,c,100,60,90);assert(r.action==LKU_SYMBOL);groups++;
 for(int a=0;a<LKU_ACTION_COUNT;a++){s=settings();s.optional_enabled=true;s.actions[16][LKU_LEFT]=(uint8_t)a;if(a==LKU_SYMBOL){assert(!local_systemkeyboardunifier_validateSettings(&s));continue;}assert(local_systemkeyboardunifier_validateSettings(&s));start(&t,&s,c,29);r=end(&t,&s,c,60,100,90);assert(r.action==(LKUAction)a);}groups++;
 s=settings();s.threshold=NAN;assert(!local_systemkeyboardunifier_validateSettings(&s));s=settings();s.axis_ratio=1;assert(!local_systemkeyboardunifier_validateSettings(&s));s=settings();s.tap_slop=30;assert(!local_systemkeyboardunifier_validateSettings(&s));s=settings();s.actions[0][0]=255;assert(!local_systemkeyboardunifier_validateSettings(&s));groups++;
 const char *expected[26]={"-","?","#",":","3",";","(",")","8","~","“","”","…","!","9","0","1","4","/","5","7","`","2",".","6","@"};for(int k=0;k<26;k++)assert(!strcmp(local_systemkeyboardunifier_symbol(k),expected[k]));assert(!local_systemkeyboardunifier_symbol(-1));assert(!local_systemkeyboardunifier_symbol(26));groups++;
 assert(!local_systemkeyboardunifier_builtinAction(LKU_ACTIVATOR));assert(!local_systemkeyboardunifier_builtinAction(LKU_COPYLOG));assert(!local_systemkeyboardunifier_builtinAction(LKU_TRANSLATE));assert(local_systemkeyboardunifier_builtinAction(LKU_COPY));groups++;
 s=settings();start(&t,&s,c,30);r=local_systemkeyboardunifier_step(&t,&s,c,LKU_MOVE_EVENT,30,16,140,100,100);assert(r.action==LKU_NATIVE);local_systemkeyboardunifier_giveToNative(&t);r=end(&t,&s,c,110,50,200);assert(r.decision==LKU_PASS&&r.action==LKU_NATIVE);groups++;
 s=settings();s.optional_enabled=true;s.actions[16][LKU_HOLD]=LKU_COPY;start(&t,&s,c,31);local_systemkeyboardunifier_giveToNative(&t);r=end(&t,&s,c,100,100,700);assert(r.action==LKU_NATIVE);groups++;
 s=settings();start(&t,&s,c,32);r=local_systemkeyboardunifier_step(&t,&s,c,LKU_MOVE_EVENT,32,16,100,50,100);assert(r.decision==LKU_PREVIEW&&!r.consume_native);assert(local_systemkeyboardunifier_claim(&t,c,32));r=end(&t,&s,c,100,100,200);assert(r.decision==LKU_ABORT&&r.consume_native&&r.action==LKU_NATIVE);groups++;
 start(&t,&s,c,33);r=local_systemkeyboardunifier_step(&t,&s,c,LKU_MOVE_EVENT,33,16,100,50,100);local_systemkeyboardunifier_giveToNative(&t);assert(!local_systemkeyboardunifier_claim(&t,c,33));r=end(&t,&s,c,100,50,200);assert(r.decision==LKU_PASS);groups++;
 start(&t,&s,c,34);r=end(&t,&s,c,100,50,200);LKUContext returned=c;returned.session_epoch+=2;assert(!local_systemkeyboardunifier_commit(&t,returned,34));groups++;
 start(&t,&s,c,35);r=local_systemkeyboardunifier_step(&t,&s,c,LKU_MOVE_EVENT,35,16,100,50,100);assert(local_systemkeyboardunifier_claim(&t,c,35));r=local_systemkeyboardunifier_step(&t,&s,c,LKU_CANCEL_EVENT,35,16,100,50,120);assert(r.consume_native&&r.decision==LKU_ABORT);assert(!local_systemkeyboardunifier_commit(&t,c,35));groups++;
 start(&t,&s,c,36);r=local_systemkeyboardunifier_step(&t,&s,c,LKU_MOVE_EVENT,36,16,100,50,100);assert(!local_systemkeyboardunifier_claim(&t,c,37));groups++;
 printf("PASS gesture-production-core %u scenario groups\n",groups);return 0;
}
