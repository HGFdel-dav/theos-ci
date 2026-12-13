#include "LocalSystemKeyboardUnifierRime.h"
#include <string.h>

/* Decode complete Unicode scalar sequences, not just plausible leading bytes. */
static bool local_systemkeyboardunifier_utf8(const unsigned char *p) {
 while(*p) {
  unsigned c=*p++;
  if(c<128){if((c<32&&c!=9)||c==127)return false;continue;}
  if(c<194||c>244)return false;
  unsigned n=c<224?1:c<240?2:3;
  if((c==224&&*p<160)||(c==237&&*p>=160)||(c==240&&*p<144)||(c==244&&*p>=144))return false;
  while(n--){if((*p&192)!=128)return false;p++;}
 }
 return true;
}
static bool local_systemkeyboardunifier_reading(const char *p) {
 unsigned n=0;
 for(;*p;p++) {
  if(*p==' '){if(!n)return false;n=0;continue;}
  if(*p<'a'||*p>'z'||++n>8)return false;
 }
 return n!=0;
}
static bool local_systemkeyboardunifier_rimeRow(char *line,bool weightOnly,LKURimeRow *r) {
 char *second=strchr(line,'\t'),*w=NULL;
 if(second){
  *second++=0;
  if(weightOnly)w=second;
  else {
   w=strchr(second,'\t');if(w)*w++=0;
   if(!local_systemkeyboardunifier_reading(second))return false;
   r->reading=second;
  }
 } else if(weightOnly)return false;
 if(!*line||strlen(line)>512||strchr(line,' '))return false;
 r->word=line;
 if(w){
  if(!*w)return false;
  for(;*w;w++){
   if(*w<'0'||*w>'9')return false;
   uint32_t d=(uint32_t)(*w-'0');
   if(r->weight>(UINT32_MAX-d)/10)return false;
   r->weight=r->weight*10+d;
  }
  r->weighted=true;
 }
 return true;
}
LKURimeStatus local_systemkeyboardunifier_rimeRead(FILE *in,const char *expectedName,LKURimeSink sink,void *context,LKURimeStats *stats) {
 if(!stats)return LKU_RIME_BAD;
 *stats=(LKURimeStats){0};
 if(!in||!expectedName||!sink)return LKU_RIME_BAD;
 static const char *const names[]={"8105","41448","base","ext","tencent","others"};
 bool known=false;
 for(unsigned i=0;i<sizeof(names)/sizeof(*names);i++)if(!strcmp(names[i],expectedName))known=true;
 if(!known)return LKU_RIME_BAD;
 const bool tencent=!strcmp(expectedName,"tencent");
 bool header=false,named=false,data=false,version=false,sorted=false;
 unsigned columns=0;
 char buf[4097];size_t n=0;
 for(;;){
  int ch=fgetc(in);
  if(ch==EOF){
   if(ferror(in))return LKU_RIME_IO;
   if(n||!data||!stats->rows)return LKU_RIME_BAD;
   return LKU_RIME_OK;
  }
  if(++stats->bytes>24u*1024u*1024u)return LKU_RIME_LIMIT;
  if(ch==0)return LKU_RIME_BAD;
  if(ch!='\n'){
   if(n==sizeof(buf)-1)return LKU_RIME_LIMIT;
   buf[n++]=(char)ch;continue;
  }
  if(++stats->lines>1200000u)return LKU_RIME_LIMIT;
  if(n&&buf[n-1]=='\r')n--;
  buf[n]=0;n=0;
  if(!local_systemkeyboardunifier_utf8((const unsigned char *)buf))return LKU_RIME_BAD;
  char *line=buf;
  if(stats->lines==1&&!strncmp(line,"\xef\xbb\xbf",3))line+=3;
  if(!*line||*line=='#')continue;
  if(!data){
   if(!header){if(strcmp(line,"---"))return LKU_RIME_BAD;header=true;continue;}
   if(!strncmp(line,"name: ",6)&&!named&&!strcmp(line+6,expectedName)){named=true;continue;}
   if(!strncmp(line,"version: ",9)&&line[9]&&!version){version=true;continue;}
   if(!strcmp(line,"sort: by_weight")&&!sorted){sorted=true;continue;}
   if(tencent&&columns==0&&!strcmp(line,"columns:")){columns=1;continue;}
   if(columns==1&&!strcmp(line,"  - text")){columns=2;continue;}
   if(columns==2&&!strcmp(line,"  - weight")){columns=3;continue;}
   if(!strcmp(line,"...")&&named&&version&&sorted&&columns==(tencent?3u:0u)){data=true;continue;}
   return LKU_RIME_BAD;
  }
  LKURimeRow row={0};
  if(!strcmp(line,"---")||!strcmp(line,"...")||!local_systemkeyboardunifier_rimeRow(line,tencent,&row))return LKU_RIME_BAD;
  if(!sink(context,&row))return LKU_RIME_CANCEL;
  stats->rows++;stats->unresolved+=!row.reading;stats->weighted+=row.weighted;
 }
}
