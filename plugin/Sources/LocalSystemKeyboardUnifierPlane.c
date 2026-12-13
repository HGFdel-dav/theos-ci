#include "LocalSystemKeyboardUnifierPlane.h"
#include <math.h>

static bool local_systemkeyboardunifier_validBox(LKUBox r) {
 return isfinite(r.x)&&isfinite(r.y)&&isfinite(r.width)&&isfinite(r.height)&&
        fabs(r.x)<4096&&fabs(r.y)<4096&&r.width>=16&&r.width<=4096&&r.height>=20&&r.height<=4096;
}
bool local_systemkeyboardunifier_observeKey(LKUPlaneSnapshot *p,int key,LKUBox r,bool sameObject) {
 if(!p||key<0||key>=26||p->generation==UINT64_MAX)return false;
 uint32_t bit=1u<<key;
 if(!local_systemkeyboardunifier_validBox(r)) {
  if(!p->mask)return false;
  p->mask=0;p->generation++;return true;
 }
 if(p->mask&bit) {
  LKUBox old=p->frames[key];
  if(sameObject&&old.x==r.x&&old.y==r.y&&old.width==r.width&&old.height==r.height)return false;
  /* New key geometry and old neighboring rectangles cannot be mixed. */
  p->mask=0;
 }
 p->frames[key]=r;p->mask|=bit;p->generation++;return true;
}
bool local_systemkeyboardunifier_validPlane(const LKUPlaneSnapshot *p,LKUBox v) {
 if(!p||p->mask!=LKU_LETTERS_MASK||!p->generation||p->generation==UINT64_MAX||!local_systemkeyboardunifier_validBox(v))return false;
 static const char *const rows[]={"qwertyuiop","asdfghjkl","zxcvbnm"};
 double priorBottom=v.y,typicalWidth=p->frames['q'-'a'].width;
 for(int row=0;row<3;row++) {
  double left=v.x,top=0,height=0,bottom=priorBottom;
  for(const char *c=rows[row];*c;c++) {
   LKUBox r=p->frames[*c-'a'];
   if(!local_systemkeyboardunifier_validBox(r)||r.x<left-1||r.y<priorBottom-1||r.x+r.width>v.x+v.width+1||r.y+r.height>v.y+v.height+1)return false;
   if(c==rows[row]) {top=r.y;height=r.height;}
   if(fabs(r.y-top)>height*0.2||fabs(r.height-height)>height*0.2||fabs(r.width-typicalWidth)>typicalWidth*0.3)return false;
   left=r.x+r.width;bottom=fmax(bottom,r.y+r.height);
  }
  priorBottom=bottom;
 }
 return true;
}
uint32_t local_systemkeyboardunifier_hints(const LKUPlaneSnapshot *p,LKUBox v,const LKUSettings *s) {
 if(!local_systemkeyboardunifier_validPlane(p,v)||!local_systemkeyboardunifier_validateSettings(s)||!s->enabled||!s->symbols_enabled)return 0;
 uint32_t result=0;
 for(int k=0;k<26;k++)if(local_systemkeyboardunifier_actionForKey(s,k,LKU_UP)==LKU_SYMBOL)result|=1u<<k;
 return result;
}
