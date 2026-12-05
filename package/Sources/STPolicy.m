// SPDX-License-Identifier: MIT
#import "STPolicy.h"
#import "STPaths.h"
#import "STSafetyCore.h"
#include <sys/sysctl.h>
#include <unistd.h>
#include <signal.h>
#include <stdatomic.h>
#include <errno.h>

static volatile sig_atomic_t gCanceled;
static void STPolicyCancelSignal(int signo){(void)signo;gCanceled=1;}
void STPolicyInstallCancelHandlers(void) {
    struct sigaction action;memset(&action,0,sizeof(action));
    action.sa_handler=STPolicyCancelSignal;sigemptyset(&action.sa_mask);
    sigaction(SIGINT,&action,NULL);sigaction(SIGTERM,&action,NULL);
}
BOOL STPolicyCanceled(void){return gCanceled!=0;}

// CLI and watch perform writes serially. The lease is thread-local so a future
// callback on another thread cannot inherit a caller's permission accidentally.
static _Thread_local BOOL gScope, gDryRun, gRestoring, gRollback, gRuntimeScope, gSettingsAbsent, gRestoreOnly;
static _Thread_local CFTypeRef gSettingsSnapshot;
static NSString *STIdentity(const char *key) {
    char value[128]={0}; size_t size=sizeof(value);
    if(sysctlbyname(key,value,&size,NULL,0)!=0 || size==0 || size>sizeof(value))return nil;
    value[sizeof(value)-1]=0;
    return [NSString stringWithUTF8String:value];
}
BOOL STPolicyTargetSupported(NSString **reason) {
    NSOperatingSystemVersion os=NSProcessInfo.processInfo.operatingSystemVersion;
    NSString *machine=STIdentity("hw.machine"), *build=STIdentity("kern.osversion");
    BOOL valid=STCoreTarget(machine.UTF8String,build.UTF8String,(int)os.majorVersion,(int)os.minorVersion);
#if !defined(__arm64e__) || !defined(APELIN_BOOTSTRAP_ROOTHIDE)
    valid=NO;
#endif
    if(!valid && reason)*reason=@"This candidate is scoped to iPhone13,2 / 19F77 / iOS15.5 / RootHide arm64e; other targets are read-only.";
    return valid;
}
BOOL STPolicyTuningEnabled(void) {
    id object=STPathsReadObject(ST_SETTINGS_LEAF,NULL);
    if(![object isKindOfClass:NSDictionary.class])return NO;
    id value=object[@"tuning_enabled"];
    return STPathsStrictBoolean(value) && [value boolValue];
}
BOOL STPolicyRuntimeMutationAvailable(void){return STPolicyTargetSupported(NULL);}
BOOL STPolicyBeginMutation(BOOL dryRun,BOOL restoring,NSString **reason) {
    if(!dryRun) {
        if(reason)*reason=@"legacy transactions remain inspection-only; use the bound runtime entry";
        return NO;
    }
    if(gScope){if(reason)*reason=@"nested mutation refused";return NO;}
    if(!STPolicyTargetSupported(reason))return NO;
    gScope=YES;gDryRun=YES;gRestoring=restoring;gRollback=NO;return YES;
}
BOOL STPolicyBeginRuntimeMutation(BOOL dryRun,BOOL restoring,NSDictionary *settings,NSString **reason) {
    if(gScope){if(reason)*reason=@"nested mutation refused";return NO;}
    if(!STPolicyRuntimeMutationAvailable()||!STPolicyTargetSupported(reason))return NO;
    if(!dryRun&&geteuid()!=0){if(reason)*reason=@"root is required; no automatic elevation";return NO;}
    NSError *failure=nil;NSData *bytes=nil;
    id object=STPathsReadObjectSnapshot(ST_SETTINGS_LEAF,&bytes,&failure);
    if((!object&&failure.code!=ENOENT)||(failure&&failure.code!=ENOENT)||(object&&![object isKindOfClass:NSDictionary.class])||
       ![settings isKindOfClass:NSDictionary.class]||![settings isEqual:object?:@{}]) {
        if(reason)*reason=@"planned settings changed or are unreadable; no scope granted";return NO;
    }
    if(!dryRun&&!restoring&&(!STPathsStrictBoolean(settings[@"tuning_enabled"])||![settings[@"tuning_enabled"] boolValue])) {
        if(reason)*reason=@"explicit tuning opt-in required";return NO;
    }
    // Restoration is bound too: switching back ON withdraws an old OFF plan.
    gSettingsAbsent=bytes==nil;
    if(bytes)gSettingsSnapshot=CFRetain((__bridge CFDataRef)bytes);
    gScope=YES;gDryRun=dryRun;gRestoring=restoring;gRollback=NO;gRuntimeScope=YES;
    return YES;
}
BOOL STPolicyBeginRuntimeRestore(BOOL dryRun,NSDictionary *settings,NSString **reason) {
    if(!STPolicyBeginRuntimeMutation(dryRun,YES,settings,reason))return NO;
    gRestoreOnly=YES;return YES;
}
BOOL STPolicyRuntimeRestoreOnly(void){return gScope&&gRuntimeScope&&gRestoring&&gRestoreOnly;}
void STPolicyEndMutation(void){
    if(gSettingsSnapshot){CFRelease(gSettingsSnapshot);gSettingsSnapshot=NULL;}
    gScope=gDryRun=gRestoring=gRollback=gRuntimeScope=gSettingsAbsent=gRestoreOnly=NO;
}
void STPolicySetRollback(BOOL rollback){gRollback=rollback;}
BOOL STPolicyWriteAllowed(NSString **reason) {
    if(!STPolicyRuntimeMutationAvailable()){if(reason)*reason=@"runtime writes are not released";return NO;}
    if(!gScope||gDryRun){if(reason)*reason=@"no live mutation scope (or dry-run)";return NO;}
    if(geteuid()!=0||!STPolicyTargetSupported(reason))return NO;
    if(!gRollback && STPolicyCanceled()){if(reason)*reason=@"canceled; only rollback may continue";return NO;}
    if(!gRestoring && !gRollback && !STPolicyTuningEnabled()) {
        if(reason)*reason=@"permission withdrawn; stop new writes";return NO;
    }
    if(gRuntimeScope) {
        NSError *failure=nil;NSData *now=STPathsReadData(ST_SETTINGS_LEAF,&failure);
        BOOL same=gSettingsAbsent?(!now&&failure.code==ENOENT):
            (now&&gSettingsSnapshot&&[now isEqualToData:(__bridge NSData *)gSettingsSnapshot]);
        if(gRollback||!same){if(reason)*reason=@"bound settings changed; stop new submissions including restoration";return NO;}
    } else {
        if(reason)*reason=@"legacy live mutations are not enabled";return NO;
    }
    return YES;
}

