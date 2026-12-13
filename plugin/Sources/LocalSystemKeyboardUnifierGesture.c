#include "LocalSystemKeyboardUnifierGesture.h"
#include <math.h>
#include <string.h>

static bool local_systemkeyboardunifier_contextOK(LKUContext c) {
 return c.session_epoch && c.field && c.layout && c.settings_epoch && c.system_keyboard && c.qwerty && c.focus && !c.secure;
}
static bool local_systemkeyboardunifier_sameContext(LKUContext a,LKUContext b) {
 return local_systemkeyboardunifier_contextOK(b) && a.field==b.field && a.layout==b.layout && a.settings_epoch==b.settings_epoch && a.session_epoch==b.session_epoch;
}
void local_systemkeyboardunifier_defaults(LKUSettings *s) {
 if(!s)return;
 memset(s,0,sizeof(*s)); s->threshold=22; s->axis_ratio=1.5;
 s->hold_ms=550; s->tap_slop=7; s->max_ms=3000;
}
bool local_systemkeyboardunifier_validateSettings(const LKUSettings *s) {
 if(!s || !isfinite(s->threshold)||s->threshold<8||s->threshold>80 ||
 !isfinite(s->axis_ratio)||s->axis_ratio<1.2||s->axis_ratio>3 ||
 !isfinite(s->hold_ms)||s->hold_ms<250||s->hold_ms>1500 ||
 !isfinite(s->tap_slop)||s->tap_slop<0||s->tap_slop>=s->threshold ||
 !isfinite(s->max_ms)||s->max_ms< s->hold_ms||s->max_ms>10000)return false;
 for(int k=0;k<26;k++)for(int d=0;d<LKU_DIRECTION_COUNT;d++) {
  if(s->actions[k][d]>=LKU_ACTION_COUNT)return false;
  if(s->actions[k][d]==LKU_SYMBOL && d!=LKU_UP)return false;
 }
 return true;
}
void local_systemkeyboardunifier_initTracker(LKUTracker *t){if(t)memset(t,0,sizeof(*t));}
const char *local_systemkeyboardunifier_symbol(int key) {
 /* Alphabetical ordering; photographed punctuation is a user preset, not an OS universal map. */
 static const char *m[26]={"-","?","#",":","3",";","(",")","8","~","“","”","…","!","9","0","1","4","/","5","7","`","2",".","6","@"};
 return key>=0&&key<26?m[key]:0;
}
bool local_systemkeyboardunifier_builtinAction(LKUAction a) {
 return a>LKU_NATIVE && a<LKU_ACTION_COUNT && a!=LKU_ACTIVATOR && a!=LKU_COPYLOG && a!=LKU_TRANSLATE &&
        a!=LKU_DICTATION && a!=LKU_PREVIOUS_KEYBOARD && a!=LKU_NEXT_KEYBOARD;
}
LKUAction local_systemkeyboardunifier_actionForKey(const LKUSettings *s,int key,int dir) {
 if(!s || !s->enabled || key<0 || key>=26 || dir<0 || dir>=LKU_DIRECTION_COUNT)return LKU_NATIVE;
 LKUAction a=s->optional_enabled?(LKUAction)s->actions[key][dir]:LKU_NATIVE;
 if(a==LKU_SYMBOL && !s->symbols_enabled)a=LKU_NATIVE;
 if(a!=LKU_NATIVE)return a;
 if(dir==LKU_UP && s->symbols_enabled)return LKU_SYMBOL;
 if(dir==LKU_DOWN && s->dismiss_down)return LKU_DISMISS_KEYBOARD;
 return LKU_NATIVE;
}
static LKUResult local_systemkeyboardunifier_result(const LKUTracker *t,LKUDecision d,LKUAction a) {
 LKUResult r={d,a,t?t->gesture_id:0,t?t->key:-1,t?t->direction:-1,d==LKU_PROPOSE||(t&&t->owner==2)};return r;
}
static LKUResult local_systemkeyboardunifier_abort(LKUTracker *t) {
 if(t){t->phase=3;t->pending=LKU_NATIVE;}
 return local_systemkeyboardunifier_result(t,LKU_ABORT,LKU_NATIVE);
}
LKUResult local_systemkeyboardunifier_step(LKUTracker *t,const LKUSettings *s,LKUContext c,
 LKUEvent event,uint64_t gid,int key,double x,double y,double ms) {
 if(!t)return local_systemkeyboardunifier_result(0,LKU_PASS,LKU_NATIVE);
 if(event==LKU_CANCEL_EVENT)return local_systemkeyboardunifier_abort(t);
 if(event<LKU_DOWN_EVENT||event>LKU_CANCEL_EVENT)return local_systemkeyboardunifier_abort(t);
 if(!isfinite(x)||!isfinite(y)||!isfinite(ms)||ms<0 || !local_systemkeyboardunifier_contextOK(c))
  return local_systemkeyboardunifier_abort(t);
 if(event==LKU_DOWN_EVENT) {
  if(t->phase==1||t->phase==2)return local_systemkeyboardunifier_abort(t);
  if(!gid||gid<=t->last_id)return local_systemkeyboardunifier_result(t,LKU_PASS,LKU_NATIVE);
  t->last_id=gid;t->gesture_id=gid;t->key=key;t->direction=-1;t->phase=3;t->pending=LKU_NATIVE;
  if(key<0||key>=26||!local_systemkeyboardunifier_validateSettings(s)||!s->enabled)
   return local_systemkeyboardunifier_result(t,LKU_PASS,LKU_NATIVE);
  t->snapshot=*s;t->context=c;t->x=x;t->y=y;t->start_ms=ms;t->last_ms=ms;t->max_distance2=0;t->phase=1;t->owner=0;
  return local_systemkeyboardunifier_result(t,LKU_TRACK,LKU_NATIVE);
 }
 if(t->phase!=1||t->owner==1)return local_systemkeyboardunifier_result(t,LKU_PASS,LKU_NATIVE);
 if(!local_systemkeyboardunifier_validateSettings(s)||!s->enabled)
  return local_systemkeyboardunifier_abort(t);
 if(gid!=t->gesture_id||key!=t->key||!local_systemkeyboardunifier_sameContext(t->context,c)||ms<t->last_ms||ms-t->start_ms>t->snapshot.max_ms)
  return local_systemkeyboardunifier_abort(t);
 double dx=x-t->x,dy=y-t->y,ax=fabs(dx),ay=fabs(dy),dist=dx*dx+dy*dy;
 if(!isfinite(dist))return local_systemkeyboardunifier_abort(t);
 t->last_ms=ms;if(dist>t->max_distance2)t->max_distance2=dist;
 int dir=-1;
 if(ay>=t->snapshot.threshold && ay>=ax*t->snapshot.axis_ratio) dir=dy<0?LKU_UP:LKU_DOWN;
 else if(ax>=t->snapshot.threshold && ax>=ay*t->snapshot.axis_ratio)dir=dx<0?LKU_LEFT:LKU_RIGHT;
 else if(ms-t->start_ms>=t->snapshot.hold_ms && t->max_distance2<=t->snapshot.tap_slop*t->snapshot.tap_slop)dir=LKU_HOLD;
 t->direction=dir;LKUAction action=local_systemkeyboardunifier_actionForKey(&t->snapshot,t->key,dir);
 t->pending=action;
 if(event==LKU_MOVE_EVENT)return local_systemkeyboardunifier_result(t,action!=LKU_NATIVE?LKU_PREVIEW:LKU_TRACK,action);
 t->phase=3;
 if(action==LKU_NATIVE)return local_systemkeyboardunifier_result(t,t->owner==2?LKU_ABORT:LKU_PASS,LKU_NATIVE);
 t->phase=2;t->pending=action;
 return local_systemkeyboardunifier_result(t,LKU_PROPOSE,action);
}
LKUAction local_systemkeyboardunifier_commit(LKUTracker *t,LKUContext c,uint64_t gid) {
 if(!t||t->phase!=2)return LKU_NATIVE;
 LKUAction action=t->pending; t->phase=3;t->pending=LKU_NATIVE;
 if(gid!=t->gesture_id||!local_systemkeyboardunifier_sameContext(t->context,c))return LKU_NATIVE;
 return action;
}
void local_systemkeyboardunifier_giveToNative(LKUTracker *t) {
 if(!t)return;
 if(t->owner==2){local_systemkeyboardunifier_abort(t);return;}
 t->owner=1;t->phase=3;t->pending=LKU_NATIVE;
}
bool local_systemkeyboardunifier_claim(LKUTracker *t,LKUContext c,uint64_t gid) {
 if(!t||(t->phase!=1&&t->phase!=2)||t->owner==1||t->pending==LKU_NATIVE||gid!=t->gesture_id||!local_systemkeyboardunifier_sameContext(t->context,c))return false;
 t->owner=2;return true;
}

