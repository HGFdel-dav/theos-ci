/* Apple Foundation host: no UIKit runtime, no device, no persistent domain.
 * The include copies the current controller byte-for-byte at TEST RUN time.
 * Prefs' worker/load/read/mutate/publish/completion are real extracted methods.
 * Only private Preferences UI, Crane, notify, domain IO and legacy import are fake.
 */
#import <Foundation/Foundation.h>
#import <dispatch/dispatch.h>
#import <CoreFoundation/CoreFoundation.h>
#import <objc/message.h>
#import <Preferences/PSListController.h>
#import "Common/PXClonePrefs.h"
#import "Common/PXCloneIdentifier.h"
#import "Common/PXCloneCrane.h"
#import "Common/PXCloneTrace.h"
#import <notify.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define PX_CHECK(expr, label) do { if (!(expr)) { \
    fprintf(stderr, "ACCOUNTS_FAIL %s line=%d\n", label, __LINE__); fflush(stderr); exit(73); \
} } while (0)

static NSUInteger UICalls, Cases, NextNotifyToken = 1;
static NSMutableDictionary<NSNumber *, id> *Observers;
static NSMutableArray<NSString *> *Events;
static void Event(NSString *event) { @synchronized (Events) { [Events addObject:event]; } }
static NSUInteger EventIndex(NSString *event) {
    @synchronized (Events) { return [Events indexOfObject:event]; }
}
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wcast-function-type-mismatch"
static id ReadRow(PSSpecifier *row) {
    return ((id (*)(id, SEL, id))objc_msgSend)(row.target, row.getter, row);
}
static void TapRow(PSSpecifier *row, BOOL value) {
    row.renderedValue = @(value);  // UISwitch's optimistic position, before save.
    ((void (*)(id, SEL, id, id))objc_msgSend)(row.target, row.setter, @(value), row);
}
#pragma clang diagnostic pop

@implementation PSSpecifier
+ (instancetype)groupSpecifierWithName:(NSString *)name {
    PSSpecifier *row = [self new]; row.name = name; return row;
}
+ (instancetype)preferenceSpecifierNamed:(NSString *)name target:(id)target
    set:(SEL)set get:(SEL)get detail:(Class)detail cell:(NSInteger)cell edit:(Class)edit {
    (void)detail; (void)edit;
    PX_CHECK(cell == PSSwitchCell, "UNEXPECTED_CELL_KIND");
    PSSpecifier *row = [self groupSpecifierWithName:name];
    row.target = target; row.setter = set; row.getter = get;
    return row;
}
- (instancetype)init {
    self = [super init]; if (self) _properties = [NSMutableDictionary dictionary]; return self;
}
- (void)setProperty:(id)value forKey:(NSString *)key {
    if (value) self.properties[key] = value; else [self.properties removeObjectForKey:key];
}
- (id)propertyForKey:(NSString *)key { return self.properties[key]; }
@end

static void Render(PSSpecifier *row) {
    if (row.getter) {
        PX_CHECK([row.target respondsToSelector:row.getter], "MISSING_REAL_GETTER");
        PX_CHECK([row.target respondsToSelector:row.setter], "MISSING_REAL_SETTER");
        row.renderedValue = ReadRow(row);
    }
}
@implementation PSListController
- (NSArray *)specifiers { return _specifiers; }
- (void)reloadSpecifiers {
    PX_CHECK(NSThread.isMainThread, "UI_RELOAD_OFF_MAIN");
    ++UICalls; ++self.fixtureReloads; Event(@"LIST_RELOAD");
    PX_CHECK(self.fixtureReloads <= 12, "RELOAD_LOOP");
    _specifiers = nil;                 // critical real PSListController contract
    NSArray *fresh = [self specifiers]; // invokes ACTUAL production getter again
    PX_CHECK(fresh != nil, "RELOAD_MUST_REGET_SPECIFIERS");
    for (PSSpecifier *row in fresh) Render(row);
}
- (void)reloadSpecifier:(PSSpecifier *)specifier animated:(BOOL)animated {
    (void)animated; PX_CHECK(NSThread.isMainThread, "UI_CELL_OFF_MAIN");
    ++UICalls; ++self.fixtureCellReloads; Render(specifier);
}
- (void)insertSpecifier:(PSSpecifier *)specifier atIndex:(NSUInteger)index animated:(BOOL)animated {
    (void)animated; PX_CHECK(NSThread.isMainThread, "UI_INSERT_OFF_MAIN");
    ++UICalls; ++self.fixtureInserts;
    NSMutableArray *rows = [_specifiers mutableCopy] ?: [NSMutableArray array];
    [rows insertObject:specifier atIndex:index]; _specifiers = rows;
}
- (void)removeSpecifier:(PSSpecifier *)specifier animated:(BOOL)animated {
    (void)animated; PX_CHECK(NSThread.isMainThread, "UI_REMOVE_OFF_MAIN");
    ++UICalls; ++self.fixtureRemoves;
    NSMutableArray *rows = [_specifiers mutableCopy]; [rows removeObject:specifier]; _specifiers = rows;
}
- (void)viewWillAppear:(BOOL)animated { (void)animated; }
- (void)viewWillDisappear:(BOOL)animated { (void)animated; }
@end

