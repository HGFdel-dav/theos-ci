// SPDX-License-Identifier: MIT
#import "STRuntime.h"
#import "STPaths.h"
#import "STPolicy.h"
#import "STProbe.h"
#import "STMutations.h"
#import "STBand.h"
#import "STSmoothCore.h"
#import "STCapacity.h"
#import "STKeyboard.h"
#import "STDiagnostics.h"
#import "STBootIdentity.h"
#include <sys/sysctl.h>
#include <sys/time.h>
#include <sys/stat.h>
#include <notify.h>
#include <dispatch/dispatch.h>
#include <errno.h>
#include <unistd.h>
#include <sysexits.h>
#include <math.h>
#include <limits.h>

static NSDictionary *STRunInputIdentity(NSString *leaf) {
    NSString *directory=STPathsPreferencesDirectory();if(!directory.length)return nil;
    struct stat info;NSString *path=[directory stringByAppendingPathComponent:leaf];
    if(lstat(path.fileSystemRepresentation,&info))return errno==ENOENT?@{ @"absent":@YES }:nil;
    if(!S_ISREG(info.st_mode))return nil;
    return @{ @"seconds":@((long long)info.st_mtimespec.tv_sec),@"nanoseconds":@((long long)info.st_mtimespec.tv_nsec),
        @"device":@((unsigned long long)info.st_dev),@"inode":@((unsigned long long)info.st_ino) };
}
static BOOL STRunReceiptFresh(double time) {
    for(NSString *leaf in @[ST_SETTINGS_LEAF,ST_PROTECT_LEAF]) {
        NSDictionary *stamp=STRunInputIdentity(leaf);if(!stamp)return NO;
        if(!stamp[@"absent"]&&time<[stamp[@"seconds"] doubleValue]+[stamp[@"nanoseconds"] doubleValue]/1e9)return NO;
    }
    return YES;
}
static NSDictionary *STRunBoot(void) {
    return STBootRead();
}
static NSDictionary *STRunDevice(void) {
    return @{ @"hw.machine":STProbeNamed(@"hw.machine").textValue?:@"",@"kern.osversion":STProbeNamed(@"kern.osversion").textValue?:@"" };
}
static BOOL STRunStore(NSString *leaf,NSDictionary *value) {
    NSError *error=nil;NSData *data=[NSPropertyListSerialization dataWithPropertyList:value format:NSPropertyListBinaryFormat_v1_0 options:0 error:&error];
    BOOL ok=data&&STPathsWriteDataAtomic(data,leaf,&error);
    if(!ok)fprintf(stderr,"runtime storage refused: %s\n",error.localizedDescription.UTF8String?:"unknown");
    return ok;
}
static NSDictionary *STRunFeature(NSString *state,NSString *reason) {
    return @{ @"state":state,@"reason":reason };
}
// Observation timestamps describe a recorded check, not the latest daemon tick.
// Reused freezer/capacity dictionaries keep their original timestamp verbatim.
static NSDictionary *STRunObserved(NSDictionary *feature) {
    NSMutableDictionary *row=[feature mutableCopy];
    row[@"observedAt"]=@(NSDate.date.timeIntervalSince1970);
    return [row copy];
}
static NSDictionary *STRunComparableStatus(NSDictionary *status) {
    if(![status isKindOfClass:NSDictionary.class])return @{};
    NSMutableDictionary *out=[status mutableCopy];[out removeObjectForKey:@"takenAt"];
    id original=out[@"features"];
    if([original isKindOfClass:NSDictionary.class]) {
        NSMutableDictionary *features=[original mutableCopy];
        for(NSString *key in @[@"freezer",@"capacity",@"protection",@"customTargets"]) {
            if(![features[key] isKindOfClass:NSDictionary.class])continue;
            NSMutableDictionary *feature=[features[key] mutableCopy];
            [feature removeObjectForKey:@"observedAt"];features[key]=feature;
        }
        out[@"features"]=features;
    }
    return [out copy];
}
static NSDictionary *STRunRecovery(NSDictionary *journal,BOOL dry) {
    NSError *error=nil;id stored=dry?journal:STPathsReadObject(ST_BACKUP_LEAF,&error);
    BOOL empty=![journal[@"knobs"] count]&&![journal[@"protectionRecords"] count]&&!journal[@"capacity"];
    BOOL bound=[stored isEqual:journal]||(!stored&&error.code==ENOENT&&empty&&!journal[@"priorSnapshot"]);
    if((error&&error.code!=ENOENT)||!bound)
        return @{ @"reason":@"执行记录尚未与磁盘读回一致；剩余事项未知，不能称已恢复" };
    NSUInteger main=0,keyboard=0;
    for(NSDictionary *record in journal[@"protectionRecords"])
        if([record[@"origin"] isEqual:@"stband-v1"])main++;else keyboard++;
    return @{ @"journalSnapshot":stored?:@{},@"remainingKnobs":@([journal[@"knobs"] count]),
        @"remainingMainProtection":@(main),@"remainingKeyboardProtection":@(keyboard),
        @"remainingCapacity":(journal[@"capacity"]!=nil)?@YES:@NO,
        @"reason":@"本工具仍保留的执行记录，不等于当前都在生效；未知项不会重复提交。容量即时缩回仍未实现" };
}
static NSDictionary *STRunKnobCounts(NSDictionary *rows) {
    NSMutableDictionary *counts=[NSMutableDictionary dictionary];
    for(NSDictionary *row in rows.allValues) {
        NSString *state=row[@"state"];
        if(![@[@"applied",@"unchanged",@"planned",@"unsupported",@"failed",@"conflict",@"deferred"] containsObject:state?:@""])state=@"failed";
        counts[state]=@([counts[state] unsignedIntegerValue]+1);
    }
    return [counts copy];
}
static NSString *STRunKnobDetailsText(NSDictionary *rows) {
    NSDictionary *c=STRunKnobCounts(rows);
    return [NSString stringWithFormat:@"应用%lu项、原值一致%lu项、预览%lu项、不适用%lu项、失败%lu项、冲突%lu项、暂缓%lu项；点开冻结参数明细查看原因",
        (unsigned long)[c[@"applied"] unsignedIntegerValue],(unsigned long)[c[@"unchanged"] unsignedIntegerValue],
        (unsigned long)[c[@"planned"] unsignedIntegerValue],(unsigned long)[c[@"unsupported"] unsignedIntegerValue],
        (unsigned long)[c[@"failed"] unsignedIntegerValue],(unsigned long)[c[@"conflict"] unsignedIntegerValue],
        (unsigned long)[c[@"deferred"] unsignedIntegerValue]];
}
NSDictionary *STRuntimeStatus(void) {
    id value=STPathsReadObject(ST_STATUS_LEAF,NULL);NSDictionary *boot=STRunBoot();
    NSError *journalError=nil;id journal=STPathsReadObject(ST_BACKUP_LEAF,&journalError);
    if((journalError&&journalError.code!=ENOENT)||(journal&&![journal isKindOfClass:NSDictionary.class])||
       ![value isKindOfClass:NSDictionary.class]||![value[@"capacityPolicy"] isEqual:@"increase-only-19F77-v1"]||
       ![value[@"capacityRecord"] isEqual:journal[@"capacity"]?:@{}])
        return @{ @"state":@"not_applied",@"reason":@"容量执行记录或策略已变化，不能沿用旧回执" };
    id recovery=value[@"recovery"];
    if(recovery&&(![recovery isKindOfClass:NSDictionary.class]||
       (recovery[@"journalSnapshot"]&&![recovery[@"journalSnapshot"] isEqual:journal?:@{}])))
        return @{ @"state":@"not_applied",@"reason":@"恢复记录已变化，不能沿用旧的剩余项或成功状态" };
    if([journal isKindOfClass:NSDictionary.class]&&[journal[@"quiesced"] boolValue]&&
       !STBootLegacyReceiptBound(value,journal,boot)&&
       !([value isKindOfClass:NSDictionary.class]&&[value[@"lifecycle"] isKindOfClass:NSDictionary.class]&&
         [value[@"lifecycle"][@"operation"] isEqual:@"restore-only"]&&[value[@"lifecycle"][@"journalSnapshot"] isEqual:journal]))
        return @{ @"state":@"not_applied",@"reason":@"已进入停用恢复，但尚未收到当前恢复回执；不能沿用旧应用成功" };
    if([value isKindOfClass:NSDictionary.class]&&[value[@"schema"] isEqual:@5]&&
       [value[@"parameterPolicy"] isEqual:@"explicit-core-v2"]&&boot&&
       STBootSame(value[@"boot"],boot)&&[value[@"device"] isEqual:STRunDevice()]) {
        NSDictionary *settings=STCurrentSettings();NSArray *selected=STBandProtectedIdentifiers();
        id taken=value[@"takenAt"];double time=[taken isKindOfClass:NSNumber.class]?[taken doubleValue]:NAN;
        BOOL enabled=STPathsStrictBoolean(settings[@"tuning_enabled"])&&[settings[@"tuning_enabled"] boolValue];
        if([value[@"settingsSnapshot"] isEqual:settings]&&[value[@"protectionSnapshot"] isEqual:selected]&&
           STPathsStrictBoolean(value[@"tuningEnabled"])&&[value[@"tuningEnabled"] boolValue]==enabled&&
           isfinite(time)&&time>=[boot[@"seconds"] doubleValue]&&time<=NSDate.date.timeIntervalSince1970+5&&STRunReceiptFresh(time)&&
           [@[@"applied",@"partial",@"disabled",@"quiesced",@"failed",@"conflict"] containsObject:value[@"state"]?:@""]&&
           [value[@"features"] isKindOfClass:NSDictionary.class])return value;
    }
    return @{ @"state":@"not_applied",@"reason":@"本次启动尚未收到有效运行回执" };
}
static BOOL STRunInt32(id number) {
    if(![number isKindOfClass:NSNumber.class]||CFGetTypeID((__bridge CFTypeRef)number)!=CFNumberGetTypeID()||
       !strchr("cCsSiIlLqQ",[number objCType][0]))return NO;
    int32_t value=0;
    return CFNumberGetValue((__bridge CFNumberRef)number,kCFNumberSInt32Type,&value)&&
        [number compare:@(value)]==NSOrderedSame;
}
static BOOL STRunValidKnobs(NSDictionary *records) {
    for(id key in records) {
        if(![key isKindOfClass:NSString.class]||!STSmoothKnownKnob([key UTF8String]))return NO;
        id row=records[key];if(![row isKindOfClass:NSDictionary.class])return NO;
        if(!STRunInt32(row[@"before"])||!STRunInt32(row[@"after"])||
           [row[@"before"] intValue]<0||[row[@"after"] intValue]<0)return NO;
        if([key isEqual:@"kern.memorystatus_swap_all_apps"]&&([row[@"before"] intValue]>1||[row[@"after"] intValue]>1))return NO;
        // Keep the last confirmed value as evidence if a retarget dispatch
        // becomes unknown. It is never a license to replay or restore pending.
        if(row[@"previousAfter"]&&(!STRunInt32(row[@"previousAfter"])||[row[@"previousAfter"] intValue]<0||
           ([key isEqual:@"kern.memorystatus_swap_all_apps"]&&[row[@"previousAfter"] intValue]>1)))return NO;
        if(![@[@"pending",@"readback_verified",@"write_failed_no_retry",@"readback_unconfirmed"] containsObject:row[@"state"]?:@""])return NO;
    }
    return YES;
}
static BOOL STRunWhole(id n) {
    return [n isKindOfClass:NSNumber.class]&&CFGetTypeID((__bridge CFTypeRef)n)==CFNumberGetTypeID()&&
        strchr("cCsSiIlLqQ",[n objCType][0])&&[n compare:@([n longLongValue])]==NSOrderedSame;
}
static BOOL STRunValidJournal(id journal) {
    if(![journal isKindOfClass:NSDictionary.class]||!STRunWhole(journal[@"schema"])||
       ![journal[@"schema"] isEqual:@5]||![journal[@"kind"] isEqual:@"smooth_runtime"])return NO;
    if(journal[@"quiesced"]&&(!STPathsStrictBoolean(journal[@"quiesced"])||![journal[@"quiesced"] boolValue]))return NO;
    STCapRecord capacityRecord;
    if(!STCapacityDecodeRecord(journal[@"capacity"],&capacityRecord))return NO;
    id device=journal[@"device"],boot=journal[@"boot"],knobs=journal[@"knobs"],records=journal[@"protectionRecords"];
    if(![device isKindOfClass:NSDictionary.class]||[device count]!=2||
       !STBootValid(boot)||
       ![knobs isKindOfClass:NSDictionary.class]||!STRunValidKnobs(knobs)||!STBandValidateRecords(records))return NO;
    for(NSString *key in @[@"hw.machine",@"kern.osversion"])
        if(![device[key] isKindOfClass:NSString.class]||![device[key] length]||[device[key] length]>128)return NO;
    if(journal[@"legacyObservedSession"]&&
       (STBootModern(boot)||!STBootUUIDObject(journal[@"legacyObservedSession"])))return NO;
    NSString *stamp=STBootStamp(boot);
    for(NSDictionary *row in records)if(![row[@"boot"] isEqual:stamp])return NO;
    return YES;
}
// syscall/write/readback is not atomic against Apple's freezer or other tweaks.
// Legacy observations are not ownership proofs. Freeze this legacy tree until a
// later, different kernel session is observed; never replay or delete its writes.
static int STRunHoldLegacy(NSDictionary *previous,NSDictionary *boot,NSDictionary *device,
                           NSDictionary *settings,BOOL dry) {
    if(dry||STPolicyCanceled())return EX_TEMPFAIL;
    NSMutableDictionary *held=[previous mutableCopy];
    if(!held[@"legacyObservedSession"]) {
        held[@"legacyObservedSession"]=boot[@"sessionUUID"];
        if(STPolicyCanceled()||!STBootSame(boot,STRunBoot()))return EX_TEMPFAIL;
        if(!STRunStore(ST_BACKUP_LEAF,held))return EX_IOERR;
    }
    NSDictionary *recovery=STRunRecovery(held,NO);
    if(!recovery[@"journalSnapshot"])return EX_IOERR;
    NSMutableDictionary *unknown=[recovery mutableCopy];unknown[@"legacyUnbound"]=@YES;
    NSString *why=@"旧执行记录没有启动编号，原件和未决操作均保留；本次启动不认领、不重放，也不自动撤销。等待后续真实新启动确认归档；不会自动重启";
    unknown[@"reason"]=why;
    NSDictionary *deferred=STRunFeature(@"deferred",why);
    NSDictionary *status=@{@"schema":@5,@"device":device,@"boot":boot,@"takenAt":@(NSDate.date.timeIntervalSince1970),
        @"tuningEnabled":(STPathsStrictBoolean(settings[@"tuning_enabled"])&&[settings[@"tuning_enabled"] boolValue])?@YES:@NO,
        @"state":@"conflict",@"reason":why,@"features":@{@"freezer":deferred,@"capacity":deferred,@"protection":deferred,@"customTargets":deferred},
        @"parameterPolicy":@"explicit-core-v2",@"capacityPolicy":@"increase-only-19F77-v1",@"capacityRecord":held[@"capacity"]?:@{},
        @"settingsSnapshot":settings,@"protectionSnapshot":STBandProtectedIdentifiers(),@"recovery":unknown,
        @"lifecycle":@{@"operation":@"legacy-hold",@"journalSnapshot":held},@"performanceValidated":@NO,@"budgetResetAttempted":@NO};
    if(STPolicyCanceled()||!STBootSame(boot,STRunBoot()))return EX_TEMPFAIL;
    if(![STRunComparableStatus(status) isEqual:STRunComparableStatus(STRuntimeStatus())]&&!STRunStore(ST_STATUS_LEAF,status))return EX_IOERR;
    return EX_TEMPFAIL;
}
// On an unexpected value, stop that capability; do not fight another writer.
static NSDictionary *STRunKnob(NSString *key,int32_t target,BOOL restoring,BOOL dry,
                              NSMutableDictionary *journal,NSMutableDictionary *records) {
    if(!STSmoothKnownKnob(key.UTF8String))return STRunFeature(@"failed",@"不在当前普通参数名单内，拒绝写入或恢复");
    if(!restoring) {
        long long low=0,high=0;NSString *why=nil;
        if(!STKnobRange(key,&low,&high,&why)||target<low||target>high)
            return STRunFeature(@"failed",why?:[NSString stringWithFormat:@"目标%d超出此接口的适配范围%lld…%lld；没有自动改为别的值",target,low,high]);
    }
    STItem *item=STProbeNamed(key);
    if(!item.present)return STRunFeature(item&&item.state==STStateMissing?@"unsupported":@"failed",item.errorLabel?:@"接口读取失败，不能当作接口不存在");
    if(item.kind!=STKindInt||item.rawSize!=4)return STRunFeature(@"failed",@"接口宽度与声明不一致");
    if(item.signedValue<0||item.signedValue>INT32_MAX)return STRunFeature(@"failed",@"当前值超出可恢复的非负32位记录范围；未写入");
    int32_t current=(int32_t)item.signedValue;
    NSDictionary *old=records[key];
    if(old&&(![old isKindOfClass:NSDictionary.class]||![old[@"before"] isKindOfClass:NSNumber.class]||![old[@"after"] isKindOfClass:NSNumber.class]))
        return STRunFeature(@"conflict",@"旧执行记录损坏，未写入");
    BOOL priorUnresolved=old&&STSmoothAttemptUnresolved([old[@"state"] UTF8String])&&
        old[@"previousAfter"]&&current==[old[@"previousAfter"] intValue];
    if(old&&!STSmoothOwnedValue(current,[old[@"before"] intValue],[old[@"after"] intValue])&&!priorUnresolved)
        return STRunFeature(@"conflict",@"系统或其它插件改变了参数，保留现场，不反复覆盖");
    if(restoring) {
        if(!old)return STRunFeature(@"unchanged",@"没有本轮需要撤销的改动");
        target=[old[@"before"] intValue];
    }
    if(old&&STSmoothAttemptUnresolved([old[@"state"] UTF8String])&&!(restoring&&current==target))
        return STRunFeature(@"deferred",@"上次请求失败或结果未确认；保留记录，不自动重放应用或撤销");
    if(current==target) {
        if(restoring&&old&&!dry){[records removeObjectForKey:key];journal[@"knobs"]=records;if(!STRunStore(ST_BACKUP_LEAF,journal))return STRunFeature(@"failed",@"恢复值已相同，但记录未保存");}
        return STRunFeature(@"unchanged",@"当前读回值已一致");
    }
    if(old&&!restoring&&!STSmoothRetargetAllowed(current,[old[@"after"] intValue],[old[@"state"] UTF8String]))
        return STRunFeature(@"conflict",@"当前值不再等于上次已确认结果；没有借新设置覆盖外部改动");
    if(dry)return STRunFeature(@"planned",[NSString stringWithFormat:@"%d → %d；未执行",current,target]);
    if(STPolicyCanceled()||!STPolicyWriteAllowed(NULL))return STRunFeature(@"deferred",@"设置已改变或取消；没有开始这次写入");
    NSMutableDictionary *row=[@{ @"before":old[@"before"]?:@(current),@"after":@(target),@"state":@"pending" } mutableCopy];
    if(restoring)row[@"after"]=old[@"after"];
    if(old)row[@"previousAfter"]=old[@"after"];
    records[key]=row;journal[@"knobs"]=records;
    if(!STRunStore(ST_BACKUP_LEAF,journal))return STRunFeature(@"failed",@"无法保存写前记录；没有写入");
    STItem *last=STProbeNamed(key);
    if(!last.present||last.kind!=STKindInt||last.rawSize!=4||last.signedValue!=current||!STPolicyWriteAllowed(NULL)) {
        // This control-flow path has not called either writer. Restore only
        // our metadata, never a kernel value, so cancellation does not erase
        // the previous successful apply's recovery record. If persistence
        // fails, the durable pending intent stays unknown and is not replayed.
        if(old)records[key]=old;else [records removeObjectForKey:key];
        journal[@"knobs"]=records;
        if(!STRunStore(ST_BACKUP_LEAF,journal))
            return STRunFeature(@"failed",@"提交前已停止且没有写入；旧记录保存失败，保留未决证据，不自动重放");
        return STRunFeature(@"conflict",@"提交前状态改变；没有写入，已保留上次确认的恢复记录");
    }
    NSString *why=nil;int failure=0;
    if(restoring) {
        int32_t value=target;
        failure=sysctlbyname(key.UTF8String,NULL,NULL,&value,sizeof(value))==0?0:(errno?:EIO);
    } else failure=STWriteKnob(key,target,&why);
    STItem *after=STProbeNamed(key);
    BOOL matched=after.present&&after.kind==STKindInt&&after.rawSize==4&&after.signedValue==target;
    row[@"state"]=failure?@"write_failed_no_retry":matched?@"readback_verified":@"readback_unconfirmed";
    row[@"errno"]=@(failure);
    if(!failure&&matched&&restoring)[records removeObjectForKey:key];else records[key]=row;
    journal[@"knobs"]=records;
    if(!STRunStore(ST_BACKUP_LEAF,journal))return STRunFeature(@"failed",@"已尝试写入但结果记录保存失败；不能宣称完成");
    if(failure)return STRunFeature(@"failed",why?:[NSString stringWithFormat:@"系统拒绝（%d），没有改走内核写入或重试",failure]);
    return STRunFeature(matched?@"applied":@"failed",matched?@"系统调用成功且读回一致；不是体感验收":@"读回不一致，保留记录，不重试");
}