BOOL STPolicyCapacityIncreaseAllowed(uint32_t files) {
    if(!gScope||!gRuntimeScope||gDryRun||gRestoring||gRestoreOnly||gRollback||
       files<1||files>32||!STPolicyWriteAllowed(NULL))return NO;
    id settings=STPathsReadObject(ST_SETTINGS_LEAF,NULL);
    if(![settings isKindOfClass:NSDictionary.class])return NO;
    id value=settings[@"capacity_mb"];
    return [value isKindOfClass:NSNumber.class]&&CFGetTypeID((__bridge CFTypeRef)value)==CFNumberGetTypeID()&&
        strchr("cCsSiIlLqQ",[value objCType][0])&&[value compare:@((uint64_t)files*128)]==NSOrderedSame&&
        STPolicyWriteAllowed(NULL);
}

#pragma mark - one-shot budget claim
static atomic_bool gBudgetAttemptClaimed = ATOMIC_VAR_INIT(false);
int STPolicyClaimBudgetRenewal(BOOL confirmed,NSString **reason) {
    if(reason)*reason=nil;
    if(!confirmed){if(reason)*reason=@"explicit --confirm-budget-reset is required; this action is not reversible";return EPERM;}
    if(STPolicyCanceled()){if(reason)*reason=@"canceled before budget submission";return ECANCELED;}
    if(gScope){if(reason)*reason=@"budget reset cannot join an ordinary parameter transaction";return EBUSY;}
    if(!STPolicyTargetSupported(reason))return ENOTSUP;
    if(geteuid()!=0){if(reason)*reason=@"root is required; no automatic elevation; kernel entitlement checks still apply";return EPERM;}
    bool expected=false;
    if(!atomic_compare_exchange_strong(&gBudgetAttemptClaimed,&expected,true)) {
        if(reason)*reason=@"this process already claimed its budget attempt; no repeat";
        return EALREADY;
    }
    // This claim stays consumed on cancellation or any later error. The
    // caller rechecks cancellation before submission and reports this claim
    // as consumed. It never enables the ordinary write gate.
    return 0;
}