uint32_t notify_register_dispatch(const char *name, int *token, dispatch_queue_t queue, void (^block)(int)) {
    (void)queue; PX_CHECK(name && token && block, "INVALID_NOTIFY_REGISTRATION");
    *token = (int)NextNotifyToken++;
    Observers[@(*token)] = @{ @"name": [NSString stringWithUTF8String:name], @"block": [block copy] };
    return NOTIFY_STATUS_OK;
}
uint32_t notify_cancel(int token) { [Observers removeObjectForKey:@(token)]; return NOTIFY_STATUS_OK; }
uint32_t notify_post(const char *name) {
    // Production prefs does call notify_post after commit; do not contact the OS.
    PX_CHECK(name != NULL, "MISSING_PREFS_NOTIFICATION"); Event(@"PREFS_NOTIFY"); return NOTIFY_STATUS_OK;
}
static void FireTrace(void) {
    NSArray *registrations = [Observers.allValues copy];
    for (NSDictionary *entry in registrations) if ([entry[@"name"] isEqual:PXCloneTraceNotification]) {
        void (^reply)(int) = entry[@"block"]; reply(0);
    }
}

static PXClonePrefs *FixturePrefs;
static NSLock *DomainLock;
static NSDictionary *Domain;
static NSArray<NSString *> *NativeApplications;
static NSMutableArray<NSString *> *WritePlans;
static NSUInteger ReadCount, WriteCount;
static BOOL GateNextRead, GateNextWrite;
static dispatch_semaphore_t ReadEntered, ReadRelease, WriteEntered, WriteRelease;
static BOOL InCatalogRequest;

static void WaitGate(dispatch_semaphore_t gate, const char *label) {
    PX_CHECK(dispatch_semaphore_wait(gate, dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_SEC)) == 0, label);
}
// These two replace ONLY the cfprefsd backend; no native preferences are changed.
static NSDictionary *PXReadDomainStore(NSError **error) {
    (void)error;
    BOOL pause;
    @synchronized (DomainLock) { ++ReadCount; pause = GateNextRead; GateNextRead = NO; }
    PX_CHECK(!NSThread.isMainThread, "DOMAIN_READ_BLOCKED_MAIN");
    if (pause) { dispatch_semaphore_signal(ReadEntered); WaitGate(ReadRelease, "READ_GATE_TIMEOUT"); }
    Event(@"STORE_READ");
    @synchronized (DomainLock) { return [Domain copy]; }
}
static void PXAccountDiagnostic(NSString *event, NSDictionary *details) {
    (void)event; (void)details;
}
static BOOL PXWriteDomainStore(NSDictionary *store, NSDictionary *expected, NSError **error) {
    (void)expected;
    BOOL pause; NSString *plan;
    @synchronized (DomainLock) {
        ++WriteCount; pause = GateNextWrite; GateNextWrite = NO;
        plan = WritePlans.count ? WritePlans[0] : @"ok";
        if (WritePlans.count) [WritePlans removeObjectAtIndex:0];
    }
    PX_CHECK(!NSThread.isMainThread, "DOMAIN_WRITE_BLOCKED_MAIN");
    if (pause) { dispatch_semaphore_signal(WriteEntered); WaitGate(WriteRelease, "WRITE_GATE_TIMEOUT"); }
    Event(@"STORE_WRITE");
    if ([plan isEqual:@"fail"]) {
        if (error) *error = [NSError errorWithDomain:@"fixture.domain" code:1
            userInfo:@{NSLocalizedDescriptionKey: @"fixture write denied"}];
        return NO;
    }
    @synchronized (DomainLock) {
        if ([plan isEqual:@"mismatch"]) {
            Domain = @{ @"CXHiddenItems": @[], @"sentinel": @"external-readback" };
        } else Domain = [store copy];
    }
    return YES;
}

@interface PXClonePrefs (Fixture)
- (dispatch_queue_t)fixtureWorker;
- (BOOL)_importLegacyStoreWithError:(NSError **)error;
@end
#include "production_accounts_prefs.inc"

static NSArray<NSDictionary *> *Catalog;
static BOOL CraneAvailable = YES;
static NSUInteger CatalogRequests;
static NSMutableArray *CatalogReplies;
// Only the mock services below omit unused framework operations.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wincomplete-implementation"
@implementation PXCloneCrane
+ (BOOL)prepareManager { return CraneAvailable; }
+ (NSArray *)cachedCatalog { return Catalog; }
+ (void)refreshCatalogWithCompletion:(void (^)(NSArray<NSDictionary *> *, NSError *))completion {
    PX_CHECK(NSThread.isMainThread, "CATALOG_REQUEST_OFF_MAIN");
    PX_CHECK(!InCatalogRequest, "CATALOG_REQUEST_REENTRANCY");
    InCatalogRequest = YES; ++CatalogRequests; Event(@"CATALOG_REQUEST");
    PX_CHECK(CatalogRequests <= 12, "GETTER_REFRESH_RELOAD_LOOP");
    [CatalogReplies addObject:[completion copy]]; InCatalogRequest = NO;
}
@end
static PXCloneTraceState TraceState;
NSString *const PXCloneTraceNotification = @"fixture.parallelx.accounts.trace";
@implementation PXCloneTrace
+ (PXCloneTraceState)state { return TraceState; }
+ (NSString *)descriptionForState:(PXCloneTraceState)state { (void)state; return @"fixture trace state"; }
@end

