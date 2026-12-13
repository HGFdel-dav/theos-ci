#include "LocalSystemKeyboardUnifierCloudCore.h"
#include <string.h>
size_t local_systemkeyboardunifier_normalizePinyin(const uint16_t *in,size_t n,char *out,size_t cap){
 if(!in||!out||!cap)return 0;
 out[0]=0;
 if(!n||n>128)return 0;
 char tmp[97];size_t used=0;
 for(size_t i=0;i<n;i++){
  uint16_t c=in[i];if(c==32||c==39||c==0x2019)continue;
  if(c>='A'&&c<='Z')c+=(uint16_t)('a'-'A');
  if(c==0xfc||c==0xdc)c='v';
  if(c<'a'||c>'z'||used==96)return 0;
  tmp[used++]=(char)c;
 }
 if(!used||used+1>cap)return 0;
 memcpy(out,tmp,used);out[used]=0;return used;
}
size_t local_systemkeyboardunifier_sogouRequest(const char *query,size_t n,uint8_t *out,size_t cap){
 if(!query||!out||!n||n>96||cap<n+10)return 0;
 for(size_t i=0;i<n;i++)if(query[i]<'a'||query[i]>'z')return 0;
 /* Documented by sample 0x61a0..0x6240, not a live-service claim. */
 uint8_t header[9]={(uint8_t)(n+10),0,5,0,0,0,0,1,(uint8_t)n};
 memcpy(out,header,9);memcpy(out+9,query,n);
 uint8_t sum=0;for(size_t i=0;i<n+9;i++)sum^=out[i];out[n+9]=sum;return n+10;
}
static bool local_systemkeyboardunifier_control(uint16_t c){return c<32||(c>=0x7f&&c<=0x9f);}
static bool local_systemkeyboardunifier_space(uint16_t c){return c==32||c==0xa0||c==0x1680||(c>=0x2000&&c<=0x200a)||c==0x2028||c==0x2029||c==0x202f||c==0x205f||c==0x3000;}
bool local_systemkeyboardunifier_sogouWord(const uint8_t *data,size_t size,uint16_t *out,size_t cap,size_t *units){
 if(units)*units=0;
 if(!data||!out||!units||size<24||size>65536)return false;
 size_t count=(size_t)data[18]|((size_t)data[19]<<8);
 size_t n=(size_t)data[20]|((size_t)data[21]<<8);
 if(count<1||count>32||!n||n>256||(n&1)||n>size-22||n/2>cap)return false;
 uint16_t tmp[128];bool any=false;
 for(size_t i=0;i<n/2;i++){
  uint16_t c=(uint16_t)((unsigned)data[22+2*i]|((unsigned)data[23+2*i]<<8));
  if(local_systemkeyboardunifier_control(c))return false;
  tmp[i]=c;if(!local_systemkeyboardunifier_space(c))any=true;
 }
 for(size_t i=0;i<n/2;i++){
  uint16_t c=tmp[i];
  if(c>=0xd800&&c<=0xdbff){if(++i>=n/2||tmp[i]<0xdc00||tmp[i]>0xdfff)return false;}
  else if(c>=0xdc00&&c<=0xdfff)return false;
 }
 if(!any)return false;
 memcpy(out,tmp,n);*units=n/2;return true;
}
void local_systemkeyboardunifier_cloudCancel(LKUCloudGate *g){if(g){g->active=false;g->pending=0;}}
uint64_t local_systemkeyboardunifier_cloudBegin(LKUCloudGate *g,uint64_t field,uint64_t layout,uint64_t settings,bool secure,bool enabled){
 if(!g)return 0;
 local_systemkeyboardunifier_cloudCancel(g);
 if(!field||!layout||!settings||secure||!enabled||g->next==UINT64_MAX)return 0;
 g->pending=++g->next;g->field=field;g->layout=layout;g->settings=settings;g->active=true;return g->pending;
}
bool local_systemkeyboardunifier_cloudAccept(LKUCloudGate *g,uint64_t token,uint64_t field,uint64_t layout,uint64_t settings,bool secure,bool enabled){
 if(!g||!g->active||!token||token!=g->pending)return false;
 bool accepted=!secure&&enabled&&field==g->field&&layout==g->layout&&settings==g->settings;
 local_systemkeyboardunifier_cloudCancel(g);return accepted;
}
