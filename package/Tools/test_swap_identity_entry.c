// C-compatible production adapters/previews, exact source extraction; fake I/O.
#define main STSIStandaloneFixtureMain
#include "test_swap_identity.c"
#undef main
#include <stdarg.h>
#include <errno.h>
#include "STLocalRepairCore.h"
typedef bool BOOL;typedef void NSString;
#define YES true
#define NO false
#define nil NULL
#define STLocateSwapSkipped 3
#include "KernelConstants.inc"
static Mock live;
static unsigned loads,forbidden;
static bool supported=true,loadOK=true,constantsOK=true;
static bool STPolicyCanceled(void){return cancelMock(&live);}
static bool STPolicyTargetSupported(void *reason){(void)reason;return supported;}
static bool STKernelLoadDetailed(NSString **error,STLocalCapIssue *issue){
 (void)error;loads++;if(issue)*issue=loadOK?(STLocalCapIssue){0}:(STLocalCapIssue){STLocalCapStageLibraryLoad,STLocalCapKindInitializationResult,-31};return loadOK;
}
static bool STKernelConstantsReadDetailed(STKernelConstants *c,NSString **error,STLocalCapIssue *issue){
 (void)error;memset(c,0,sizeof(*c));c->staticBase=base;c->kernelBase=base+live.slide;c->slide=live.slide;
 if(issue)*issue=constantsOK?(STLocalCapIssue){0}:(STLocalCapIssue){STLocalCapStageConstants,STLocalCapKindConstantsUnavailable,EPROTO};
 return constantsOK;
}
static bool STKernelReadBufferDetailed(uint64_t a,void *p,size_t n,int *result){bool ok=readMock(&live,a,p,n);if(result)*result=ok?0:-73;return ok;}
static int recordPrint(const char *format,...){(void)format;return 0;}
static int recordFilePrint(FILE *f,const char *format,...){(void)f;(void)format;return 0;}
static int recordPuts(const char *s){(void)s;return 0;}
#define printf recordPrint
#define fprintf recordFilePrint
#define puts recordPuts
static BOOL STLocPrepare(void){forbidden++;return false;}
static BOOL STLocSwapDerivedFiles(unsigned *v){(void)v;forbidden++;return false;}
static BOOL STLocFindSwapTriple(uint64_t *a,uint64_t *b,uint64_t *c,uint64_t *d,unsigned e){(void)a;(void)b;(void)c;(void)d;(void)e;forbidden++;return false;}
static BOOL STLocFindSwapConfig(uint64_t a,unsigned b,uint64_t *c,uint32_t *d,uint32_t *e){(void)a;(void)b;(void)c;(void)d;(void)e;forbidden++;return false;}
static const char *STLocSwapIssueText(void){forbidden++;return "forbidden";}
static BOOL STLocWrite64Inside(uint64_t a,uint64_t b){(void)a;(void)b;forbidden++;return false;}
static BOOL STLocRead64(uint64_t a,uint64_t *b){(void)a;(void)b;forbidden++;return false;}
static BOOL STLocRead(uint64_t a,void *p,size_t n){(void)a;(void)p;(void)n;forbidden++;return false;}
static BOOL STLocateWrite32(uint64_t a,uint32_t b){(void)a;(void)b;forbidden++;return false;}
#include "IdentityEntry.inc"
#undef printf
#undef fprintf
#undef puts
static void fresh(void){reset(&live);loads=forbidden=0;supported=loadOK=constantsOK=true;}
int main(int argc,char **argv) {
 CHECK(argc==3,"entry-args");load(argv[1],originalHeader,5808);load(argv[2],originalCode,2516);
 fresh();CHECK(STLocateSwapSetConfig(8,NO)==2&&loads==0&&live.reads==0,"entry-nondry-no-read");cases++;
 fresh();CHECK(STLocateSwapNoReclaim(NO)==2&&loads==0&&live.reads==0,"entry-nondry-no-reclaim");cases++;
 fresh();CHECK(STLocateSwapRestoreReclaim(NO)==2&&loads==0&&live.reads==0,"entry-nondry-no-restore");cases++;
 fresh();CHECK(STLocateSwapSetConfig(0,YES)==2&&loads==0,"entry-zero-range");CHECK(STLocateSwapSetConfig(33,YES)==2&&loads==0,"entry-large-range");cases+=2;
 fresh();CHECK(STLocateSwapSetConfig(8,YES)==0&&loads==1&&live.pairReads==2&&forbidden==0,"entry-exact-increase");cases++;
 fresh();CHECK(STLocateSwapSetConfig(5,YES)==0&&forbidden==0,"entry-equal");cases++;
 fresh();CHECK(STLocateSwapSetConfig(3,YES)==3&&forbidden==0,"entry-decrease-not-undo");cases++;
 fresh();put32(live.pair+4,9);CHECK(STLocateSwapSetConfig(8,YES)==3&&forbidden==0,"entry-over-active");cases++;
 fresh();CHECK(STLocateSwapNoReclaim(YES)==0&&forbidden==0,"entry-threshold-preview");cases++;
 fresh();CHECK(STLocateSwapRestoreReclaim(YES)==0&&forbidden==0,"entry-ratio-preview");cases++;
 fresh();put64(live.limits+8,UINT64_MAX);CHECK(STLocateSwapRestoreReclaim(YES)==2&&forbidden==0,"entry-ratio-overflow");cases++;
 fresh();supported=false;CHECK(STLocateSwapSetConfig(8,YES)==2&&loads==0&&live.reads==0,"entry-target-gate");cases++;
 fresh();live.canceled=true;CHECK(STLocateSwapSetConfig(8,YES)==2&&loads==0&&live.reads==0,"entry-cancel-before-load");cases++;
 fresh();loadOK=false;CHECK(STLocateSwapSetConfig(8,YES)==2&&live.reads==0&&forbidden==0,"entry-load-failed");cases++;
 fresh();constantsOK=false;CHECK(STLocateSwapSetConfig(8,YES)==2&&live.reads==0&&forbidden==0,"entry-constants-failed");cases++;
 fresh();live.failRead=1;CHECK(STLocateSwapSetConfig(8,YES)==2&&live.reads==1&&forbidden==0,"entry-read-no-fallback");cases++;
 fresh();live.changePair=1;CHECK(STLocateSwapSetConfig(8,YES)==2&&forbidden==0,"entry-changing-no-fallback");cases++;
 fresh();live.code[0]^=1;CHECK(STLocateSwapSetConfig(8,YES)==2&&forbidden==0,"entry-code-no-fallback");cases++;
 fresh();live.header[command(&live,0x1b,NULL)+8]^=1;CHECK(STLocateSwapSetConfig(8,YES)==2&&forbidden==0,"entry-uuid-no-fallback");cases++;
 STSIObservation observation;STLocalCapIssue issue;
 fresh();issue=(STLocalCapIssue){STLocalCapStageTarget,STLocalCapKindTargetGate,123};
 CHECK(STLocateSwapObserveDetailed(&observation,&issue)==STSIOK&&issue.stage==STLocalCapStageNone&&issue.kind==STLocalCapKindNone&&issue.code==0,"entry-success-clears-diagnostic");cases++;
 fresh();loadOK=false;CHECK(STLocateSwapObserveDetailed(&observation,&issue)==STSIReadFailed&&issue.stage==STLocalCapStageLibraryLoad&&issue.kind==STLocalCapKindInitializationResult&&issue.code==-31&&live.reads==0,"entry-load-diagnostic");cases++;
 fresh();constantsOK=false;CHECK(STLocateSwapObserveDetailed(&observation,&issue)==STSIReadFailed&&issue.stage==STLocalCapStageConstants&&issue.kind==STLocalCapKindConstantsUnavailable&&issue.code==EPROTO&&live.reads==0,"entry-constants-diagnostic");cases++;
 fresh();live.failRead=1;CHECK(STLocateSwapObserveDetailed(&observation,&issue)==STSIReadFailed&&issue.stage==STLocalCapStageKernelRead&&issue.kind==STLocalCapKindPrimitiveReadResult&&issue.code==-73&&live.reads==1,"entry-read-diagnostic");cases++;
 fresh();live.canceled=true;CHECK(STLocateSwapObserveDetailed(&observation,&issue)==STSICanceled&&issue.stage==STLocalCapStageCancellation&&issue.code==ECANCELED&&loads==0,"entry-cancel-diagnostic");cases++;
 fresh();live.code[0]^=1;CHECK(STLocateSwapObserveDetailed(&observation,&issue)==STSICodeMismatch&&issue.kind==STLocalCapKindIdentityRejected&&issue.code==STSICodeMismatch,"entry-identity-diagnostic");cases++;
 fresh();CHECK(STLocateSwapObserveDetailed(NULL,&issue)==STSIValues&&issue.kind==STLocalCapKindInvalidInput&&issue.code==EINVAL&&loads==0,"entry-null-diagnostic");cases++;
 fresh();CHECK(STLocateSwapObserve(&observation)==STSIOK&&loads==1,"entry-legacy-wrapper-preserved");cases++;
 printf("IDENTITY_ENTRY_PASS %u scenarios %u assertions; VERBATIM_ADAPTERS_FAKE_IO_LOGGING\n",cases,assertions);
 return 0;
}
