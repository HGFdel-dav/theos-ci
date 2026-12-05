// Host C harness; official bytes are data, every external read is substituted.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "STSwapIdentityCore.h"
static unsigned assertions,cases;
#define CHECK(x,label) do{assertions++;if(!(x)){fprintf(stderr,"IDENTITY_FAIL %s\n",label);exit(71);}}while(0)
static uint8_t originalHeader[5808],originalCode[2516];
static const uint64_t functionVA[5]={0xfffffff007bebdf4ULL,0xfffffff007beee28ULL,0xfffffff007bed638ULL,0xfffffff007bed920ULL,0xfffffff007beef0cULL};
static const size_t functionSize[5]={772,28,744,904,68};
static const uint64_t base=0xfffffff007004000ULL,config=0xfffffff009ceed00ULL,threshold=0xfffffff009ceed80ULL;
typedef struct {
    uint8_t header[5808],code[2516],pair[8],limits[32];
    uint64_t slide;unsigned reads,failRead,cancelAfterRead,pairReads,limitReads;
    int changePair,changeLimits;bool canceled,rangeBad;
} Mock;
static void put32(uint8_t *p,uint32_t n){for(int i=0;i<4;i++)p[i]=(uint8_t)(n>>(8*i));}
static void put64(uint8_t *p,uint64_t n){for(int i=0;i<8;i++)p[i]=(uint8_t)(n>>(8*i));}
static uint64_t get64(const uint8_t *p){uint64_t n=0;for(int i=0;i<8;i++)n|=(uint64_t)p[i]<<(8*i);return n;}
static void reset(Mock *m) {
    memset(m,0,sizeof(*m));memcpy(m->header,originalHeader,5808);memcpy(m->code,originalCode,2516);
    m->slide=0x21000000;m->cancelAfterRead=UINT_MAX;
    put32(m->pair,5);put32(m->pair+4,1);
    put64(m->limits,65536);put64(m->limits+8,1024);put64(m->limits+16,3481);put64(m->limits+24,2662);
}
static size_t command(Mock *m,uint32_t kind,const char *name) {
    size_t at=32;for(int i=0;i<26;i++) {
        uint32_t k=STSIU32(m->header+at),n=STSIU32(m->header+at+4);
        if(k==kind&&(!name||!strncmp((char *)m->header+at+8,name,16)))return at;
        at+=n;
    }return 0;
}
static bool copyRange(uint64_t a,uint64_t start,size_t len,const void *from,void *to,size_t n) {
    if(a<start||n>len||a-start>len-n)return false;
    memcpy(to,(const uint8_t *)from+(size_t)(a-start),n);return true;
}
static bool readMock(void *ctx,uint64_t a,void *to,size_t n) {
    Mock *m=ctx;m->reads++;
    if(m->reads==m->failRead)return false;
    if(!n||n>4096||((a&4095)+n)>4096){m->rangeBad=true;return false;}
    if(copyRange(a,base+m->slide,5808,m->header,to,n))return true;
    size_t offset=0;
    for(int i=0;i<5;i++) {
        if(copyRange(a,functionVA[i]+m->slide,functionSize[i],m->code+offset,to,n))return true;
        offset+=functionSize[i];
    }
    if(a==config+m->slide&&n==8) {
        m->pairReads++;if(m->pairReads==2&&m->changePair)put32(m->pair+(m->changePair==1?0:4),3);
        memcpy(to,m->pair,n);return true;
    }
    if(a==threshold+m->slide&&n==32) {
        m->limitReads++;if(m->limitReads==2&&m->changeLimits)m->limits[(m->changeLimits-1)*8]^=1;
        memcpy(to,m->limits,n);return true;
    }
    m->rangeBad=true;return false;
}
static bool cancelMock(void *ctx){Mock *m=ctx;return m->canceled||m->reads>=m->cancelAfterRead;}
static STSIObservation observe(Mock *m,STSIState expected,const char *label) {
    STSIObservation out;memset(&out,0xa5,sizeof(out));STSIOps ops={readMock,cancelMock,m};
    STSIState s=STSIObserve(true,base,base+m->slide,m->slide,&ops,&out);
    CHECK(s==expected,label);CHECK(!m->rangeBad,"no-outside-read");
    if(s!=STSIOK){STSIObservation empty={0};CHECK(!memcmp(&out,&empty,sizeof(out)),"failure-leaves-no-result");}
    cases++;return out;
}
static void load(const char *path,void *to,size_t size) {
    FILE *f=fopen(path,"rb");CHECK(f!=NULL,"fixture-open");CHECK(fread(to,1,size,f)==size,"fixture-length");CHECK(fgetc(f)==EOF,"fixture-no-extra");fclose(f);
}
int main(int argc,char **argv) {
    CHECK(argc==3,"args");load(argv[1],originalHeader,5808);load(argv[2],originalCode,2516);
    Mock m;reset(&m);STSIObservation o=observe(&m,STSIOK,"official-good");unsigned normalReads=m.reads;
    CHECK(o.configRaw==5&&o.configEffective==5&&o.active==1,"independent-live-count");
    CHECK(o.configAddress==config+m.slide&&o.activeAddress==config+m.slide+4,"slide-once");
    CHECK(o.hiwater==1024&&o.reclaim==3481&&o.minimum==2662&&o.initialHiwater==1024&&o.initialReclaim==3481&&o.initialMinimum==2662,"initial-ratios-official");
    CHECK(o.initialReclaim==o.hiwater*34/10&&o.initialMinimum==o.hiwater*26/10,"original-equivalent-when-divisible");
    reset(&m);put64(m.limits,65537);o=observe(&m,STSIOK,"nondividing-chunk");
    CHECK(o.initialHiwater==1023&&o.initialReclaim==3479&&o.initialMinimum==2661,"initial-floor-at-correct-stage");
    CHECK(o.initialReclaim!=o.initialHiwater*34/10,"not-unconditional-original-equivalence");
    reset(&m);put64(m.limits,1);o=observe(&m,STSIOK,"w-register-arithmetic");
    CHECK(o.initialReclaim==228170137&&o.initialMinimum==174483046,"w-register-results");
    reset(&m);m.slide=0;observe(&m,STSIOK,"zero-slide");
    reset(&m);for(size_t p=32;p<5808;p+=STSIU32(m.header+p+4))if(STSIU32(m.header+p)==0x19)put64(m.header+p+24,get64(m.header+p+24)+m.slide);
    o=observe(&m,STSIOK,"already-slid-header");CHECK(o.activeAddress==config+m.slide+4,"no-double-slide");
    reset(&m);put64(m.header+command(&m,0x19,"__DATA")+24,0xfffffff009c54000ULL+m.slide);observe(&m,STSILayout,"mixed-slide-refused");
    reset(&m);STSIOps ops={readMock,cancelMock,&m};memset(&o,0xa5,sizeof(o));CHECK(STSIObserve(false,base,base+m.slide,m.slide,&ops,&o)==STSITarget&&m.reads==0,"target-no-read");cases++;
    CHECK(STSIObserve(true,base+0x4000,base+m.slide,m.slide,&ops,&o)==STSIBase&&m.reads==0,"base-no-read");cases++;
    CHECK(STSIObserve(true,base,base+m.slide+4,m.slide,&ops,&o)==STSIBase&&m.reads==0,"base-sum");cases++;
    reset(&m);m.slide=4;observe(&m,STSIBase,"unaligned-slide");
    reset(&m);m.slide=UINT64_MAX;observe(&m,STSIBase,"overflow-slide");
    for(unsigned at=0;at<24;at+=4){reset(&m);m.header[at]^=1;observe(&m,STSIHeader,"header-fields");}
    reset(&m);m.header[command(&m,0x1b,NULL)+8]^=1;observe(&m,STSIUUID,"uuid-mismatch");
    reset(&m);put32(m.header+36,0);observe(&m,STSIHeader,"zero-command");
    reset(&m);put32(m.header+36,5808);observe(&m,STSIHeader,"oversized-command");
    for(unsigned at=24;at<=64;at+=4){reset(&m);m.header[command(&m,0x19,"__DATA")+at]^=1;observe(&m,STSILayout,"data-layout-fields");}
    reset(&m);memcpy(m.header+command(&m,0x19,"__DATA")+8,"__TEXT",7);observe(&m,STSILayout,"duplicate-segment");
    reset(&m);put32(m.header+command(&m,0x1b,NULL),0x99);observe(&m,STSILayout,"missing-uuid");
    size_t offset=0;for(int i=0;i<5;i++){reset(&m);m.code[offset]^=1;observe(&m,STSICodeMismatch,"code-mismatch");offset+=functionSize[i];}
    for(unsigned i=1;i<=normalReads;i++){reset(&m);m.failRead=i;observe(&m,STSIReadFailed,"every-read-failure");CHECK(m.reads==i,"no-read-retry");}
    for(unsigned i=0;i<=normalReads;i++){reset(&m);m.cancelAfterRead=i;observe(&m,STSICanceled,"every-read-cancel");CHECK(m.reads==i,"cancel-stop");}
    for(int i=1;i<=2;i++){reset(&m);m.changePair=i;observe(&m,STSIChanged,"count-changed");}
    for(int i=1;i<=4;i++){reset(&m);m.changeLimits=i;observe(&m,STSIChanged,"threshold-changed");}
    reset(&m);put32(m.pair,0);o=observe(&m,STSIOK,"zero-config-raw");CHECK(o.configRaw==0&&o.configEffective==5,"getter-only-fallback");
    reset(&m);put32(m.pair+4,7);o=observe(&m,STSIOK,"over-config-observed");CHECK(o.active==7&&o.overConfigured,"over-config-not-hidden");
    reset(&m);put32(m.pair+4,0);o=observe(&m,STSIOK,"actual-zero");CHECK(o.active==0,"zero-only-actual");
    reset(&m);put32(m.pair,0xffffffff);observe(&m,STSIValues,"negative-config");
    reset(&m);put32(m.pair+4,0xffffffff);observe(&m,STSIValues,"negative-active");
    reset(&m);put64(m.limits,0);observe(&m,STSIValues,"zero-segment");
    reset(&m);put64(m.limits,UINT64_MAX);observe(&m,STSIValues,"huge-segment");
    reset(&m);put64(m.limits+16,UINT64_MAX);put64(m.limits+24,UINT64_MAX);o=observe(&m,STSIOK,"modified-thresholds-observe");CHECK(o.reclaim==UINT64_MAX&&o.minimum==UINT64_MAX,"no-clamp");
    m.code[0]^=1;observe(&m,STSICodeMismatch,"no-stale-cache");
    printf("IDENTITY_PASS %u scenarios %u assertions; REAL_READ_CORE_FAKE_IO OFFICIAL_DATA_ONLY\n",cases,assertions);
    return 0;
}