// Build the original ordinary group once from the bound settings snapshot.
// A malformed override is a failure for that item, not permission to fall back
// to a default the user did not choose. No budget/capacity/kernel-write keys.
static NSMutableDictionary *STRunTargets(NSDictionary *settings,NSMutableDictionary *errors,NSMutableSet *customKeys) {
    NSMutableDictionary *targets=[NSMutableDictionary dictionary];
    id choice=settings[@"core_tuning_selected"];
    BOOL explicitlySelected=STPathsStrictBoolean(choice)&&[choice boolValue];
    // Missing/false choice never opts legacy enabled installations into this group.
    if(!STSmoothChoiceEnabled(YES,explicitlySelected))return targets;
    for(size_t i=0;i<ST_SMOOTH_DEFAULT_COUNT;i++) {
        if(STLocalCoreDefaultSelected(STSmoothDefaults[i].key,explicitlySelected))
            targets[@(STSmoothDefaults[i].key)]=@(STSmoothDefaults[i].value);
    }
    NSString *swap=@"kern.memorystatus_swap_all_apps",*band=@"kern.memorystatus_freeze_max_candidate_band";
    id swapSetting=settings[@"swap_all_apps"];
    if(swapSetting) {
        if([swapSetting isKindOfClass:NSNumber.class]&&([swapSetting isEqual:@0]||[swapSetting isEqual:@1]))
            targets[swap]=@([swapSetting boolValue]?1:0);
        else errors[swap]=STRunFeature(@"failed",@"整应用换出保存值无效，未写入");
    }
    id overrides=settings[@"targets"];
    if(overrides&&(![overrides isKindOfClass:NSDictionary.class]||[overrides count]>32)) {
        errors[@"targets"]=STRunFeature(@"failed",@"自选参数字典无效，未套用其中任何值");
        [customKeys addObject:@"targets"];return targets;
    }
    if(!overrides[band])errors[band]=STRunFeature(@"unsupported",@"原预设band 40超出适配范围0…20；不自动夹成20，保留当前值，需合法自选值才申请");
    for(id key in overrides) {
        if(![key isKindOfClass:NSString.class]) {
            errors[@"targets"]=STRunFeature(@"failed",@"自选参数名不是字符串，未写入此项");[customKeys addObject:@"targets"];continue;
        }
        [customKeys addObject:key];id value=overrides[key];long long low=0,high=0;NSString *why=nil;
        BOOL valid=STSmoothKnownKnob([key UTF8String])&&STRunInt32(value)&&
            STKnobRange(key,&low,&high,&why)&&[value longLongValue]>=low&&[value longLongValue]<=high;
        if([key isEqual:swap]&&swapSetting&&![value isEqual:targets[swap]])valid=NO;
        if(!valid) {
            [targets removeObjectForKey:key];errors[key]=STRunFeature(@"failed",why?:@"自选值不合法或与面板开关冲突；没有偷偷套回默认值");
        } else if(!errors[key])targets[key]=value;
    }
    return targets;
}

