#import "DYYYPreviewPathTrace.h"
#if DYYY_PP_ENABLED
#import "DYYYPreviewPathStore.h"
#import "DYYYCarrierEvidenceStore.h"
#import "DYYYCarrierEvidencePolicy.h"
#include <errno.h>
#import "DYYYUtils.h"
#import "DYYYConstants.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#include <math.h>
#include <string.h>
#include <unistd.h>

// All state below is accessed on the UI thread only. This is a passive recorder:
// it never sets geometry, alpha, visibility, hit testing or a business state.
static char gDYYYPPIdentityKey, gDYYYPPBindingKey, gDYYYPPBeginKey, gDYYYPPContextKey;
static char gDYYYPPPageLinkKey, gDYYYPPTouchKey, gDYYYPPActionKey, gDYYYPPActionPageKey;
static char gDYYYPPFirstTableScanKey;
static uint64_t gDYYYPPObjectNumber, gDYYYPPSequence, gDYYYPPTicket;
static unsigned gDYYYPPActionNumber, gDYYYPPDeleteCount;
static BOOL gDYYYPPReading, gDYYYPPStoreAttempted, gDYYYPPStoreStarted;
static NSTimeInterval gDYYYPPStart, gDYYYPPHeartbeatStart;
static NSTimer *gDYYYPPHeartbeat;
static NSHashTable<UIView *> *gDYYYPPPpages;
static unsigned gDYYYPPCount[4]; /* snapshots, bindings, actions, lifecycle */
static __weak UIView *gDYYYCEPage;
static uint64_t gDYYYCESequence, gDYYYCEGestureID, gDYYYCEGestureEventID;
static uint64_t gDYYYCEHitEventID, gDYYYCEHitPageID, gDYYYCEHitEpoch;
static unsigned gDYYYCEHitCount, gDYYYCEHitPerGesture, gDYYYCEGestureCount;
static unsigned gDYYYCEStatusCount, gDYYYCEStatusInfoCount, gDYYYCEStatusDrops;
static BOOL gDYYYCEInTouch, gDYYYCEInHit, gDYYYCETouchRecorded;
static double gDYYYCEStart, gDYYYCEGestureStart, gDYYYCEGestureStamp, gDYYYCEHitStamp;
static __weak UIView *gDYYYCEGesturePage;
static __weak UITouch *gDYYYCETouch;
static DYYYCEBudget gDYYYCEBudget;
static dispatch_queue_t gDYYYCEWriter;
static NSString *gDYYYCESession;
static NSMutableSet *gDYYYCETreeRoots, *gDYYYCEReported;
static NSMutableArray *gDYYYCEGestureHits;

@interface DYYYPPBinding : NSObject
@property (nonatomic) uint64_t model;
@property (nonatomic) uint64_t generation;
@end
@implementation DYYYPPBinding @end

@interface DYYYPPWeakPage : NSObject
@property (nonatomic, weak) UIView *page;
@end
@implementation DYYYPPWeakPage @end

