#include "LocalSystemKeyboardUnifierCloudLifecycle.h"
#include <string.h>
static size_t local_systemkeyboardunifier_cloudQueryLength(const char *q) {
 if(!q)return 0;
 for(size_t i=0;i<97;i++){
  if(!q[i])return i;
  if(q[i]<'a'||q[i]>'z')return 0;
 }
 return 0;
}
bool local_systemkeyboardunifier_cloudEligible(const LKUCloudContext *c,const char *q) {
 return c&&c->session&&c->composition&&c->layout&&c->settings&&c->enabled&&
 c->secureKnown&&!c->secure&&c->systemChinesePhonetic&&
 (c->provider==LKUCloudProviderBaidu||c->provider==LKUCloudProviderSogou)&&
 local_systemkeyboardunifier_cloudQueryLength(q)>0;
}
bool local_systemkeyboardunifier_cloudContextEqual(const LKUCloudContext *a,const LKUCloudContext *b) {
 return a&&b&&a->session==b->session&&a->composition==b->composition&&
 a->layout==b->layout&&a->settings==b->settings&&a->provider==b->provider&&
 a->enabled==b->enabled&&a->secureKnown==b->secureKnown&&a->secure==b->secure&&
 a->systemChinesePhonetic==b->systemChinesePhonetic;
}
void local_systemkeyboardunifier_cloudInvalidate(LKUCloudLifecycle *s) {
 if(!s)return;
 s->active=false;s->pending=0;
 memset(&s->context,0,sizeof(s->context));memset(s->query,0,sizeof(s->query));
}
uint64_t local_systemkeyboardunifier_cloudStart(LKUCloudLifecycle *s,const LKUCloudContext *c,const char *q) {
 if(!s)return 0;
 /* Accept input aliases without using the cleared state after invalidation. */
 LKUCloudContext copy={0};char query[97]={0};
 bool eligible=local_systemkeyboardunifier_cloudEligible(c,q);
 if(eligible){copy=*c;memcpy(query,q,local_systemkeyboardunifier_cloudQueryLength(q)+1);}
 local_systemkeyboardunifier_cloudInvalidate(s);
 if(!eligible||s->next==UINT64_MAX)return 0;
 s->context=copy;memcpy(s->query,query,sizeof(query));
 s->pending=++s->next;s->active=true;return s->pending;
}
bool local_systemkeyboardunifier_cloudMatches(const LKUCloudLifecycle *s,uint64_t token,const LKUCloudContext *c,const char *q) {
 return s&&s->active&&token&&token==s->pending&&
 local_systemkeyboardunifier_cloudEligible(c,q)&&
 local_systemkeyboardunifier_cloudContextEqual(&s->context,c)&&strcmp(s->query,q)==0;
}
bool local_systemkeyboardunifier_cloudTake(LKUCloudLifecycle *s,uint64_t token,const LKUCloudContext *c,const char *q) {
 if(!s||!s->active||!token||token!=s->pending)return false;
 bool accepted=local_systemkeyboardunifier_cloudMatches(s,token,c,q);
 local_systemkeyboardunifier_cloudInvalidate(s);return accepted;
}
