#include "LocalSystemKeyboardUnifierPlane.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <string.h>
static LKUBox box(double x,double y,double w,double h){return (LKUBox){x,y,w,h};}
static bool put(LKUPlaneSnapshot *p,const char *letters,int row,double x,double y,double width,double height) {
 for(const char *c=letters;*c;c++,x+=width)if(!local_systemkeyboardunifier_observeKey(p,*c-'a',box(x,y,width,height),false))return false;
 (void)row;return true;
}
static LKUPlaneSnapshot full(void){LKUPlaneSnapshot p={0};assert(put(&p,"qwertyuiop",0,5,0,25,40));assert(put(&p,"asdfghjkl",1,17,43,25,40));assert(put(&p,"zxcvbnm",2,42,86,25,40));return p;}
int main(void){unsigned g=0;LKUPlaneSnapshot p={0};LKUBox view=box(0,0,270,130);LKUSettings s;local_systemkeyboardunifier_defaults(&s);s.enabled=true;s.symbols_enabled=true;
 assert(!local_systemkeyboardunifier_validPlane(&p,view));assert(local_systemkeyboardunifier_hints(&p,view,&s)==0);g++;
 const char *rows[]={"qwertyuiop","asdfghjkl","zxcvbnm"};double xs[]={5,17,42},ys[]={0,43,86};
 for(int row=0;row<3;row++)for(const char *c=rows[row];*c;c++,xs[row]+=25){assert(local_systemkeyboardunifier_observeKey(&p,*c-'a',box(xs[row],ys[row],25,40),false));bool last=(row==2&&c[1]==0);assert(local_systemkeyboardunifier_validPlane(&p,view)==last);assert(local_systemkeyboardunifier_hints(&p,view,&s)==(last?LKU_LETTERS_MASK:0));}
 assert(local_systemkeyboardunifier_validPlane(&p,view));assert(local_systemkeyboardunifier_hints(&p,view,&s)==((1u<<26)-1));g++;
 uint64_t gen=p.generation;assert(!local_systemkeyboardunifier_observeKey(&p,16,box(5,0,25,40),true));assert(p.generation==gen&&p.mask==((1u<<26)-1));g++;
 assert(local_systemkeyboardunifier_observeKey(&p,16,box(7,0,25,40),true));assert(p.mask==(1u<<16));assert(!local_systemkeyboardunifier_validPlane(&p,view));g++;
 p=full();assert(local_systemkeyboardunifier_observeKey(&p,16,box(5,0,25,40),false));assert(p.mask==(1u<<16));assert(!local_systemkeyboardunifier_validPlane(&p,view));g++;
 p=full();assert(local_systemkeyboardunifier_validPlane(&p,view));LKUBox bad=box(NAN,0,25,40);assert(local_systemkeyboardunifier_observeKey(&p,16,bad,true));assert(p.mask==0);g++;
 p=full();assert(!local_systemkeyboardunifier_validPlane(&p,box(0,0,200,50)));assert(!local_systemkeyboardunifier_validPlane(&p,box(NAN,0,270,130)));g++;
 p=full();assert(local_systemkeyboardunifier_hints(&p,view,&s)==((1u<<26)-1));s.optional_enabled=true;s.actions[0][LKU_UP]=LKU_COPY;assert(local_systemkeyboardunifier_hints(&p,view,&s)==(((1u<<26)-1)&~1u));s.symbols_enabled=false;assert(local_systemkeyboardunifier_hints(&p,view,&s)==0);s.symbols_enabled=true;s.enabled=false;assert(local_systemkeyboardunifier_hints(&p,view,&s)==0);g++;
 p=full();for(int row=0;row<3;row++)for(const char *c=rows[row];*c;c++){int k=*c-'a';assert(local_systemkeyboardunifier_observeKey(&p,k,box(p.frames[k].x,p.frames[k].y,p.frames[k].width,p.frames[k].height),true)==false);}assert(local_systemkeyboardunifier_validPlane(&p,view));g++;
 local_systemkeyboardunifier_defaults(&s);s.enabled=true;s.symbols_enabled=true;s.optional_enabled=true;
 p=full();assert(local_systemkeyboardunifier_visibleHints(&p,view,&s)==LKU_LETTERS_MASK);
 p.mask&=~(1u<<('a'-'a'));
 uint32_t expected=0;
 for(const char *q="qwertyuiopzxcvbnm";*q;q++)expected|=1u<<(*q-'a');
 assert(local_systemkeyboardunifier_visibleHints(&p,view,&s)==expected);g++;
 s.enabled=false;assert(!local_systemkeyboardunifier_visibleHints(&p,view,&s));s.enabled=true;
 s.symbols_enabled=false;assert(!local_systemkeyboardunifier_visibleHints(&p,view,&s));s.symbols_enabled=true;
 s.actions['q'-'a'][LKU_UP]=LKU_COPY;
 assert(local_systemkeyboardunifier_visibleHints(&p,view,&s)==(expected&~(1u<<('q'-'a'))));g++;
 p.frames['z'-'a'].y=0;assert(!local_systemkeyboardunifier_visibleHints(&p,view,&s));
 p.frames['z'-'a'].y=NAN;assert(!local_systemkeyboardunifier_visibleHints(&p,view,&s));g++;
 printf("PASS plane snapshot %u scenario groups; host geometry only\n",g);return 0;}