#pragma clang diagnostic pop

// Include the whole real controller. Count its actual tasks, including the outer
// global dispatch. A worker barrier alone cannot prove that UIKit was skipped.
static dispatch_group_t ControllerWork;
#define dispatch_async(q, ...) dispatch_group_async(ControllerWork, (q), __VA_ARGS__)
#include "Prefs/PXCloneAccountsController.m"
#undef dispatch_async

static void PumpUntil(BOOL (^done)(void), const char *label) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:4];
    while (!done() && deadline.timeIntervalSinceNow > 0)
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.001]];
    PX_CHECK(done(), label);
}
static void DrainMain(void) {
    __block BOOL drained = NO;
    dispatch_async(dispatch_get_main_queue(), ^{ drained = YES; });
    PumpUntil(^BOOL { return drained; }, "MAIN_DRAIN_TIMEOUT");
}
static void FlushWorker(void) {
    // All real _finishOnMain callbacks are enqueued before this serial barrier.
    dispatch_sync([FixturePrefs fixtureWorker], ^{}); DrainMain();
}
static NSArray *GoodCatalog(void) {
    return @[@{ @"bundle": @"fixture.app", @"name": @"App",
        @"containers": @[@{@"container": @"default", @"isDefault": @YES},
                         @{@"container": @"work", @"name": @"Work", @"isDefault": @NO}] }];
}
static void CompleteCatalog(NSUInteger index, NSError *error) {
    PX_CHECK(index < CatalogReplies.count, "MISSING_CATALOG_CALLBACK");
    void (^reply)(NSArray *, NSError *) = CatalogReplies[index];
    reply(Catalog, error);
}
static NSUInteger ErrorGroups(PXCloneAccountsController *controller) {
    NSUInteger n = 0;
    for (PSSpecifier *row in [controller specifiers]) if ([row.name isEqual:@"存储状态"]) ++n;
    return n;
}
static PSSpecifier *WorkRow(PXCloneAccountsController *controller) {
    for (PSSpecifier *row in [controller specifiers])
        if ([[row propertyForKey:@"cxContainerID"] isEqual:@"work"]) return row;
    PX_CHECK(NO, "MISSING_WORK_SWITCH"); return nil;
}
static PXCloneAccountsController *NewController(void) {
    PXCloneAccountsController *c = [PXCloneAccountsController new]; c.viewLoaded = YES; return c;
}
static void Reset(void) {
    PX_CHECK(CatalogReplies.count == 0, "RESET_WITH_PENDING_CATALOG");
    [Observers removeAllObjects]; [Events removeAllObjects];
    FixturePrefs = nil;
    UICalls = ReadCount = WriteCount = CatalogRequests = 0;
    TraceState = PXCloneTraceStateUnknown; CraneAvailable = YES; InCatalogRequest = NO;
    Catalog = GoodCatalog();
    NativeApplications = @[];
    @synchronized (DomainLock) {
        Domain = @{ @"CXHiddenItems": @[], @"sentinel": @"preserve-me" };
        [WritePlans removeAllObjects]; GateNextRead = GateNextWrite = NO;
    }
    FixturePrefs = [PXClonePrefs new]; FlushWorker(); // real init's asynchronous load
    [Events removeAllObjects]; UICalls = ReadCount = WriteCount = 0;
}
static void ClearCallbacks(void) { [CatalogReplies removeAllObjects]; }
static void AwaitCatalog(NSUInteger n) {
    PumpUntil(^BOOL { return CatalogRequests == n; }, "APPEAR_DID_NOT_START_CATALOG");
}
static PXCloneAccountsController *OpenLoaded(void) {
    PXCloneAccountsController *c = NewController();
    [c specifiers]; [c viewWillAppear:NO]; AwaitCatalog(1); CompleteCatalog(0, nil); ClearCallbacks();
    PX_CHECK(c.fixtureReloads == 1, "APPEAR_RELOAD_COUNT");
    return c;
}
static void Done(NSString *name) { ++Cases; printf("ACCOUNTS_CASE %s\n", name.UTF8String); fflush(stdout); }

