#include "LocalSystemKeyboardUnifierRime.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
static bool sink(void *c,const LKURimeRow *r){(void)c;(void)r;return true;}
int main(void){LKURimeStats s;FILE *f=tmpfile();assert(f);
 /* Empty lines must count even without emitted words; otherwise a malicious
    source can spin forever before a header. */
 for(unsigned i=0;i<1200001u;i++)assert(fputc('\n',f)!=EOF);
 rewind(f);assert(local_systemkeyboardunifier_rimeRead(f,"base",sink,NULL,&s)==LKU_RIME_LIMIT);
 assert(s.lines==1200001u&&s.rows==0&&s.bytes==1200001u);fclose(f);
 f=tmpfile();assert(f);char line[4096];memset(line,'x',sizeof(line));line[0]='#';line[sizeof(line)-1]='\n';
 for(unsigned i=0;i<6145u;i++)assert(fwrite(line,1,sizeof(line),f)==sizeof(line));
 rewind(f);assert(local_systemkeyboardunifier_rimeRead(f,"base",sink,NULL,&s)==LKU_RIME_LIMIT);
 assert(s.bytes==24u*1024u*1024u+1u&&s.rows==0);fclose(f);
 /* Portable Linux/macOS host-only read error, not a forced product bypass. */
 f=fopen("/dev/null","wb");assert(f);
 assert(local_systemkeyboardunifier_rimeRead(f,"base",sink,NULL,&s)==LKU_RIME_IO);fclose(f);
 puts("PASS Rime line cap, byte cap, and real stream read error; no output files retained");return 0;}
