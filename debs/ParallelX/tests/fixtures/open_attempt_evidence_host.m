#define main PXTraceOldMain
#import "../trace_writer_host.m"
#undef main
#import "../../Common/PXCloneTransactionDiagnostics.h"
#include <assert.h>
static NSDictionary *sample(NSString *session,unsigned token,NSString *stage,double now,unsigned phase,unsigned retry) {
    return @{ @"session":session,@"token":@(token),@"stage":stage,@"monotonic":@(now),
        @"phase":@(phase),@"retry":@(retry),@"code":@0,@"bundle":@"test.bundle",@"time":@(now) };
}
static PXCloneTraceState save(NSArray *rows) {
    __block BOOL done=NO;__block PXCloneTraceState state=PXCloneTraceStateUnknown;
    [PXCloneTrace writeEvents:@[] completion:^(PXCloneTraceState value,NSError *error) {
        (void)error;state=value;done=YES;
    } transactions:rows];
    NSDate *end=[NSDate dateWithTimeIntervalSinceNow:8];
    while(!done && end.timeIntervalSinceNow>0)[NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.005]];
    assert(done);return state;
}
static NSDictionary *attempt(unsigned retry,BOOL raw) {
    return @{ @"epoch": @(retry+1), @"retry": @(retry), @"firstMS": @(retry*1000), @"lastMS": @(retry*1000+999),
        @"poll": @99, @"bridgeArrivals": @1, @"completionReceived": @YES, @"completionRawOK": @(raw),
        @"completionOriginalPresent": @YES, @"completionForwarded": @YES, @"completionThrew": @NO,
        @"completionAccepted": @(raw), @"nativeOpenReturned": @(raw), @"queueMS": @1,
        @"generationKnown": @YES, @"generationAtArrival": @20, @"generationLast": @21,
        @"hostRequestFirst": @(retry+100), @"hostRequestLast": @(retry+100) };
}
int main(void) { @autoreleasepool {
    NSString *session=@"00000000-0000-0000-0000-000000000003";
    NSArray *rows=PXCloneTransactionObserve(@[],sample(session,1,@"request",1,1,0));
    NSMutableArray *attempts=[NSMutableArray array];
    for(unsigned i=0;i<3;i++) {
        [attempts addObject:attempt(i,NO)];
        NSMutableDictionary *event=[sample(session,1,@"native_completion_forwarded",2+i,5,i) mutableCopy];
        event[@"openAttempts"]=[attempts copy];rows=PXCloneTransactionObserve(rows,event);
    }
    for(unsigned i=0;i<5000;i++)rows=PXCloneTransactionObserve(rows,sample(session,1,@"open_visibility",5+i*.001,5,2));
    rows=PXCloneTransactionObserve(rows,sample(session,1,@"failed",11,5,2));
    rows=PXCloneTransactionObserve(rows,sample(session,1,@"transaction_finished",12,5,2));
    assert(PXCloneTransactionsValid(rows));assert([rows[0][@"openAttempts"] isEqual:attempts]);
    assert(![rows[0][@"openAttempts"][0][@"completionRawOK"] boolValue]);
    assert(save(rows)==PXCloneTraceStatePersisted);
    NSArray *before=rows;
    rows=PXCloneTransactionLateOpen(rows,session,1,1,100,YES,YES,YES,NO);
    assert(rows!=before && PXCloneTransactionsValid(rows));
    assert([rows[0][@"status"] isEqual:before[0][@"status"]]);
    assert([rows[0][@"elapsedMS"] isEqual:before[0][@"elapsedMS"]]);
    assert([rows[0][@"stages"] isEqual:before[0][@"stages"]]);
    assert([rows[0][@"openAttempts"][0][@"lateRawOK"] boolValue]);
    assert([rows[0][@"openAttempts"][0][@"lateThrew"] boolValue]);
    assert(![rows[0][@"openAttempts"][0][@"lateAccepted"] boolValue]);
    assert(PXCloneTransactionLateOpen(rows,session,1,1,999,YES,YES,NO,YES)==rows);
    assert(PXCloneTransactionLateOpen(rows,@"00000000-0000-0000-0000-000000000099",1,1,100,YES,YES,NO,YES)==rows);
    assert(save(rows)==PXCloneTraceStatePersisted);
    assert(writeEvents(@[])==PXCloneTraceStatePersisted); /* legacy caller cannot erase new evidence */
    NSArray *evicted=rows;
    for(unsigned token=2;token<7;token++)evicted=PXCloneTransactionObserve(evicted,sample(session,token,@"request",20+token,1,0));
    assert([evicted count]==4);
    assert(PXCloneTransactionLateOpen(evicted,session,1,1,100,YES,YES,NO,YES)==evicted);
    assert(PXCloneOpenAttemptsValid(@[])); /* old schema remains valid */
    NSMutableArray *bad=[attempts mutableCopy];[bad addObject:attempt(3,YES)];assert(!PXCloneOpenAttemptsValid(bad));
    NSMutableDictionary *extra=[attempts[0] mutableCopy];extra[@"content"]=@1;assert(!PXCloneOpenAttemptsValid(@[extra]));
    extra=[attempts[0] mutableCopy];extra[@"epoch"]=@0;assert(!PXCloneOpenAttemptsValid(@[extra]));
    extra=[attempts[0] mutableCopy];extra[@"completionRawOK"]=@2;assert(!PXCloneOpenAttemptsValid(@[extra]));
    extra=[attempts[0] mutableCopy];extra[@"lastMS"]=@(NAN);assert(!PXCloneOpenAttemptsValid(@[extra]));
    extra=[attempts[0] mutableCopy];extra[@"poll"]=@101;assert(!PXCloneOpenAttemptsValid(@[extra]));
    extra=[attempts[0] mutableCopy];extra[@"retry"]=@4294967296ULL;assert(!PXCloneOpenAttemptsValid(@[extra]));
    extra=[attempts[0] mutableCopy];extra[@"hostRequestFirst"]=@999;assert(!PXCloneOpenAttemptsValid(@[extra]));
    assert(!PXCloneOpenAttemptsValid(@[attempts[1],attempts[0]]));
    // D1 persistence: complete only the first current request after reentry;
    // a still older normal late request must not erase its thrown result.
    NSMutableDictionary *d1=[attempt(0,YES) mutableCopy];
    d1[@"hostRequestLast"]=@102; d1[@"nativeFirstRequest"]=@101;
    d1[@"nativeFirstRawOK"]=@YES; d1[@"nativeFirstOriginalPresent"]=@YES;
    d1[@"nativeFirstForwarded"]=@NO;
    NSMutableDictionary *d1row=[rows[0] mutableCopy];
    d1row[@"openAttempts"]=@[d1,attempts[1],attempts[2]];
    rows=@[d1row];assert(PXCloneTransactionsValid(rows));
    rows=PXCloneTransactionLateOpen(rows,session,1,1,101,YES,YES,YES,NO);
    assert([rows[0][@"openAttempts"][0][@"nativeFirstForwarded"] boolValue]);
    rows=PXCloneTransactionLateOpen(rows,session,1,1,100,YES,YES,NO,YES);
    NSDictionary *preserved=rows[0][@"openAttempts"][0];
    assert([preserved[@"nativeFirstThrew"] boolValue] && ![preserved[@"nativeFirstAccepted"] boolValue]);
    assert([preserved[@"lateRequest"] unsignedIntValue]==100 && ![preserved[@"lateThrew"] boolValue]);
    assert(save(rows)==PXCloneTraceStatePersisted);
    NSDictionary *disk=[NSDictionary dictionaryWithContentsOfFile:PXCloneCurrentTracePath(NULL)];
    assert([disk[@"CXLaunchTransactions"] isEqual:rows]);
    assert(writeEvents(@[])==PXCloneTraceStatePersisted);
    disk=[NSDictionary dictionaryWithContentsOfFile:PXCloneCurrentTracePath(NULL)];
    assert([disk[@"CXLaunchTransactions"] isEqual:rows]);
    printf("production_attempt_evidence_saved=3 after_visibility=5000 d1_first_thrown_persisted=1\n");
}return 0;}