static void CasePure(void) {
    Reset(); PXCloneAccountsController *c = NewController();
    NSArray *first = [c specifiers]; PSSpecifier *firstWork = WorkRow(c);
    PX_CHECK([c specifiers] == first, "GETTER_DID_NOT_CACHE");
    PX_CHECK(CatalogRequests == 0, "GETTER_TRIGGERED_REFRESH");
    PX_CHECK(ReadCount == 0 && WriteCount == 0 && UICalls == 0, "GETTER_DID_IO_OR_UI");
    PX_CHECK([firstWork propertyForKey:@"default"] != nil, "SWITCH_DEFAULT_MISSING");
    PX_CHECK(firstWork.getter == @selector(readShown:), "GETTER_SELECTOR_WIRING");
    PX_CHECK(firstWork.setter == @selector(writeShown:specifier:), "SETTER_SELECTOR_WIRING");
    [c reloadSpecifiers];
    PX_CHECK([c specifiers] != first && WorkRow(c) != firstWork, "RELOAD_DID_NOT_CLEAR_AND_REGET");
    PX_CHECK([WorkRow(c).renderedValue boolValue], "REAL_GETTER_NOT_RENDERED");
    [c reloadSpecifiers]; [c reloadSpecifiers]; DrainMain();
    PX_CHECK(c.fixtureReloads == 3 && CatalogRequests == 0, "RELOAD_STARTED_REFRESH_LOOP");
    PX_CHECK(ReadCount == 0 && WriteCount == 0, "RELOAD_DID_STORAGE_IO");
    ClearCallbacks(); Done(@"pure_and_reload_reentry");
}
static void CaseHidden(void) {
    Reset(); PXCloneAccountsController *c = NewController();
    [c specifiers]; [c rebuildAndReload];
    PX_CHECK(UICalls == 0, "HIDDEN_REBUILD_TOUCHED_UI");
    c.viewLoaded = NO; [c viewWillAppear:NO]; AwaitCatalog(1); CompleteCatalog(0, nil);
    PX_CHECK(UICalls == 0, "UNLOADED_REBUILD_TOUCHED_UI");
    FireTrace(); PX_CHECK(UICalls == 0, "UNLOADED_TRACE_TOUCHED_UI");
    [c viewWillDisappear:NO]; c.viewLoaded = YES;
    [c refreshCatalog]; CompleteCatalog(1, nil);
    [c rebuildAndReload]; FireTrace();
    PX_CHECK(UICalls == 0, "HIDDEN_CALLBACK_TOUCHED_UI");
    ClearCallbacks(); Done(@"hidden_and_unloaded_visibility");
}
static void CaseAppear(void) {
    Reset(); PXCloneAccountsController *c = NewController(); [c specifiers];
    @synchronized (DomainLock) { GateNextRead = YES; }
    [c viewWillAppear:NO]; WaitGate(ReadEntered, "NO_BACKGROUND_LOAD");
    PX_CHECK(CatalogRequests == 0 && c.fixtureReloads == 0, "CATALOG_BEFORE_STORE_LOAD");
    __block BOOL heartbeat = NO;
    dispatch_async(dispatch_get_main_queue(), ^{ heartbeat = YES; }); DrainMain();
    PX_CHECK(heartbeat, "STORE_LOAD_BLOCKED_MAIN_QUEUE");
    dispatch_semaphore_signal(ReadRelease); AwaitCatalog(1);
    PX_CHECK(EventIndex(@"STORE_READ") < EventIndex(@"CATALOG_REQUEST"), "LOAD_CATALOG_ORDER");
    PX_CHECK(c.fixtureReloads == 0, "UI_RELOADED_BEFORE_CATALOG_CALLBACK");
    CompleteCatalog(0, nil); DrainMain();
    PX_CHECK(c.fixtureReloads == 1 && CatalogRequests == 1, "APPEAR_MUST_RELOAD_EXACTLY_ONCE");
    PX_CHECK(EventIndex(@"CATALOG_REQUEST") < EventIndex(@"LIST_RELOAD"), "CATALOG_RELOAD_ORDER");
    PX_CHECK([ReadRow(WorkRow(c)) boolValue], "LOADED_STORE_NOT_IN_REAL_GETTER");
    for (int i = 0; i < 3; ++i) DrainMain();
    PX_CHECK(CatalogRequests == 1 && c.fixtureReloads == 1, "ASYNC_GETTER_REFRESH_LOOP");
    [c viewWillDisappear:NO]; ClearCallbacks(); Done(@"async_load_catalog_once");
}
static void CaseCancelLoading(void) {
    Reset(); PXCloneAccountsController *c = NewController(); [c specifiers];
    @synchronized (DomainLock) { GateNextRead = YES; }
    [c viewWillAppear:NO]; WaitGate(ReadEntered, "CANCEL_LOAD_NOT_STARTED");
    [c viewWillDisappear:NO]; dispatch_semaphore_signal(ReadRelease);
    PumpUntil(^BOOL { return dispatch_group_wait(ControllerWork, DISPATCH_TIME_NOW) == 0; },
              "CANCELLED_CONTROLLER_WORK_DID_NOT_FINISH");
    FlushWorker();
    PX_CHECK(CatalogRequests == 0 && UICalls == 0, "CANCELLED_LOAD_REACHED_UI_OR_CATALOG");
    ClearCallbacks(); Done(@"leave_during_store_load");
}
static void CaseCancelCatalogAndReenter(void) {
    Reset(); PXCloneAccountsController *c = NewController(); [c specifiers];
    [c viewWillAppear:NO]; AwaitCatalog(1); [c viewWillDisappear:NO];
    CompleteCatalog(0, [NSError errorWithDomain:@"fixture" code:2 userInfo:nil]);
    FireTrace(); PX_CHECK(UICalls == 0, "LEFT_PAGE_OLD_CATALOG_OR_NOTIFY_TOUCHED_UI");
    [c viewWillAppear:NO]; AwaitCatalog(2);
    CompleteCatalog(0, nil); PX_CHECK(UICalls == 0, "OLD_GENERATION_RELOADED_NEW_PAGE");
    CompleteCatalog(1, nil); PX_CHECK(c.fixtureReloads == 1, "CURRENT_GENERATION_DID_NOT_RELOAD");
    FireTrace(); PX_CHECK(c.fixtureReloads == 2, "VISIBLE_TRACE_DID_NOT_RELOAD");
    PX_CHECK(CatalogRequests == 2, "TRACE_RELOAD_STARTED_CATALOG");
    [c viewWillDisappear:NO]; FireTrace();
    PX_CHECK(c.fixtureReloads == 2, "HIDDEN_TRACE_DID_RELOAD");
    ClearCallbacks(); Done(@"leave_catalog_reenter_trace");
}
static void CaseRefreshEpoch(void) {
    Reset(); PXCloneAccountsController *c = OpenLoaded(); NSUInteger reloads = c.fixtureReloads;
    [c refreshCatalog]; [c refreshCatalog];
    CompleteCatalog(0, nil); PX_CHECK(c.fixtureReloads == reloads, "OLDER_REFRESH_RELOADED");
    CompleteCatalog(1, nil); PX_CHECK(c.fixtureReloads == reloads + 1, "LATEST_REFRESH_DID_NOT_RELOAD");
    [c refreshCatalog]; [c viewWillDisappear:NO]; CompleteCatalog(2, nil);
    PX_CHECK(c.fixtureReloads == reloads + 1, "LEAVE_REFRESH_TOUCHED_UI");
    ClearCallbacks(); Done(@"manual_refresh_generation");
}
static void CaseDealloc(void) {
    Reset(); __weak PXCloneAccountsController *weak;
    @autoreleasepool {
        PXCloneAccountsController *c = NewController(); weak = c;
        [c specifiers]; [c viewWillAppear:NO]; AwaitCatalog(1); [c viewWillDisappear:NO];
    }
    PX_CHECK(weak == nil, "CATALOG_RETAINED_CONTROLLER");
    CompleteCatalog(0, nil); FireTrace();
    PX_CHECK(UICalls == 0 && Observers.count == 1, "DEALLOC_LEFT_TRACE_OBSERVER_OR_UI"); // prefs observer only
    ClearCallbacks(); Done(@"weak_catalog_and_notify_teardown");
}
static void ExpectCommitted(BOOL shown, const char *label) {
    BOOL hidden;
    @synchronized (DomainLock) { hidden = [Domain[@"CXHiddenItems"] containsObject:@"fixture.app#work"]; }
    PX_CHECK(hidden == !shown, label);
    PX_CHECK([FixturePrefs isVisibleBundle:@"fixture.app" container:@"work"] == shown, label);
}
static void Plan(NSString *value) { @synchronized (DomainLock) { [WritePlans addObject:value]; } }
static void BlockWrite(void) { @synchronized (DomainLock) { GateNextWrite = YES; } }

