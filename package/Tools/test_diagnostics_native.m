// Future Darwin + GITHUB_ACTIONS=true only. REAL included diagnostic body.
// Only external diagnostic file I/O is replaced by an in-memory dictionary.
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import "STPaths.h"
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
static NSMutableDictionary *store;
static NSMutableArray *reads,*updates;
static NSUInteger writes,notifications,checks;
static int readError,updateError;
static BOOL throwRead,throwUpdate;
static const int originalError=E2BIG;
static NSString *const control=@"dev.pear.swaptune.diagnostics-control.plist";
static NSString *const runtime=@"dev.pear.swaptune.diagnostics-runtime.plist";
static NSString *const panel=@"dev.pear.swaptune.diagnostics-ui.plist";
static void T(BOOL condition,const char *label) {
    checks++;if(!condition){fprintf(stderr,"DIAGNOSTICS_NATIVE_FAIL %s\n",label);exit(73);}
}
static BOOL failIO(NSError **error,int code) {
    if(error)*error=[NSError errorWithDomain:@"fixture.io" code:code userInfo:nil];return NO;
}
static BOOL allowed(NSString *leaf) { return [@[control,runtime,panel] containsObject:leaf]; }
NSDictionary *STPathsReadDiagnostic(NSString *leaf,NSError **error) {
    if(error)*error=nil;[reads addObject:leaf];errno=EDOM;
    T(allowed(leaf),"read-only-diagnostic-leaves");
    if(throwRead)[NSException raise:@"FixtureRead" format:@"synthetic read fault"];
    if(readError){failIO(error,readError);return nil;}
    id item=store[leaf];
    if(!item){failIO(error,ENOENT);return nil;}
    if(![item isKindOfClass:NSDictionary.class]){failIO(error,EINVAL);return nil;}
    return item;
}
BOOL STPathsUpdateDiagnostic(NSString *leaf,NSDictionary *(^transform)(NSDictionary *),NSError **error) {
    if(error)*error=nil;[updates addObject:leaf];errno=EDOM;
    T(allowed(leaf),"update-only-diagnostic-leaves");
    if(throwUpdate)[NSException raise:@"FixtureUpdate" format:@"synthetic update fault"];
    if(updateError)return failIO(error,updateError);
    id old=store[leaf];
    if(old&&![old isKindOfClass:NSDictionary.class])return failIO(error,EINVAL);
    NSDictionary *next=transform(old);
    if(![next isKindOfClass:NSDictionary.class])return failIO(error,EINVAL);
    if([next isEqual:old])return YES;
    // Snapshot property-list values, without copying any diagnostic policy.
    NSData *data=[NSPropertyListSerialization dataWithPropertyList:next format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
    T(data!=nil,"fixture-property-list-output");
    store[leaf]=[NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:NULL];
    writes++;notifications++;return YES;
}
// Explicit external strict-bool implementation: byte-for-byte production body.
BOOL STPathsStrictBoolean(id _Nullable value) {
    return [value isKindOfClass:NSNumber.class] &&
           CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID();
}
#include "STDiagnostics.inc"
static NSDictionary *ordinary(void) {
    return @{ST_SETTINGS_LEAF:@{@"keep":@"settings"},ST_PROTECT_LEAF:@{@"keep":@"protect"},ST_STATUS_LEAF:@{@"keep":@"status"},ST_BACKUP_LEAF:@{@"keep":@"journal"}};
}
static void reset(void) {
    store=[ordinary() mutableCopy];reads=[NSMutableArray array];updates=[NSMutableArray array];
    writes=notifications=0;readError=updateError=0;throwRead=throwUpdate=NO;
    // Reset documented dedup state through public calls, not internal rewrites.
    STDiagnosticsRuntimeEvent(@"inputs_read",0);
    NSMutableDictionary *s=STDiagnosticsBegin(@"protection_tick",YES,YES);STDiagnosticsEnd(s,0);
    [reads removeAllObjects];[updates removeAllObjects];writes=notifications=0;
}
static NSArray *events(NSString *leaf) { return store[leaf][@"events"]?:@[]; }
static BOOL keys(id item,NSArray *wanted) {
    return [item isKindOfClass:NSDictionary.class]&&[item count]==wanted.count&&[[NSSet setWithArray:[item allKeys]] isEqual:[NSSet setWithArray:wanted]];
}
static void ordinaryPreserved(void) {
    for(NSString *leaf in ordinary())T([store[leaf] isEqual:ordinary()[leaf]],"ordinary-config-and-journal-untouched");
}
static void validEvents(NSString *leaf) {
    NSDictionary *log=store[leaf];
    T(keys(log,@[@"schema",@"version",@"events",@"lastFailure",@"dropped"]),"fixed-log-fields");
    T([log[@"version"] isEqual:@"0.6.23"],"diagnostic-version");
    NSArray *ops=@[@"apply",@"restore",@"resume",@"protection_tick",@"watch",@"settings",@"panel"];
    NSArray *stages=@[@"begin",@"identity",@"boot",@"mutation_lock",@"settings_read",@"journal_read",@"policy",@"freezer",@"protection",@"capacity",@"status_save",@"finished",@"daemon_lock",@"notify_register",@"notify_received",@"inputs_invalid",@"inputs_read",@"watch_stopped",@"settings_begin",@"settings_saved_notified",@"settings_unchanged",@"settings_failed",@"panel_received",@"panel_unavailable"];
    for(NSDictionary *row in events(leaf)) {
        T(keys(row,@[@"id",@"operation",@"stage",@"state",@"time",@"elapsed",@"code"]),"fixed-event-fields");
        T([[NSUUID alloc] initWithUUIDString:row[@"id"]]!=nil,"event-id-uuid");
        T([ops containsObject:row[@"operation"]]&&[stages containsObject:row[@"stage"]],"event-fixed-vocabulary");
        T([@[@"begin",@"step",@"end",@"event"] containsObject:row[@"state"]],"event-fixed-state");
        T([row[@"time"] doubleValue]>=0&&[row[@"elapsed"] doubleValue]>=0,"event-time-nonnegative");
        T(!STPathsStrictBoolean(row[@"code"]),"event-code-not-bool");
    }
}
static void basics(void) {
    reset();NSDictionary *summary=STDiagnosticsReadSummary();
    T(keys(summary,@[@"text",@"detailed",@"controlValid"]),"summary-fixed-fields");
    T(STPathsStrictBoolean(summary[@"detailed"])&&![summary[@"detailed"] boolValue]&&[summary[@"controlValid"] boolValue],"default-detailed-false");
    T(writes==0&&updates.count==0,"summary-readonly-zero-writes");
    T(reads.count==3&&[[NSSet setWithArray:reads] isEqual:[NSSet setWithArray:@[control,runtime,panel]]],"summary-only-three-diagnostic-reads");
    NSError *error=nil;T(STDiagnosticsSetDetailed(YES,&error)&&!error,"enable-detailed-success");
    T(writes==1&&notifications==1&&[updates isEqual:@[control]],"independent-control-only-write");
    T(keys(store[control],@[@"schema",@"detailed"])&&STPathsStrictBoolean(store[control][@"detailed"]),"control-real-bool");
    T([STDiagnosticsReadSummary()[@"detailed"] boolValue],"detailed-readback");
    T(STDiagnosticsSetDetailed(YES,&error)&&writes==1&&notifications==1,"same-control-no-duplicate-notification");
    T(STDiagnosticsSetDetailed(NO,&error)&&writes==2&&notifications==2,"disable-control-only");
    T(![STDiagnosticsReadSummary()[@"detailed"] boolValue],"disabled-readback");ordinaryPreserved();
    NSUInteger before=updates.count;
    for(int i=0;i<4;i++)STDiagnosticsReadSummary();
    T(before==updates.count&&writes==2,"repeated-summary-readonly");
}
static void recording(void) {
    reset();errno=originalError;
    NSMutableDictionary *s=STDiagnosticsBegin(@"apply",YES,NO);
    T(errno==originalError,"begin-preserves-errno");
    STDiagnosticsStep(s,@"identity");STDiagnosticsStep(s,@"capacity");STDiagnosticsEnd(s,EPERM);
    T(errno==originalError,"step-end-preserve-errno");
    T(events(runtime).count==4,"real-operation-key-stages");
    T([events(runtime).lastObject[@"code"] intValue]==EPERM,"original-result-code");
    NSDictionary *failure=store[runtime][@"lastFailure"];
    for(unsigned i=0;i<70;i++)STDiagnosticsRuntimeEvent(@"watch_stopped",0);
    T(events(runtime).count==64,"runtime-ring-64");
    T([store[runtime][@"dropped"] unsignedIntegerValue]==10,"runtime-ring-dropped-exact");
    T([store[runtime][@"lastFailure"] isEqual:failure]&&![events(runtime) containsObject:failure],"last-failure-survives-eviction");
    NSDictionary *runtimeCopy=store[runtime];
    STDiagnosticsUIEvent(@"settings_failed",EACCES);NSDictionary *panelFailure=store[panel][@"lastFailure"];
    for(unsigned i=0;i<70;i++)STDiagnosticsUIEvent(@"panel_received",0);
    T(events(panel).count==64&&[store[panel][@"dropped"] unsignedIntegerValue]==7,"ui-ring-64");
    T([store[panel][@"lastFailure"] isEqual:panelFailure],"ui-last-failure-retained");
    T([store[runtime] isEqual:runtimeCopy],"two-independent-writers");
    validEvents(runtime);validEvents(panel);ordinaryPreserved();
    NSUInteger before=updates.count;NSDictionary *summary=STDiagnosticsReadSummary();
    T(updates.count==before&&[summary[@"text"] length]<=18100,"bounded-readonly-summary");
    T([summary[@"text"] containsString:@"最近非零结果"],"summary-retains-last-failure");
}
static void quietDry(void) {
    for(NSNumber *detail in @[@NO,@YES]) {
        reset();T(STDiagnosticsSetDetailed(detail.boolValue,NULL),"quiet-setup-detailed");
        NSUInteger before=writes,attempts=updates.count;
        for(unsigned i=0;i<70;i++) {
            NSMutableDictionary *s=STDiagnosticsBegin(@"protection_tick",YES,YES);
            STDiagnosticsStep(s,@"identity");STDiagnosticsStep(s,@"protection");STDiagnosticsEnd(s,0);
        }
        T(writes==before&&updates.count==attempts,"quiet-stable-zero-writes");
        for(unsigned i=0;i<3;i++) {
            NSMutableDictionary *s=STDiagnosticsBegin(@"protection_tick",YES,YES);
            STDiagnosticsStep(s,@"protection");STDiagnosticsEnd(s,EIO);
        }
        T(writes==before+1,"quiet-repeated-failure-once");
        NSMutableDictionary *s=STDiagnosticsBegin(@"protection_tick",YES,YES);
        STDiagnosticsStep(s,@"protection");STDiagnosticsEnd(s,0);STDiagnosticsEnd(s,EIO);
        T(writes==before+2,"quiet-recovered-then-failed-recorded");
        before=writes;attempts=updates.count;NSUInteger readCount=reads.count;
        s=STDiagnosticsBegin(@"apply",NO,NO);STDiagnosticsStep(s,@"capacity");STDiagnosticsEnd(s,EIO);
        T(writes==before&&updates.count==attempts&&reads.count==readCount,"dry-zero-io");
    }
}
static void dedup(void) {
    reset();STDiagnosticsRuntimeEvent(@"notify_received",0);STDiagnosticsRuntimeEvent(@"inputs_read",0);
    T(writes==0&&updates.count==0,"basic-notify-no-write");
    STDiagnosticsRuntimeEvent(@"inputs_invalid",EINVAL);STDiagnosticsRuntimeEvent(@"inputs_invalid",EINVAL);
    T(writes==1,"same-input-failure-notification-once");
    STDiagnosticsRuntimeEvent(@"inputs_invalid",EIO);T(writes==2,"changed-input-failure-recorded");
    STDiagnosticsRuntimeEvent(@"inputs_read",0);STDiagnosticsRuntimeEvent(@"inputs_invalid",EIO);
    T(writes==3,"recovered-input-failure-recorded");
    T(STDiagnosticsSetDetailed(YES,NULL),"detailed-notify-setup");
    NSUInteger before=writes;STDiagnosticsRuntimeEvent(@"notify_received",0);STDiagnosticsRuntimeEvent(@"inputs_read",0);
    T(writes==before+2,"detailed-runtime-notification-recorded");
    NSMutableDictionary *s=STDiagnosticsBegin(@"apply",YES,NO);STDiagnosticsStep(s,@"identity");before=writes;
    STDiagnosticsStep(s,@"identity");T(writes==before,"same-stage-not-repeated");
}
static void redteam(void) {
    reset();NSArray *attacks=@[@"/private/var/mobile/Library/secret",@"0xfffffff007004000",@"api_key=NOT-A-REAL-KEY",@"token=NOT-A-REAL-TOKEN",@"com.secret.app",@"../settings",@"unknown-phase"];
    for(NSString *bad in attacks) {
        NSMutableDictionary *s=STDiagnosticsBegin(bad,YES,NO);STDiagnosticsStep(s,bad);STDiagnosticsEnd(s,0);
        STDiagnosticsRuntimeEvent(bad,0);STDiagnosticsUIEvent(bad,0);
    }
    T(writes==0&&updates.count==0,"unknown-operation-events-refused");
    NSMutableDictionary *s=STDiagnosticsBegin(@"apply",YES,NO);STDiagnosticsStep(s,@"identity");NSUInteger before=writes;
    for(NSString *bad in attacks)STDiagnosticsStep(s,bad);
    T(writes==before&&[s[@"stage"] isEqual:@"identity"],"unknown-phase-refused");
    s[@"path"]=attacks[0];s[@"api_key"]=attacks[2];s[@"address"]=attacks[1];s[@"applications"]=@[attacks[4]];
    STDiagnosticsEnd(s,EIO);validEvents(runtime);
    NSString *text=STDiagnosticsReadSummary()[@"text"];
    for(NSString *bad in attacks)T(![text containsString:bad],"summary-secret-path-address-app-not-leaked");
    NSDictionary *clean=store[runtime];NSMutableDictionary *row=[events(runtime).lastObject mutableCopy];row[@"api_key"]=attacks[2];
    NSMutableDictionary *badLog=[clean mutableCopy];badLog[@"events"]=@[row];store[runtime]=badLog;
    before=writes;text=STDiagnosticsReadSummary()[@"text"];
    T(![text containsString:attacks[2]]&&[text containsString:@"不展示原始内容"],"extra-field-log-not-displayed");
    STDiagnosticsRuntimeEvent(@"watch_stopped",0);
    T(writes==before&&[store[runtime] isEqual:badLog],"invalid-log-not-overwritten");
}
static void corrupt(void) {
    for(id value in @[@0,@1,@2,@"true",@"false",@[],@{},NSNull.null]) {
        reset();store[control]=@{@"schema":@1,@"detailed":value};NSDictionary *old=store[control];
        NSDictionary *summary=STDiagnosticsReadSummary();
        T(![summary[@"controlValid"] boolValue]&&![summary[@"detailed"] boolValue],"nonbool-control-refused");
        NSError *error=nil;T(!STDiagnosticsSetDetailed(YES,&error)&&error.code==EINVAL,"nonbool-control-cannot-rewrite");
        T(writes==0&&[store[control] isEqual:old],"nonbool-control-original-preserved");
    }
    NSArray *controls=@[@{},@{@"schema":@2,@"detailed":@NO},@{@"schema":@YES,@"detailed":@NO},@{@"schema":@1,@"detailed":@NO,@"path":@"PRIVATE"},@{@"schema":@1},@"not-a-plist-dictionary"];
    for(id item in controls) {
        reset();store[control]=item;NSError *error=nil;
        T(![STDiagnosticsReadSummary()[@"controlValid"] boolValue],"corrupt-control-invalid");
        T(!STDiagnosticsSetDetailed(NO,&error)&&error!=nil&&writes==0&&[store[control] isEqual:item],"corrupt-control-not-overwritten");
    }
    reset();NSMutableDictionary *s=STDiagnosticsBegin(@"apply",YES,NO);STDiagnosticsEnd(s,EIO);
    NSDictionary *clean=store[runtime];NSDictionary *baseRow=events(runtime).lastObject;
    NSArray *patches=@[@{@"id":@"/private/path"},@{@"operation":@"api_key=PRIVATE"},@{@"stage":@"unknown"},@{@"state":@"completed"},@{@"code":@YES},@{@"code":@1.5},@{@"code":@((long long)INT_MAX+1)},@{@"time":@(-1)},@{@"elapsed":@(INFINITY)}];
    NSMutableArray *logs=[NSMutableArray arrayWithObjects:@{},@{@"schema":@1},@"broken-bytes",nil];
    for(NSDictionary *patch in patches) {
        NSMutableDictionary *row=[baseRow mutableCopy];[row addEntriesFromDictionary:patch];
        NSMutableDictionary *log=[clean mutableCopy];log[@"events"]=@[row];[logs addObject:log];
    }
    for(NSString *key in @[@"schema",@"version",@"events",@"lastFailure",@"dropped"]) {
        NSMutableDictionary *log=[clean mutableCopy];[log removeObjectForKey:key];[logs addObject:log];
    }
    NSMutableDictionary *log=[clean mutableCopy];log[@"version"]=@"0.6.22";[logs addObject:log];
    log=[clean mutableCopy];log[@"dropped"]=@(-1);[logs addObject:log];
    log=[clean mutableCopy];log[@"lastFailure"]=@{@"code":@0};[logs addObject:log];
    for(id bad in logs) {
        store[runtime]=bad;NSUInteger before=writes;
        STDiagnosticsReadSummary();STDiagnosticsRuntimeEvent(@"watch_stopped",0);
        T(writes==before&&[store[runtime] isEqual:bad],"corrupt-log-preserved");
    }
}
static void errors(void) {
    reset();STDiagnosticsUIEvent(@"settings_begin",0);NSDictionary *old=[store copy];
    updateError=ENOSPC;errno=originalError;NSMutableDictionary *s=STDiagnosticsBegin(@"apply",YES,NO);
    STDiagnosticsStep(s,@"capacity");STDiagnosticsEnd(s,EACCES);
    STDiagnosticsRuntimeEvent(@"watch_stopped",EACCES);STDiagnosticsUIEvent(@"settings_failed",EACCES);
    T(errno==originalError,"io-failure-preserves-operation-errno");
    T([store isEqual:old]&&writes==1,"io-failure-does-not-invent-storage-success");
    NSError *error=nil;T(!STDiagnosticsSetDetailed(YES,&error)&&error.code==ENOSPC,"set-detailed-original-error");
    updateError=0;throwUpdate=YES;errno=originalError;
    s=STDiagnosticsBegin(@"restore",YES,NO);STDiagnosticsStep(s,@"policy");STDiagnosticsEnd(s,EACCES);
    T(errno==originalError&&[store isEqual:old],"storage-exception-preserves-operation");
    T(!STDiagnosticsSetDetailed(YES,&error)&&error.code==EIO,"set-detailed-exception-not-success");
    throwUpdate=NO;readError=EACCES;NSUInteger before=writes;
    NSDictionary *summary=STDiagnosticsReadSummary();
    T(![summary[@"controlValid"] boolValue]&&![summary[@"detailed"] boolValue]&&[summary[@"text"] containsString:@"未知"],"read-error-not-default-success");
    T(writes==before,"read-error-zero-writes");
    readError=0;throwRead=YES;summary=STDiagnosticsReadSummary();
    T(![summary[@"controlValid"] boolValue]&&![summary[@"detailed"] boolValue]&&writes==before,"summary-exception-no-success");
    throwRead=NO;ordinaryPreserved();
}
static void retryDedup(void) {
    // Each existing caller event gets one attempt. Errors/exceptions must not
    // consume the dedup key; confirmed storage must still suppress duplicates.
    for(unsigned fault=0;fault<3;fault++) {
        reset();NSMutableDictionary *s=STDiagnosticsBegin(@"protection_tick",YES,YES);
        STDiagnosticsStep(s,@"protection");errno=originalError;
        updateError=fault==0?ENOSPC:(fault==1?EACCES:0);throwUpdate=fault==2;
        STDiagnosticsEnd(s,EIO);
        T(writes==0&&updates.count==1&&errno==originalError,"quiet-store-failure-one-attempt");
        updateError=0;throwUpdate=NO;
        STDiagnosticsEnd(s,EIO);
        T(writes==1&&updates.count==2&&errno==originalError,"quiet-store-failure-retried-after-recovery");
        STDiagnosticsEnd(s,EIO);
        T(writes==1&&updates.count==2,"quiet-success-dedup-after-recovery");
        T([events(runtime).lastObject[@"code"] intValue]==EIO,"quiet-recovery-original-result");
        ordinaryPreserved();

        reset();errno=originalError;
        updateError=fault==0?ENOSPC:(fault==1?EACCES:0);throwUpdate=fault==2;
        STDiagnosticsRuntimeEvent(@"inputs_invalid",EINVAL);
        T(writes==0&&updates.count==1&&errno==originalError,"input-store-failure-one-attempt");
        updateError=0;throwUpdate=NO;
        STDiagnosticsRuntimeEvent(@"inputs_invalid",EINVAL);
        T(writes==1&&updates.count==2&&errno==originalError,"input-store-failure-retried-after-recovery");
        STDiagnosticsRuntimeEvent(@"inputs_invalid",EINVAL);
        T(writes==1&&updates.count==2,"input-success-dedup-after-recovery");
        T([events(runtime).lastObject[@"code"] intValue]==EINVAL,"input-recovery-original-result");
        ordinaryPreserved();
    }
}
static void interrupted(void) {
    reset();NSMutableDictionary *s=STDiagnosticsBegin(@"apply",YES,NO);STDiagnosticsStep(s,@"capacity");
    T(events(runtime).count==2,"interrupted-events-retained");
    for(NSDictionary *row in events(runtime))T(![row[@"state"] isEqual:@"end"],"interruption-no-fake-end");
    NSUInteger before=writes;NSString *text=STDiagnosticsReadSummary()[@"text"];
    T([text containsString:@"未完成"]&&[text containsString:@"原因未知"]&&writes==before,"interruption-summary-unknown-readonly");
    STDiagnosticsEnd(s,ECANCELED);NSDictionary *last=events(runtime).lastObject;
    T([last[@"state"] isEqual:@"end"]&&[last[@"code"] intValue]==ECANCELED,"cancel-original-code-not-success");
    T([store[runtime][@"lastFailure"] isEqual:last],"cancel-last-failure-retained");
    text=STDiagnosticsReadSummary()[@"text"];
    T([text containsString:[NSString stringWithFormat:@"code %d",ECANCELED]],"cancel-summary-original-code");
    reset();s=STDiagnosticsBegin(@"resume",YES,NO);STDiagnosticsStep(s,@"journal_read");
    before=writes;updateError=EIO;STDiagnosticsEnd(s,0);updateError=0;
    T(writes==before&&![events(runtime).lastObject[@"state"] isEqual:@"end"],"lost-end-not-invented");
    T([STDiagnosticsReadSummary()[@"text"] containsString:@"记录未保存"],"lost-end-summary-not-complete");
}
int main(int argc,const char **argv) { @autoreleasepool {
    NSString *target=argc==2?[NSString stringWithUTF8String:argv[1]]:@"all";
    BOOL all=[target isEqual:@"all"],known=all;
#define RUN(name,fn) do { if(all||[target isEqual:@name]) {known=YES;fn();} } while(0)
    RUN("basics",basics);RUN("recording",recording);RUN("quiet",quietDry);RUN("dedup",dedup);
    RUN("redteam",redteam);RUN("corrupt",corrupt);RUN("errors",errors);RUN("retry",retryDedup);RUN("interrupted",interrupted);
#undef RUN
    T(known,"known-test-target");
    printf("DIAGNOSTICS_NATIVE_PASS %lu checks; REAL_STDIAGNOSTICS_INC_MEMORY_IO_NOT_DEVICE\n",(unsigned long)checks);
 }return 0;}
