// SPDX-License-Identifier: MIT
#import "STCapacity.h"
#import "STLocate.h"
#import "STKernel.h"
#import "STPolicy.h"
#include <string.h>
#include <errno.h>

static BOOL STCapacityInteger(id value,uint32_t maximum,uint32_t *out) {
    if(!out||![value isKindOfClass:NSNumber.class]||
       CFGetTypeID((__bridge CFTypeRef)value)!=CFNumberGetTypeID()||
       !strchr("cCsSiIlLqQ",[value objCType][0])||[value compare:@0]==NSOrderedAscending||
       [value compare:@(maximum)]==NSOrderedDescending)return NO;
    uint32_t n=[value unsignedIntValue];if([value compare:@(n)]!=NSOrderedSame)return NO;
    *out=n;return YES;
}
BOOL STCapacityDecodeRecord(id object,STCapRecord *record) {
    if(!record)return NO;memset(record,0,sizeof(*record));
    if(!object)return YES;
    if(![object isKindOfClass:NSDictionary.class]||[object count]!=5||
       ![object[@"policy"] isEqual:@"increase-only-19F77-v1"])return NO;
    NSString *state=object[@"state"];
    if(![state isKindOfClass:NSString.class])return NO;
    STCapRecord r={0};
    r.phase=[state isEqual:@"pending"]?STCapPending:[state isEqual:@"readback_verified"]?STCapVerified:
        [state isEqual:@"unknown"]?STCapUnknown:STCapNone;
    if(!r.phase||!STCapacityInteger(object[@"before"],32,&r.before)||
       !STCapacityInteger(object[@"after"],32,&r.after)||
       !STCapacityInteger(object[@"previousAfter"],32,&r.previousAfter)||!STCapRecordValid(r))return NO;
    *record=r;return YES;
}
static NSDictionary *STCapacityEncode(STCapRecord r) {
    if(r.phase==STCapNone)return nil;
    return @{ @"policy":@"increase-only-19F77-v1",@"state":r.phase==STCapPending?@"pending":r.phase==STCapVerified?@"readback_verified":@"unknown",
        @"before":@(r.before),@"after":@(r.after),@"previousAfter":@(r.previousAfter) };
}
@interface STCapacityContext : NSObject
@property(nonatomic,copy) BOOL (^persist)(NSDictionary *);
@property(nonatomic) STSIState observationState;
@property(nonatomic) STLocalCapIssue issue;
@property(nonatomic) NSUInteger observationCount;
@property(nonatomic) NSUInteger persistCount;
@end
@implementation STCapacityContext
@end
static void STCapacityKeepIssue(STCapacityContext *context,STLocalCapIssue issue) {
    if(context.issue.kind==STLocalCapKindNone&&issue.kind!=STLocalCapKindNone)context.issue=issue;
}
static bool STCapacityObserve(void *context,STSIObservation *value) {
    STCapacityContext *c=(__bridge STCapacityContext *)context;c.observationCount++;
    STLocalCapIssue issue={0};
    c.observationState=STLocateSwapObserveDetailed(value,&issue);
    STCapacityKeepIssue(c,issue);
    return c.observationState==STSIOK;
}
static bool STCapacityAllowed(void *context,uint32_t files) {
    STCapacityContext *c=(__bridge STCapacityContext *)context;BOOL allowed=STPolicyCapacityIncreaseAllowed(files);
    if(!allowed)STCapacityKeepIssue(c,(STLocalCapIssue){STLocalCapStageAllowed,STLocalCapKindPolicyDenied,EPERM});
    return allowed;
}
static bool STCapacityCanceled(void *context) {
    STCapacityContext *c=(__bridge STCapacityContext *)context;BOOL canceled=STPolicyCanceled();
    if(canceled)STCapacityKeepIssue(c,(STLocalCapIssue){STLocalCapStageCancellation,STLocalCapKindCanceled,ECANCELED});
    return canceled;
}
static bool STCapacityPersist(void *context,const STCapRecord *record) {
    STCapacityContext *c=(__bridge STCapacityContext *)context;c.persistCount++;
    BOOL ok=record&&STCapRecordValid(*record)&&c.persist&&c.persist(STCapacityEncode(*record));
    if(!ok)STCapacityKeepIssue(c,(STLocalCapIssue){c.persistCount==1?STLocalCapStageIntentPersist:STLocalCapStageReceiptPersist,STLocalCapKindPersistFailed,EIO});
    return ok;
}
static STCapDispatch STCapacityIncrease(void *context,const STSIObservation *old,uint32_t files) {
    (void)context;return STKernelIncreaseSwapConfig(old,files);
}
static NSDictionary *STCapacitySample(STSIObservation v) {
    return @{ @"configFiles":@(v.configRaw),@"activeFiles":@(v.active),@"nominalLimitMiB":@((uint64_t)v.configRaw*128),
        @"segmentBytes":@(v.segmentBytes),@"atomicSnapshot":@NO };
}
NSDictionary *STCapacityReconcile(id requestedMB,BOOL enabled,BOOL dry,id record,BOOL (^persist)(NSDictionary *)) {
    STCapRecord old={0};uint32_t mb=0;
    if(!STCapacityDecodeRecord(record,&old))return @{ @"state":@"failed",@"reason":@"容量记录损坏；保留证据，不写入" };
    BOOL restoring=!enabled||!requestedMB;
    if(!restoring&&(!STCapacityInteger(requestedMB,4096,&mb)||mb<128||mb%128))
        return @{ @"state":@"failed",@"reason":@"容量必须为128…4096 MiB且为128的整数倍；没有替换成默认值" };
    STCapacityContext *context=[STCapacityContext new];context.persist=persist;context.observationState=STSIOK;
    STCapOps ops={STCapacityObserve,STCapacityAllowed,STCapacityCanceled,STCapacityPersist,STCapacityIncrease,(__bridge void *)context};
    STCapResult result=STCapRun(mb/128,restoring,dry,old,&ops);
    if(context.issue.kind==STLocalCapKindNone) {
        if(result.state==STCapReadFailed||result.state==STCapConflict)
            context.issue=(STLocalCapIssue){STLocalCapStageValidation,STLocalCapKindIdentityRejected,(int)(result.state==STCapConflict?STSIChanged:STSIValues)};
        else if(result.state==STCapDispatchRefused)
            context.issue=(STLocalCapIssue){STLocalCapStagePreDispatchObserve,STLocalCapKindDispatchRefused,0};
    }
    NSString *state=@"failed",*reason=@"容量请求无效，未开始写入";
    switch(result.state) {
        case STCapUnchanged:state=@"unchanged";reason=restoring?@"没有本次启动的容量改动需要撤销":@"当前读回配置已相同；不是磁盘已分配或流畅度证明";break;
        case STCapPlanned:state=@"planned";reason=@"只预览提高配置上限，不分配文件、不写入";break;
        case STCapDecreaseDeferred:state=@"deferred";reason=@"已保存较小档位，但即时缩回尚未实现；没有降低上限";break;
        case STCapRestoreDeferred:state=@"deferred";reason=@"停止新增增容；本次启动已有容量记录，缩回和撤销待办，未恢复原值";break;
        case STCapPriorUnknown:state=@"deferred";reason=@"上次增容有未决记录；不因当前读数相同而重放或假报成功";break;
        case STCapConflict:state=@"deferred";reason=@"配置已被系统或其他写方改变；保留记录，不覆盖";break;
        case STCapCanceled:state=@"deferred";reason=@"已取消，未开始容量写入";break;
        case STCapReadFailed:reason=[NSString stringWithFormat:@"首次观察未通过（%@/%@）；未写入，保留身份检查",@(STLocalCapStageLabel(context.issue.stage)),@(STLocalCapKindLabel(context.issue.kind))];break;
        case STCapNotAllowed:state=@"deferred";reason=[NSString stringWithFormat:@"%@；没有写容量",@(STLocalCapKindLabel(context.issue.kind))];break;
        case STCapIntentFailed:reason=[NSString stringWithFormat:@"%@；没有调用写入原语",@(STLocalCapKindLabel(context.issue.kind))];break;
        case STCapDispatchRefused:state=@"deferred";reason=[NSString stringWithFormat:@"%@；旧确认记录已保留，不重放",@(STLocalCapKindLabel(context.issue.kind))];break;
        case STCapResultUnknown:reason=@"增容提交结果未确认或提交后取消；保留记录，不重试、不强行回滚";break;
        case STCapApplied:state=@"applied";reason=@"配置上限提高且本次读回一致；仅允许系统随后按需创建，非立即分配或实际可用容量证明";break;
        case STCapStoreFailed:reason=@"执行记录保存失败；保留磁盘上的未决证据，不宣称完成或重试";break;
        case STCapInvalid:break;
    }
    NSMutableDictionary *report=[@{ @"state":state,@"reason":reason,@"policy":@"increase-only-19F77-v1",
        @"writeAttempts":@(result.attempts),@"primitiveResult":@(result.primitiveResult),@"canceledAfterSubmission":@(result.canceledAfter),
        @"restorePending":@(old.phase!=STCapNone||result.attempts>0),@"allocationVerified":@NO,
        @"observationState":@(context.observationState),@"diagnosticStage":@(context.issue.stage),
        @"diagnosticStageName":@(STLocalCapStageName(context.issue.stage)),@"diagnosticStageLabel":@(STLocalCapStageLabel(context.issue.stage)),
        @"diagnosticKind":@(context.issue.kind),@"diagnosticKindName":@(STLocalCapKindName(context.issue.kind)),@"diagnosticKindLabel":@(STLocalCapKindLabel(context.issue.kind)),
        @"diagnosticCode":@(context.issue.code),@"observationCount":@(context.observationCount),@"persistCount":@(context.persistCount),
        @"observedAt":@(NSDate.date.timeIntervalSince1970) } mutableCopy];
    if(!restoring)report[@"requestedMiB"]=@(mb);
    report[@"observationAttempted"]=@(context.observationCount>0);
    report[@"writePrimitiveInvoked"]=@(result.attempts>0);
    if(!context.observationCount)[report removeObjectForKey:@"observationState"];
    if(!result.attempts)[report removeObjectForKey:@"primitiveResult"];
    if(result.hasBefore)report[@"before"]=STCapacitySample(result.before);
    if(result.hasAfter)report[@"after"]=STCapacitySample(result.after);
    return report;
}
