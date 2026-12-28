#include "../Common/PXWindowDiagnosticPolicy.h"
#include <assert.h>
#include <stdio.h>
static unsigned checks;
#define CHECK(x) do {checks++;assert(x);}while(0)
int main(void) {
 PXWMDiagnosticGate gate={0};
 CHECK(PXWMDiagnosticShouldRecord(&gate,1,PXWMLaneReady,PXWMReasonIdentity));
 for(unsigned i=0;i<2000;i++) CHECK(!PXWMDiagnosticShouldRecord(&gate,1,PXWMLaneReady,PXWMReasonIdentity));
 CHECK(PXWMDiagnosticShouldRecord(&gate,1,PXWMLaneQueue,PXWMReasonIdentity));
 CHECK(PXWMDiagnosticShouldRecord(&gate,2,PXWMLaneReady,PXWMReasonIdentity));CHECK(gate.count==1);
 unsigned accepted=1;
 for(unsigned lane=0;lane<PXWMLaneCount;lane++)for(unsigned reason=1;reason<30;reason++)
  if(PXWMDiagnosticShouldRecord(&gate,2,lane,reason))accepted++;
 CHECK(accepted==24);CHECK(gate.count==24);
 CHECK(!PXWMDiagnosticShouldRecord(&gate,2,99,1));CHECK(!PXWMDiagnosticShouldRecord(&gate,2,1,63));
 CHECK(PXWMDiagnosticShouldRecord(&gate,3,PXWMLaneCallback,PXWMReasonBudget));
 CHECK(PXWMDiagnosticMayAppendAfter(0,100,100));CHECK(PXWMDiagnosticMayAppendAfter(11,100,220));
 CHECK(!PXWMDiagnosticMayAppendAfter(12,100,110));CHECK(!PXWMDiagnosticMayAppendAfter(11,100,221));
 CHECK(!PXWMDiagnosticMayAppendAfter(0,100,99));CHECK(!PXWMDiagnosticMayAppendAfter(0,NAN,100));
 CHECK(!PXWMDiagnosticMayAppendAfter(0,100,99));CHECK(!PXWMDiagnosticMayAppendAfter(0,NAN,100));
 CHECK(PXWMEdgeTraceMaySample(0,0));CHECK(PXWMEdgeTraceMaySample(PXWMEdgeTraceSampleLimit-1,PXWMEdgeTraceDurationMs-0.1));
 CHECK(!PXWMEdgeTraceMaySample(PXWMEdgeTraceSampleLimit,0));
 CHECK(!PXWMEdgeTraceMaySample(1,PXWMEdgeTraceDurationMs));CHECK(!PXWMEdgeTraceMaySample(1,NAN));
 CHECK(!PXWMEdgeTraceMaySample(1,-1));
 CHECK(PXWMEdgeTraceMismatch(1.01,1));CHECK(!PXWMEdgeTraceMismatch(1,1));
 CHECK(!PXWMEdgeTraceMismatch(NAN,1));CHECK(!PXWMEdgeTraceMismatch(1,INFINITY));
 PXWMHostGate watch={0};
 unsigned normal=PXWHHostPath|PXWHAnchor|PXWHSurfaceKnown|PXWHSurface|PXWHForegroundKnown|PXWHForeground;
 unsigned detached=normal&~(PXWHHostWindow|PXWHSameWindow|PXWHInCanvas);
 unsigned quietRows=0;
 for(unsigned i=0;i<=3600;i+=5) {
  PXWMHostRecord h=PXWMHostStep(&watch,1,18,0,i,normal,0);
  CHECK(!h.lost && !h.confirmed);
  if(h.reason){ ++quietRows; CHECK(h.reason==(i ? PXWHHeartbeat : PXWHBaseline)); }
  if(i==3180)CHECK(h.reason==PXWHHeartbeat && h.checks==12 && h.maxGap==5);
 }
 CHECK(quietRows==61);
 PXWMHostRecord loss=PXWMHostStep(&watch,1,18,1,3605,detached,0);
 CHECK(loss.lost && !loss.confirmed && loss.reason==PXWHChange && loss.previous==normal);
 CHECK(PXWMHostStep(&watch,1,18,1,3606,detached|PXWHError,0).confirmed==false);
 CHECK(!PXWMHostStep(&watch,1,18,1,3606,detached,0).confirmed);
 CHECK(PXWMHostStep(&watch,1,18,1,3610,detached,0).confirmed);
 CHECK(!PXWMHostStep(&watch,1,18,1,3615,detached,0).confirmed);
 CHECK(!PXWMHostStep(&watch,1,18,1,3620,normal,0).lost);
 CHECK(!PXWMHostStep(&watch,1,18,1,3625,detached|PXWHInteracting,PXWHBegin).lost);
 CHECK(!PXWMHostStep(&watch,1,18,2,3630,detached|PXWHParking,PXWHPark).lost);
 CHECK(!PXWMHostStep(&watch,1,18,2,3635,detached|PXWHError,0).confirmed);
 CHECK(!PXWMHostStep(&watch,1,18,2,3640,normal&~(PXWHSurface|PXWHSurfaceKnown),0).lost);
 CHECK(PXWMHostStep(&watch,1,18,1,3660,normal&~PXWHSurface,0).lost);
 PXWMHostGate neverAttached={0};unsigned empty=(PXWHAnchor|PXWHSurfaceKnown);
 CHECK(PXWMHostStep(&neverAttached,1,30,0,0,empty,0).reason==PXWHBaseline);
 PXWMHostRecord absent=PXWMHostStep(&neverAttached,1,30,0,5,empty,0);
 CHECK(absent.lost && absent.confirmed && absent.reason==PXWHChange);
 CHECK((absent.lossMask&2u)!=0 && (absent.lossMask&4u)!=0);
 PXWMHostRecord presentAgain=PXWMHostStep(&neverAttached,1,30,0,7,normal,0);
 CHECK(!presentAgain.lost);
 PXWMHostRecord rebound=PXWMHostStep(&neverAttached,1,30,1,10,empty,0);
 CHECK(rebound.lost && !rebound.confirmed && rebound.lossMask==3u);
 absent=PXWMHostStep(&neverAttached,1,30,1,15,empty,0);
 CHECK(absent.lost && absent.confirmed && absent.newlyConfirmed && absent.lossMask==3u);
 PXWMHostRecord ongoing=PXWMHostStep(&neverAttached,1,30,1,75,empty,0);
 CHECK(ongoing.reason==PXWHHeartbeat && ongoing.confirmed && !ongoing.newlyConfirmed);
 PXWMHostRecord closed=PXWMHostStep(&neverAttached,1,30,1,76,empty,PXWHClose);
 CHECK(closed.confirmed && !closed.newlyConfirmed);
 CHECK(!PXWMHostStep(&watch,0,18,2,3661,normal,0).reason);
 CHECK(!PXWMHostStep(&watch,2,18,2,3665,detached,0).previousKnown);
 CHECK(!PXWMHostStep(&watch,2,19,0,3670,detached,0).previousKnown);
 CHECK(!PXWMHostStep(&watch,2,19,0,3000,normal,0).reason);
 CHECK(!PXWMHostStep(&watch,2,19,0,NAN,normal,0).reason);
 unsigned writes=0;
 for(unsigned i=0;i<400;i++)if(PXWMHostStep(&watch,2,20,i,3700+i*.05,normal,i%2?PXWHBegin:PXWHEnd).reason)writes++;
 CHECK(writes==12);
 PXWMHostRecord end=PXWMHostStep(&watch,2,20,400,3721,normal,PXWHClose);
 CHECK(end.reason==PXWHClose && end.dropped==388 && !end.confirmed);
 uint64_t state=PXWMDiagnosticPackStatus(8,8,5,70000);
 CHECK((state&255)==8);CHECK(((state>>8)&255)==8);CHECK(((state>>16)&65535)==5);CHECK(((state>>32)&65535)==65535);
 printf("DIAGNOSTIC_POLICY_PASS checks=%u\n",checks);return 0;
}