static void CaseRoundTrip(void) {
    Reset(); PXCloneAccountsController *c = OpenLoaded(); PSSpecifier *r = WorkRow(c);
    PX_CHECK(FixturePrefs.isLoaded && [ReadRow(r) boolValue], "MISSING_SNAPSHOT");
    [Events removeAllObjects]; TapRow(r, NO); FlushWorker();
    ExpectCommitted(NO, "OFF_NOT_PERSISTED");
    PX_CHECK(![r.renderedValue boolValue] && c.fixtureCellReloads == 1, "OFF_NOT_RENDERED");
    NSUInteger first = EventIndex(@"STORE_WRITE"), last = EventIndex(@"PREFS_NOTIFY");
    PX_CHECK(first != NSNotFound && last != NSNotFound && first + 1 < last &&
             [Events[first + 1] isEqual:@"STORE_READ"], "NOTIFY_BEFORE_VERIFICATION");
    PXClonePrefs *reader = [PXClonePrefs new]; dispatch_sync([reader fixtureWorker], ^{});
    PX_CHECK(reader.isLoaded && ![reader isVisibleBundle:@"fixture.app" container:@"work"], "READER_OFF");
    TapRow(r, YES); FlushWorker(); ExpectCommitted(YES, "ON_NOT_PERSISTED");
    PX_CHECK([r.renderedValue boolValue] && c.fixtureCellReloads == 2, "ON_NOT_RENDERED");
    // Re-deliver the observed prefs event via the actual registered blocks.
    for (NSDictionary *entry in [Observers.allValues copy]) {
        if (![entry[@"name"] isEqual:PXClonePrefsNotification]) continue;
        void (^handler)(int) = entry[@"block"]; handler(0);
    }
    dispatch_sync([reader fixtureWorker], ^{}); FlushWorker();
    PX_CHECK([reader isVisibleBundle:@"fixture.app" container:@"work"], "READER_ON");
    PX_CHECK([Domain[@"sentinel"] isEqual:@"preserve-me"], "OTHER_SETTING_LOST");
    [c viewWillDisappear:NO]; Done(@"roundtrip_reader");
}
static void CaseFailedWrite(void) {
    Reset(); PXCloneAccountsController *c = OpenLoaded(); PSSpecifier *r = WorkRow(c);
    for (NSString *plan in @[@"fail", @"mismatch"]) {
        Plan(plan); TapRow(r, NO); FlushWorker();
        PX_CHECK([r.renderedValue boolValue] && ErrorGroups(c)==1 && c.fixtureInserts==1, "NO_ROLLBACK");
        PX_CHECK([FixturePrefs.snapshot[@"sentinel"] isEqual:@"preserve-me"], "FAILED_SNAPSHOT_PUBLISHED");
        PX_CHECK(!FixturePrefs.snapshot[@"CXSelectionResets"], "FAILED_OFF_RESET_MENU");
        PX_CHECK(EventIndex(@"PREFS_NOTIFY")==NSNotFound, "FAILED_WRITE_NOTIFIED");
        PSSpecifier *group = [[c specifiers] firstObject];
        PX_CHECK([[group propertyForKey:@"footerText"] isEqual:FixturePrefs.storageError.localizedDescription],
                 "ERROR_FOOTER_KEPT_OLD_REASON");
    }
    TapRow(r, NO); FlushWorker(); ExpectCommitted(NO,"RECOVERY");
    PX_CHECK(![r.renderedValue boolValue] && ErrorGroups(c)==0, "STALE_ERROR");
    [c viewWillDisappear:NO]; Done(@"failed_write_mismatch_recovery");
}
static void CaseRapid(BOOL failFirst) {
    Reset(); PXCloneAccountsController *c = OpenLoaded(); PSSpecifier *r = WorkRow(c);
    if (failFirst) Plan(@"fail");
    BlockWrite(); TapRow(r, NO); WaitGate(WriteEntered, "FIRST_TAP_MISSING");
    TapRow(r, YES); dispatch_semaphore_signal(WriteRelease); FlushWorker();
    PX_CHECK(WriteCount == 2 && c.fixtureCellReloads == 1 && !c.fixtureInserts, "STALE_REPLY_APPLIED");
    ExpectCommitted(YES, "LAST_TAP_LOST");
    PX_CHECK([r.renderedValue boolValue] && !ErrorGroups(c), "LAST_TAP_NOT_RENDERED");
    [c viewWillDisappear:NO]; Done(failFirst ? @"rapid_failure_then_latest_success" : @"rapid_opposite");
}
static void CaseReplaceOrLeave(BOOL leave) {
    Reset(); PXCloneAccountsController *c = OpenLoaded(); PSSpecifier *old = WorkRow(c);
    BlockWrite(); TapRow(old, NO); WaitGate(WriteEntered, "WRITE_NOT_STARTED");
    if (leave) [c viewWillDisappear:NO]; else FireTrace();
    NSUInteger calls = UICalls;
    dispatch_semaphore_signal(WriteRelease); FlushWorker(); ExpectCommitted(NO, "WRITE_DROPPED");
    if (leave) PX_CHECK(calls == UICalls, "LEFT_PAGE_UI_UPDATE");
    else {
        PX_CHECK(WorkRow(c) != old && ![WorkRow(c).renderedValue boolValue], "RELOADED_WRONG_ROW");
        [c viewWillDisappear:NO];
    }
    Done(leave ? @"leave_during_write" : @"trace_replaces_active_row");
}
static void CaseReloadWhileSaving(BOOL fail) {
    Reset(); PXCloneAccountsController *c = OpenLoaded(); PSSpecifier *old = WorkRow(c);
    if (fail) Plan(@"fail");
    BlockWrite(); TapRow(old, NO); WaitGate(WriteEntered, "RELOAD_WRITE_NOT_STARTED");
    [c refreshCatalog]; CompleteCatalog(0, nil); ClearCallbacks();
    PX_CHECK(WorkRow(c) != old, "REFRESH_DID_NOT_REPLACE_ROWS");
    dispatch_semaphore_signal(WriteRelease); FlushWorker();
    ExpectCommitted(fail, "REFRESH_UNEXPECTED_COMMIT");
    PX_CHECK([WorkRow(c).renderedValue boolValue] == fail && ErrorGroups(c) == (NSUInteger)fail,
             "MANUAL_REFRESH_DROPPED_WRITE_RESULT");
    [c viewWillDisappear:NO];
    Done(fail ? @"refresh_while_write_fails" : @"refresh_while_write_succeeds");
}
static void CaseReverseFails(void) {
    Reset();
    NSString *identifier = PXCloneVirtualIdentifierForBundle(@"fixture.app", @"work");
    PX_CHECK(identifier.length, "REVERSE_SELECTED_ID_MISSING");
    NativeApplications = @[identifier]; // OFF must start with a native menu selection.
    PXCloneAccountsController *c = OpenLoaded(); PSSpecifier *r = WorkRow(c);
    Plan(@"ok"); Plan(@"fail"); BlockWrite(); TapRow(r, NO);
    WaitGate(WriteEntered, "REVERSE_WRITE_NOT_STARTED"); TapRow(r, YES);
    dispatch_semaphore_signal(WriteRelease); FlushWorker(); ExpectCommitted(NO, "SECOND_FAILURE_LOST_FIRST");
    PX_CHECK(![r.renderedValue boolValue] && ErrorGroups(c) == 1, "SECOND_FAILURE_NOT_RENDERED");
    NSString *revision = FixturePrefs.snapshot[@"CXSelectionResets"][@"fixture.app#work"];
    PX_CHECK(revision.length, "OFF_WITHOUT_REVISION");
    [c viewWillDisappear:NO]; [c viewWillAppear:NO]; AwaitCatalog(2); CompleteCatalog(0, nil); ClearCallbacks();
    PX_CHECK(![WorkRow(c).renderedValue boolValue] && !ErrorGroups(c), "REOPEN_DID_NOT_CONFIRM");
    TapRow(WorkRow(c), YES); FlushWorker(); ExpectCommitted(YES, "REOPEN_TAP_FAILED");
    PX_CHECK([FixturePrefs.snapshot[@"CXSelectionResets"][@"fixture.app#work"] isEqual:revision], "ON_LOST_OFF");
    [c viewWillDisappear:NO]; Done(@"reverse_denied_and_reopen");
}
static void CaseMissingDomain(void) {
    Reset(); PXCloneAccountsController *c = OpenLoaded();
    @synchronized (DomainLock) { Domain = nil; }
    TapRow(WorkRow(c), NO); FlushWorker();
    PX_CHECK(!WriteCount && !Domain && ErrorGroups(c)==1 && [WorkRow(c).renderedValue boolValue], "MISSING_REPLACED");
    [c viewWillDisappear:NO]; Done(@"missing_domain_preserves_snapshot");
}
static void CaseOffOnlyResetsSelectedNativeItem(void) {
    Reset(); PXCloneAccountsController *c = OpenLoaded();
    NSString *identifier = PXCloneVirtualIdentifierForBundle(@"fixture.app", @"work");
    PSSpecifier *row = WorkRow(c);
    PX_CHECK(identifier.length, "MISSING_SHARED_MENU_ID");
    TapRow(row, NO); FlushWorker(); ExpectCommitted(NO, "OFF_EMPTY_MENU_NOT_STORED");
    PX_CHECK(!FixturePrefs.snapshot[@"CXSelectionResets"] && WriteCount > 0,
             "UNSELECTED_OFF_CREATED_RESET");
    TapRow(row, YES); FlushWorker(); ExpectCommitted(YES, "REOPEN_UNSELECTED");
    NativeApplications = @[identifier];
    TapRow(row, NO); FlushWorker(); ExpectCommitted(NO, "OFF_SELECTED_MENU_NOT_STORED");
    NSString *first = FixturePrefs.snapshot[@"CXSelectionResets"][@"fixture.app#work"];
    PX_CHECK(first.length && [Domain[@"CXSelectionResets"] isEqual:FixturePrefs.snapshot[@"CXSelectionResets"]],
             "SELECTED_OFF_MISSING_READBACK_RECEIPT");
    TapRow(row, YES); FlushWorker(); ExpectCommitted(YES, "ON_SELECTED_MENU_FAILED");
    PX_CHECK([FixturePrefs.snapshot[@"CXSelectionResets"][@"fixture.app#work"] isEqual:first],
             "ON_MUST_NOT_CANCEL_PENDING_RESET");
    NativeApplications = @[]; // The native '-' has removed the old selection.
    TapRow(row, NO); FlushWorker(); ExpectCommitted(NO, "OFF_AFTER_MINUS_FAILED");
    PX_CHECK(!FixturePrefs.snapshot[@"CXSelectionResets"][@"fixture.app#work"],
             "OFF_AFTER_MINUS_LEFT_STALE_RESET");
    TapRow(row, YES); FlushWorker();
    NativeApplications = nil; [Events removeAllObjects]; NSUInteger writes = WriteCount;
    __block BOOL rejected = NO;
    [FixturePrefs setVisible:NO bundle:@"fixture.app" container:@"work" completion:^(BOOL ok, NSError *err) {
        PX_CHECK(NSThread.isMainThread && !ok && err.code==PXClonePrefsErrorReadFailed, "UNREADABLE_MENU_REPLY");
        rejected = YES;
    }];
    FlushWorker();
    PX_CHECK(rejected && WriteCount==writes && [FixturePrefs isVisibleBundle:@"fixture.app" container:@"work"] &&
             EventIndex(@"PREFS_NOTIFY")==NSNotFound, "UNREADABLE_MENU_MUST_FAIL_CLOSED");
    [c viewWillDisappear:NO]; Done(@"off_reset_only_for_selected_native_item");
}
static void CaseInitialFailure(void) {
    Reset(); FixturePrefs = nil;
    NSDictionary *bad = @{@"CXHiddenItems":@[], @"CXSelectionResets":@{@"fixture.app#work":@42}};
    @synchronized (DomainLock) { Domain = bad; }
    FixturePrefs = [PXClonePrefs new]; FlushWorker();
    PXCloneAccountsController *c = NewController(); [c specifiers];
    PX_CHECK(!FixturePrefs.isLoaded && ErrorGroups(c)==1, "FIRST_READ_DID_NOT_FAIL");
    for (PSSpecifier *row in [c specifiers]) PX_CHECK(!row.getter, "FIRST_READ_FAKE_SWITCH");
    __block NSUInteger rejected = 0;
    [FixturePrefs setVisible:NO bundle:@"fixture.app" container:@"work" completion:^(BOOL ok, NSError *err) {
        PX_CHECK(NSThread.isMainThread && !ok && err.code==PXClonePrefsErrorCorruptStore, "BAD_FIRST_WRITE_REPLY");
        ++rejected;
    }];
    FlushWorker();
    PX_CHECK(rejected==1 && !WriteCount && [Domain isEqual:bad] && !FixturePrefs.isLoaded &&
             EventIndex(@"PREFS_NOTIFY")==NSNotFound, "BAD_FIRST_WRITE_COMMITTED");
    @synchronized (DomainLock) { Domain = @{@"CXHiddenItems":@[@"fixture.app#work"],@"sentinel":@"preserve-me"}; }
    [c viewWillAppear:NO]; AwaitCatalog(1); CompleteCatalog(0,nil); ClearCallbacks();
    PX_CHECK(![WorkRow(c).renderedValue boolValue] && !ErrorGroups(c), "FIRST_READ_RECOVERY_DROPPED_OFF");
    TapRow(WorkRow(c),YES); FlushWorker(); ExpectCommitted(YES,"FIRST_READ_RECOVERY_TAP");
    PX_CHECK([Domain[@"sentinel"] isEqual:@"preserve-me"], "FIRST_READ_RECOVERY_DATA_LOSS");
    [c viewWillDisappear:NO]; Done(@"first_load_refused_then_recovered");
}
static void CaseUnconfirmed(void) {
    Reset(); PXCloneAccountsController *c = OpenLoaded();
    TapRow(WorkRow(c),NO); FlushWorker(); ExpectCommitted(NO,"OFF_BEFORE_UNCONFIRMED");
    [Events removeAllObjects]; Plan(@"mismatch"); TapRow(WorkRow(c),YES); FlushWorker();
    PX_CHECK(![WorkRow(c).renderedValue boolValue] && ErrorGroups(c)==1 &&
             FixturePrefs.storageError.code==PXClonePrefsErrorReadbackMismatch &&
             EventIndex(@"PREFS_NOTIFY")==NSNotFound, "UNCONFIRMED_MUST_NOT_PUBLISH");
    PX_CHECK([Domain[@"sentinel"] isEqual:@"external-readback"], "NO_EXTERNAL_CHANGE");
    [c viewWillDisappear:NO]; [c viewWillAppear:NO]; AwaitCatalog(2); CompleteCatalog(0,nil); ClearCallbacks();
    PX_CHECK([WorkRow(c).renderedValue boolValue] && !ErrorGroups(c) && WriteCount==2,
             "REOPEN_MUST_USE_READBACK_NOT_ASSUMED_ROLLBACK");
    [c viewWillDisappear:NO]; Done(@"unconfirmed_reopen_external_value");
}
int main(int argc, const char **argv) { @autoreleasepool {
    ControllerWork = dispatch_group_create();
    Observers = [NSMutableDictionary dictionary]; Events = [NSMutableArray array];
    DomainLock = [NSLock new]; WritePlans = [NSMutableArray array]; CatalogReplies = [NSMutableArray array];
    ReadEntered = dispatch_semaphore_create(0); ReadRelease = dispatch_semaphore_create(0);
    WriteEntered = dispatch_semaphore_create(0); WriteRelease = dispatch_semaphore_create(0);
    if (argc == 2) {
        if (!strcmp(argv[1], "pure")) CasePure(); else if (!strcmp(argv[1], "hidden")) CaseHidden(); else return 64;
        return 0;
    }
    CasePure(); CaseHidden(); CaseAppear(); CaseCancelLoading(); CaseCancelCatalogAndReenter();
    CaseRefreshEpoch(); CaseDealloc(); CaseRoundTrip(); CaseFailedWrite();
    CaseRapid(NO); CaseRapid(YES); CaseReplaceOrLeave(NO); CaseReplaceOrLeave(YES);
    CaseReloadWhileSaving(NO); CaseReloadWhileSaving(YES); CaseReverseFails(); CaseMissingDomain();
    CaseInitialFailure(); CaseUnconfirmed(); CaseOffOnlyResetsSelectedNativeItem();
    PX_CHECK(Cases == 20, "MISSING_CASES");
    printf("accounts_lifecycle_cases=%lu\n", (unsigned long)Cases);
} return 0; }