// The protection implementation is separate from the freezer parameter group.
// Persist-before-submit is shared with the daemon's same-boot journal.
extern NSDictionary *STBandReconcile(NSArray<NSString *> *,NSArray<NSDictionary *> *,BOOL,BOOL,BOOL (^)(NSArray *));
static int STRunApply(BOOL dry,BOOL protectionOnly,BOOL restoreOnly) {
    NSMutableDictionary *diagnostic=STDiagnosticsBegin(restoreOnly?@"restore":protectionOnly?@"protection_tick":@"apply",!dry,protectionOnly);
    int diagnosticResult=(^int {
    STDiagnosticsStep(diagnostic,@"identity");
    if(!STPolicyTargetSupported(NULL)||(!dry&&geteuid()!=0))return EX_NOPERM;
    NSDictionary *device=STRunDevice(),*boot=STRunBoot();
    STDiagnosticsStep(diagnostic,@"boot");
    if(!boot)return EX_UNAVAILABLE;
    STDiagnosticsStep(diagnostic,@"mutation_lock");
    NSError *error=nil;int lease=dry?-1:STPathsMutationLock(&error);
    if(!dry&&lease<0)return EX_TEMPFAIL;
    BOOL scope=NO;int exitCode=EX_SOFTWARE;
    @try {
        STDiagnosticsStep(diagnostic,@"settings_read");
        id savedSettings=STPathsReadObject(ST_SETTINGS_LEAF,&error);
        if((!savedSettings&&error.code!=ENOENT)||(savedSettings&&![savedSettings isKindOfClass:NSDictionary.class]))return EX_DATAERR;
        NSDictionary *settings=savedSettings?:@{};
        if(!STKSettingsValid(settings))return EX_DATAERR;
        BOOL keyboardSelected=STKEnabled(settings)&&STKTargets(settings).count>0;
        BOOL configuredEnabled=STPathsStrictBoolean(settings[@"tuning_enabled"])&&[settings[@"tuning_enabled"] boolValue];
        BOOL coreTuningSelected=STPathsStrictBoolean(settings[@"core_tuning_selected"])&&[settings[@"core_tuning_selected"] boolValue];
        BOOL enabled=configuredEnabled&&!restoreOnly;
        STDiagnosticsStep(diagnostic,@"journal_read");
        id previous=STPathsReadObject(ST_BACKUP_LEAF,&error);
        if((!previous&&error.code!=ENOENT)||(error&&error.code!=ENOENT)||(previous&&![previous isKindOfClass:NSDictionary.class]))return EX_DATAERR;
        if([previous[@"schema"] isEqual:@3])return EX_TEMPFAIL; // retain the old explicit transaction
        if(previous&&(!STRunValidJournal(previous)||![previous[@"device"] isEqual:device]))return EX_DATAERR;
        if(STBootLegacyNeedsHold(previous,boot))return STRunHoldLegacy(previous,boot,device,settings,dry);
        if(!restoreOnly&&[previous[@"quiesced"] boolValue]) {
            fputs("runtime is quiesced; explicit clean resume required, no new tuning\n",stderr);return EX_TEMPFAIL;
        }
        NSMutableDictionary *journal;
        if([previous[@"schema"] isEqual:@5]&&[previous[@"kind"] isEqual:@"smooth_runtime"]&&STBootSame(previous[@"boot"],boot)&&[previous[@"device"] isEqual:device])journal=[previous mutableCopy];
        else {
            journal=[@{ @"schema":@5,@"kind":@"smooth_runtime",@"device":device,@"boot":boot,@"knobs":@{},@"protectionRecords":@[] } mutableCopy];
            if(previous) {
                journal[@"priorSnapshot"]=[previous copy];
                if(!dry) {
                    if(STPolicyCanceled()||!STBootSame(boot,STRunBoot()))return EX_TEMPFAIL;
                    if(!STRunStore(ST_BACKUP_LEAF,journal))return EX_IOERR;
                }
            }
        }
        if(![journal[@"knobs"] isKindOfClass:NSDictionary.class]||![journal[@"protectionRecords"] isKindOfClass:NSArray.class]||
           !STRunValidKnobs(journal[@"knobs"]))return EX_DATAERR;
        NSMutableDictionary *records=[journal[@"knobs"] mutableCopy];
        // Capture only a bound prior receipt before this invocation alters its journal.
        NSDictionary *prior=STRuntimeStatus();
        NSString *reason=nil;
        STDiagnosticsStep(diagnostic,@"policy");
        scope=restoreOnly?STPolicyBeginRuntimeRestore(dry,settings,&reason):STPolicyBeginRuntimeMutation(dry,!enabled,settings,&reason);
        if(!scope){fprintf(stderr,"runtime policy refused: %s\n",reason.UTF8String?:"unknown");return EX_NOPERM;}
        if(restoreOnly&&!dry) {
            if(STPolicyCanceled()||!STPolicyWriteAllowed(NULL))return EX_TEMPFAIL;
            journal[@"quiesced"]=@YES;
            if(!STRunStore(ST_BACKUP_LEAF,journal))return EX_IOERR;
        }
        // Only actual settings changes/startup run the freezer group, not each protection tick.
        NSMutableDictionary *rows=[NSMutableDictionary dictionary];BOOL failed=NO;
        BOOL defaultBandSkipped=NO;
        NSMutableSet *customKeys=[NSMutableSet set];
        STDiagnosticsStep(diagnostic,@"freezer");
        if(!protectionOnly) {
            NSMutableDictionary *errors=[NSMutableDictionary dictionary];
            NSDictionary *targets=enabled?STRunTargets(settings,errors,customKeys):@{};
            [rows addEntriesFromDictionary:errors];
            for(NSString *key in errors) {
                BOOL expectedSkip=STSmoothDefaultSkip(key.UTF8String,[errors[key][@"state"] UTF8String],
                    enabled&&coreTuningSelected,[customKeys containsObject:key]||targets[key]!=nil,records[key]!=nil);
                if(expectedSkip)defaultBandSkipped=YES;else failed=YES;
            }
            id savedTargets=settings[@"targets"];
            BOOL targetContainerInvalid=enabled&&savedTargets&&
                (![savedTargets isKindOfClass:NSDictionary.class]||[savedTargets count]>32);
            NSMutableSet *work=[NSMutableSet setWithArray:records.allKeys];[work addObjectsFromArray:targets.allKeys];
            for(NSString *key in [[work allObjects] sortedArrayUsingSelector:@selector(compare:)]) {
                if(targetContainerInvalid)break;
                if(errors[key])continue;
                BOOL restore=!enabled||!targets[key];
                int32_t target=restore?0:[targets[key] intValue];
                id requested=restore?records[key][@"before"]?:NSNull.null:@(target);
                NSDictionary *result=STRunKnob(key,target,restore,dry,journal,records);
                NSMutableDictionary *detail=[result mutableCopy];detail[@"requested"]=requested;
                detail[@"operation"]=restore?@"restore":@"apply";rows[key]=detail;
                NSString *state=result[@"state"];
                if(![@[@"applied",@"unchanged",@"planned"] containsObject:state])failed=YES;
                if(STPolicyCanceled()){failed=YES;break;}
            }
        }
        BOOL freezerFailed=failed;
        // Clearing an existing protection must survive withdrawing the master
        // switch. STBand gates NEW enables by the current master/list itself.
        STPolicyEndMutation();scope=restoreOnly?STPolicyBeginRuntimeRestore(dry,settings,&reason):STPolicyBeginRuntimeMutation(dry,YES,settings,&reason);
        if(!scope)return EX_NOPERM;
        STDiagnosticsStep(diagnostic,@"protection");
        NSArray *selected=STBandProtectedIdentifiers();
        NSDictionary *protection=STBandReconcile(selected,journal[@"protectionRecords"],enabled,dry,^BOOL(NSArray *pending){
            NSMutableDictionary *next=[journal mutableCopy];next[@"protectionRecords"]=pending;
            if(!STRunValidJournal(next)||(!dry&&!STRunStore(ST_BACKUP_LEAF,next)))return NO;
            journal[@"protectionRecords"]=pending;return YES;
        });
        // A failed intent may be durable but unconfirmed. Never let a later
        // capacity save overwrite it or a rejected mixed-identity candidate.
        if([protection[@"state"] isEqual:@"journal-failed"])return EX_IOERR;
        if(!STBootSame(boot,STRunBoot()))return EX_TEMPFAIL;
        if(!protection)protection=STRunFeature(@"failed",@"保护模块没有有效回执");
        NSMutableDictionary *protectionView=[protection mutableCopy];
        NSString *rawState=protection[@"state"]?:@"missing";protectionView[@"nativeState"]=rawState;
        if([rawState isEqual:@"ok"]) {
            BOOL active=NO,uncertain=NO;
            for(NSDictionary *row in protection[@"records"]) {
                if([row[@"phase"] isEqual:@"active"])active=YES;else uncertain=YES;
            }
            protectionView[@"state"]=uncertain?@"deferred":!enabled?@"disabled":active?@"applied":(selected.count||keyboardSelected)?@"deferred":@"unchanged";
            NSMutableDictionary *skipCounts=[protection[@"discovery"][@"skipCounts"] isKindOfClass:NSDictionary.class]?[protection[@"discovery"][@"skipCounts"] mutableCopy]:[NSMutableDictionary dictionary];
            NSUInteger scanned=[protection[@"discovery"][@"scanned"] unsignedIntegerValue];
            NSUInteger candidates=[protection[@"discovery"][@"matchedMainCandidates"] unsignedIntegerValue];
            NSUInteger extensions=[skipCounts[@"extension-not-main-app"] unsignedIntegerValue];
            NSUInteger keyboards=[protection[@"discovery"][@"matchedKeyboardCandidates"] unsignedIntegerValue];
            NSDictionary *skipLabels=@{@"invalid-pid":@"PID无效",@"self-process":@"自身进程",@"already-seen-pid":@"PID已检查",
                @"path-unavailable":@"路径读取失败",@"not-application-main-path":@"非支持主App路径",
                @"path-unsafe-text":@"路径含不安全组件",@"path-prefix-unsupported":@"非支持App容器前缀",
                @"path-container-invalid":@"App容器UUID无效",@"path-main-shape-invalid":@"非三段主App路径",
                @"info-unreadable":@"Info读取失败",@"bundle-id-missing-or-invalid":@"应用标识缺失",@"not-selected":@"非所选App",
                @"main-executable-metadata-mismatch":@"主程序信息不匹配",@"extension-not-main-app":@"扩展不属于主App保护范围"};
            NSMutableArray *skipParts=[NSMutableArray array];
            for(NSString *skipKey in [[skipCounts allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
                NSUInteger count=[skipCounts[skipKey] unsignedIntegerValue];if(!count)continue;
                NSString *label=skipLabels[skipKey]?:@"其它筛选跳过";
                [skipParts addObject:[NSString stringWithFormat:@"%@%lu",label,(unsigned long)count]];
            }
            NSString *skipText=skipParts.count?[NSString stringWithFormat:@"筛除：%@",[skipParts componentsJoinedByString:@"、"]]:@"筛除：无";
            NSString *scanText=[NSString stringWithFormat:@"进程筛选：扫描%lu、主App候选%lu、键盘候选%lu、其他扩展跳过%lu（扩展不等于主App已受保护）。%@",
                (unsigned long)scanned,(unsigned long)candidates,(unsigned long)keyboards,(unsigned long)extensions,skipText];
            NSString *baseReason=active?@"后台提升已接受并有同身份记录；不代表永久保活或独占保护":
                (selected.count||keyboardSelected)&&enabled?@"没有活动记录；以主App/键盘各自筛选原因判断是否找到符合资格的候选":@"没有新增保护；撤销由系统后续调度生效";
            protectionView[@"reason"]=[NSString stringWithFormat:@"%@。%@",baseReason,scanText];
        } else if([rawState isEqual:@"dry-run"])protectionView[@"state"]=@"planned";
        else if(![rawState isEqual:@"deferred"])protectionView[@"state"]=@"failed";
        NSUInteger mainRecords=0,keyboardRecords=0;
        for(NSDictionary *record in journal[@"protectionRecords"])
            if([record[@"origin"] isEqual:@"stband-v1"])mainRecords++;else keyboardRecords++;
        protectionView[@"mainRecordCount"]=@(mainRecords);
        protectionView[@"keyboardRecordCount"]=@(keyboardRecords);
        protectionView[@"keyboardSelected"]=@(keyboardSelected);
        protection=STRunObserved(protectionView);
        if(![@[@"applied",@"unchanged",@"disabled",@"planned"] containsObject:protection[@"state"]])failed=YES;
        BOOL priorMatches=[prior[@"settingsSnapshot"] isEqual:settings]&&[prior[@"protectionSnapshot"] isEqual:selected];
        id priorFeatures=prior[@"features"];
        id priorFreezer=[priorFeatures isKindOfClass:NSDictionary.class]?priorFeatures[@"freezer"]:nil;
        if(![priorFreezer isKindOfClass:NSDictionary.class])priorFreezer=nil;
        NSString *priorState=[priorFreezer[@"state"] isKindOfClass:NSString.class]?priorFreezer[@"state"]:nil;
        NSDictionary *counts=STRunKnobCounts(rows);
        NSUInteger good=[counts[@"applied"] unsignedIntegerValue]+[counts[@"unchanged"] unsignedIntegerValue]+[counts[@"planned"] unsignedIntegerValue];
        NSUInteger unsupported=[counts[@"unsupported"] unsignedIntegerValue];
        NSString *freezerState=@(STSmoothFreezerReceipt(protectionOnly,priorMatches,priorState.UTF8String,freezerFailed,enabled,dry));
        NSDictionary *freezer=protectionOnly&&priorMatches&&priorState?priorFreezer:nil;
        if(!protectionOnly) {
            if(freezerFailed)freezerState=good?@"partial":unsupported==rows.count&&unsupported?@"unsupported":@"failed";
            else if(defaultBandSkipped)freezerState=dry?@"planned":@"applied_with_skips";
            else if(enabled&&!coreTuningSelected)freezerState=@"unchanged";
        }
        if(!freezer) {
            NSString *baseReason=protectionOnly?@"本轮只检查保护；没有当前配置的冻结回执，不能认定已应用":
                !enabled?@"已停新增调优；仅撤销同次启动有记录且当前值一致的改动":
                !coreTuningSelected?@"未选择冻结调优：不套预设，仅处理此前已记录的恢复；容量与保护不受此开关影响":
                @"逐项系统调用与读回如下；缺失或范围冲突不连带掩盖其它项结果";
            freezer=@{@"state":freezerState,@"reason":baseReason,@"details":rows,@"counts":counts,
                @"detailsText":STRunKnobDetailsText(rows)};
            if(!protectionOnly)freezer=STRunObserved(freezer);
        }
        // Capacity is last: a failed journal persistence cannot be overwritten
        // by a later protection/knob save in this invocation. Protection ticks
        // reuse only a bound receipt and never read or write kernel capacity.
        STDiagnosticsStep(diagnostic,@"capacity");
        NSDictionary *capacity=nil;
        if(protectionOnly) {
            id oldCapacity=[priorFeatures isKindOfClass:NSDictionary.class]?priorFeatures[@"capacity"]:nil;
            capacity=priorMatches&&[oldCapacity isKindOfClass:NSDictionary.class]?oldCapacity:
                STRunFeature(@"deferred",@"本轮只检查保护；没有当前容量回执，不读写容量");
        } else {
            STPolicyEndMutation();scope=restoreOnly?STPolicyBeginRuntimeRestore(dry,settings,&reason):STPolicyBeginRuntimeMutation(dry,!enabled,settings,&reason);
            if(!scope)capacity=STRunFeature(@"deferred",@"容量执行前设置或权限已改变，未提交");
            else capacity=STCapacityReconcile(settings[@"capacity_mb"],enabled,dry,journal[@"capacity"],^BOOL(NSDictionary *pending){
                if(pending)journal[@"capacity"]=pending;else [journal removeObjectForKey:@"capacity"];
                return dry||STRunStore(ST_BACKUP_LEAF,journal);
            });
        }
        if(!capacity)capacity=STRunFeature(@"failed",@"容量模块没有有效回执");
        if(![@[@"applied",@"unchanged",@"planned"] containsObject:capacity[@"state"]])failed=YES;
        if(![@[@"applied",@"applied_with_skips",@"unchanged",@"disabled",@"planned"] containsObject:freezer[@"state"]])failed=YES;
        BOOL customTargets=enabled&&coreTuningSelected&&settings[@"targets"]!=nil&&
            (![settings[@"targets"] isKindOfClass:NSDictionary.class]||[settings[@"targets"] count]>0);
        NSMutableDictionary *customDetails=[NSMutableDictionary dictionary];BOOL customFailed=NO,customDeferred=NO,customUnsupported=NO;
        for(NSString *key in customKeys) {
            NSDictionary *row=rows[key]?:STRunFeature(@"deferred",@"本轮在此项前停止，没有执行证据");customDetails[key]=row;
            NSString *state=row[@"state"];
            if([state isEqual:@"failed"]||[state isEqual:@"conflict"])customFailed=YES;
            else if([state isEqual:@"deferred"])customDeferred=YES;
            else if([state isEqual:@"unsupported"])customUnsupported=YES;
        }
        NSDictionary *custom=nil;
        if(protectionOnly) {
            id oldCustom=[priorFeatures isKindOfClass:NSDictionary.class]?priorFeatures[@"customTargets"]:nil;
            custom=priorMatches&&[oldCustom isKindOfClass:NSDictionary.class]?oldCustom:STRunFeature(@"deferred",@"本轮只检查保护，没有当前自选参数回执");
        } else custom=@{ @"state":!enabled?@"disabled":!customTargets?@"unchanged":customFailed?@"failed":customDeferred?@"deferred":customUnsupported?@"unsupported":dry?@"planned":@"applied",
            @"reason":@"自选值与普通参数共用逐项验证、写前记录和读回；只认本轮证据，不表示原生效果已验收",@"details":customDetails };
        if(!protectionOnly)custom=STRunObserved(custom);
        if(![@[@"applied",@"unchanged",@"disabled",@"planned"] containsObject:custom[@"state"]])failed=YES;
        BOOL remaining=[journal[@"knobs"] count]||[journal[@"protectionRecords"] count]||journal[@"capacity"];
        if((restoreOnly||!enabled)&&remaining)failed=YES;
        NSDictionary *features=@{ @"freezer":freezer,@"capacity":capacity,@"protection":protection,@"customTargets":custom };
        BOOL sameInput=[settings isEqual:STCurrentSettings()]&&[selected isEqual:STBandProtectedIdentifiers()];
        if(!sameInput)failed=YES;
        NSMutableDictionary *status=[@{ @"schema":@5,@"device":device,@"boot":boot,@"takenAt":@([[NSDate date] timeIntervalSince1970]),@"tuningEnabled":@(configuredEnabled),@"state":failed?@"partial":restoreOnly?@"quiesced":enabled?@"applied":@"disabled",@"features":features,@"performanceValidated":@NO,@"budgetResetAttempted":@NO } mutableCopy];
        // A handled default exclusion is not full preset application. Keep the
        // aggregate visibly partial even when the operation itself returned OK.
        if([freezer[@"state"] isEqual:@"applied_with_skips"])status[@"state"]=@"partial";
        status[@"parameterPolicy"]=@"explicit-core-v2";
        status[@"capacityPolicy"]=@"increase-only-19F77-v1";status[@"capacityRecord"]=journal[@"capacity"]?:@{};
        status[@"settingsSnapshot"]=settings;status[@"protectionSnapshot"]=selected;
        status[@"recovery"]=STRunRecovery(journal,dry);
        if(!status[@"recovery"][@"journalSnapshot"]){failed=YES;status[@"state"]=@"partial";}
        if(restoreOnly)status[@"lifecycle"]=@{ @"operation":@"restore-only",@"quiesced":@YES,@"journalSnapshot":[journal copy],
            @"remainingKnobs":@([journal[@"knobs"] count]),@"remainingProtection":@([journal[@"protectionRecords"] count]),@"remainingCapacity":(journal[@"capacity"]!=nil)?@YES:@NO,
            @"reason":@"停止新增调优；仅撤销已记载改动，不宣称恢复其它插件或系统调度历史" };
        if(!sameInput||STPolicyCanceled())status[@"state"]=@"conflict";
        if(dry){printf("runtime dry-run: %s\n",status.description.UTF8String);return failed?EX_UNAVAILABLE:EX_OK;}
        // Stable protection ticks do not cause periodic preferences writes/UI refreshes.
        NSDictionary *comparable=STRunComparableStatus(status),*oldComparable=STRunComparableStatus(prior);
        STDiagnosticsStep(diagnostic,@"status_save");
        if((!protectionOnly||![comparable isEqual:oldComparable])&&!STRunStore(ST_STATUS_LEAF,status))return EX_IOERR;
        exitCode=(failed||!sameInput||STPolicyCanceled())?EX_UNAVAILABLE:EX_OK;
    } @finally {if(scope)STPolicyEndMutation();if(lease>=0)close(lease);}
    return exitCode;

    })();
    STDiagnosticsEnd(diagnostic,diagnosticResult);
    return diagnosticResult;
}
int STRuntimeApply(BOOL dry,BOOL protectionOnly) {return STRunApply(dry,protectionOnly,NO);}
int STRuntimeRestore(BOOL dry) {
    NSMutableDictionary *diagnostic=STDiagnosticsBegin(@"restore",!dry,NO);
    int diagnosticResult=(^int {
    if(!STPolicyTargetSupported(NULL)||(!dry&&geteuid()!=0))return EX_NOPERM;
    STDiagnosticsStep(diagnostic,@"daemon_lock");
    int daemonLease=dry?-1:STPathsDaemonLock(NULL);
    if(!dry&&daemonLease<0){fputs("watch still running or lease unavailable; no restore\n",stderr);return EX_TEMPFAIL;}
    int result=EX_SOFTWARE;
    @try { result=STRunApply(dry,NO,YES); }
    @finally {if(daemonLease>=0)close(daemonLease);}
    fprintf(stderr,"restore-only exit=%d; nonzero means unresolved: retain journal, do not remove package\n",result);
    return result;

    })();
    STDiagnosticsEnd(diagnostic,diagnosticResult);
    return diagnosticResult;
}
int STRuntimeResume(void) {
    NSMutableDictionary *diagnostic=STDiagnosticsBegin(@"resume",YES,NO);
    int diagnosticResult=(^int {
    STDiagnosticsStep(diagnostic,@"identity");
    if(geteuid()!=0||!STPolicyTargetSupported(NULL)||STPolicyCanceled())return EX_NOPERM;
    STDiagnosticsStep(diagnostic,@"daemon_lock");
    int daemonLease=STPathsDaemonLock(NULL);if(daemonLease<0)return EX_TEMPFAIL;
    int mutationLease=-1;int result=EX_SOFTWARE;
    @try {
        STDiagnosticsStep(diagnostic,@"mutation_lock");
        mutationLease=STPathsMutationLock(NULL);if(mutationLease<0)return EX_TEMPFAIL;
        STDiagnosticsStep(diagnostic,@"journal_read");
        NSError *error=nil;id journal=STPathsReadObject(ST_BACKUP_LEAF,&error);
        if(!journal&&error.code==ENOENT)return EX_OK;
        NSDictionary *boot=STRunBoot();
        if(error||!boot||!STRunValidJournal(journal)||![journal[@"device"] isEqual:STRunDevice()])return EX_DATAERR;
        if(STBootLegacyNeedsHold(journal,boot))return EX_TEMPFAIL;
        if(![journal[@"quiesced"] boolValue])return EX_OK;
        if(STBootSame(journal[@"boot"],boot)&&([journal[@"knobs"] count]||[journal[@"protectionRecords"] count]||journal[@"capacity"]))return EX_TEMPFAIL;
        // Retain prior-boot evidence; the next apply archives it, never replays it.
        if(STPolicyCanceled())return EX_TEMPFAIL;
        NSMutableDictionary *next=[journal mutableCopy];[next removeObjectForKey:@"quiesced"];
        STDiagnosticsStep(diagnostic,@"status_save");
        result=STRunStore(ST_BACKUP_LEAF,next)?EX_OK:EX_IOERR;
    } @finally {if(mutationLease>=0)close(mutationLease);close(daemonLease);}
    return result;

    })();
    STDiagnosticsEnd(diagnostic,diagnosticResult);
    return diagnosticResult;
}
static NSDictionary *STRunInputs(void) {
    NSMutableDictionary *snapshot=[NSMutableDictionary dictionary];
    for(NSString *leaf in @[ST_SETTINGS_LEAF,ST_PROTECT_LEAF]) {
        NSError *error=nil;NSData *bytes=nil;
        id object=STPathsReadObjectSnapshot(leaf,&bytes,&error);
        if((!object&&error.code!=ENOENT)||(error&&error.code!=ENOENT))return nil;
        NSDictionary *identity=STRunInputIdentity(leaf);if(!identity)return nil;
        snapshot[leaf]=@{ @"bytes":bytes?:NSNull.null,@"identity":identity };
    }
    return snapshot;
}
int STRuntimeWatch(unsigned interval,BOOL dry) {
    NSMutableDictionary *diagnostic=STDiagnosticsBegin(@"watch",!dry,NO);
    int diagnosticResult=(^int {
    STDiagnosticsStep(diagnostic,@"identity");
    if(interval<15||interval>3600)return EX_USAGE;
    if(dry)return STRuntimeApply(YES,NO);
    if(geteuid()!=0||!STPolicyTargetSupported(NULL))return EX_NOPERM;
    STDiagnosticsStep(diagnostic,@"daemon_lock");
    int daemonLease=STPathsDaemonLock(NULL);if(daemonLease<0)return EX_TEMPFAIL;
    // Serial worker: notification coalescing, no main-thread kernel/VM scanning.
    dispatch_queue_t queue=dispatch_queue_create("dev.pear.swaptune.runtime",DISPATCH_QUEUE_SERIAL);
    int token=-1;__block BOOL scheduled=NO;__block NSDictionary *lastInputs=nil;
    void (^applyFull)(void)=^{
        @autoreleasepool {
            NSDictionary *before=STRunInputs();if(!before){STDiagnosticsRuntimeEvent(@"inputs_invalid",0);lastInputs=nil;return;}
            STDiagnosticsRuntimeEvent(@"inputs_read",0);
            if([before isEqual:lastInputs])return;
            int result=STRuntimeApply(NO,NO);
            NSDictionary *after=STRunInputs();
            lastInputs=((result==EX_OK||result==EX_UNAVAILABLE)&&[before isEqual:after])?after:nil;
        }
    };
    void (^schedule)(void)=^{
        if(scheduled||STPolicyCanceled())return;scheduled=YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,250*NSEC_PER_MSEC),queue,^{scheduled=NO;if(!STPolicyCanceled())applyFull();});
    };
    STDiagnosticsStep(diagnostic,@"notify_register");
    if(notify_register_dispatch(STPathsSettingsChangedNotification.UTF8String,&token,queue,^(int n){(void)n;STDiagnosticsRuntimeEvent(@"notify_received",0);schedule();})!=NOTIFY_STATUS_OK){close(daemonLease);return EX_UNAVAILABLE;}
    dispatch_async(queue,schedule);
    dispatch_source_t timer=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,queue);
    dispatch_source_set_timer(timer,dispatch_time(DISPATCH_TIME_NOW,(int64_t)interval*NSEC_PER_SEC),(uint64_t)interval*NSEC_PER_SEC,3*NSEC_PER_SEC);
    dispatch_source_set_event_handler(timer,^{
        @autoreleasepool {
        if(STPolicyCanceled())return;
        NSDictionary *currentInputs=STRunInputs();
        if(!currentInputs){STDiagnosticsRuntimeEvent(@"inputs_invalid",0);lastInputs=nil;return;}
        // A missed notification changes these two files, not the polling cadence.
        // Stable inputs do NOT replay the ordinary parameter group.
        if(![currentInputs isEqual:lastInputs]){applyFull();return;}
        // Retain read-only follow-up for deferred clears even after the master
        // switch/list is empty. STBand never repeats an unknown native request.
        id saved=STPathsReadObject(ST_BACKUP_LEAF,NULL);
        BOOL pending=[saved isKindOfClass:NSDictionary.class]&&[saved[@"schema"] isEqual:@5]&&
            [saved[@"kind"] isEqual:@"smooth_runtime"]&&STBootSame(saved[@"boot"],STRunBoot())&&
            [saved[@"device"] isEqual:STRunDevice()]&&[saved[@"protectionRecords"] isKindOfClass:NSArray.class]&&[saved[@"protectionRecords"] count]>0;
        if(pending||(STPolicyTuningEnabled()&&STBandProtectedIdentifiers().count))STRuntimeApply(NO,YES);
        }
    });
    dispatch_resume(timer);
    while(!STPolicyCanceled()){struct timespec pause={1,0};nanosleep(&pause,NULL);}
    notify_cancel(token);dispatch_source_cancel(timer);dispatch_sync(queue,^{});close(daemonLease);
    STDiagnosticsStep(diagnostic,@"watch_stopped");
    return EX_OK;

    })();
    STDiagnosticsEnd(diagnostic,diagnosticResult);
    return diagnosticResult;
}
