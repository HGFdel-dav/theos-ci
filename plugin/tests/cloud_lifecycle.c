#include "LocalSystemKeyboardUnifierCloudLifecycle.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
static LKUCloudContext valid(void) {
 LKUCloudContext c={.session=1,.composition=2,.layout=3,.settings=4,
 .provider=LKUCloudProviderBaidu,.enabled=true,.secureKnown=true,.secure=false,.systemChinesePhonetic=true};return c;
}
int main(void) {
 unsigned groups=0;LKUCloudLifecycle s={0};LKUCloudContext c=valid(),bad={0};
 assert(!local_systemkeyboardunifier_cloudStart(&s,&bad,"ni"));groups++;
 uint64_t t=local_systemkeyboardunifier_cloudStart(&s,&c,"ni");
 assert(t&&local_systemkeyboardunifier_cloudMatches(&s,t,&c,"ni"));
 assert(!local_systemkeyboardunifier_cloudMatches(&s,t+1,&c,"ni"));
 assert(!local_systemkeyboardunifier_cloudMatches(&s,0,&c,"ni"));
 assert(local_systemkeyboardunifier_cloudTake(&s,t,&c,"ni"));
 assert(!local_systemkeyboardunifier_cloudTake(&s,t,&c,"ni"));groups++;
 assert(!s.active&&!s.pending&&!s.query[0]&&!s.context.session);groups++;
 /* Same text and field address cannot authorize an earlier focus/composition. */
 for(int i=0;i<10;i++) {
  t=local_systemkeyboardunifier_cloudStart(&s,&c,"ni");bad=c;
  switch(i) {
   case 0:bad.session+=2;break;case 1:bad.composition+=2;break;
   case 2:bad.layout++;break;case 3:bad.settings++;break;
   case 4:bad.provider=LKUCloudProviderSogou;break;
   case 5:bad.enabled=false;break;case 6:bad.secure=true;break;
   case 7:bad.secureKnown=false;break;case 8:bad.systemChinesePhonetic=false;break;
   default:break;
  }
  assert(!local_systemkeyboardunifier_cloudMatches(&s,t,&bad,i==9?"hao":"ni"));
  assert(!local_systemkeyboardunifier_cloudTake(&s,t,&bad,i==9?"hao":"ni"));
  assert(!local_systemkeyboardunifier_cloudTake(&s,t,&c,"ni"));groups++;
 }
 t=local_systemkeyboardunifier_cloudStart(&s,&c,"ni");
 uint64_t newer=local_systemkeyboardunifier_cloudStart(&s,&c,"hao");
 assert(!local_systemkeyboardunifier_cloudTake(&s,t,&c,"ni"));
 assert(local_systemkeyboardunifier_cloudTake(&s,newer,&c,"hao"));groups++;
 t=local_systemkeyboardunifier_cloudStart(&s,&c,"ni");local_systemkeyboardunifier_cloudInvalidate(&s);
 assert(!local_systemkeyboardunifier_cloudTake(&s,t,&c,"ni"));groups++;
 for(int i=0;i<10;i++) {
  bad=c;switch(i){
   case 0:bad.session=0;break;case 1:bad.composition=0;break;
   case 2:bad.layout=0;break;case 3:bad.settings=0;break;
   case 4:bad.provider=LKUCloudProviderOff;break;case 5:bad.provider=(LKUCloudProvider)99;break;
   case 6:bad.enabled=false;break;case 7:bad.secure=true;break;
   case 8:bad.secureKnown=false;break;case 9:bad.systemChinesePhonetic=false;break;
  }
  t=local_systemkeyboardunifier_cloudStart(&s,&c,"ni");assert(t);
  assert(!local_systemkeyboardunifier_cloudStart(&s,&bad,"ni"));
  assert(!local_systemkeyboardunifier_cloudTake(&s,t,&c,"ni"));groups++;
 }
 const char *invalid[]={NULL,"","Ni","ni hao","ni'hao","ni&hao","ni\nhao","ni\xC3\xBC"};
 for(size_t i=0;i<sizeof(invalid)/sizeof(*invalid);i++) {
  assert(!local_systemkeyboardunifier_cloudStart(&s,&c,invalid[i]));groups++;
 }
 char q[98];memset(q,'a',97);q[97]=0;
 assert(!local_systemkeyboardunifier_cloudStart(&s,&c,q));q[96]=0;
 t=local_systemkeyboardunifier_cloudStart(&s,&c,q);assert(t);
 assert(local_systemkeyboardunifier_cloudTake(&s,t,&c,q));groups++;
 t=local_systemkeyboardunifier_cloudStart(&s,&c,"ni");
 newer=local_systemkeyboardunifier_cloudStart(&s,&s.context,s.query);
 assert(newer>t&&local_systemkeyboardunifier_cloudTake(&s,newer,&c,"ni"));groups++;
 s.next=UINT64_MAX;assert(!local_systemkeyboardunifier_cloudStart(&s,&c,"ni"));assert(!s.active);groups++;
 assert(!local_systemkeyboardunifier_cloudStart(NULL,&c,"ni"));
 assert(!local_systemkeyboardunifier_cloudStart(&s,NULL,"ni"));
 assert(!local_systemkeyboardunifier_cloudMatches(NULL,1,&c,"ni"));
 assert(!local_systemkeyboardunifier_cloudTake(NULL,1,&c,"ni"));
 local_systemkeyboardunifier_cloudInvalidate(NULL);groups++;
 printf("PASS cloud lifecycle %u groups; no requests, no private APIs\n",groups);
 return 0;
}