static double DYYYPPNumber(double x) {
    return isfinite(x) && fabs(x) < 1000000.0 ? round(x * 10.0) / 10.0 : -1000000.0;
}
static NSArray *DYYYPPRect(CGRect r) {
    return @[@(DYYYPPNumber(r.origin.x)), @(DYYYPPNumber(r.origin.y)),
             @(DYYYPPNumber(r.size.width)), @(DYYYPPNumber(r.size.height))];
}
static NSString *DYYYPPText(const char *value) {
    return value ? [NSString stringWithUTF8String:value] : @"";
}
static NSString *DYYYPPType(id object) {
    if (!object) return @"none";
    NSString *name = NSStringFromClass(object_getClass(object));
    return name.length <= 72 ? name : [name substringToIndex:72];
}
static uint64_t DYYYPPID(id object) {
    if (!object) return 0;
    NSNumber *n = objc_getAssociatedObject(object, &gDYYYPPIdentityKey);
    if (!n) {
        n = @(++gDYYYPPObjectNumber);
        objc_setAssociatedObject(object, &gDYYYPPIdentityKey, n, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return n.unsignedLongLongValue;
}
static BOOL DYYYPPKind(id object, NSString *name) {
    Class cls = NSClassFromString(name);
    return cls && [object isKindOfClass:cls];
}
static UIView *DYYYPPUp(UIView *v, NSString *name) {
    for (unsigned i = 0; v && i < 32; i++, v = v.superview)
        if (DYYYPPKind(v, name)) return v;
    return nil;
}
static UIView *DYYYPPPPage(UIView *v) {
    UIViewController *c = [DYYYUtils firstAvailableViewControllerFromView:v];
    if (!DYYYPPKind(c, @"AWELiveNewPreStreamViewController")) return nil;
    UIView *page = c.viewIfLoaded;
    return page && (v == page || [v isDescendantOfView:page]) ? page : nil;
}
static BOOL DYYYPPOn(void) {
    if (![NSThread isMainThread] || gDYYYPPReading) return NO;
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    id opt = [d objectForKey:@"DYYYPreviewPathDiagnosticsEnabled"];
    if (!DYYYGetBool(@"DYYYUserAgreementAccepted") || !DYYYGetBool(@"DYYYEnableFullScreen") || (opt && ![opt boolValue]))
        return NO;
    if (gDYYYPPStoreAttempted) {
        if (!gDYYYPPStoreStarted || gDYYYPPSequence >= 1500 || CACurrentMediaTime() - gDYYYPPStart > 180.0)
            return NO;
        DYYYPreviewPathStoreStats stats = DYYYPreviewPathStoreGetStats();
        if (!stats.accepting || stats.worker_done || stats.file_limit_reached) return NO;
    }
    return YES;
}
static BOOL DYYYPPStartStore(void) {
    if (gDYYYPPStoreAttempted) return gDYYYPPStoreStarted;
    gDYYYPPStoreAttempted = YES;
    gDYYYPPStart = CACurrentMediaTime();
    NSString *name = [NSString stringWithFormat:@"previewpath-%@-p%d-%.0f.jsonl", DYYY_VERSION,
                      getpid(), gDYYYPPStart * 1000000.0];
    gDYYYPPStoreStarted = DYYYPreviewPathStoreStartInHome([NSHomeDirectory() fileSystemRepresentation],
                                                           name.UTF8String, NULL);
    return gDYYYPPStoreStarted;
}
static size_t gDYYYPPOrdinaryBytes, gDYYYCEReceiptBytes;
static unsigned gDYYYPPBudgetDrops;
static BOOL DYYYPPBoundedEnqueue(NSData *data, BOOL receipt) {
    if (!NSThread.isMainThread || !data.length || data.length > DYYY_PP_TRACE_LINE_MAX) return NO;
    size_t *used = receipt ? &gDYYYCEReceiptBytes : &gDYYYPPOrdinaryBytes;
    size_t cap = receipt ? (256u * 1024u) : (DYYY_PP_TRACE_FILE_MAX - 256u * 1024u);
    if (*used > cap || data.length + 1 > cap - *used) { ++gDYYYPPBudgetDrops; return NO; }
    BOOL accepted = DYYYPreviewPathStoreEnqueue(data.bytes,data.length);
    if (accepted) *used += data.length + 1;
    return accepted;
}
static void DYYYPPEnqueueDictionary(NSDictionary *record) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:record options:0 error:NULL];
    (void)DYYYPPBoundedEnqueue(data,NO);
}
static void DYYYPPEmit(NSString *event, NSDictionary *fields) {
    if (!DYYYPPStartStore() || gDYYYPPSequence >= 1500 ||
        CACurrentMediaTime() - gDYYYPPStart > 180.0) return;
    NSMutableDictionary *d = [fields mutableCopy];
    DYYYPreviewPathStoreStats s = DYYYPreviewPathStoreGetStats();
    d[@"schema"] = @"preview-path-1";
    d[@"version"] = DYYY_VERSION;
    d[@"pid"] = @(getpid());
    d[@"seq"] = @(++gDYYYPPSequence);
    d[@"mono"] = @(CACurrentMediaTime());
    d[@"event"] = event;
    d[@"queue_dropped"] = @(s.dropped);
    d[@"written"] = @(s.written);
    d[@"store_error"] = @(s.last_errno);
    d[@"file_limit"] = @(s.file_limit_reached);
    d[@"worker_done"] = @(s.worker_done);
    NSData *data = [NSJSONSerialization dataWithJSONObject:d options:0 error:NULL];
    if (data.length && data.length <= DYYY_PP_TRACE_LINE_MAX) {
        (void)DYYYPPBoundedEnqueue(data,NO);
    } else {
        DYYYPPEnqueueDictionary(@{@"schema": @"preview-path-1", @"version": DYYY_VERSION, @"pid": @(getpid()),
            @"seq": @(gDYYYPPSequence), @"event": @"oversize_record", @"original_event": event,
            @"byte_count": @(data.length)});
    }
}
static NSDictionary *DYYYPPGeometry(UIView *v) {
    if (!v) return @{};
    CGRect w = v.window ? [v convertRect:v.bounds toView:v.window] : CGRectNull;
    CGAffineTransform t = v.transform;
    NSMutableDictionary *d = [@{
        @"id": @(DYYYPPID(v)), @"parent": @(DYYYPPID(v.superview)), @"type": DYYYPPType(v),
        @"bounds": DYYYPPRect(v.bounds), @"window_rect": DYYYPPRect(w),
        @"hidden": @(v.hidden), @"alpha": @(DYYYPPNumber(v.alpha)), @"clip": @(v.clipsToBounds),
        @"input": @(v.userInteractionEnabled)
    } mutableCopy];
    if (!CGAffineTransformIsIdentity(t) && isfinite(t.a) && isfinite(t.d))
        d[@"transform"] = @[@(DYYYPPNumber(t.a)), @(DYYYPPNumber(t.b)), @(DYYYPPNumber(t.c)),
                            @(DYYYPPNumber(t.d)), @(DYYYPPNumber(t.tx)), @(DYYYPPNumber(t.ty))];
    return d;
}
static BOOL DYYYPPCandidateVisible(UIView *v, UIView *stop) {
    if (!v.window || v.hidden || v.alpha < 0.01) return NO;
    if (!stop) stop = v.window; /* out-of-page candidates may still be in the observed window */
    for (UIView *p = v; p; p = p.superview) {
        if (p.hidden || p.alpha < 0.01) return NO;
        if (p == stop) return YES;
    }
    return NO;
}
static NSDictionary *DYYYPPPromptFields(UIView *v, BOOL inPage) {
    return @{@"id": @(DYYYPPID(v)), @"parent": @(DYYYPPID(v.superview)), @"type": DYYYPPType(v),
        @"window_rect": DYYYPPRect(v.window ? [v convertRect:v.bounds toView:v.window] : CGRectNull),
        @"hidden": @(v.hidden), @"alpha": @(DYYYPPNumber(v.alpha)), @"in_window_chain": @(v.window != nil),
        @"in_page_subtree": @(inPage), @"visibility_candidate": @(DYYYPPCandidateVisible(v, DYYYPPPPage(v))),
        @"semantic": @"candidate-class-not-verified-countdown"};
}
static NSDictionary *DYYYPPContext(UIView *page) {
    UIView *table = DYYYPPUp(page, @"AWEFeedTableView");
    NSMutableArray *cells = [NSMutableArray array];
    uint64_t model = 0, generation = 0;
    for (UIView *v = page; v && v != table && cells.count < 8; v = v.superview) {
        if (!(DYYYPPKind(v, @"AWEFeedViewCell") || DYYYPPKind(v, @"AWEFeedTableViewCell") ||
              [v isKindOfClass:UITableViewCell.class])) continue;
        DYYYPPBinding *b = objc_getAssociatedObject(v, &gDYYYPPBindingKey);
        [cells addObject:@{@"id": @(DYYYPPID(v)), @"type": DYYYPPType(v),
                           @"model": @(b ? b.model : 0), @"generation": @(b ? b.generation : 0)}];
        if (!model && b && b.model && b.generation) { model = b.model; generation = b.generation; }
    }
    return @{@"page": @(DYYYPPID(page)), @"table": @(DYYYPPID(table)), @"window": @(DYYYPPID(page.window)),
        @"cells": cells, @"model": @(model), @"binding_generation": @(generation),
        @"content_identity_known": @(model != 0 && generation != 0)};
}
static void DYYYPPCollectWindowPrompts(UIView *window, UIView *page, NSMutableArray *prompts,
                                       unsigned *windowCount, BOOL *complete) {
    UIView *q[256] = {window}; unsigned n = 1; unsigned found = 0;
    for (unsigned i = 0; i < n; i++) {
        UIView *v = q[i];
        if (DYYYPPKind(v, @"AWELiveAutoEnterStyleAView")) {
            found++;
            if (prompts.count < 4) [prompts addObject:DYYYPPPromptFields(v, [v isDescendantOfView:page])];
            else *complete = NO;
        }
        for (UIView *child in v.subviews) {
            if (n == 256 || child.superview != v) { *complete = NO; break; }
            q[n++] = child;
        }
    }
    *windowCount = found;
}
static void DYYYPPTakeSnapshot(UIView *page, NSString *op, NSString *stage, uint64_t ticket) {
    if (!page || !page.window) return;
    if (gDYYYPPReading) return;
    if (!gDYYYPPPpages) gDYYYPPPpages = [NSHashTable weakObjectsHashTable];
    [gDYYYPPPpages addObject:page];
    if (gDYYYPPCount[0] >= 300) return;
    gDYYYPPReading = YES;
    gDYYYPPCount[0]++;
    @try {
    UIView *table = DYYYPPUp(page, @"AWEFeedTableView");
    UIView *nodes[192] = {page}; unsigned count = 1; BOOL complete = YES;
    NSMutableArray *geometry = [NSMutableArray array], *prompts = [NSMutableArray array];
    for (unsigned i = 0; i < count; i++) {
        UIView *v = nodes[i];
        BOOL prompt = DYYYPPKind(v, @"AWELiveAutoEnterStyleAView");
        if (prompt) {
            [prompts addObject:DYYYPPPromptFields(v, YES)];
            objc_setAssociatedObject(v, &gDYYYPPContextKey, DYYYPPContext(page), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            DYYYPPWeakPage *link = objc_getAssociatedObject(v, &gDYYYPPPageLinkKey);
            if (!link) { link = [DYYYPPWeakPage new]; objc_setAssociatedObject(v, &gDYYYPPPageLinkKey, link, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
            link.page = page;
        }
        BOOL interesting = prompt || DYYYPPKind(v, @"AWEElementStackView") || DYYYPPKind(v, @"IESLiveStackView") ||
            DYYYPPKind(v, @"AWELivePrestreamGuideView") || DYYYPPKind(v, @"AWELiveFeedLabelTagView") ||
            [v isKindOfClass:UILabel.class];
        if (interesting) {
            if (geometry.count < 12) [geometry addObject:DYYYPPGeometry(v)]; else complete = NO;
        }
        for (UIView *child in v.subviews) {
            if (count == 192 || child.superview != v) { complete = NO; break; }
            nodes[count++] = child;
        }
    }
    unsigned windowPromptCount = 0; BOOL windowComplete = YES;
    if (page.window) DYYYPPCollectWindowPrompts(page.window, page, prompts, &windowPromptCount, &windowComplete);
    UIView *bar = nil; UIView *wq[256] = {page.window}; unsigned wn = 1; BOOL barComplete = YES;
    for (unsigned i = 0; i < wn; i++) {
        UIView *v = wq[i];
        if (DYYYPPKind(v, @"AWENormalModeTabBar")) { bar = v; break; }
        for (UIView *child in v.subviews) {
            if (wn == 256 || child.superview != v) { barComplete = NO; break; }
            wq[wn++] = child;
        }
    }
    NSMutableArray *ancestors = [NSMutableArray array];
    for (UIView *v = page; v && ancestors.count < 10; v = v.superview) {
        [ancestors addObject:DYYYPPGeometry(v)];
        if (v == table) break;
    }
    NSMutableDictionary *d = [DYYYPPContext(page) mutableCopy];
    d[@"ticket"] = @(ticket);
    d[@"operation"] = op;
    d[@"stage"] = stage;
    d[@"page_scan_complete"] = @(complete);
    d[@"prompt_class_loaded"] = @(NSClassFromString(@"AWELiveAutoEnterStyleAView") != Nil);
    d[@"prompt_scope"] = @"page-subtree-and-window-bounded";
    d[@"window_prompt_count"] = @(windowPromptCount);
    d[@"window_prompt_scan_complete"] = @(windowComplete);
    d[@"prompts"] = prompts;
    d[@"geometry"] = geometry;
    d[@"page_geometry"] = DYYYPPGeometry(page);
    d[@"table_geometry"] = DYYYPPGeometry(table);
    d[@"ancestors"] = ancestors;
    d[@"tabbar_scan_complete"] = @(barComplete);
    d[@"tabbar_found"] = @(bar != nil);
    d[@"tabbar_geometry"] = DYYYPPGeometry(bar);
    d[@"wall_time"] = @([[NSDate date] timeIntervalSince1970]);
    if ([table isKindOfClass:UIScrollView.class]) {
        UIScrollView *scroll = (UIScrollView *)table;
        d[@"offset"] = @[@(DYYYPPNumber(scroll.contentOffset.x)), @(DYYYPPNumber(scroll.contentOffset.y))];
        d[@"moving"] = @(scroll.tracking || scroll.dragging || scroll.decelerating);
    }
    DYYYPPEmit(@"snapshot", d);
    } @catch (__unused NSException *exception) {
    } @finally {
        gDYYYPPReading = NO;
    }
}
static unsigned DYYYPPSubtreeSnapshots(UIView *root, NSString *op, NSString *stage, uint64_t ticket,
                                       BOOL *complete) {
    if (!root) return 0;
    UIView *q[512] = {root}; unsigned n = 1, found = 0; BOOL ok = YES;
    NSMutableSet<NSNumber *> *seen = [NSMutableSet set];
    for (unsigned i = 0; i < n; i++) {
        UIView *v = q[i];
        UIView *page = DYYYPPPPage(v);
        if (page && ![seen containsObject:@(DYYYPPID(page))]) {
            [seen addObject:@(DYYYPPID(page))]; found++;
            DYYYPPTakeSnapshot(page, op, stage, ticket);
        }
        for (UIView *child in v.subviews) {
            if (n == 512 || child.superview != v) { ok = NO; break; }
            q[n++] = child;
        }
    }
    if (complete) *complete = ok;
    return found;
}
static void DYYYPPHeartbeatTick(NSTimer *timer) {
    if (!DYYYPPOn() || CACurrentMediaTime() - gDYYYPPHeartbeatStart > 30.0 ||
        gDYYYPPCount[0] >= 300) {
        [timer invalidate]; gDYYYPPHeartbeat = nil; return;
    }
    for (UIView *page in gDYYYPPPpages.allObjects) if (DYYYPPPPage(page)) DYYYPPTakeSnapshot(page, @"heartbeat", @"periodic", 0);
}
static void DYYYPPBeginHeartbeat(UIView *page) {
    if (![NSThread isMainThread]) return;
    if (!gDYYYPPPpages) gDYYYPPPpages = [NSHashTable weakObjectsHashTable];
    [gDYYYPPPpages addObject:page];
    if (gDYYYPPHeartbeat) return;
    gDYYYPPHeartbeatStart = CACurrentMediaTime();
    __weak NSHashTable *weakPages = gDYYYPPPpages;
    gDYYYPPHeartbeat = [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *t) {
        (void)weakPages;
        DYYYPPHeartbeatTick(t);
    }];
}
static void DYYYPPRecordTable(UIView *table, NSString *op, NSString *stage, uint64_t ticket) {
    if (!table || !NSThread.isMainThread) return;
    /* One bounded discovery at first table observation catches pages existing before the first stack callback. */
    if (!objc_getAssociatedObject(table, &gDYYYPPFirstTableScanKey)) {
        objc_setAssociatedObject(table, &gDYYYPPFirstTableScanKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        BOOL complete = YES;
        unsigned found = DYYYPPSubtreeSnapshots(table, op, @"first-table-scan", ticket, &complete);
        DYYYPPEmit(@"table-discovery", @{@"table": DYYYPPGeometry(table), @"stage": @"first-table-scan",
            @"preview_count": @(found), @"scan_complete": @(complete), @"unmatched_content_identity": @YES});
    }
    NSMutableArray *active = [NSMutableArray array];
    for (UIView *page in gDYYYPPPpages.allObjects)
        if (page.window && [page isDescendantOfView:table]) [active addObject:page];
    if (!active.count) return;
    BOOL complete = YES;
    for (UIView *page in active) DYYYPPTakeSnapshot(page, op, stage, ticket);
    NSMutableDictionary *d = [@{@"table": DYYYPPGeometry(table), @"ticket": @(ticket), @"operation": op,
        @"stage": stage, @"preview_count": @(active.count), @"scan_complete": @(complete),
        @"content_identity_known": @NO, @"coverage": @"bounded-sampling"} mutableCopy];
    DYYYPPEmit(@"table-stage", d);
}
uint64_t DYYYPPBegin(UIView *view, const char *op) {
    if (!DYYYPPOn() || !view) return 0;
    UIView *page = DYYYPPPPage(view);
    BOOL table = DYYYPPKind(view, @"AWEFeedTableView");
    if (!page && !table) return 0;
    double now = CACurrentMediaTime();
    NSNumber *last = objc_getAssociatedObject(view, &gDYYYPPBeginKey);
    if (last && now - last.doubleValue < (table ? 0.35 : 0.20)) return 0;
    objc_setAssociatedObject(view, &gDYYYPPBeginKey, @(now), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    uint64_t t = ++gDYYYPPTicket;
    if (page) { DYYYPPBeginHeartbeat(page); DYYYPPTakeSnapshot(page, DYYYPPText(op), @"before-native", t); }
    else DYYYPPRecordTable(view, DYYYPPText(op), @"before-native", t);
    return t;
}
void DYYYPPStage(UIView *view, uint64_t t, const char *stage) {
    if (!t) return;
    UIView *page = DYYYPPPPage(view);
    if (page) DYYYPPTakeSnapshot(page, @"layout", DYYYPPText(stage), t);
    else if (DYYYPPKind(view, @"AWEFeedTableView")) DYYYPPRecordTable(view, @"layout", DYYYPPText(stage), t);
}
void DYYYPPEnd(UIView *view, uint64_t t) {
    if (!t) return;
    UIView *page = DYYYPPPPage(view);
    if (page) DYYYPPTakeSnapshot(page, @"layout", @"after-plugin", t);
    else if (DYYYPPKind(view, @"AWEFeedTableView")) DYYYPPRecordTable(view, @"layout", @"after-plugin", t);
}
void DYYYPPBindStage(UIView *cell, id model, BOOL reuse, const char *stage) {
    if (!DYYYPPOn() || !cell) return;
    DYYYPPBinding *b = objc_getAssociatedObject(cell, &gDYYYPPBindingKey);
    if (!b) { b = [DYYYPPBinding new]; objc_setAssociatedObject(cell, &gDYYYPPBindingKey, b, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    if (!strcmp(stage, "before") && !reuse) {
        /* The new model is not committed until after %orig. */
        uint64_t candidate = model ? DYYYPPID(model) : 0;
        UIView *page = DYYYPPPPage(cell), *table = DYYYPPUp(cell, @"AWEFeedTableView");
        if (page && table && gDYYYPPCount[1] < 200) { gDYYYPPCount[1]++; DYYYPPEmit(@"content-binding-proposal", @{@"cell": @(DYYYPPID(cell)), @"candidate_model": @(candidate),
            @"current_model": @(b.model), @"generation": @(b.generation), @"table": @(DYYYPPID(table)), @"page": @(DYYYPPID(page))}); }
        return;
    }
    uint64_t old = b.model, oldGeneration = b.generation, next = reuse ? 0 : (model ? DYYYPPID(model) : 0);
    if (reuse || !b.generation || old != next) b.generation++;
    b.model = next;
    UIView *page = DYYYPPPPage(cell), *table = DYYYPPUp(cell, @"AWEFeedTableView");
    if (page && table && gDYYYPPCount[1] < 200) { gDYYYPPCount[1]++; DYYYPPEmit(@"content-binding", @{@"cell": @(DYYYPPID(cell)), @"old_model": @(old), @"model": @(next),
        @"old_generation": @(oldGeneration), @"generation": @(b.generation), @"reuse": @(reuse),
        @"stage": DYYYPPText(stage), @"page": @(DYYYPPID(page)), @"table": @(DYYYPPID(table)),
        @"content_identity_known": @(b.model != 0 && b.generation != 0)}); }
    if (page) DYYYPPTakeSnapshot(page, @"content-binding", DYYYPPText(stage), 0);
}
void DYYYPPBoundary(UIView *view, const char *stage) {
    if (!DYYYPPOn() || !view) return;
    UIView *page = DYYYPPPPage(view), *table = DYYYPPKind(view, @"AWEFeedTableView") ? view : DYYYPPUp(view, @"AWEFeedTableView");
    if (table) DYYYPPEmit(@"observation-boundary", @{@"view": DYYYPPGeometry(view), @"page": @(DYYYPPID(page)),
        @"table": @(DYYYPPID(table)), @"stage": DYYYPPText(stage), @"wall_time": @([[NSDate date] timeIntervalSince1970]),
        @"meaning": @"observation-window-only-not-business-result"});
}
void DYYYPPStageEvent(const char *event, UIView *view, UIView *other, CGRect rect, double a, double b) {
    if (!DYYYPPOn() || !view) return;
    UIView *page = DYYYPPPPage(view), *table = DYYYPPKind(view, @"AWEFeedTableView") ? view : DYYYPPUp(view, @"AWEFeedTableView");
    if (!page && !table) return;
    NSMutableDictionary *d = [(page ? DYYYPPContext(page) : @{@"table": @(DYYYPPID(table)), @"content_identity_known": @NO}) mutableCopy];
    d[@"code"] = DYYYPPText(event); d[@"view"] = DYYYPPGeometry(view); d[@"other"] = DYYYPPGeometry(other);
    d[@"rect"] = DYYYPPRect(rect); d[@"a"] = @(DYYYPPNumber(a)); d[@"b"] = @(DYYYPPNumber(b));
    DYYYPPEmit(@"layout-event", d);
    if (!strncmp(event, "preview-update", 14) || !strncmp(event, "preview-layout", 14)) {
        UIView *capturePage = DYYYPPPPage(view);
        if (capturePage) DYYYPPBeginHeartbeat(capturePage);
        DYYYPPTakeSnapshot(capturePage, @"preview-phase", DYYYPPText(event), 0);
    }
}
static BOOL DYYYPPWantedMark(const char *event) {
    static const char *const allowed[] = {"layout_entry", "usable_rect", "accepted", "pair_ok", "hold_pair",
        "invalid_ancestor", "ancestor_capacity", "write_intent", "applied", "readback_mismatch", "restore_native",
        "native_relayout", "before_write_changed", "finished", "no_overlap", "no_groups", "measure_rejected",
        "page_gate", "native_yield", "viewport_rejected", "no_roots", "invalid_root", "invalid_center",
        "conversion_failed", "root_limit", "group_limit", "no_foreground", "no_roots",
        "measure_limit", "measure_reject_node", "child_changed", "invalid_offset", "lost_page"};
    for (unsigned i = 0; i < sizeof(allowed) / sizeof(allowed[0]); i++)
        if (!strcmp(event, allowed[i])) return YES;
    return NO;
}
void DYYYPPMark(const char *event, UIView *view, UIView *other, CGRect rect, double a, double b) {
    if (!DYYYPPWantedMark(event) || !DYYYPPOn() || !view) return;
    UIView *page = DYYYPPPPage(view), *table = DYYYPPKind(view, @"AWEFeedTableView") ? view : DYYYPPUp(view, @"AWEFeedTableView");
    if (!page && !table) return;
    NSMutableDictionary *d = [(page ? DYYYPPContext(page) : @{@"table": @(DYYYPPID(table)), @"content_identity_known": @NO}) mutableCopy];
    d[@"code"] = DYYYPPText(event); d[@"view"] = DYYYPPGeometry(view); d[@"other"] = DYYYPPGeometry(other);
    d[@"rect"] = DYYYPPRect(rect); d[@"a"] = @(DYYYPPNumber(a)); d[@"b"] = @(DYYYPPNumber(b));
    DYYYPPEmit(@"plugin-decision", d);
}
static void DYYYPPMaybePage(UIView *v, NSString *stage) {
    if (!DYYYPPKind(v, @"AWELiveAutoEnterStyleAView")) return;
    if (gDYYYPPCount[3] >= 300) return;
    gDYYYPPCount[3]++;
    UIView *page = DYYYPPPPage(v);
    DYYYPPWeakPage *existing = objc_getAssociatedObject(v, &gDYYYPPPageLinkKey);
    if (!page && existing.page && existing.page.window) page = existing.page;
    NSMutableDictionary *d = [@{@"prompt": DYYYPPPromptFields(v, page != nil), @"stage": stage,
        @"reason": @"unknown", @"plugin_hide_setting": @(DYYYGetBool(@"DYYYHideLiveView"))} mutableCopy];
    if (page) {
        NSDictionary *ctx = DYYYPPContext(page);
        d[@"context"] = ctx;
        objc_setAssociatedObject(v, &gDYYYPPContextKey, ctx, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        DYYYPPWeakPage *l = objc_getAssociatedObject(v, &gDYYYPPPageLinkKey);
        if (!l) { l = [DYYYPPWeakPage new]; objc_setAssociatedObject(v, &gDYYYPPPageLinkKey, l, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
        l.page = page;
    }
    DYYYPPEmit(@"prompt-lifecycle", d);
    if (page) DYYYPPTakeSnapshot(page, @"prompt-lifecycle", stage, 0);
}
void DYYYPPLifecycle(UIView *view, const char *stage) { if (DYYYPPOn()) DYYYPPMaybePage(view, DYYYPPText(stage)); }
void DYYYPPAction(UIControl *control, SEL action, id target, const char *stage) {
    if (!DYYYPPOn() || !control) return;
    BOOL before = !strcmp(stage, "before");
    UIView *prompt = DYYYPPUp(control, @"AWELiveAutoEnterStyleAView");
    NSNumber *a = objc_getAssociatedObject(control, &gDYYYPPActionKey);
    NSDictionary *ctx = objc_getAssociatedObject(control, &gDYYYPPContextKey);
    if (before) {
        if (!prompt) return;
        ctx = DYYYPPContext(DYYYPPPPage(prompt));
        a = @(++gDYYYPPActionNumber);
        objc_setAssociatedObject(control, &gDYYYPPActionKey, a, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(control, &gDYYYPPContextKey, ctx, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(control, &gDYYYPPPageLinkKey, @(DYYYPPID(prompt)), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        DYYYPPWeakPage *pageLink = [DYYYPPWeakPage new]; pageLink.page = DYYYPPPPage(prompt);
        objc_setAssociatedObject(control, &gDYYYPPActionPageKey, pageLink, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else if (!ctx && !prompt) return;
    NSNumber *savedPrompt = objc_getAssociatedObject(control, &gDYYYPPPageLinkKey);
    NSMutableDictionary *d = [(ctx ?: @{@"content_identity_known": @NO}) mutableCopy];
    d[@"action_id"] = @(a ? a.unsignedLongLongValue : 0); d[@"stage"] = DYYYPPText(stage); d[@"control"] = @(DYYYPPID(control));
    d[@"prompt"] = @(prompt ? DYYYPPID(prompt) : (savedPrompt ? savedPrompt.unsignedLongLongValue : 0));
    NSString *s = NSStringFromSelector(action) ?: @"none";
    d[@"actual_selector"] = s.length <= 96 ? s : [s substringToIndex:96]; d[@"target_class"] = DYYYPPType(target);
    d[@"semantic"] = @"unknown-no-business-cancel-confirmed";
    DYYYPPEmit(@"prompt-control-action", d);
    if (prompt) DYYYPPTakeSnapshot(DYYYPPPPage(prompt), @"prompt-control-action", DYYYPPText(stage), 0);
    if (!before) {
        objc_setAssociatedObject(control, &gDYYYPPActionKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(control, &gDYYYPPContextKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(control, &gDYYYPPPageLinkKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(control, &gDYYYPPActionPageKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}
static NSNumber *DYYYPPTouchPhaseNumber(UITouchPhase p) { return @(p); }
static NSString *DYYYPPTouchPhaseName(UITouchPhase p) {
    if (p == UITouchPhaseBegan) return @"began"; if (p == UITouchPhaseEnded) return @"ended";
    if (p == UITouchPhaseCancelled) return @"cancelled"; return @"other";
}
void DYYYPPTouch(UIWindow *window, UIEvent *event, const char *stage) {
    if (!DYYYPPOn() || !window || event.type != UIEventTypeTouches) return;
    for (UITouch *u in event.allTouches) {
        if (u.window != window) continue;
        if (u.phase != UITouchPhaseBegan && u.phase != UITouchPhaseEnded && u.phase != UITouchPhaseCancelled) continue;
        UIView *prompt = DYYYPPUp(u.view, @"AWELiveAutoEnterStyleAView");
        NSDictionary *ctx = objc_getAssociatedObject(u, &gDYYYPPTouchKey);
        if (prompt && u.phase == UITouchPhaseBegan) {
            NSMutableDictionary *first = [DYYYPPContext(DYYYPPPPage(prompt)) mutableCopy];
            first[@"prompt_id"] = @(DYYYPPID(prompt));
            ctx = first;
            objc_setAssociatedObject(u, &gDYYYPPTouchKey, ctx, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (!prompt && !ctx) continue;
        NSMutableDictionary *d = [(ctx ?: @{@"content_identity_known": @NO}) mutableCopy];
        d[@"phase"] = DYYYPPTouchPhaseNumber(u.phase); d[@"phase_name"] = DYYYPPTouchPhaseName(u.phase);
        d[@"stage"] = DYYYPPText(stage); d[@"prompt"] = @(prompt ? DYYYPPID(prompt) : (ctx[@"prompt_id"] ? [ctx[@"prompt_id"] unsignedLongLongValue] : 0)); d[@"touch_id"] = @(DYYYPPID(u));
        d[@"semantic"] = @"touch-phase-only-not-business-cancel";
        DYYYPPEmit(@"prompt-touch", d);
        if (prompt && u.phase == UITouchPhaseBegan) {
            DYYYPPWeakPage *l = [DYYYPPWeakPage new]; l.page = DYYYPPPPage(prompt);
            objc_setAssociatedObject(u, &gDYYYPPPageLinkKey, l, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        DYYYPPWeakPage *l = objc_getAssociatedObject(u, &gDYYYPPPageLinkKey);
        if (l.page) DYYYPPTakeSnapshot(l.page, @"prompt-touch", DYYYPPText(stage), 0);
        if (u.phase != UITouchPhaseBegan) {
            objc_setAssociatedObject(u, &gDYYYPPTouchKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(u, &gDYYYPPPageLinkKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
}
#include "DYYYCarrierEvidenceRecorder.inc"

#else
void DYYYPPBindStage(UIView *c, id m, BOOL r, const char *s) { (void)c; (void)m; (void)r; (void)s; }
void DYYYPPBoundary(UIView *v, const char *s) { (void)v; (void)s; }
void DYYYPPStageEvent(const char *e, UIView *v, UIView *o, CGRect r, double a, double b) { (void)e; (void)v; (void)o; (void)r; (void)a; (void)b; }
void DYYYPPMark(const char *e, UIView *v, UIView *o, CGRect r, double a, double b) { (void)e; (void)v; (void)o; (void)r; (void)a; (void)b; }
#endif
