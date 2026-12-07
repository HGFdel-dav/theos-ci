// Host-only Foundation regressions. External reads/writes/target are substitutes;
// the authorization, journal validation and overwrite gate are production text.
#import <Foundation/Foundation.h>
#import "STPaths.h"
#import "STPolicy.h"
#import "STBand.h"
#import "STBandCore.h"
#import "STBandPathCore.h"
#import "STSmoothCore.h"
#import "STCapacity.h"
#import "STBootSessionCore.h"
#include <sys/sysctl.h>
#include <sys/time.h>
#include <string.h>
#include <fcntl.h>
#include <unistd.h>
#include <sysexits.h>
#include <limits.h>
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>

NSString *const STPathsErrorDomain=@"fixture.paths";
NSString *const STPathsSettingsChangedNotification=@"fixture.settings";
NSString *const STPathsRuntimeChangedNotification=@"fixture.runtime";
static NSMutableDictionary<NSString *,NSData *> *disk;
static BOOL canceled,target=YES,root=YES,readFails;
static unsigned writes,checks,notified;
#define T(condition,label) do { checks++; if(!(condition)){fprintf(stderr,"RUNTIME_CONTRACT_FAIL %s\n",label);abort();}} while(0)
static uid_t hostUid(void){return root?0:501;}
#define geteuid hostUid
#define CFNotificationCenterPostNotification(...) ((void)(notified++))
BOOL STPolicyTargetSupported(NSString **reason){(void)reason;return target;}
BOOL STPolicyCanceled(void){return canceled;}
static BOOL STPathsFail(NSError **error,NSInteger code,NSString *why){if(error)*error=[NSError errorWithDomain:STPathsErrorDomain code:code userInfo:@{NSLocalizedDescriptionKey:why}];return NO;}
NSData *STPathsReadData(NSString *leaf,NSError **error){
    if(error)*error=nil;
    if(readFails){STPathsFail(error,EIO,@"read refused");return nil;}
    NSData *b=disk[leaf];if(!b)STPathsFail(error,ENOENT,@"absent");return b;
}
static int STPathsBeginWrite(int *lock,NSError **error){(void)error;*lock=-1;return 12;}
static void STPathsEndWrite(int dir,int lock){(void)dir;(void)lock;}
static NSData *STPathsReadAt(int dir,NSString *leaf,struct stat *stamp,NSError **error){(void)dir;(void)stamp;return STPathsReadData(leaf,error);}
static BOOL STPathsWriteAt(int dir,NSData *data,NSString *leaf,NSError **error){(void)dir;(void)error;disk[leaf]=data;writes++;return YES;}
int STPathsMutationLock(NSError **error){(void)error;return open("/dev/null",O_RDONLY);}
BOOL STPathsMigrate(NSError **error){(void)error;return YES;}
NSString *STPathsPreference(NSString *leaf){return leaf;}
static NSDictionary *STBackupSnapshot(void){return @{ @"schema":@1 };}
static BOOL STStoreObject(NSString *leaf,NSDictionary *obj,NSString **error){
    (void)error;NSData *b=[NSPropertyListSerialization dataWithPropertyList:obj format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];return STPathsWriteDataAtomic(b,leaf,NULL);
}
#include "RuntimeContract.inc"
static void put(NSString *leaf,id value){
    if(!value){[disk removeObjectForKey:leaf];return;}
    NSData *b=[NSPropertyListSerialization dataWithPropertyList:value format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];T(b!=nil,"fixture-plist");disk[leaf]=b;
}
static NSDictionary *journal(void){return @{@"schema":@5,@"kind":@"smooth_runtime",@"device":@{@"hw.machine":@"iPhone13,2",@"kern.osversion":@"19F77"},@"boot":@{@"seconds":@123,@"microseconds":@4},@"knobs":@{},@"protectionRecords":@[]};}
// Decode real current-boot records, including absent optional capacity, without
// calling the kernel, changing settings, or replacing production validation.
static void testCapacityRecords(void) {
    unsigned priorWrites=writes,priorNotified=notified;
    STCapRecord value={STCapUnknown,9,10,0};
    T(STCapacityDecodeRecord(nil,&value),"capacity-absent");
    T(value.phase==STCapNone&&!value.before&&!value.after&&!value.previousAfter,"capacity-absent-zero");
    T(!STCapacityDecodeRecord(nil,NULL),"capacity-output-required");
    T(!STRunValidJournal(nil),"journal-nil");
    unsigned index=0;STCapPhase phases[]={STCapPending,STCapVerified,STCapUnknown};
    for(NSString *state in @[@"pending",@"readback_verified",@"unknown"]) {
        NSDictionary *record=@{@"policy":@"increase-only-19F77-v1",@"state":state,@"before":@1,@"after":@8,@"previousAfter":@4};
        T(STCapacityDecodeRecord(record,&value),"capacity-valid-decode");
        T(value.phase==phases[index++]&&value.before==1&&value.after==8&&value.previousAfter==4,"capacity-valid-fields");
        NSMutableDictionary *j=[journal() mutableCopy];j[@"capacity"]=record;
        T(STRunValidJournal(j),"capacity-valid-journal");
    }
    NSDictionary *valid=@{@"policy":@"increase-only-19F77-v1",@"state":@"pending",@"before":@1,@"after":@8,@"previousAfter":@0};
    T(STCapacityDecodeRecord(valid,&value)&&value.previousAfter==0,"capacity-first-attempt");
    NSMutableArray *invalid=[NSMutableArray arrayWithArray:@[NSNull.null,@[],@1,@"invalid",@{}]];
    for(NSString *key in valid){NSMutableDictionary *r=[valid mutableCopy];[r removeObjectForKey:key];[invalid addObject:r];}
    for(NSDictionary *change in @[@{@"policy":@"unknown"},@{@"state":@"invented"},@{@"before":@YES},@{@"after":@"8"},@{@"after":@1.5},@{@"before":@0},@{@"after":@33},@{@"after":@1},@{@"previousAfter":@8},@{@"previousAfter":@1},@{@"extra":@0}]) {
        NSMutableDictionary *r=[valid mutableCopy];[r addEntriesFromDictionary:change];[invalid addObject:r];
    }
    for(id record in invalid) {
        T(!STCapacityDecodeRecord(record,&value),"capacity-malformed-decode");
        NSMutableDictionary *j=[journal() mutableCopy];j[@"capacity"]=record;
        T(!STRunValidJournal(j),"capacity-malformed-journal");
    }
    T(writes==priorWrites&&notified==priorNotified,"capacity-validation-no-effects");
}
int main(void){@autoreleasepool {
    disk=[NSMutableDictionary dictionary];
    NSDictionary *a=@{@"tuning_enabled":@YES,@"swap_all_apps":@YES};
    NSDictionary *b=@{@"tuning_enabled":@YES,@"swap_all_apps":@NO};
    NSDictionary *off=@{@"tuning_enabled":@NO};
    put(ST_SETTINGS_LEAF,b);
    T(!STPolicyBeginRuntimeMutation(NO,NO,a,NULL),"plan-mismatch");
    T(STPolicyBeginRuntimeMutation(NO,NO,b,NULL),"scope-good");
    T(STPolicyWriteAllowed(NULL),"scope-write");
    put(ST_SETTINGS_LEAF,a);T(!STPolicyWriteAllowed(NULL),"changed-after-scope");STPolicyEndMutation();
    put(ST_SETTINGS_LEAF,off);T(STPolicyBeginRuntimeMutation(NO,YES,off,NULL),"restore-begin");
    T(STPolicyWriteAllowed(NULL),"restore-allowed");put(ST_SETTINGS_LEAF,a);
    T(!STPolicyWriteAllowed(NULL),"restore-withdrawn");STPolicyEndMutation();
    put(ST_SETTINGS_LEAF,off);T(!STPolicyBeginRuntimeMutation(NO,NO,off,NULL),"off-no-enable");
    put(ST_SETTINGS_LEAF,nil);T(STPolicyBeginRuntimeMutation(NO,YES,@{},NULL),"missing-off");
    T(STPolicyWriteAllowed(NULL),"missing-still-off");readFails=YES;
    T(!STPolicyWriteAllowed(NULL),"missing-not-read-error");readFails=NO;STPolicyEndMutation();
    put(ST_SETTINGS_LEAF,@{@"tuning_enabled":@1});T(!STPolicyBeginRuntimeMutation(NO,YES,@{},NULL),"malformed-not-empty");
    put(ST_SETTINGS_LEAF,a);root=NO;T(!STPolicyBeginRuntimeMutation(NO,NO,a,NULL),"nonroot");root=YES;
    target=NO;T(!STPolicyBeginRuntimeMutation(NO,NO,a,NULL),"wrong-target");target=YES;
    T(!STPolicyBeginMutation(NO,NO,NULL),"legacy-no-live-scope");
    T(STPolicyBeginMutation(YES,NO,NULL),"legacy-dry-only");T(!STPolicyWriteAllowed(NULL),"dry-no-write");STPolicyEndMutation();
    T(STPolicyBeginRuntimeMutation(NO,NO,a,NULL),"cancel-scope");canceled=YES;T(!STPolicyWriteAllowed(NULL),"canceled-no-write");canceled=NO;STPolicyEndMutation();
    testCapacityRecords();
    T(STRunValidJournal(journal()),"valid-journal");
    for(NSString *key in @[@"device",@"boot",@"knobs",@"protectionRecords"]){NSMutableDictionary *j=[journal() mutableCopy];[j removeObjectForKey:key];T(!STRunValidJournal(j),"missing-envelope");}
    NSMutableDictionary *j=[journal() mutableCopy];j[@"boot"]=@{@"seconds":@YES,@"microseconds":@4};T(!STRunValidJournal(j),"bad-boot");
    j=[journal() mutableCopy];j[@"knobs"]=@{@"unknown":@{@"before":@1,@"after":@2,@"state":@"pending"}};T(!STRunValidJournal(j),"unknown-knob");
    NSDictionary *row=@{@"schema":@1,@"origin":@"stband-v1",@"pid":@34,@"birthSec":@125,@"birthUSec":@5,@"lastErrno":@0,@"executable":@"/var/containers/Bundle/Application/11111111-1111-1111-1111-111111111111/Demo.app/Demo",@"bundleIdentifier":@"net.example.demo",@"boot":@"123:4",@"phase":@"pending-disable",@"ownershipNotExclusive":@YES};
    j=[journal() mutableCopy];j[@"protectionRecords"]=@[row];T(STRunValidJournal(j),"pending-record-valid");
    j[@"protectionRecords"]=@[row,row];T(!STRunValidJournal(j),"duplicate-record");
    NSMutableDictionary *bad=[row mutableCopy];bad[@"boot"]=@"124:4";j[@"protectionRecords"]=@[bad];T(!STRunValidJournal(j),"record-boot-mismatch");
    bad=[row mutableCopy];bad[@"phase"]=@"invented";j[@"protectionRecords"]=@[bad];T(!STRunValidJournal(j),"unknown-phase");
    put(ST_BACKUP_LEAF,journal());NSData *before=disk[ST_BACKUP_LEAF];unsigned count=writes;
    NSData *old=[NSPropertyListSerialization dataWithPropertyList:@{@"schema":@1} format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
    T(!STPathsWriteDataAtomic(old,ST_BACKUP_LEAF,NULL),"retain-schema5");T([before isEqual:disk[ST_BACKUP_LEAF]]&&writes==count,"no-overwrite");
    T(STMutationBackupSave()==EX_TEMPFAIL,"old-backup-refused");T([before isEqual:disk[ST_BACKUP_LEAF]]&&writes==count,"backup-keeps-bytes");
    T(notified==0,"no-settings-notify");
    printf("RUNTIME_CONTRACT_PASS %u assertions; REAL_CODE_FAKE_EXTERNAL_IO_NOT_DEVICE\n",checks);
    return 0;
}}
