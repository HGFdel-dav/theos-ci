#import <Foundation/Foundation.h>
#import <dispatch/dispatch.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#import "../../Common/PXCloneTransactionDiagnostics.h"
#import "../../Common/PXCloneTrace.h"
#import "../../Common/PXCloneOpenAttempt.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#define D1_CHECK(test) do { if (!(test)) { fputs("OPEN_FIRST_EXCEPTION_LOST\n", stderr); exit(73); } } while (0)
typedef struct { uint64_t token; unsigned phase; } FakeFlow;
enum { PXCloneFlowOpening = 5 };
static BOOL PXCloneFlowIsCurrent(FakeFlow *flow,uint64_t token) { return token && flow->token==token; }
static void PXWindowInputDiagnosticsLinkTransaction(id bridge,uint64_t token) { (void)bridge;(void)token; }
static void (*PXOriginalHostedOpen)(id,SEL,id,id,id,void (^)(BOOL));
static NSMutableArray *callbacks;
static unsigned SavedSnapshots;
static BOOL SyncCallback;
@implementation PXCloneTrace
+ (PXCloneTraceState)state { return PXCloneTraceStateUnknown; }
+ (NSString *)descriptionForState:(PXCloneTraceState)state { (void)state; return @"fixture"; }
+ (void)writeEvents:(NSArray *)events completion:(void (^)(PXCloneTraceState,NSError *))completion {
    [self writeEvents:events completion:completion transactions:@[]];
}
+ (void)writeEvents:(NSArray *)events completion:(void (^)(PXCloneTraceState,NSError *))completion transactions:(NSArray *)transactions {
    (void)events; assert(PXCloneTransactionsValid(transactions)); ++SavedSnapshots;
    if (completion) completion(PXCloneTraceStatePersisted,nil);
}
@end
static BOOL PXCloneInstanceMethodMatches(id object,SEL selector,const char *type,NSArray *arguments) {
    (void)object;(void)selector;(void)type;(void)arguments;return NO; /* unknown native generation, not guessed */
}
@interface PXCloneLaunchController : NSObject {
@public
    FakeFlow _flow;
    PXCloneOpenAttempt _openAttempt;
    NSString *_bundle;
    id _openingBridge;
    NSUInteger _bridgeArrivals, _attempt, _splitRetries;
    BOOL _completionReceived,_completionRawOK,_completionOriginalPresent;
    BOOL _completionForwarded,_completionThrew,_completionAccepted,_nativeOpenReturned;
    double _completionQueueMS;
    NSDictionary *_recordDetail;
    unsigned received,forwarded,returned;
    double _openAttemptStarted;
    NSMutableArray *_openAttempts, *_trace;
    NSDictionary *_lastOpenDiagnostic;
    NSString *_transactionSession;
    NSArray *_transactions;
    PXCloneTraceState _reportedTraceState;
    BOOL throwObservation;
}
+ (instancetype)shared;
- (void)observeBridge:(id)bridge;
- (uint64_t)tokenForOpeningBundle:(id)bundle;
- (uint64_t)attemptForToken:(uint64_t)token;
- (uint64_t)captureOpeningBridge:(id)bridge;
- (void)observeAttempt;
- (void)lateCompletion:(BOOL)raw original:(BOOL)present threw:(BOOL)threw accepted:(BOOL)accepted bridge:(id)bridge token:(uint64_t)token attempt:(uint64_t)epoch request:(uint64_t)request;
- (void)record:(NSString *)stage code:(NSInteger)code;
- (void)completionReceived:(BOOL)raw original:(BOOL)present queuedAt:(CFAbsoluteTime)time bridge:(id)bridge token:(uint64_t)token attempt:(uint64_t)epoch request:(uint64_t)request;
- (void)completionForwarded:(BOOL)accepted threw:(BOOL)threw bridge:(id)bridge token:(uint64_t)token attempt:(uint64_t)epoch request:(uint64_t)request;
- (void)nativeOpenReturned:(BOOL)ok bridge:(id)bridge token:(uint64_t)token attempt:(uint64_t)epoch request:(uint64_t)request;
@end
/* The generated include contains the EXACT production wrapper and five small
 * adapter methods; only native panel/UI actions are replaced by a counter. */