bool local_systemkeyboardunifier_waitForHold(const LKUTracker *t,LKUContext now,double ms) {
 if(!t||t->owner!=0||t->phase!=1||!isfinite(ms)||ms<t->last_ms||!local_systemkeyboardunifier_sameContext(t->context,now))return false;
 const LKUSettings *s=&t->snapshot;
 LKUAction hold=local_systemkeyboardunifier_actionForKey(s,t->key,LKU_HOLD);
 return ms-t->start_ms<s->hold_ms && t->max_distance2<=s->tap_slop*s->tap_slop &&
  local_systemkeyboardunifier_builtinAction(hold)&&hold!=LKU_DISMISS_AUTOCORRECT;
}
/* This function is also used at the UIKit boundary: there is no second,
   less conservative drag policy in the adapter. No event is cached or replayed. */
LKUMoveRoute local_systemkeyboardunifier_routeMove(LKUTracker *t,LKUContext now,LKUResult r,double x,double y,double now_ms) {
 const LKUSettings *s=t?&t->snapshot:NULL;
 if(!t || t->owner==1)return LKU_FORWARD;
 if(t->phase!=1 || !local_systemkeyboardunifier_sameContext(t->context,now) ||
    t->gesture_id!=r.gesture_id || t->key!=r.key || !isfinite(x) || !isfinite(y) ||
    !isfinite(now_ms) || now_ms<t->start_ms || t->pending!=r.action || t->direction!=r.direction) {
  if(t)local_systemkeyboardunifier_abort(t);
  return t&&t->owner==2?LKU_CONSUME:LKU_FORWARD;
 }
 if(t->owner==2)return LKU_CONSUME;
 /* Jitter must not cancel a configured long press before its own deadline. */
 if(r.decision==LKU_TRACK && r.direction<0 && r.action==LKU_NATIVE &&
    local_systemkeyboardunifier_waitForHold(t,now,now_ms))return LKU_DEFER;
 if(r.decision!=LKU_TRACK || r.direction>=0 || r.action!=LKU_NATIVE || now_ms-t->start_ms>LKU_MOVE_GRACE_MS ||
    t->max_distance2>s->threshold*s->threshold*LKU_MOVE_GRACE_RADIUS_MULTIPLIER*LKU_MOVE_GRACE_RADIUS_MULTIPLIER) {
  local_systemkeyboardunifier_giveToNative(t);return LKU_FORWARD;
 }
 const double dx=x-t->x,dy=y-t->y,ax=fabs(dx),ay=fabs(dy);
 int candidate=-1;
 if(ay>=ax*s->axis_ratio)candidate=dy<0?LKU_UP:LKU_DOWN;
 else if(ax>=ay*s->axis_ratio)candidate=dx<0?LKU_LEFT:LKU_RIGHT;
 const bool jitter=t->max_distance2<=s->tap_slop*s->tap_slop;
 for(int d=0;d<LKU_DIRECTION_COUNT;d++) {
  if(!jitter && candidate!=d)continue;
  LKUAction a=local_systemkeyboardunifier_actionForKey(s,t->key,d);
  if(local_systemkeyboardunifier_builtinAction(a) && a!=LKU_DISMISS_AUTOCORRECT)return LKU_DEFER;
 }
 local_systemkeyboardunifier_giveToNative(t);
 return LKU_FORWARD;
}

/* In particular, native + custom timers must not both manufacture oldHold. */
bool local_systemkeyboardunifier_holdFallback(LKUTracker *t,bool nativeCallback) {
 if(!t||t->owner==2)return false;
 local_systemkeyboardunifier_giveToNative(t);
 return nativeCallback;
}
