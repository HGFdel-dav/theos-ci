#include "DYYYCarrierEvidencePolicy.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static unsigned count;
#define C(x) do{++count;if(!(x)){fprintf(stderr,"FAIL line%d %s\n",__LINE__,#x);return 1;}}while(0)
static int eq(const char*a,const char*b){return a&&b&&!strcmp(a,b);}
int main(void){
 C(DYYYCEGateReason(1,0,0,1,1,1,0)==NULL);
 C(DYYYCEGateReason(1,0,0,1,1,1,240)==NULL);
 C(eq(DYYYCEGateReason(0,0,0,1,1,1,0),"off-main"));
 C(eq(DYYYCEGateReason(1,1,0,1,1,1,0),"reentrant"));
 C(eq(DYYYCEGateReason(1,0,1,1,1,1,0),"reentrant"));
 C(eq(DYYYCEGateReason(1,0,0,0,1,1,0),"disabled"));
 C(eq(DYYYCEGateReason(1,0,0,1,0,1,0),"disabled"));
 C(eq(DYYYCEGateReason(1,0,0,1,1,0,0),"disabled"));
 C(eq(DYYYCEGateReason(1,0,0,1,1,1,240.01),"time-limit"));
 C(eq(DYYYCEGateReason(1,0,0,1,1,1,NAN),"time-limit"));
 C(eq(DYYYCEGateReason(1,0,0,1,1,1,INFINITY),"time-limit"));
 C(eq(DYYYCEGateReason(1,0,0,1,1,1,-1),"time-limit"));
 DYYYCEBudget b={0};C(eq(DYYYCEBudgetReason(NULL,DYYYCEKindTree),"bad-kind"));
 C(eq(DYYYCEBudgetReason(&b,(DYYYCEKind)-1),"bad-kind"));
 C(eq(DYYYCEBudgetReason(&b,DYYYCEKindCount),"bad-kind"));
 C(!DYYYCEPartSizeAllowed(0));C(DYYYCEPartSizeAllowed(1));C(DYYYCEPartSizeAllowed(65536));C(!DYYYCEPartSizeAllowed(65537));
 C(eq(DYYYCEBatchReason(&b,DYYYCEKindTree,0),"part-limit"));C(eq(DYYYCEBatchReason(&b,DYYYCEKindTree,5),"part-limit"));
 for(unsigned i=0;i<4;i++){C(DYYYCEBatchReason(&b,DYYYCEKindTree,4)==NULL);DYYYCEBudgetAdmit(&b,DYYYCEKindTree,4);}
 C(b.pending==4&&b.files==16);C(eq(DYYYCEBudgetReason(&b,DYYYCEKindTouch),"queue-full"));
 for(unsigned i=0;i<5;i++)DYYYCEBudgetComplete(&b);C(b.pending==0);
 C(eq(DYYYCEBudgetReason(&b,DYYYCEKindTree),"kind-limit"));
 for(unsigned i=0;i<8;i++){C(DYYYCEBatchReason(&b,DYYYCEKindHits,1)==NULL);DYYYCEBudgetAdmit(&b,DYYYCEKindHits,1);DYYYCEBudgetComplete(&b);}
 C(eq(DYYYCEBatchReason(&b,DYYYCEKindHits,1),"kind-file-limit"));
 for(unsigned i=0;i<4;i++){C(DYYYCEBatchReason(&b,DYYYCEKindTouch,1)==NULL);DYYYCEBudgetAdmit(&b,DYYYCEKindTouch,1);DYYYCEBudgetComplete(&b);}
 for(unsigned i=0;i<4;i++){C(DYYYCEBatchReason(&b,DYYYCEKindAction,1)==NULL);DYYYCEBudgetAdmit(&b,DYYYCEKindAction,1);DYYYCEBudgetComplete(&b);}
 C(b.total==20&&b.files==32&&b.pending==0);
 C(eq(DYYYCEBatchReason(&b,DYYYCEKindAction,1),"kind-file-limit"));
 b=(DYYYCEBudget){0};b.attempts=128;C(eq(DYYYCEBudgetReason(&b,DYYYCEKindTree),"attempt-limit"));
 b=(DYYYCEBudget){0};b.total=32;C(eq(DYYYCEBudgetReason(&b,DYYYCEKindTree),"record-limit"));
 b=(DYYYCEBudget){0};b.files=33;C(eq(DYYYCEBatchReason(&b,DYYYCEKindTree,1),"file-limit"));
 b=(DYYYCEBudget){0};b.files=31;C(eq(DYYYCEBatchReason(&b,DYYYCEKindTree,2),"file-limit"));
 b=(DYYYCEBudget){0};b.kind_files[0]=17;C(eq(DYYYCEBatchReason(&b,DYYYCEKindTree,1),"kind-file-limit"));
 printf("POLICY_ASSERTIONS_PASS %u (production header, host only)\n",count);return 0;
}