#include "production_open_adapter.inc"
@implementation PXCloneLaunchController
+ (instancetype)shared { static id value; if(!value)value=[self new];return value; }
- (void)observeBridge:(id)bridge { (void)bridge; }
- (void)record:(NSString *)stage code:(NSInteger)code {
    (void)code;
    if([stage isEqual:@"native_completion_received"])++received;
    if([stage isEqual:@"native_completion_forwarded"])++forwarded;
    if(throwObservation) @throw [NSException exceptionWithName:@"observe" reason:nil userInfo:nil];
    [self observeAttempt];
    NSDictionary *event=@{ @"session":_transactionSession, @"token":@(_flow.token), @"stage":stage,
        @"phase":@(_flow.phase), @"monotonic":@(CACurrentMediaTime()), @"retry":@0,
        @"openAttempts":[_openAttempts copy], @"bundle":_bundle, @"code":@(code) };
    _transactions=PXCloneTransactionObserve(_transactions,event);
}
- (void)nativeOpenReturned:(BOOL)ok bridge:(id)bridge token:(uint64_t)token attempt:(uint64_t)epoch request:(uint64_t)request {
    (void)ok;
    if(PXCloneFlowIsCurrent(&_flow,token)&&PXCloneOpenAttemptHostCurrent(&_openAttempt,epoch,request)&&bridge==_openingBridge)++returned;
}
#include "production_open_methods.inc"
@end
static void capture(id bridge,SEL command,id bundle,id canvas,id overlay,void (^completion)(BOOL)) {
    (void)bridge;(void)command;(void)bundle;(void)canvas;(void)overlay;
    [callbacks addObject:[completion copy]];
    if (SyncCallback) { completion(YES); completion(NO); }
}
static void drain(void) {
    __block BOOL done=NO;dispatch_async(dispatch_get_main_queue(),^{done=YES;});
    NSDate *end=[NSDate dateWithTimeIntervalSinceNow:3];
    while(!done && end.timeIntervalSinceNow>0)[NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.001]];
    assert(done);
}
static void reset(PXCloneLaunchController *c) {
    PXCloneOpenAttemptStop(&c->_openAttempt);
    c->_flow=(FakeFlow){c->_flow.token+1,PXCloneFlowOpening}; c->_bundle=@"test.bundle";
    c->_openAttemptStarted=CACurrentMediaTime(); c->_openAttempts=[NSMutableArray array]; c->_trace=[NSMutableArray array];
    c->_transactions=@[]; c->_transactionSession=@"00000000-0000-0000-0000-000000000004";
    c->received=c->forwarded=c->returned=0; c->throwObservation=NO;
    c->_splitRetries=c->_attempt=c->_bridgeArrivals=0;
    [callbacks removeAllObjects]; [c record:@"request" code:0];
}
int main(void) { @autoreleasepool {
    callbacks=[NSMutableArray array];PXOriginalHostedOpen=capture;
    PXCloneLaunchController *c=PXCloneLaunchController.shared;
    NSObject *bridge=[NSObject new];__block unsigned originals=0;
    reset(c);
    uint64_t first=PXCloneOpenAttemptBegin(&c->_openAttempt,false);
    PXHostedOpen(bridge,NULL,c->_bundle,nil,nil,^(BOOL ok){assert(!ok);++originals;});
    [c observeAttempt]; uint64_t retry=PXCloneOpenAttemptBegin(&c->_openAttempt,true);
    void (^old)(BOOL)=callbacks[0]; old(NO); old(NO); drain();
    assert(originals==1 && !c->received && !c->forwarded && !c->returned);
    assert([c->_transactions[0][@"openAttempts"][0][@"lateCount"] unsignedIntValue]==1);
    assert(!PXCloneOpenAttemptCurrent(&c->_openAttempt,first));
    assert(PXCloneOpenAttemptActivate(&c->_openAttempt,retry));
    c->_splitRetries=1;
    PXHostedOpen(bridge,NULL,c->_bundle,nil,nil,^(BOOL ok){assert(ok);++originals;});
    void (^live)(BOOL)=callbacks[1]; old(NO);live(YES);live(NO);drain();
    assert(originals==2 && c->received==1 && c->forwarded==1 && c->returned==1);
    assert(c->_completionRawOK && c->_completionAccepted);
    assert([c->_transactions[0][@"openAttempts"][0][@"lateCount"] unsignedIntValue]==1);

    reset(c);PXCloneOpenAttemptBegin(&c->_openAttempt,false);
    PXHostedOpen(bridge,NULL,c->_bundle,nil,nil,^(BOOL ok){(void)ok;++originals;@throw [NSException exceptionWithName:@"fixture" reason:nil userInfo:nil];});
    void (^throws)(BOOL)=callbacks[0];throws(YES);drain();
    assert(originals==3 && c->_completionThrew && !c->_completionAccepted && c->returned==1);
    assert([c->_transactions[0][@"openAttempts"][0][@"nativeFirstRawOK"] boolValue]);
    assert([c->_transactions[0][@"openAttempts"][0][@"nativeFirstThrew"] boolValue]);

    reset(c);PXCloneOpenAttemptBegin(&c->_openAttempt,false);
    PXHostedOpen(bridge,NULL,c->_bundle,nil,nil,^(BOOL ok){(void)ok;++originals;});
    PXCloneOpenAttemptStop(&c->_openAttempt);void (^cancelled)(BOOL)=callbacks[0];cancelled(NO);drain();
    assert(originals==4 && !c->received && !c->forwarded && !c->returned);

    // Same epoch AND same bridge, two requests: stale rawYES cannot satisfy new host.
    reset(c);PXCloneOpenAttemptBegin(&c->_openAttempt,false);
    PXHostedOpen(bridge,NULL,c->_bundle,nil,nil,^(BOOL ok){(void)ok;++originals;});
    PXHostedOpen(bridge,NULL,c->_bundle,nil,nil,^(BOOL ok){(void)ok;++originals;});
    void (^one)(BOOL)=callbacks[0]; void (^two)(BOOL)=callbacks[1];one(YES);drain();
    assert(!c->received && !c->returned && !c->_completionReceived);
    two(NO);drain();assert(originals==6 && c->received==1 && c->returned==1 && !c->_completionAccepted);
    assert([c->_openAttempts[0][@"lateRequest"] unsignedLongLongValue] < [c->_openAttempts[0][@"hostRequestLast"] unsignedLongLongValue]);

    // Raw completion queued on main, then permission withdrawn before delivery.
    reset(c);PXCloneOpenAttemptBegin(&c->_openAttempt,false);
    PXHostedOpen(bridge,NULL,c->_bundle,nil,nil,^(BOOL ok){(void)ok;++originals;});
    void (^queued)(BOOL)=callbacks[0];queued(YES);PXCloneOpenAttemptStop(&c->_openAttempt);drain();
    assert(originals==7 && !c->received && !c->returned);

    // Original continuation reenters and invalidates the attempt.
    reset(c);PXCloneOpenAttemptBegin(&c->_openAttempt,false);
    PXHostedOpen(bridge,NULL,c->_bundle,nil,nil,^(BOOL ok){(void)ok;++originals;PXCloneOpenAttemptBegin(&c->_openAttempt,true);});
    void (^reentrant)(BOOL)=callbacks[0];reentrant(YES);drain();
    assert(originals==8 && c->received==1 && !c->forwarded && !c->returned);
    assert([c->_openAttempts[0][@"lateAccepted"] boolValue]);

    reset(c);PXCloneOpenAttemptBegin(&c->_openAttempt,false);SyncCallback=YES;
    PXHostedOpen(bridge,NULL,c->_bundle,nil,nil,^(BOOL ok){assert(ok);++originals;});SyncCallback=NO;
    assert(originals==8);drain();assert(originals==9 && c->returned==1);
    reset(c);PXCloneOpenAttemptBegin(&c->_openAttempt,false);
    PXHostedOpen(bridge,NULL,c->_bundle,nil,nil,^(BOOL ok){(void)ok;++originals;});c->throwObservation=YES;
    void (^observer)(BOOL)=callbacks[0];observer(YES);drain();
    assert(originals==10 && c->returned==1);c->throwObservation=NO;
    // D1: H1 is first current receipt; its original creates H2 then throws.
    // Older H0 completes later and overwrites ONLY the late-last slot.
    reset(c);PXCloneOpenAttemptBegin(&c->_openAttempt,false);
    __block unsigned d1Originals=0;
    PXHostedOpen(bridge,NULL,c->_bundle,nil,nil,^(BOOL ok){assert(ok);++d1Originals;});
    uint64_t h0=c->_openAttempt.hostRequest;
    PXHostedOpen(bridge,NULL,c->_bundle,nil,nil,^(BOOL ok){
        assert(ok);++d1Originals;
        PXHostedOpen(bridge,NULL,c->_bundle,nil,nil,^(BOOL accepted){assert(accepted);++d1Originals;});
        @throw [NSException exceptionWithName:@"first-reentrant" reason:nil userInfo:nil];
    });
    uint64_t h1=c->_openAttempt.hostRequest;
    void (^h1Callback)(BOOL)=callbacks[1];h1Callback(YES);drain();
    assert(callbacks.count==3 && d1Originals==1 && c->returned==0 && !c->forwarded);
    NSDictionary *firstRow=c->_transactions[0][@"openAttempts"][0];
    D1_CHECK([firstRow[@"nativeFirstRequest"] unsignedLongLongValue]==h1);
    D1_CHECK([firstRow[@"nativeFirstRawOK"] boolValue] && [firstRow[@"nativeFirstForwarded"] boolValue]);
    D1_CHECK([firstRow[@"nativeFirstThrew"] boolValue] && ![firstRow[@"nativeFirstAccepted"] boolValue]);
    void (^h0Callback)(BOOL)=callbacks[0];h0Callback(YES);drain();
    void (^h2Callback)(BOOL)=callbacks[2];h2Callback(YES);drain();
    [c record:@"after_late_and_current" code:0];
    firstRow=c->_transactions[0][@"openAttempts"][0];
    assert(d1Originals==3 && c->returned==1 && c->_completionAccepted && !c->_completionThrew);
    assert([firstRow[@"lateRequest"] unsignedLongLongValue]==h0 && ![firstRow[@"lateThrew"] boolValue]);
    D1_CHECK([firstRow[@"nativeFirstRequest"] unsignedLongLongValue]==h1);
    D1_CHECK([firstRow[@"nativeFirstRawOK"] boolValue] && [firstRow[@"nativeFirstForwarded"] boolValue]);
    D1_CHECK([firstRow[@"nativeFirstThrew"] boolValue] && ![firstRow[@"nativeFirstAccepted"] boolValue]);
    NSArray *fixed=c->_transactions;
    NSArray *repeated=PXCloneTransactionLateOpen(fixed,c->_transactionSession,c->_flow.token,c->_openAttempt.epoch,h1,NO,YES,NO,YES);
    assert([repeated[0][@"openAttempts"][0][@"nativeFirstThrew"] boolValue]);
    assert([repeated[0][@"openAttempts"][0][@"nativeFirstRawOK"] boolValue]);
    h0Callback(NO);h1Callback(NO);h2Callback(NO);drain();assert(d1Originals==3);
    assert(SavedSnapshots>=5);
    printf("production_open_wrapper_cases=11 originals=%u d1_originals=%u\n",originals,d1Originals);
}return 0;}
