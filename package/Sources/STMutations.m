// SPDX-License-Identifier: MIT
#import "STMutations.h"
#import "STPaths.h"
#import "STPolicy.h"
#import "STProbe.h"
#import "STSafetyCore.h"
#include <sysexits.h>
#include <sys/sysctl.h>
#include <sys/time.h>
#include <stdio.h>
#include <errno.h>

NSDictionary *STCurrentSettings(void) {
    id value=STPathsReadObject(ST_SETTINGS_LEAF,NULL);
    return [value isKindOfClass:NSDictionary.class]?value:@{};
}
BOOL STSaveSetting(NSString *key,id value,NSString **error) {
    if(![@[@"capacity_mb",@"swap_all_apps",@"tuning_enabled",@"targets"] containsObject:key]) {
        if(error)*error=@"unknown setting";return NO;
    }
    NSError *failure=nil;BOOL changed=NO;
    BOOL ok=STPathsUpdateObject(ST_SETTINGS_LEAF,^id(id object){
        NSMutableDictionary *next=[object isKindOfClass:NSDictionary.class]?[object mutableCopy]:[NSMutableDictionary dictionary];
        next[key]=value;return next;
    },&changed,&failure);
    if(!ok&&error)*error=failure.localizedDescription;return ok;
}
static NSDictionary *STIdentitySnapshot(void) {
    STItem *m=STProbeNamed(@"hw.machine"),*b=STProbeNamed(@"kern.osversion");
    return @{@"hw.machine":m.textValue?:@"",@"kern.osversion":b.textValue?:@""};
}
static NSDictionary *STBootIdentity(void) {
    struct timeval boot={0};size_t size=sizeof(boot);
    if(sysctlbyname("kern.boottime",&boot,&size,NULL,0)!=0||size!=sizeof(boot)||boot.tv_sec<=0)return @{};
    return @{@"seconds":@((long long)boot.tv_sec),@"microseconds":@((long long)boot.tv_usec)};
}
static BOOL STStoreObject(NSString *leaf,NSDictionary *object,NSString **error) {
    NSError *failure=nil;
    NSData *bytes=[NSPropertyListSerialization dataWithPropertyList:object format:NSPropertyListBinaryFormat_v1_0 options:0 error:&failure];
    BOOL ok=bytes&&STPathsWriteDataAtomic(bytes,leaf,&failure);
    if(!ok&&error)*error=failure.localizedDescription?:@"storage verification failed";
    return ok;
}
static NSDictionary *STBackupSnapshot(void) {
    NSMutableArray *rows=[NSMutableArray array];
    for(STItem *item in STTunableKnobs()) {
        NSMutableDictionary *row=[@{@"name":item.name,@"present":@(item.present),@"readOnly":@(!STKnobIsWritable(item.name,NULL))} mutableCopy];
        if(item.present&&item.kind==STKindInt)row[@"value"]=@(item.signedValue);
        [rows addObject:row];
    }
    return @{@"schema":@1,@"device":STIdentitySnapshot(),@"takenAt":@([[NSDate date] timeIntervalSince1970]),@"values":rows};
}
int STMutationBackupSave(void) {
    NSError *failure=nil;int lease=STPathsMutationLock(&failure);
    if(lease<0)return EX_TEMPFAIL;
    @try {
        if(!STPathsMigrate(&failure)){fprintf(stderr,"migration: %s\n",failure.localizedDescription.UTF8String);return EX_CANTCREAT;}
        NSDictionary *existing=STPathsReadObject(ST_BACKUP_LEAF,NULL);
        if([existing[@"schema"] intValue]==3||[existing[@"schema"] intValue]==5){fputs("mutation journal retained; snapshots cannot replace transaction/runtime evidence\n",stderr);return EX_TEMPFAIL;}
        NSString *error=nil;
        if(!STStoreObject(ST_BACKUP_LEAF,STBackupSnapshot(),&error)) {
            fprintf(stderr,"backup: %s\n",error.UTF8String);return EX_CANTCREAT;
        }
        printf("backup saved and read back: %s\n",STPathsPreference(ST_BACKUP_LEAF).UTF8String);return EX_OK;
    } @finally {close(lease);}
}
int STMutationBackupShow(BOOL asJSON) {
    id object=STPathsReadObject(ST_BACKUP_LEAF,NULL);if(![object isKindOfClass:NSDictionary.class])return EX_NOINPUT;
    if(asJSON) {
        NSData *bytes=[NSJSONSerialization dataWithJSONObject:object options:NSJSONWritingPrettyPrinted error:NULL];
        if(!bytes)return EX_DATAERR;fwrite(bytes.bytes,1,bytes.length,stdout);puts("");
    } else printf("%s\n",[object description].UTF8String);
    return EX_OK;
}
static NSString *STTxLabel(STTxState state) {
    switch(state) {
        case STTxOK:return @"applied";case STTxDryRun:return @"dry_run";
        case STTxInvalid:return @"invalid";case STTxPreflight:return @"preflight_failed";
        case STTxCanceled:return @"canceled";case STTxRolledBack:return @"rolled_back";
        case STTxUncertain:return @"rollback_unconfirmed";
    }
    return @"invalid";
}
// Context points at a live object held by the synchronous caller. No arbitrary
// kernel addresses are accepted: transaction slots map only to whitelist keys.
static __thread BOOL gRestoringTransaction;
typedef struct { const void *keys; } STSysctlContext;
static NSString *STContextKey(STSysctlContext *context,uint64_t slot) {
    NSArray *keys=(__bridge NSArray *)context->keys;
    return slot>=4&&!(slot&3)&&slot/4-1<keys.count?keys[(NSUInteger)(slot/4-1)]:nil;
}
static bool STSysctlRead(void *raw,uint64_t slot,unsigned width,uint64_t *value) {
    NSString *key=STContextKey(raw,slot);if(!key||width!=4)return false;
    STItem *item=STProbeNamed(key);if(!item.present||item.kind!=STKindInt||item.rawSize!=4)return false;
    *value=(uint32_t)(int32_t)item.signedValue;return true;
}
static bool STSysctlWrite(void *raw,uint64_t slot,unsigned width,uint64_t value,bool rollback) {
    NSString *key=STContextKey(raw,slot);if(!key||width!=4||value>UINT32_MAX)return false;
    STPolicySetRollback(rollback);
    // Rollback may restore the validated preflight value outside NEW tuning
    // bounds. It can only target a slot from this exact live transaction.
    BOOL ok=NO;
    if(rollback||gRestoringTransaction) {
        int32_t payload=(int32_t)(uint32_t)value;size_t bytes=0;
        if(STKnobIsWritable(key,NULL)&&STPolicyWriteAllowed(NULL)&&
           sysctlbyname(key.UTF8String,NULL,&bytes,NULL,0)==0&&bytes==4)
            ok=sysctlbyname(key.UTF8String,NULL,NULL,&payload,4)==0;
    } else ok=STWriteKnob(key,(int32_t)(uint32_t)value,NULL)==0;
    STPolicySetRollback(NO);return ok;
}
static bool STSysctlPermit(void *raw){(void)raw;return STPolicyWriteAllowed(NULL);}
static __thread const void *gRestoreProof;
static __thread const void *gSavedPlan;
int STMutationApplySaved(NSDictionary *settings,BOOL dryRun) {
    if(gSavedPlan||![settings isKindOfClass:NSDictionary.class])return EX_DATAERR;
    id targets=settings[@"targets"];int result=EX_SOFTWARE;
    gSavedPlan=(__bridge const void *)settings;
    @try {result=STMutationApply([targets isKindOfClass:NSDictionary.class]?targets:@{},dryRun,NO);}
    @finally {gSavedPlan=NULL;}
    return result;
}
int STMutationApply(NSDictionary<NSString *,NSNumber *> *targets,BOOL dryRun,BOOL restoring) {
    if(![targets isKindOfClass:NSDictionary.class]||targets.count>ST_TX_MAX)return EX_DATAERR;
    if(targets.count==0){puts("inspection only: no explicit sysctl targets; no values changed");return EX_OK;}
    NSString *error=nil;NSError *failure=nil;
    if(!STPolicyBeginMutation(dryRun,restoring,&error)){fprintf(stderr,"refused: %s\n",error.UTF8String);return EX_NOPERM;}
    int lease=-1,result=EX_SOFTWARE;
    @try {
        if(!dryRun) {
            lease=STPathsMutationLock(&failure);
            if(lease<0){fprintf(stderr,"mutation lock: %s\n",failure.localizedDescription.UTF8String);return EX_TEMPFAIL;}
            if(!STPathsMigrate(&failure)){fprintf(stderr,"migration: %s\n",failure.localizedDescription.UTF8String);return EX_CANTCREAT;}
        }
        if(gSavedPlan && ![(__bridge NSDictionary *)gSavedPlan isEqual:STPathsReadObject(ST_SETTINGS_LEAF,NULL)]) {
            fputs("saved settings changed before apply; no write started\n",stderr);return EX_TEMPFAIL;
        }
        NSDictionary *proof=restoring?(__bridge NSDictionary *)gRestoreProof:nil;
        if(restoring&&(!proof||![proof isEqual:STPathsReadObject(ST_BACKUP_LEAF,NULL)]))return EX_TEMPFAIL;
        if(!dryRun&&STBootIdentity().count!=2){fputs("no verified boot identity; nothing written\n",stderr);return EX_UNAVAILABLE;}
        for(id key in targets)if(![key isKindOfClass:NSString.class])return EX_DATAERR;
        NSArray<NSString *> *keys=[targets.allKeys sortedArrayUsingSelector:@selector(compare:)];
        STTxOp operations[ST_TX_MAX]={0};NSMutableArray *journal=[NSMutableArray array];
        for(NSUInteger i=0;i<keys.count;i++) {
            NSString *key=keys[i];id target=targets[key];long long low=0,high=0;
            STItem *item=STProbeNamed(key);
            if(![key isKindOfClass:NSString.class]||![STKnobCanonicalName(key) isEqual:key]||
               ![target isKindOfClass:NSNumber.class]||STPathsStrictBoolean(target)||
               [target doubleValue]!=(double)[target longLongValue]||
               !STKnobRange(key,&low,&high,&error)||
               (!restoring&&([target longLongValue]<low||[target longLongValue]>high))||
               [target longLongValue]<INT32_MIN||[target longLongValue]>INT32_MAX||
               !item.present||item.kind!=STKindInt||item.rawSize!=4) {
                fprintf(stderr,"preflight refused %s; ALL targets must validate before any write\n",[key description].UTF8String);return EX_DATAERR;
            }
            if(restoring) {
                NSDictionary *journalRow=nil;
                for(NSDictionary *row in proof[@"operations"])if([row[@"name"] isEqual:key])journalRow=row;
                if(!journalRow||![journalRow[@"before"] isEqual:target]||
                   (item.signedValue!=[journalRow[@"before"] longLongValue]&&item.signedValue!=[journalRow[@"after"] longLongValue]))return EX_TEMPFAIL;
            }
            operations[i]=(STTxOp){(i+1)*4,(uint32_t)(int32_t)item.signedValue,(uint32_t)[target intValue],4};
            [journal addObject:@{@"name":key,@"before":@((int32_t)operations[i].before),@"after":target}];
            printf("%s: %lld -> %lld%s\n",key.UTF8String,item.signedValue,[target longLongValue],dryRun?" (would change)":" (planned)");
        }
        if(!dryRun&&!restoring) {
            NSDictionary *prior=STPathsReadObject(ST_BACKUP_LEAF,NULL);
            if([prior[@"schema"] intValue]==3||[prior[@"schema"] intValue]==5) {
                fputs("one journal already exists; retain/review it rather than overwrite original values\n",stderr);return EX_TEMPFAIL;
            }
            NSDictionary *backup=@{@"schema":@3,@"device":STIdentitySnapshot(),@"boot":STBootIdentity(),@"takenAt":@([[NSDate date] timeIntervalSince1970]),@"operations":journal};
            if(!STStoreObject(ST_BACKUP_LEAF,backup,&error)){fprintf(stderr,"verified journal required: %s\n",error.UTF8String);return EX_CANTCREAT;}
        }
        if(!dryRun) {
            NSDictionary *pending=@{@"state":@"in_progress",@"device":STIdentitySnapshot(),@"boot":STBootIdentity(),@"takenAt":@([[NSDate date] timeIntervalSince1970]),@"capacityApplied":@NO,@"protectionApplied":@NO};
            if(!STStoreObject(ST_STATUS_LEAF,pending,&error)) {
                fprintf(stderr,"in-progress readback required before any write: %s\n",error.UTF8String);return EX_CANTCREAT;
            }
        }
        gRestoringTransaction=restoring;
        STSysctlContext context={(__bridge const void *)keys};
        STTxResult tx=STCoreTransaction(operations,keys.count,STSysctlRead,STSysctlWrite,STSysctlPermit,&context,dryRun);
        NSDictionary *status=@{@"state":STTxLabel(tx.state),@"device":STIdentitySnapshot(),@"boot":STBootIdentity(),@"takenAt":@([[NSDate date] timeIntervalSince1970]),@"attempted":@(tx.attempted),@"changed":@(tx.changed),@"rollbackFailures":@(tx.rollbackFailures),@"capacityApplied":@NO,@"protectionApplied":@NO};
        printf("transaction: %s; attempts %zu, rollback failures %zu\n",STTxLabel(tx.state).UTF8String,tx.attempted,tx.rollbackFailures);
        if(!dryRun&&!STStoreObject(ST_STATUS_LEAF,status,&error)) {
            fprintf(stderr,"kernel transaction state above; status save failed: %s\n",error.UTF8String);return EX_IOERR;
        }
        result=(tx.state==STTxOK||tx.state==STTxDryRun)?EX_OK:EX_SOFTWARE;
        if(!dryRun&&restoring&&tx.state==STTxOK) {
            NSDictionary *closed=@{@"schema":@4,@"state":@"restored_and_readback",@"journal":proof,@"device":STIdentitySnapshot(),@"boot":STBootIdentity()};
            if(!STStoreObject(ST_BACKUP_LEAF,closed,&error)) {
                fprintf(stderr,"restore values verified but closing journal failed: %s\n",error.UTF8String);return EX_IOERR;
            }
        }
    } @finally {
        if(lease>=0)close(lease);
        gRestoringTransaction=NO;
        STPolicyEndMutation();
    }
    return result;
}
int STMutationRestore(BOOL dryRun) {
    NSDictionary *backup=STPathsReadObject(ST_BACKUP_LEAF,NULL);
    if(![backup isKindOfClass:NSDictionary.class]||[backup[@"schema"] intValue]!=3||
       ![backup[@"device"] isEqual:STIdentitySnapshot()]||STBootIdentity().count!=2||![backup[@"boot"] isEqual:STBootIdentity()]) {
        fputs("restore needs a verified mutation journal from this device/build/boot; snapshots are inspection only\n",stderr);return EX_DATAERR;
    }
    id rows=backup[@"operations"];if(![rows isKindOfClass:NSArray.class]||[rows count]>ST_TX_MAX)return EX_DATAERR;
    NSMutableDictionary *targets=[NSMutableDictionary dictionary];
    for(id row in rows) {
        if(![row isKindOfClass:NSDictionary.class])return EX_DATAERR;
        NSString *key=row[@"name"];id before=row[@"before"],after=row[@"after"];
        if(![key isKindOfClass:NSString.class]||![before isKindOfClass:NSNumber.class]||![after isKindOfClass:NSNumber.class]||targets[key])return EX_DATAERR;
        STItem *current=STProbeNamed(key);
        if(!current.present||current.kind!=STKindInt||
           (current.signedValue!=[before longLongValue]&&current.signedValue!=[after longLongValue])) {
            fprintf(stderr,"restore conflict %s: external value preserved; no restore started\n",key.UTF8String);return EX_TEMPFAIL;
        }
        targets[key]=before;
    }
    int result=EX_SOFTWARE;gRestoreProof=(__bridge const void *)backup;
    @try {result=STMutationApply(targets,dryRun,YES);} @finally {gRestoreProof=NULL;}
    return result;
}
NSDictionary *STMutationStatus(void) {
    id object=STPathsReadObject(ST_STATUS_LEAF,NULL);
    if([object isKindOfClass:NSDictionary.class] && [object[@"device"] isEqual:STIdentitySnapshot()] &&
       STBootIdentity().count==2 && [object[@"boot"] isEqual:STBootIdentity()])return object;
    return @{@"state":@"not_applied_or_historical",@"capacityApplied":@NO,@"protectionApplied":@NO};
}
