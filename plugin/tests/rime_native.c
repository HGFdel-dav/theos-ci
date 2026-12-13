#include "LocalSystemKeyboardUnifierRime.h"
#include <assert.h>
#include <string.h>
#define BASE "---\nname: base\nversion: 1\nsort: by_weight\n...\n"
#define TX "---\nname: tencent\nversion: 1\nsort: by_weight\ncolumns:\n  - text\n  - weight\n...\n"
static bool accept(void *p,const LKURimeRow *r) {
 assert(r->word&&*r->word);
 if(p){unsigned *n=p;(*n)++;
  if(!strcmp(r->word,"你好"))assert(!strcmp(r->reading,"ni hao")&&r->weighted&&r->weight==5);
  if(!strcmp(r->word,"合并"))assert(!r->reading&&r->weighted&&r->weight==100);
  if(!strcmp(r->word,"𠮷"))assert(!r->weighted&&!strcmp(r->reading,"ji"));
 }
 return true;
}
static bool cancel(void *p,const LKURimeRow *r){(void)p;(void)r;return false;}
static LKURimeStats stats;
static LKURimeStatus test(const char *data,size_t n,const char *name,LKURimeSink sink){
 FILE *f=tmpfile();assert(f);assert(fwrite(data,1,n,f)==n);rewind(f);unsigned count=0;
 LKURimeStatus status=local_systemkeyboardunifier_rimeRead(f,name,sink,&count,&stats);
 assert(count==stats.rows);fclose(f);return status;
}
#define TRY(x) test(x,sizeof(x)-1,"base",accept)
int main(int argc,char **argv){
 if(argc==2){LKURimeStatus result=local_systemkeyboardunifier_rimeRead(stdin,argv[1],accept,NULL,&stats);
  printf("%u %u %u %u %llu\n",stats.lines,stats.rows,stats.unresolved,stats.weighted,(unsigned long long)stats.bytes);return result;}
 unsigned g=0;
 assert(TRY("# ...\n" BASE "你好\tni hao\t5\n𠮷\tji\n一个词\n")==LKU_RIME_OK&&stats.rows==3&&stats.unresolved==1&&stats.weighted==1);g++;
 const char tx[]=TX "合并\t100\n";
 assert(test(tx,sizeof(tx)-1,"tencent",accept)==LKU_RIME_OK&&stats.unresolved==1&&stats.weighted==1);g++;
 assert(TRY(tx)==LKU_RIME_BAD&&TRY(BASE "词\t100\n")==LKU_RIME_BAD);g++;
 assert(TRY(BASE "词\tci\t4294967296\n")==LKU_RIME_BAD&&TRY(BASE "词\tci\t4294967295\n")==LKU_RIME_OK);g++;
 assert(TRY(BASE "词\tci\t-1\n")==LKU_RIME_BAD&&TRY(BASE "词\tci\t1\t2\n")==LKU_RIME_BAD);g++;
 assert(TRY(BASE "\xc0\x80\n")==LKU_RIME_BAD&&TRY(BASE "\xed\xa0\x80\n")==LKU_RIME_BAD&&TRY(BASE "\xf4\x90\x80\x80\n")==LKU_RIME_BAD);g++;
 assert(TRY(BASE "词\0语\n")==LKU_RIME_BAD&&TRY(BASE "词\tci")==LKU_RIME_BAD);g++;
 assert(TRY(BASE "词\tci  yu\n")==LKU_RIME_BAD&&TRY(BASE "词\t\n")==LKU_RIME_BAD);g++;
 assert(TRY(BASE "# only comment\n")==LKU_RIME_BAD&&TRY("not a header\n")==LKU_RIME_BAD);g++;
 assert(TRY("\xef\xbb\xbf" BASE "词\tci\r\n")==LKU_RIME_OK);g++;
 assert(test(tx,sizeof(tx)-1,"tencent",cancel)==LKU_RIME_CANCEL&&stats.rows==0);g++;
 char huge[4100];memset(huge,'a',sizeof(huge));assert(test(huge,sizeof(huge),"base",accept)==LKU_RIME_LIMIT);g++;
 assert(TRY(BASE "好\thao\n坏\t+\n")==LKU_RIME_BAD&&stats.rows==1);g++;
 assert(TRY(BASE "好\thao\n词\tci")==LKU_RIME_BAD&&stats.rows==1);g++;
 printf("PASS Rime %u scenario groups; source parsing only\n",g);return 0;
}
