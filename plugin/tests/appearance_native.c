#include "LocalSystemKeyboardUnifierAppearanceCore.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <string.h>
static unsigned groups;
static void reset(LKUStyleSlot *s){*s=(LKUStyleSlot){0};}
static void colors(void){LKUStyleColor c;
 assert(local_systemkeyboardunifier_parseStyleColor("#0A84FF",&c));assert(c.red==10/255.0&&c.green==132/255.0&&c.blue==1&&c.alpha==1);groups++;
 assert(local_systemkeyboardunifier_parseStyleColor("#fF00aB80",&c));assert(c.red==1&&c.green==0&&c.blue==171/255.0&&c.alpha==128/255.0);groups++;
 for(unsigned i=0;i<256;i++){char s[10];snprintf(s,sizeof(s),"#%02x%02X%02x%02X",i,255-i,i/2,i);assert(local_systemkeyboardunifier_parseStyleColor(s,&c));assert(c.red==i/255.0&&c.green==(255-i)/255.0&&c.blue==(i/2)/255.0&&c.alpha==i/255.0);}groups++;
 const char *bad[]={"","#","fff000","#fffff","#fffffffff","#12345z","#123456  ","#1234567",NULL};
 for(size_t i=0;i<sizeof(bad)/sizeof(*bad);i++){c=(LKUStyleColor){1,1,1,1};assert(!local_systemkeyboardunifier_parseStyleColor(bad[i],&c));assert(c.red==0&&c.green==0&&c.blue==0&&c.alpha==0);}assert(!local_systemkeyboardunifier_parseStyleColor("#123456",NULL));groups++;
}
static void slots(void){LKUStyleSlot s={0};
 assert(local_systemkeyboardunifier_styleWrite(&s,11,22,false)==LKU_STYLE_NONE&&!s.owned);groups++;
 assert(local_systemkeyboardunifier_styleWrite(&s,11,22,true)==LKU_STYLE_APPLY&&s.owned&&s.native==11&&s.last==22);groups++;
 assert(local_systemkeyboardunifier_styleWrite(&s,22,22,true)==LKU_STYLE_NONE&&s.native==11&&s.last==22);groups++;
 assert(local_systemkeyboardunifier_styleWrite(&s,22,33,true)==LKU_STYLE_APPLY&&s.native==11&&s.last==33);groups++;
 assert(local_systemkeyboardunifier_styleWrite(&s,33,0,false)==LKU_STYLE_RESTORE&&!s.owned&&s.native==11);groups++;
 assert(local_systemkeyboardunifier_styleWrite(&s,11,0,false)==LKU_STYLE_NONE);groups++;
 reset(&s);assert(local_systemkeyboardunifier_styleWrite(&s,11,22,true)==LKU_STYLE_APPLY);assert(local_systemkeyboardunifier_styleWrite(&s,99,0,false)==LKU_STYLE_NONE&&!s.owned);groups++;
 reset(&s);assert(local_systemkeyboardunifier_styleWrite(&s,11,22,true)==LKU_STYLE_APPLY);assert(local_systemkeyboardunifier_styleWrite(&s,99,33,true)==LKU_STYLE_APPLY&&s.native==99);assert(local_systemkeyboardunifier_styleWrite(&s,33,0,false)==LKU_STYLE_RESTORE&&s.native==99);groups++;
 reset(&s);assert(local_systemkeyboardunifier_styleWrite(&s,0,22,true)==LKU_STYLE_APPLY);assert(local_systemkeyboardunifier_styleWrite(&s,22,0,false)==LKU_STYLE_RESTORE&&s.native==0);groups++;
 reset(&s);assert(local_systemkeyboardunifier_styleWrite(&s,11,0,true)==LKU_STYLE_APPLY);assert(local_systemkeyboardunifier_styleWrite(&s,0,0,false)==LKU_STYLE_RESTORE&&s.native==11);groups++;
 reset(&s);assert(local_systemkeyboardunifier_styleWrite(&s,11,11,true)==LKU_STYLE_NONE&&!s.owned);assert(local_systemkeyboardunifier_styleWrite(&s,11,0,false)==LKU_STYLE_NONE);groups++;
 reset(&s);assert(!local_systemkeyboardunifier_styleEcho(&s,0));assert(!local_systemkeyboardunifier_styleEcho(NULL,0));assert(local_systemkeyboardunifier_styleWrite(&s,11,22,true)==LKU_STYLE_APPLY);assert(local_systemkeyboardunifier_styleEcho(&s,22)&&!local_systemkeyboardunifier_styleEcho(&s,11));groups++;
 assert(local_systemkeyboardunifier_styleWrite(NULL,1,2,true)==LKU_STYLE_NONE);groups++;
}
static void takeover(void){
 LKUStyleSlot s={0};
 assert(local_systemkeyboardunifier_styleWrite(&s,11,22,true)==LKU_STYLE_APPLY);
 assert(local_systemkeyboardunifier_styleWrite(&s,33,33,true)==LKU_STYLE_NONE);
 assert(!s.owned&&!local_systemkeyboardunifier_styleEcho(&s,22));groups++;
 assert(local_systemkeyboardunifier_styleWrite(&s,22,0,false)==LKU_STYLE_NONE);groups++;
}
static void geometry(void){size_t w=9,h=9;double a,b;LKUStyleRect bounds={0,0,100,40},text={10,0,80,40};
 assert(local_systemkeyboardunifier_stylePatternSize(bounds,3,&w,&h)&&w==300&&h==120);groups++;
 assert(local_systemkeyboardunifier_styleTextSpan(bounds,text,&a,&b)&&a==0.1&&b==0.9);groups++;
 bounds=(LKUStyleRect){20,30,100,40};text=(LKUStyleRect){30,30,80,40};assert(local_systemkeyboardunifier_styleTextSpan(bounds,text,&a,&b)&&a==0.1&&b==0.9);groups++;
 LKUStyleRect bad[]={{0,0,0,40},{0,0,-1,40},{0,0,100,0},{NAN,0,100,40},{0,0,INFINITY,40},{0,0,1025,40},{0,0,100,257},{0,0,1024,256}};
 for(size_t i=0;i<sizeof(bad)/sizeof(*bad);i++){w=h=9;assert(!local_systemkeyboardunifier_stylePatternSize(bad[i],3,&w,&h)&&w==0&&h==0);}groups++;
 for(int i=0;i<4;i++){double scale=i==0?NAN:i==1?0.5:i==2?4:INFINITY;w=h=9;assert(!local_systemkeyboardunifier_stylePatternSize(bounds,scale,&w,&h)&&w==0&&h==0);}groups++;
 assert(local_systemkeyboardunifier_stylePatternSize((LKUStyleRect){0,0,1024,128},1,&w,&h)&&w*h==LKU_STYLE_PATTERN_PIXELS);assert(!local_systemkeyboardunifier_stylePatternSize((LKUStyleRect){0,0,1024,129},1,&w,&h));groups++;
 assert(!local_systemkeyboardunifier_stylePatternSize(bounds,1,NULL,&h)&&h==0);groups++;
 assert(!local_systemkeyboardunifier_styleTextSpan(bounds,(LKUStyleRect){10,30,80,40},&a,&b)&&a==0&&b==0);assert(!local_systemkeyboardunifier_styleTextSpan(bounds,(LKUStyleRect){30,30,180,40},&a,&b));groups++;
}
static void budget(void){LKUStyleBudget b={0};
 for(unsigned i=0;i<8;i++){assert(local_systemkeyboardunifier_styleResizeBudget(&b,0,LKU_STYLE_PATTERN_PIXELS));}
 assert(b.pixels==LKU_STYLE_CACHE_PIXELS);groups++;
 assert(!local_systemkeyboardunifier_styleResizeBudget(&b,0,1)&&b.pixels==LKU_STYLE_CACHE_PIXELS);groups++;
 assert(local_systemkeyboardunifier_styleResizeBudget(&b,LKU_STYLE_PATTERN_PIXELS,2));assert(b.pixels==LKU_STYLE_CACHE_PIXELS-LKU_STYLE_PATTERN_PIXELS+2);groups++;
 size_t saved=b.pixels;assert(!local_systemkeyboardunifier_styleResizeBudget(&b,saved+1,0)&&b.pixels==saved);assert(!local_systemkeyboardunifier_styleResizeBudget(&b,0,LKU_STYLE_PATTERN_PIXELS+1));groups++;
 assert(local_systemkeyboardunifier_styleResizeBudget(&b,saved,0)&&b.pixels==0);assert(!local_systemkeyboardunifier_styleResizeBudget(NULL,0,0));groups++;
}
static void keyStack(void){LKUStyleKeyStack s={0};
 assert(local_systemkeyboardunifier_styleEnterKey(&s,11));assert(!local_systemkeyboardunifier_styleEnterKey(&s,11)&&s.count==1);groups++;
 assert(local_systemkeyboardunifier_styleEnterKey(&s,22)&&s.count==2);assert(!local_systemkeyboardunifier_styleLeaveKey(&s,11)&&s.count==2);assert(local_systemkeyboardunifier_styleLeaveKey(&s,22));assert(local_systemkeyboardunifier_styleLeaveKey(&s,11)&&s.count==0);groups++;
 for(uintptr_t i=1;i<=8;i++){assert(local_systemkeyboardunifier_styleEnterKey(&s,i));}
 assert(!local_systemkeyboardunifier_styleEnterKey(&s,9)&&s.count==8);
 for(uintptr_t i=8;i>0;i--){assert(local_systemkeyboardunifier_styleLeaveKey(&s,i));}
 assert(s.count==0);groups++;
 assert(!local_systemkeyboardunifier_styleEnterKey(NULL,1));assert(!local_systemkeyboardunifier_styleEnterKey(&s,0));assert(!local_systemkeyboardunifier_styleLeaveKey(&s,1));assert(!local_systemkeyboardunifier_styleLeaveKey(NULL,1));groups++;
}
static void confirmation(void){LKUStyleSlot previous={0},planned;LKUStyleWrite a;
 planned=previous;a=local_systemkeyboardunifier_styleWrite(&planned,11,22,true);
 assert(local_systemkeyboardunifier_styleConfirm(&planned,&previous,a,33,true)&&planned.owned&&planned.native==11&&planned.last==33);groups++;
 previous=planned;a=local_systemkeyboardunifier_styleWrite(&planned,33,44,true);
 assert(!local_systemkeyboardunifier_styleConfirm(&planned,&previous,a,33,false)&&planned.last==33&&planned.native==11&&planned.owned);groups++;
 a=local_systemkeyboardunifier_styleWrite(&planned,33,0,false);
 assert(!local_systemkeyboardunifier_styleConfirm(&planned,&previous,a,33,false)&&planned.owned&&planned.native==11);groups++;
 a=local_systemkeyboardunifier_styleWrite(&planned,33,0,false);
 assert(local_systemkeyboardunifier_styleConfirm(&planned,&previous,a,11,true)&&!planned.owned);groups++;
 planned=previous;a=local_systemkeyboardunifier_styleWrite(&planned,33,44,true);
 assert(!local_systemkeyboardunifier_styleConfirm(&planned,&previous,a,99,false)&&!planned.owned);groups++;
 planned=(LKUStyleSlot){0};previous=planned;a=local_systemkeyboardunifier_styleWrite(&planned,11,22,true);
 assert(!local_systemkeyboardunifier_styleConfirm(&planned,&previous,a,11,false)&&!planned.owned);
 assert(!local_systemkeyboardunifier_styleConfirm(NULL,&previous,a,11,false));assert(!local_systemkeyboardunifier_styleConfirm(&planned,NULL,a,11,false));groups++;
}
static void targeting(void){
 for(unsigned m=0;m<128;m++){
  bool allowed=(m&3)==3, label=m&4;
  LKUStyleTarget expected=LKU_STYLE_OFF;
  if(allowed&&label&&(m&24)==24)expected=LKU_STYLE_TEXT;
  if(allowed&&!label&&(m&32))expected=m&64?LKU_STYLE_DARK:LKU_STYLE_LIGHT;
  assert(local_systemkeyboardunifier_styleTarget(m&1,m&2,m&4,m&8,m&16,m&32,m&64)==expected);
 }groups++;
 assert(!strcmp(local_systemkeyboardunifier_backgroundDefault(LKU_STYLE_LIGHT),"#F2F2F7"));groups++;
 assert(!strcmp(local_systemkeyboardunifier_backgroundDefault(LKU_STYLE_DARK),"#1C1C1E"));groups++;
 assert(!local_systemkeyboardunifier_backgroundDefault(LKU_STYLE_TEXT)&&!local_systemkeyboardunifier_backgroundDefault(LKU_STYLE_OFF));groups++;
}
int main(void){targeting();colors();slots();takeover();geometry();budget();keyStack();confirmation();printf("PASS appearance core %u groups; actual color/ownership/geometry/budget/key/readback policy only, no UIKit\n",groups);return 0;}
