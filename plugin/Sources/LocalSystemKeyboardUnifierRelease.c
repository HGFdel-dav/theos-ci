#include "LocalSystemKeyboardUnifierRelease.h"
#include <math.h>
LKUMoveRoute local_systemkeyboardunifier_releaseMove(LKUTracker *t,LKUContext now,LKUResult r,double x,double y,double ms){
 /* step() already recorded distance/time; only its validated native move can
    remain observable without interfering with the original drag dispatch. */
 if(t&&t->owner==0&&t->phase==1&&r.decision==LKU_TRACK&&r.action==LKU_NATIVE&&
    t->gesture_id==r.gesture_id&&t->key==r.key&&t->pending==LKU_NATIVE&&
    t->snapshot.enabled&&!t->snapshot.symbols_enabled&&!t->snapshot.optional_enabled&&!t->snapshot.dismiss_down&&
    local_systemkeyboardunifier_validateSettings(&t->snapshot)&&isfinite(x)&&isfinite(y)&&isfinite(ms)&&ms==t->last_ms&&
    now.focus&&!now.secure&&now.system_keyboard&&now.qwerty&&now.field==t->context.field&&now.layout==t->context.layout&&
    now.settings_epoch==t->context.settings_epoch&&now.session_epoch==t->context.session_epoch)return LKU_FORWARD;
 return local_systemkeyboardunifier_routeMove(t,now,r,x,y,ms);
}
void local_systemkeyboardunifier_releaseClose(LKURelease *r){
 if(r)*r=(LKURelease){.closed=true};
}
LKUReleaseRoute local_systemkeyboardunifier_releaseBegin(LKURelease *r,const LKUTracker *t,LKUAction action,uintptr_t key,bool live,bool feedback,double now){
 if(!r||r->closed||r->gesture)return LKU_RELEASE_PASS;
 local_systemkeyboardunifier_releaseClose(r);
 if(!t||!key||!live||!t->gesture_id||t->key<0||t->key>=26||t->phase!=3||!t->snapshot.enabled||
    !isfinite(now)||now!=t->last_ms||now<t->start_ms||now-t->start_ms>t->snapshot.max_ms)return LKU_RELEASE_PASS;
 LKUReleaseRoute route=LKU_RELEASE_PASS;
 if(action==LKU_SYMBOL&&t->owner==2&&t->direction==LKU_UP&&
    local_systemkeyboardunifier_actionForKey(&t->snapshot,t->key,LKU_UP)==LKU_SYMBOL)route=LKU_RELEASE_SYMBOL;
 else if(action==LKU_NATIVE&&feedback&&t->owner==0&&t->direction<0&&
         now-t->start_ms<t->snapshot.hold_ms&&t->max_distance2<=t->snapshot.tap_slop*t->snapshot.tap_slop)route=LKU_RELEASE_TAP;
 if(route!=LKU_RELEASE_PASS)*r=(LKURelease){t->gesture_id,key,t->key,route,false};
 return route;
}
LKUReleaseRoute local_systemkeyboardunifier_releaseTake(LKURelease *r,uint64_t gesture,uintptr_t key,unsigned letter,uint64_t flags,bool live){
 if(!r||r->closed||!r->gesture)return LKU_RELEASE_PASS;
 LKURelease saved=*r;
 /* First attempt is final even for an unexpected event. No delayed fallback. */
 local_systemkeyboardunifier_releaseClose(r);
 if(!live||flags||gesture!=saved.gesture||key!=saved.keyIdentity)return LKU_RELEASE_PASS;
 if(letter>='a'&&letter<='z')letter-='a'-'A';
 if(letter!='A'+(unsigned)saved.index)return LKU_RELEASE_PASS;
 return saved.route;
}
LKUReleaseRoute local_systemkeyboardunifier_releaseEnd(const LKUTracker *t,LKUReleaseRoute pending,LKUAction action,uintptr_t key,bool live,bool feedback,double ms,LKURelease *r){
 if(pending!=LKU_RELEASE_PASS||!t||!r)return pending;
 LKUReleaseRoute route=local_systemkeyboardunifier_releaseBegin(r,t,action,key,live,feedback,ms);
 return route==LKU_RELEASE_PASS?pending:route;
}
