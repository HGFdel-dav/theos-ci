#include <assert.h>
#include <stdio.h>
#include <string.h>
#include "PXActivityDiagnosticPolicy.h"

static unsigned group(const char *s) {
    uint16_t u[64] = {0};
    size_t n = strlen(s);
    assert(n <= 64);
    for (size_t i=0;i<n;i++) u[i]=(unsigned char)s[i];
    return PXVADClassify(u,n);
}
static void order(unsigned a,unsigned b,unsigned c) {
    PXVADBudget q = {0};
    unsigned order[] = {0,a,b,c,4};
    for (unsigned i=0;i<5;i++) {
        unsigned g=order[i];
        assert(PXVADTake(&q,g,0,true,0));
        assert(PXVADTake(&q,g,7,false,0));
        assert(PXVADTake(&q,g,1,false,0));
        assert(!PXVADTake(&q,g,1,false,0.999));
        assert(!PXVADTake(&q,g,0,false,0.5));
    }
    for (unsigned i=0;i<5;i++) {
        unsigned g=order[4-i];
        assert(PXVADTake(&q,g,1,false,1)==(g!=4));
        assert(!PXVADTake(&q,g,7,false,4.99));
        assert(PXVADTake(&q,g,2,false,5)==(g!=4));
        assert(!PXVADTake(&q,g,0,true,9.99));
        assert(PXVADTake(&q,g,0,true,10));
        assert(PXVADTake(&q,g,1,false,10));
    }
}
int main(void) {
    assert(group("m.qidian.QDReaderAppStore")==1);
    assert(group("M.QIDIAN.QDREADERAPPSTORE")==1);
    assert(group("com.jingyao.EasyBike")==2);
    assert(group("COM.TENCENT.MQQ")==3);
    assert(group("com.tencent.mqq.share")==4);
    assert(group("com.tencent.mq")==4);
    assert(group("Xcom.jingyao.easybike")==4);
    assert(group("unrelated")==4);
    assert(group("")==0 && PXVADClassify(NULL,3)==0);
    uint16_t u[] = {'c','o','m','.','t','e','n','c','e','n','t','.','m','q','q',0,'a'};
    assert(PXVADClassify(u,17)==4 && PXVADClassify(u,16)==4);
    u[0]=0xff43;assert(PXVADClassify(u,15)==4);
    for (unsigned a=1;a<4;a++) for (unsigned b=1;b<4;b++) if (a!=b) order(a,b,6-a-b);
    PXVADBudget q={0};
    assert(!PXVADTake(NULL,0,0,0,0) && !PXVADTake(&q,5,0,0,0));
    assert(!PXVADTake(&q,0,9,0,0) && !PXVADTake(&q,0,1,1,0));
    assert(!PXVADTake(&q,0,1,0,-1) && !PXVADTake(&q,0,1,0,NAN));
    assert(!PXVADTake(&q,0,1,0,INFINITY));
    unsigned hit[5]={0};
    for (unsigned ms=0;ms<60000;ms++) for (unsigned g=0;g<5;g++)
        hit[g]+=PXVADTake(&q,g,1,false,ms/1000.0);
    assert(hit[0]==60 && hit[1]==60 && hit[2]==60 && hit[3]==60 && hit[4]==6);
    puts("PASS 6 orders; 300000 initial failures; 60 60 60 60 6");
}
