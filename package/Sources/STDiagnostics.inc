// SPDX-License-Identifier: MIT
// Shared implementation compiled once per executable/bundle.
#import "STDiagnostics.h"
#import "STPaths.h"
#include <errno.h>
#include <math.h>
#include <time.h>
#include <limits.h>
#define STD_CONTROL @"dev.pear.swaptune.diagnostics-control.plist"
#define STD_RUNTIME @"dev.pear.swaptune.diagnostics-runtime.plist"
#define STD_UI @"dev.pear.swaptune.diagnostics-ui.plist"
#define STD_VERSION @"0.6.32"
#define STD_MAX_EVENTS 64u
static NSArray *STDStages(void) {
    return @[@"begin",@"identity",@"boot",@"mutation_lock",@"settings_read",@"journal_read",@"policy",@"freezer",@"protection",@"capacity",@"status_save",@"finished",@"daemon_lock",@"notify_register",@"notify_received",@"inputs_invalid",@"inputs_read",@"watch_stopped",@"settings_begin",@"settings_saved_notified",@"settings_unchanged",@"settings_failed",@"panel_received",@"panel_unavailable"];
}
static NSArray *STDOps(void) {return @[@"apply",@"restore",@"resume",@"protection_tick",@"watch",@"settings",@"panel"];}
static BOOL STDWhole(id x,long long low,long long high) {
    if(![x isKindOfClass:NSNumber.class]||STPathsStrictBoolean(x)||!strchr("cCsSiIlLqQ",[x objCType][0]))return NO;
    long long n=[x longLongValue];return n>=low&&n<=high&&[x compare:@(n)]==NSOrderedSame;
}
static BOOL STDReal(id x,double high) {
    return [x isKindOfClass:NSNumber.class]&&!STPathsStrictBoolean(x)&&isfinite([x doubleValue])&&[x doubleValue]>=0&&[x doubleValue]<=high;
}
static BOOL STDKeys(NSDictionary *x,NSArray *keys) {return [x isKindOfClass:NSDictionary.class]&&x.count==keys.count&&[[NSSet setWithArray:x.allKeys] isEqual:[NSSet setWithArray:keys]];}
static BOOL STDControl(id x) {return STDKeys(x,@[@"schema",@"detailed"])&&STDWhole(x[@"schema"],1,1)&&STPathsStrictBoolean(x[@"detailed"]);}
static BOOL STDEvent(id x) {
    if(!STDKeys(x,@[@"id",@"operation",@"stage",@"state",@"time",@"elapsed",@"code"]))return NO;
    if(![x[@"id"] isKindOfClass:NSString.class]||[x[@"id"] length]!=36||![[NSUUID alloc] initWithUUIDString:x[@"id"]])return NO;
    return [STDOps() containsObject:x[@"operation"]]&&[STDStages() containsObject:x[@"stage"]]&&
        [@[@"begin",@"step",@"end",@"event"] containsObject:x[@"state"]]&&STDReal(x[@"time"],1e12)&&STDReal(x[@"elapsed"],1e9)&&STDWhole(x[@"code"],INT_MIN,INT_MAX);
}
static BOOL STDLog(id x) {
    if(!STDKeys(x,@[@"schema",@"version",@"events",@"lastFailure",@"dropped"])||!STDWhole(x[@"schema"],1,1)||![x[@"version"] isEqual:STD_VERSION]||!STDWhole(x[@"dropped"],0,INT_MAX))return NO;
    if(![x[@"events"] isKindOfClass:NSArray.class]||[x[@"events"] count]>STD_MAX_EVENTS||![x[@"lastFailure"] isKindOfClass:NSDictionary.class])return NO;
    if([x[@"lastFailure"] count]&&(!STDEvent(x[@"lastFailure"])||![x[@"lastFailure"][@"code"] intValue]))return NO;
    for(id row in x[@"events"])if(!STDEvent(row))return NO;
    return YES;
}
static double STDMono(void) {struct timespec t={0};return clock_gettime(CLOCK_MONOTONIC,&t)?0:(double)t.tv_sec+t.tv_nsec/1e9;}
@interface STDiagnosticState : NSObject @end
@implementation STDiagnosticState @end
static void STDStorageError(int code) {fprintf(stderr,"SWAPTUNE_DIAGNOSTIC_STORAGE_UNCONFIRMED code=%d\n",code);}
static BOOL STDAppend(NSString *leaf,NSDictionary *event) {
    if(!STDEvent(event))return NO;
    NSError *error=nil;
    BOOL ok=STPathsUpdateDiagnostic(leaf,^NSDictionary *(NSDictionary *old){
        if(old&&!STDLog(old))return nil;
        NSMutableArray *events=old?[old[@"events"] mutableCopy]:[NSMutableArray array];
        [events addObject:event];long long dropped=[old[@"dropped"] longLongValue];
        if(events.count>STD_MAX_EVENTS){[events removeObjectAtIndex:0];if(dropped<INT_MAX)dropped++;}
        NSDictionary *failure=[event[@"code"] intValue]?event:old[@"lastFailure"]?:@{};
        return @{ @"schema":@1,@"version":STD_VERSION,@"events":[events copy],@"lastFailure":failure,@"dropped":@(dropped) };
    },&error);
    if(!ok)STDStorageError((int)(error.code?:EIO));
    return ok;
}
static NSDictionary *STDRow(NSMutableDictionary *s,NSString *state,int code) {
    double elapsed=STDMono()-[s[@"mono"] doubleValue];if(!isfinite(elapsed)||elapsed<0)elapsed=0;if(elapsed>1e9)elapsed=1e9;
    return @{ @"id":s[@"id"],@"operation":s[@"operation"],@"stage":s[@"stage"],@"state":state,
        @"time":@(NSDate.date.timeIntervalSince1970),@"elapsed":@(elapsed),@"code":@(code) };
}
static BOOL STDDetailed(void) {id control=STPathsReadDiagnostic(STD_CONTROL,NULL);return STDControl(control)&&[control[@"detailed"] boolValue];}
NSMutableDictionary *STDiagnosticsBegin(NSString *operation,BOOL persist,BOOL quiet) {
    int saved=errno;
    @try {
        if(!persist||![STDOps() containsObject:operation])return [NSMutableDictionary dictionary];
        NSMutableDictionary *s=[@{ @"id":NSUUID.UUID.UUIDString,@"operation":operation,@"stage":@"begin",@"mono":@(STDMono()),@"quiet":@(quiet),@"detailed":@(STDDetailed()) } mutableCopy];
        if(!quiet)STDAppend(STD_RUNTIME,STDRow(s,@"begin",0));
        return s;
    } @catch(NSException *e) {(void)e;STDStorageError(EIO);return [NSMutableDictionary dictionary];}
    @finally {errno=saved;}
}
void STDiagnosticsStep(NSMutableDictionary *session,NSString *stage) {
    int saved=errno;
    @try {
        if(!session[@"id"]||![STDStages() containsObject:stage])return;
        if([session[@"stage"] isEqual:stage])return;
        session[@"stage"]=stage;
        // Basic mode records the high-level last stage too; detail adds notify
        // events. Quiet timer work has no periodic file writes in either mode.
        if(![session[@"quiet"] boolValue])STDAppend(STD_RUNTIME,STDRow(session,@"step",0));
    } @catch(NSException *e) {(void)e;STDStorageError(EIO);}
    @finally {errno=saved;}
}
void STDiagnosticsEnd(NSMutableDictionary *session,int code) {
    static NSString *lastQuietFailure;
    int saved=errno;
    @try {
        if(!session[@"id"])return;
        if([session[@"quiet"] boolValue]) {
            NSString *fingerprint=[NSString stringWithFormat:@"%@:%@:%d",session[@"operation"],session[@"stage"],code];
            @synchronized(STDiagnosticState.class) {
                if(!code){lastQuietFailure=nil;return;}
                if([fingerprint isEqual:lastQuietFailure])return;
                // Do not consume the dedup key until persistence is confirmed.
                // One attempt per caller event; no timer, loop or business retry.
                if(STDAppend(STD_RUNTIME,STDRow(session,@"end",code)))lastQuietFailure=fingerprint;
                return;
            }
        }
        STDAppend(STD_RUNTIME,STDRow(session,@"end",code));
    } @catch(NSException *e) {(void)e;STDStorageError(EIO);}
    @finally {errno=saved;}
}
static BOOL STDFixedEvent(NSString *leaf,NSString *operation,NSString *stage,int code) {
    if(![STDStages() containsObject:stage])return NO;
    NSMutableDictionary *s=[@{@"id":NSUUID.UUID.UUIDString,@"operation":operation,@"stage":stage,@"mono":@(STDMono())} mutableCopy];
    return STDAppend(leaf,STDRow(s,@"event",code));
}
void STDiagnosticsUIEvent(NSString *stage,int code) {
    int saved=errno;
    @try {
        if(![@[@"settings_begin",@"settings_saved_notified",@"settings_unchanged",@"settings_failed",@"panel_received",@"panel_unavailable"] containsObject:stage])return;
        STDFixedEvent(STD_UI,[stage hasPrefix:@"panel_"]?@"panel":@"settings",stage,code);
    } @catch(NSException *e) {(void)e;STDStorageError(EIO);}
    @finally {errno=saved;}
}
void STDiagnosticsRuntimeEvent(NSString *stage,int code) {
    static NSString *lastInputsFailure;
    int saved=errno;
    @try {
        if(![@[@"notify_received",@"inputs_invalid",@"inputs_read",@"watch_stopped"] containsObject:stage])return;
        @synchronized(STDiagnosticState.class) {
            if([stage isEqual:@"inputs_invalid"]) {
                NSString *key=[NSString stringWithFormat:@"%d",code];
                if([key isEqual:lastInputsFailure])return;
                if(STDFixedEvent(STD_RUNTIME,@"watch",stage,code))lastInputsFailure=key;
                return;
            } else if([stage isEqual:@"inputs_read"]) {lastInputsFailure=nil;if(!STDDetailed())return;}
        }
        if([stage isEqual:@"notify_received"]&&!STDDetailed())return;
        STDFixedEvent(STD_RUNTIME,@"watch",stage,code);
    } @catch(NSException *e) {(void)e;STDStorageError(EIO);}
    @finally {errno=saved;}
}
BOOL STDiagnosticsSetDetailed(BOOL enabled,NSError **error) {
    if(error)*error=nil;
    @try {
        BOOL ok=STPathsUpdateDiagnostic(STD_CONTROL,^NSDictionary *(NSDictionary *old){
            return old&&!STDControl(old)?nil:@{@"schema":@1,@"detailed":@(enabled)};
        },error);
        if(!ok&&error)*error=[NSError errorWithDomain:@"dev.pear.swaptune.diagnostics" code:((*error).code?:EIO) userInfo:@{NSLocalizedDescriptionKey:@"诊断选项未确认保存；原记录保留，未改变调优设置。"}];
        return ok;
    } @catch(NSException *e) {(void)e;if(error)*error=[NSError errorWithDomain:@"dev.pear.swaptune.diagnostics" code:EIO userInfo:@{NSLocalizedDescriptionKey:@"诊断保存异常；没有改变调优设置。"}];return NO;}
}
static NSString *STDDisplay(NSDictionary *row) {
    return [NSString stringWithFormat:@"%.3f · %@ · %@ / %@ · %@ · code %d · %.3fs",[row[@"time"] doubleValue],row[@"id"],row[@"operation"],row[@"stage"],row[@"state"],[row[@"code"] intValue],[row[@"elapsed"] doubleValue]];
}
NSDictionary *STDiagnosticsReadSummary(void) {
    @try {
        NSError *error=nil;id control=STPathsReadDiagnostic(STD_CONTROL,&error);
        BOOL controlValid=control?STDControl(control):error.code==ENOENT;
        BOOL detailed=controlValid&&control&&[control[@"detailed"] boolValue];
        NSMutableString *text=[NSMutableString stringWithFormat:@"SwapTune %@ 诊断摘要\n仅已保存过程，不代表实时在线或效果验收。\n时间为Unix秒；end=返回，begin/step无配对end=未完成或记录未保存，原因未知。\n详细记录：%@\n",STD_VERSION,controlValid?(detailed?@"已开启":@"关闭（基础关键阶段保留）"):@"读取失败或损坏；未假定已关闭"];
        for(NSString *leaf in @[STD_RUNTIME,STD_UI]) {
            NSError *readError=nil;NSDictionary *log=STPathsReadDiagnostic(leaf,&readError);
            [text appendFormat:@"\n=== %@ ===\n",[leaf isEqual:STD_RUNTIME]?@"运行端":@"设置面板"];
            if(!log){[text appendString:readError.code==ENOENT?@"尚无记录\n":@"读取失败；原件未改，保存状态未知\n"];continue;}
            if(!STDLog(log)){[text appendString:@"格式或版本不符；不展示原始内容，不覆盖\n"];continue;}
            if([log[@"dropped"] longLongValue])[text appendFormat:@"旧记录因限额滚动移除：%@\n",log[@"dropped"]];
            if([log[@"lastFailure"] count])[text appendFormat:@"保留的最近非零结果：%@\n",STDDisplay(log[@"lastFailure"])];
            for(NSDictionary *row in log[@"events"])[text appendFormat:@"%@\n",STDDisplay(row)];
        }
        if(text.length>18000){[text deleteCharactersInRange:NSMakeRange(18000,text.length-18000)];[text appendString:@"\n摘要显示已截断；不冒完整过程。"];}
        return @{@"text":[text copy],@"detailed":@(detailed),@"controlValid":@(controlValid)};
    } @catch(NSException *e) {(void)e;return @{@"text":@"诊断读取异常；没有运行任何调优或探测。",@"detailed":@NO,@"controlValid":@NO};}
}
