/* Host C harness: ONLY byte reads, segment metadata and cancellation are fake.
 * Scanner and estimator are extracted verbatim from production STLocate.m. */
#include <stdint.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
typedef bool BOOL;
#define YES true
#define NO false
#define MIN(a,b) ((a)<(b)?(a):(b))
typedef struct { char name[17];uint64_t start,size; } STLocSegment;
static STLocSegment gSegments[40];static int gSegmentCount;
static unsigned long gChunksRead,gChunksFailed;
#define B UINT64_C(0x100000)
#define SZ 0x24000
static uint8_t image[2][SZ];
static unsigned reads,cancelAfter;static BOOL canceled,faultSmall,changeTriple,changePair;
static uint64_t fault,taddr,paddr;static unsigned pairReads;
static BOOL STPolicyCanceled(void){return canceled||(cancelAfter&&reads>=cancelAfter);}
static void setbytes(uint64_t address,const void *v,size_t n) {
    unsigned slot=(address>=B+0x40000)?1:0;uint64_t off=address-(B+slot*0x40000);
    if(off>SZ||n>SZ-off)abort();
    memcpy(image[slot]+off,v,n);
}
static BOOL STLocRead(uint64_t address,void *buffer,size_t size) {
    reads++;
    if(fault&&address<=fault&&fault-address<size&&(!faultSmall||size==8))return NO;
    if(changeTriple&&address==taddr&&size==24){uint64_t changed=128;setbytes(address,&changed,8);}
    if(address==paddr&&size==8&&++pairReads==2&&changePair){uint32_t changed=6;setbytes(address,&changed,4);}
    for(unsigned i=0;i<2;i++) {
        uint64_t start=B+i*0x40000;
        if(address>=start&&address-start<=SZ&&size<=SZ-(address-start)) {memcpy(buffer,image[i]+(address-start),size);return YES;}
    }
    return NO;
}
#include "SwapScan.inc"
static unsigned assertions,cases;
#define T(v,label) do{assertions++;if(!(v)){fprintf(stderr,"SWAP_SCAN_FAIL %s\n",label);return 71;}}while(0)
static void reset(void) {
    memset(image,0xff,sizeof(image));memset(gSegments,0,sizeof(gSegments));
    strcpy(gSegments[0].name,"__DATA_CONST");gSegments[0].start=B;gSegments[0].size=SZ;gSegmentCount=1;
    reads=cancelAfter=pairReads=0;fault=taddr=paddr=0;
    canceled=faultSmall=changeTriple=changePair=NO;gChunksRead=gChunksFailed=0;
}
static void candidate(uint64_t a,uint64_t p,uint32_t count) {
    uint64_t triple[3]={64,64*34/10,64*26/10};uint32_t pair[2]={5,count};
    setbytes(a,triple,sizeof(triple));setbytes(p,pair,sizeof(pair));taddr=a;paddr=p;
}
static BOOL scan(unsigned count){return STLocFindSwapTriple(NULL,NULL,NULL,NULL,count);}
static int tests(void) {
    reset();candidate(B+0x3000,B+0x2f70,1);uint64_t a=0,b=0,c=0,address=0;
    T(STLocFindSwapTriple(&address,&a,&b,&c,1)&&address==B+0x3000&&a==64&&b==217&&c==166,"single");
    T(gSwapIssue==STLocSwapOK&&strstr(STLocSwapIssueText(),"unverified"),"not-identity-proof");cases++;
    candidate(B+0x13000,B+0x12f70,1);T(!scan(1)&&gSwapIssue==STLocSwapAmbiguous,"second-candidate-no-cache");cases++;
    reset();candidate(B+0x3000,B+0x2f70,1);strcpy(gSegments[1].name,"__DATA_CONST");gSegments[1].start=B+0x40000;gSegments[1].size=SZ;gSegmentCount=2;
    candidate(B+0x43000,B+0x42f70,1);T(!scan(1)&&gSwapIssue==STLocSwapAmbiguous,"all-data-segments");cases++;
    reset();candidate(B+0x3000,B+0x2f70,1);uint32_t pair[2]={7,1};setbytes(B+0x3100,pair,8);
    T(!scan(1)&&gSwapIssue==STLocSwapAmbiguous,"multiple-pairs");cases++;
    reset();candidate(B+0x10000-8,B+0xff00,1);T(scan(1),"chunk-overlap-once");cases++;
    reset();candidate(B+8,B+0x80,1);T(scan(1),"window-clipped-to-data");cases++;
    reset();candidate(B+0x3000,B+0x2f70,0);T(scan(0),"zero-count-no-self-pair");cases++;
    reset();T(!scan(1)&&gSwapIssue==STLocSwapNotFound,"not-found");cases++;
    reset();candidate(B+0x3000,B+0x2f70,1);fault=B+0x21000;
    T(!scan(1)&&gSwapIssue==STLocSwapReadFailed,"late-read-fails-closed");cases++;
    reset();candidate(B+0x3000,B+0x2f70,1);fault=B+0x2200;faultSmall=YES;
    T(!scan(1)&&gSwapIssue==STLocSwapReadFailed,"pair-read-fails-closed");cases++;
    reset();candidate(B+0x3000,B+0x2f70,1);canceled=YES;
    T(!scan(1)&&gSwapIssue==STLocSwapCanceled&&!reads,"cancel-before-read");cases++;
    reset();candidate(B+0x3000,B+0x2f70,1);cancelAfter=20;
    T(!scan(1)&&gSwapIssue==STLocSwapCanceled,"cancel-in-scan");cases++;
    reset();candidate(B+0x3000,B+0x2f70,1);changeTriple=YES;
    T(!scan(1)&&gSwapIssue==STLocSwapChanged,"triple-readback-changed");cases++;
    reset();candidate(B+0x3000,B+0x2f70,1);changePair=YES;
    T(!scan(1)&&gSwapIssue==STLocSwapChanged,"pair-readback-changed");cases++;
    reset();gSegments[0].start=UINT64_MAX-4;gSegments[0].size=20;
    T(!scan(1)&&gSwapIssue==STLocSwapBadSegments&&!reads,"segment-overflow");cases++;
    reset();gSegments[1]=gSegments[0];gSegmentCount=2;
    T(!scan(1)&&gSwapIssue==STLocSwapBadSegments&&!reads,"segment-overlap");cases++;
    reset();strcpy(gSegments[0].name,"__TEXT");T(!scan(1)&&!reads,"text-not-data");cases++;
    reset();T(!scan(65)&&!reads,"count-bound");cases++;
    reset();candidate(B+0x3000,B+0x2f70,1);uint64_t open[2]={UINT64_MAX,UINT64_MAX};setbytes(B+0x3008,open,16);
    T(scan(1),"original-open-shape");cases++;
    reset();candidate(B+0x3000,B+0x2f70,1);T(!scan(2),"count-mismatch");cases++;
    unsigned files=99;
    T(!STLocSwapCountFromBytes(NO,0,0,&files)&&files==99,"missing-not-zero");
    T(STLocSwapCountFromBytes(YES,0,0,&files)&&files==0,"observed-zero");
    T(!STLocSwapCountFromBytes(YES,128ull<<20,0,&files),"no-size-fallback");
    T(STLocSwapCountFromBytes(YES,128ull<<20,64ull<<20,&files)&&files==2,"measured-small-estimate");
    T(STLocSwapCountFromBytes(YES,128ull<<20,128ull<<20,&files)&&files==1,"measured-large-estimate");
    T(!STLocSwapCountFromBytes(YES,129ull<<20,128ull<<20,&files),"no-round-up");
    T(!STLocSwapCountFromBytes(YES,UINT64_MAX,128ull<<20,&files),"estimate-overflow");
    T(!STLocSwapCountFromBytes(YES,128ull<<20,32ull<<20,&files),"unsupported-size");
    T(!STLocSwapCountFromBytes(YES,0,0,NULL),"mandatory-count-output");cases++;
    printf("SWAP_SCAN_PASS %u cases %u assertions REAL_PRODUCTION_FAKE_READS\n",cases,assertions);return 0;
}
int main(void){return tests();}
