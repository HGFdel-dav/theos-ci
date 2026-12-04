// Apple host only: actual STProbe.m and exact production budget Policy claim,
// plus actual STRunBudget. Syscalls/target identity are controlled test doubles.
#import <Foundation/Foundation.h>
#include <assert.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdint.h>
#include <sys/types.h>
#include <sys/sysctl.h>
#include <sysexits.h>
#include <unistd.h>
static NSString *testCase;
static int writes,intervalQueries,sampleNumber;
static BOOL canceledFlag,targetOK=YES;
static uid_t mockUID=0;
static uint64_t remaining=0,multiplier=100;
static uint32_t interval=7,enabled=1;
static int fake_sysctl(const char *,void *,size_t *,void *,size_t);
#define sysctlbyname fake_sysctl
#import "STProbe.m"
#undef sysctlbyname
static _Thread_local BOOL gScope;
BOOL STPolicyTargetSupported(NSString **reason){if(!targetOK&&reason)*reason=@"fixture target mismatch";return targetOK;}
BOOL STPolicyCanceled(void){return canceledFlag;}
BOOL STPolicyWriteAllowed(NSString **reason){if(reason)*reason=@"ordinary gate closed in fixture";return NO;}
static uid_t fake_geteuid(void){return mockUID;}
#define geteuid fake_geteuid
#include "BudgetPolicy.inc"
#undef geteuid
#include "BudgetCLI.inc"
static void require(BOOL value,const char *what) {
    if(!value){fprintf(stderr,"BUDGET_NATIVE_FAIL %s %s\n",testCase.UTF8String,what);abort();}
}
static BOOL isCase(NSString *value){return [testCase isEqual:value]||[testCase isEqual:[@"cli_" stringByAppendingString:value]];}
static int fail(int value){errno=value;return -1;}
static int fake_sysctl(const char *name,void *old,size_t *length,void *newValue,size_t newLength) {
    NSString *key=@(name);
    if(newValue) {
        require([key isEqual:@"kern.memorystatus_freeze_budget_multiplier"],"only-multiplier-write");
        require(newLength==8&&*(uint64_t *)newValue==100,"only-fixed-u64-100");
        require(++writes==1,"at-most-one-write");
        if(isCase(@"write_denied"))return fail(EPERM);
        if(isCase(@"write_refused"))return fail(ENOTSUP);
        interval++;remaining=64;
        if(isCase(@"zero_budget")||isCase(@"twice"))remaining=0;
        if(isCase(@"interval_jump"))interval++;
        if(isCase(@"multiplier_changed"))multiplier=99;
        if(isCase(@"cancel_after"))canceledFlag=YES;
        if(isCase(@"write_unknown"))return fail(EINTR);
        return 0;
    }
    require(length!=NULL,"read-has-size");require(newLength==0,"read-no-new-data");
    if([key isEqual:@"kern.memorystatus_freeze_interval"]&&!old) {
        if(intervalQueries++%3==0)sampleNumber++;
        if(isCase(@"cancel_prewrite")&&sampleNumber==2)canceledFlag=YES;
    }
    if([key isEqual:@"kern.memorystatus_swap_all_apps"])return fail(ENOENT);
    if(isCase(@"missing_required")&&[key isEqual:@"kern.memorystatus_freeze_budget_multiplier"])return fail(ENOENT);
    if(isCase(@"read_denied")&&[key isEqual:@"kern.memorystatus_freeze_budget_multiplier"])return fail(EACCES);
    if(isCase(@"missing_after")&&writes&&[key isEqual:@"kern.memorystatus_freeze_budget_multiplier"])return fail(EIO);
    uint64_t value=9;size_t width=8;
    if([key isEqual:@"vm.freeze_enabled"]){width=4;value=enabled;}
    else if([key isEqual:@"kern.memorystatus_freeze_interval"]){width=4;value=interval;}
    else if([key isEqual:@"kern.memorystatus_freeze_budget_pages_remaining"]){value=remaining;if(isCase(@"precondition_changed")&&sampleNumber>=2)value=1;}
    else if([key isEqual:@"kern.memorystatus_freeze_budget_multiplier"]){value=multiplier;if(isCase(@"bad_width"))width=4;}
    if(isCase(@"read_window_changed")&&[key isEqual:@"kern.memorystatus_freeze_interval"]&&intervalQueries%3==0)value++;
    if(!old){*length=width;return 0;}
    if(*length<width){*length=width;return fail(ENOMEM);}
    memcpy(old,&value,width);*length=width;return 0;
}
int main(int argc,char **argv) {
    @autoreleasepool {
        require(argc==2,"case-argument");testCase=@(argv[1]);
        if(isCase(@"freeze_off"))enabled=0;
        if(isCase(@"budget_available"))remaining=1;
        if(isCase(@"non100"))multiplier=90;
        if(isCase(@"bad_target"))targetOK=NO;
        if(isCase(@"nonroot"))mockUID=501;
        if(isCase(@"nested"))gScope=YES;
        if(isCase(@"cancel_before"))canceledFlag=YES;
        if(isCase(@"cli")) {
            require(STRunBudget(@[],NO,NO,YES)==EX_OK&&writes==0,"cli-status");
            require(STRunBudget(@[@"renew"],NO,NO,NO)==EX_NOPERM&&writes==0,"cli-confirmation");
            require(STRunBudget(@[@"status"],YES,NO,NO)==EX_USAGE&&writes==0,"cli-invalid-confirm");
            require(STRunBudget(@[@"renew"],NO,YES,YES)==EX_OK&&writes==0,"cli-dry");
            require(STRunBudget(@[@"renew"],YES,NO,YES)==EX_OK&&writes==1,"cli-renew");
        } else if([testCase hasPrefix:@"cli_"]) {
            NSDictionary *exits=@{@"cli_write_denied":@(EX_NOPERM),@"cli_write_unknown":@(EX_UNAVAILABLE),
                @"cli_zero_budget":@(EX_UNAVAILABLE),@"cli_cancel_after":@(EX_TEMPFAIL)};
            NSNumber *expectedExit=exits[testCase];require(expectedExit!=nil,"known-cli-failure");
            int result=STRunBudget(@[@"renew"],YES,NO,YES);
            require(result==expectedExit.intValue&&writes==1,"cli-failure-exit-not-success");
        } else if(isCase(@"ordinary")) {
            NSString *reason=nil;require(!STKnobIsWritable(@"kern.memorystatus_freeze_budget_multiplier",&reason),"multiplier-not-normal-knob");
            require(STWriteKnob(@"kern.memorystatus_freeze_pages_min",512,&reason)==EPERM&&writes==0,"ordinary-gate-kept");
        } else {
            BOOL renew=!isCase(@"status"),confirmed=!isCase(@"no_confirm"),dry=isCase(@"dry");
            NSDictionary *r=STBudgetCommand(renew,confirmed,dry);
            NSDictionary *expected=@{
                @"status":@"eligible_for_manual_attempt_permission_unverified",@"dry":@"eligible_for_manual_attempt_permission_unverified",
                @"no_confirm":@"confirmation_required",@"freeze_off":@"freeze_disabled",@"budget_available":@"budget_already_available",@"non100":@"multiplier_not_100",
                @"missing_required":@"interface_missing",@"read_denied":@"read_denied",@"bad_width":@"width_or_value_invalid",@"read_window_changed":@"window_changed_during_read",
                @"bad_target":@"policy_refused",@"nonroot":@"policy_refused",@"nested":@"policy_refused",@"cancel_before":@"canceled_before_submission",@"cancel_prewrite":@"canceled_before_submission",
                @"precondition_changed":@"precondition_changed",@"write_denied":@"write_denied_no_retry",@"write_refused":@"write_refused_no_retry",@"write_unknown":@"write_outcome_unknown_no_retry",
                @"missing_after":@"readback_unknown_no_retry",@"zero_budget":@"new_window_no_budget_observed",@"twice":@"new_window_no_budget_observed",
                @"interval_jump":@"window_change_unconfirmed_no_retry",@"multiplier_changed":@"window_change_unconfirmed_no_retry",@"cancel_after":@"new_window_budget_observed",@"success":@"new_window_budget_observed"};
            NSString *want=expected[testCase];require(want!=nil&&[r[@"state"] isEqual:want],"expected-state");
            BOOL submitted=[@[@"write_denied",@"write_refused",@"write_unknown",@"missing_after",@"zero_budget",@"twice",@"interval_jump",@"multiplier_changed",@"cancel_after",@"success"] containsObject:testCase];
            require(writes==(submitted?1:0)&&[r[@"writeAttempts"] intValue]==writes,"attempt-count");
            BOOL observed=isCase(@"success")||isCase(@"cancel_after");
            require([r[@"budgetObservedAfter"] boolValue]==observed,"observed-budget-flag");
            require([r[@"commandCompleted"] boolValue]==(observed||isCase(@"status")||isCase(@"dry")),"completion-flag");
            NSDictionary *errors=@{@"no_confirm":@(EPERM),@"freeze_off":@(EBUSY),@"budget_available":@(EBUSY),@"non100":@(EBUSY),
                @"missing_required":@(ENOENT),@"read_denied":@(EACCES),@"bad_width":@(EPROTO),@"read_window_changed":@(EAGAIN),
                @"bad_target":@(ENOTSUP),@"nonroot":@(EPERM),@"nested":@(EBUSY),@"cancel_before":@(ECANCELED),@"cancel_prewrite":@(ECANCELED),
                @"precondition_changed":@(EAGAIN),@"write_denied":@(EPERM),@"write_refused":@(ENOTSUP),@"write_unknown":@(EINTR)};
            require([r[@"errno"] intValue]==[errors[testCase] intValue],"exact-error-code");
            require([r[@"readbackErrno"] intValue]==(isCase(@"missing_after")?EIO:0),"exact-readback-error");
            require(![r[@"freezingVerified"] boolValue]&&![r[@"reversible"] boolValue]&&![r[@"automaticRetry"] boolValue],"no-overclaim");
            require([NSJSONSerialization isValidJSONObject:r],"json-report");
            if(isCase(@"cancel_after"))require([r[@"canceledAfterSubmission"] boolValue],"after-cancel-visible");
            if(isCase(@"cancel_prewrite"))require([r[@"claimConsumed"] boolValue],"claim-recorded-even-canceled");
            if(isCase(@"status")) {
                NSArray *fields=r[@"samples"][0][@"fields"];
                require([fields.lastObject[@"state"] isEqual:@"interface_missing"],"optional-missing-not-global-failure");
            }
            if(isCase(@"twice")) {
                NSDictionary *again=STBudgetCommand(YES,YES,NO);
                require([again[@"state"] isEqual:@"attempt_already_claimed"]&&writes==1,"same-process-no-second-attempt");
            }
        }
        printf("BUDGET_NATIVE_PASS %s; REAL_PROBE_AND_CLAIM_FAKE_SYSCTLS_NOT_DEVICE\n",testCase.UTF8String);
    }
    return 0;
}
