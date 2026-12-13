#include "LocalSystemKeyboardUnifierAppearanceCore.h"
#include <math.h>
#include <string.h>
LKUStyleTarget local_systemkeyboardunifier_styleTarget(bool master,bool scope,bool label,bool marked,bool gradient,bool background,bool dark){
 if(!master||!scope)return LKU_STYLE_OFF;
 if(label)return marked&&gradient?LKU_STYLE_TEXT:LKU_STYLE_OFF;
 if(!background)return LKU_STYLE_OFF;
 return dark?LKU_STYLE_DARK:LKU_STYLE_LIGHT;
}
const char *local_systemkeyboardunifier_backgroundDefault(LKUStyleTarget target){
 if(target==LKU_STYLE_DARK)return "#1C1C1E";
 if(target==LKU_STYLE_LIGHT)return "#F2F2F7";
 return NULL;
}
static int local_systemkeyboardunifier_hex(char c) {
 if(c>='0'&&c<='9')return c-'0';
 if(c>='A'&&c<='F')return c-'A'+10;
 if(c>='a'&&c<='f')return c-'a'+10;
 return -1;
}
bool local_systemkeyboardunifier_parseStyleColor(const char *s,LKUStyleColor *out) {
 if(!out)return false;
 *out=(LKUStyleColor){0};
 if(!s||s[0]!='#')return false;
 size_t n=strlen(s);if(n!=7&&n!=9)return false;
 double values[4]={0,0,0,1};
 for(size_t i=0;i<(n-1)/2;i++){
  int a=local_systemkeyboardunifier_hex(s[i*2+1]),b=local_systemkeyboardunifier_hex(s[i*2+2]);
  if(a<0||b<0)return false;
  values[i]=(a*16+b)/255.0;
 }
 *out=(LKUStyleColor){values[0],values[1],values[2],values[3]};return true;
}
LKUStyleWrite local_systemkeyboardunifier_styleWrite(LKUStyleSlot *s,uintptr_t current,uintptr_t wanted,bool enabled) {
 if(!s)return LKU_STYLE_NONE;
 if(!enabled){
  bool restore=s->owned&&current==s->last&&current!=s->native;
  s->owned=false;s->last=0;
  return restore?LKU_STYLE_RESTORE:LKU_STYLE_NONE;
 }
 if(!s->owned||current!=s->last)s->native=current;
 if(current==wanted){
  if(!s->owned||current!=s->last){s->owned=false;s->last=0;}
  return LKU_STYLE_NONE;
 }
 s->owned=true;s->last=wanted;return LKU_STYLE_APPLY;
}
static bool local_systemkeyboardunifier_styleRectOK(LKUStyleRect b) {
 return isfinite(b.x)&&isfinite(b.y)&&isfinite(b.width)&&isfinite(b.height)&&fabs(b.x)<=4096&&fabs(b.y)<=4096&&b.width>0&&b.height>0;
}
bool local_systemkeyboardunifier_stylePatternSize(LKUStyleRect b,double scale,size_t *w,size_t *h) {
 if(w)*w=0;
 if(h)*h=0;
 if(!w||!h||!local_systemkeyboardunifier_styleRectOK(b)||!isfinite(scale)||scale<1||scale>3||b.width>1024||b.height>256)return false;
 double pw=ceil(b.width*scale),ph=ceil(b.height*scale);
 if(pw<1||ph<1||pw*ph>LKU_STYLE_PATTERN_PIXELS)return false;
 *w=(size_t)pw;*h=(size_t)ph;return true;
}
bool local_systemkeyboardunifier_styleTextSpan(LKUStyleRect b,LKUStyleRect t,double *start,double *end) {
 if(start)*start=0;
 if(end)*end=0;
 if(!start||!end||!local_systemkeyboardunifier_styleRectOK(b)||!local_systemkeyboardunifier_styleRectOK(t))return false;
 if(t.x<b.x-1||t.y<b.y-1||t.x+t.width>b.x+b.width+1||t.y+t.height>b.y+b.height+1)return false;
 *start=fmax(0,(t.x-b.x)/b.width);*end=fmin(1,(t.x+t.width-b.x)/b.width);
 return *end>*start;
}

bool local_systemkeyboardunifier_styleResizeBudget(LKUStyleBudget *b,size_t previous,size_t wanted){
 if(!b||previous>b->pixels||b->pixels>LKU_STYLE_CACHE_PIXELS||wanted>LKU_STYLE_PATTERN_PIXELS)return false;
 size_t kept=b->pixels-previous;
 if(wanted>LKU_STYLE_CACHE_PIXELS-kept)return false;
 b->pixels=kept+wanted;return true;
}

bool local_systemkeyboardunifier_styleEcho(const LKUStyleSlot *s,uintptr_t incoming){
 return s&&s->owned&&s->last==incoming;
}

bool local_systemkeyboardunifier_styleEnterKey(LKUStyleKeyStack *s,uintptr_t key){
 if(!s||!key||s->count>=sizeof(s->keys)/sizeof(*s->keys))return false;
 for(size_t i=0;i<s->count;i++)if(s->keys[i]==key)return false;
 s->keys[s->count++]=key;return true;
}
bool local_systemkeyboardunifier_styleLeaveKey(LKUStyleKeyStack *s,uintptr_t key){
 if(!s||!s->count||s->count>sizeof(s->keys)/sizeof(*s->keys)||s->keys[s->count-1]!=key)return false;
 s->keys[--s->count]=0;return true;
}

bool local_systemkeyboardunifier_styleConfirm(LKUStyleSlot *planned,const LKUStyleSlot *previous,LKUStyleWrite action,uintptr_t actual,bool matches){
 if(!planned||!previous||action<LKU_STYLE_NONE||action>LKU_STYLE_RESTORE)return false;
 if(action==LKU_STYLE_NONE)return true;
 if(matches){
  if(action==LKU_STYLE_APPLY)planned->last=actual;
  return true;
 }
 if(previous->owned&&actual==previous->last)*planned=*previous;
 else *planned=(LKUStyleSlot){0};
 return false;
}
