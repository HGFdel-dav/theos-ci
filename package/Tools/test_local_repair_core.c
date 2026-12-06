// Portable policy helper checks only; no Apple APIs, filesystem access or device data.
#include "STLocalRepairCore.h"
#include <assert.h>
#include <string.h>
int main(void) {
    const char *band="kern.memorystatus_freeze_max_candidate_band";
    const char *min="kern.memorystatus_freeze_pages_min";
    assert(STLocalCapChoiceEnabled(false,true)==false);
    assert(STLocalCapChoiceEnabled(true,false)==false);
    assert(STLocalCapChoiceEnabled(true,true)==true);
    assert(STLocalCoreDefaultSelected(min,false)==false);
    assert(STLocalCoreDefaultSelected(min,true)==true);
    assert(STLocalCoreDefaultSelected(band,true)==false);
    assert(strcmp(STLocalAppSkipReason(false,false,false,false,false,false,false),"path-unavailable")==0);
    assert(strcmp(STLocalAppSkipReason(true,false,false,false,false,false,true),"extension-not-main-app")==0);
    assert(strcmp(STLocalAppSkipReason(true,false,false,false,false,false,false),"not-application-main-path")==0);
    assert(strcmp(STLocalAppSkipReason(true,true,false,false,false,false,false),"info-unreadable")==0);
    assert(strcmp(STLocalAppSkipReason(true,true,true,false,false,false,false),"bundle-id-missing-or-invalid")==0);
    assert(strcmp(STLocalAppSkipReason(true,true,true,true,false,false,false),"not-selected")==0);
    assert(strcmp(STLocalAppSkipReason(true,true,true,true,true,false,false),"main-executable-metadata-mismatch")==0);
    assert(strcmp(STLocalAppSkipReason(true,true,true,true,true,true,false),"candidate")==0);
    assert(STLocalCapIssueValid((STLocalCapIssue){STLocalCapStageKernelRead,STLocalCapKindPrimitiveReadResult,17}));
    assert(!STLocalCapIssueValid((STLocalCapIssue){(STLocalCapStage)999,STLocalCapKindNone,0}));
    STLocalCapIssue issue={0};
    STLocalLoadIssue(&issue,STLocalCapKindDependencyLoad,0);assert(issue.kind==STLocalCapKindDependencyLoad);
    STLocalLoadIssue(&issue,STLocalCapKindRequiredSymbol,0);assert(issue.kind==STLocalCapKindRequiredSymbol);
    STLocalLoadIssue(&issue,STLocalCapKindInitializationResult,-31);assert(issue.code==-31);
    STLocalLoadIssue(&issue,STLocalCapKindDependencyLoad,0);assert(issue.kind==STLocalCapKindInitializationResult&&issue.code==-31);
    STLocalLoadIssue(&issue,STLocalCapKindInitializationResult,17);assert(issue.code==-31);
    for(int s=0;s<=STLocalCapStageReceiptPersist;s++)assert(strcmp(STLocalCapStageName((STLocalCapStage)s),"invalid")&&strlen(STLocalCapStageLabel((STLocalCapStage)s)));
    for(int k=0;k<=STLocalCapKindInvalidInput;k++)assert(strcmp(STLocalCapKindName((STLocalCapKind)k),"invalid")&&strlen(STLocalCapKindLabel((STLocalCapKind)k)));
    return 0;
}
