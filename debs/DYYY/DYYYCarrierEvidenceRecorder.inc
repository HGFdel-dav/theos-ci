/* Carrier helpers: main-thread capture only, one bounded serial utility writer. */
static void DYYYCEStatus(NSString *phase, NSString *result, uint64_t record, NSDictionary *extra) {
    if (!NSThread.isMainThread || gDYYYCEStatusCount >= 128) return;
    BOOL terminalOrQueued = [result isEqualToString:@"queued-not-written"] || [result isEqualToString:@"written"] || [result isEqualToString:@"write-failed"];
    if (!terminalOrQueued && gDYYYCEStatusInfoCount >= 32) return;
    if (!DYYYGetBool(@"DYYYUserAgreementAccepted") || !DYYYGetBool(@"DYYYEnableFullScreen")) return;
    id opt = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYPreviewPathDiagnosticsEnabled"];
    if (opt && ![opt boolValue]) return;
    ++gDYYYCEStatusCount;
    if (!terminalOrQueued) ++gDYYYCEStatusInfoCount;
    if (!DYYYPPStartStore()) return;
    NSMutableDictionary *d = [@{@"schema": @"preview-path-1", @"version": DYYY_VERSION,
        @"pid": @(getpid()), @"seq": @(++gDYYYPPSequence), @"mono": @(CACurrentMediaTime()),
        @"wall_time": @([[NSDate date] timeIntervalSince1970]), @"event": @"carrier-status",
        @"phase": phase ?: @"unknown", @"result": result ?: @"unknown", @"record": @(record),
        @"accepted_records": @(gDYYYCEBudget.total), @"pending": @(gDYYYCEBudget.pending),
        @"status_queue_rejects": @(gDYYYCEStatusDrops), @"ordinary_budget_rejects": @(gDYYYPPBudgetDrops),
        @"reserved_files": @(gDYYYCEBudget.files)} mutableCopy];
    if (extra) [d addEntriesFromDictionary:extra];
    NSData *b = [NSJSONSerialization dataWithJSONObject:d options:0 error:NULL];
    if (!DYYYPPBoundedEnqueue(b,YES)) ++gDYYYCEStatusDrops;
}
static BOOL DYYYCEEnabled(NSString *phase) {
    if (!NSThread.isMainThread) return NO;
    BOOL consent = DYYYGetBool(@"DYYYUserAgreementAccepted"), full = DYYYGetBool(@"DYYYEnableFullScreen");
    id opt = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYPreviewPathDiagnosticsEnabled"];
    if (!consent || !full || (opt && ![opt boolValue])) return NO;
    double elapsed = gDYYYCEStart ? CACurrentMediaTime() - gDYYYCEStart : 0;
    const char *reason = DYYYCEGateReason(YES, gDYYYPPReading, gDYYYCEInHit,
                                        consent, full, YES, elapsed);
    if (reason) {
        NSString *key = [NSString stringWithFormat:@"%@-%s", phase, reason];
        if (!gDYYYCEReported) gDYYYCEReported = [NSMutableSet set];
        if (![gDYYYCEReported containsObject:key]) {
            [gDYYYCEReported addObject:key]; DYYYCEStatus(phase, DYYYPPText(reason), 0, nil);
        }
        return NO;
    }
    return YES;
}
static NSString *DYYYCESession(void) {
    if (!gDYYYCESession) gDYYYCESession = [NSString stringWithFormat:@"p%d-%.0f", getpid(), gDYYYCEStart * 1000000.0];
    return gDYYYCESession;
}
static BOOL DYYYCESaveRecord(DYYYCEKind type, NSString *kind, NSDictionary *payload) {
    if (!NSThread.isMainThread || !gDYYYCEStart || !payload.count) return NO;
    if (!DYYYGetBool(@"DYYYUserAgreementAccepted") || !DYYYGetBool(@"DYYYEnableFullScreen")) return NO;
    id diagnosticOption = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYPreviewPathDiagnosticsEnabled"];
    if (diagnosticOption && ![diagnosticOption boolValue]) return NO;
    if (DYYYCEGateReason(YES,NO,NO,YES,YES,YES,CACurrentMediaTime()-gDYYYCEStart)) return NO;
    const char *limit = DYYYCEBudgetReason(&gDYYYCEBudget, type);
    if (limit) {
        NSString *key = [NSString stringWithFormat:@"%@-%s",kind,limit];
        if (!gDYYYCEReported) gDYYYCEReported = [NSMutableSet set];
        if (![gDYYYCEReported containsObject:key]) {
            [gDYYYCEReported addObject:key]; DYYYCEStatus(kind,DYYYPPText(limit),0,nil);
        }
        return NO;
    }
    ++gDYYYCEBudget.attempts;
    uint64_t record = ++gDYYYCESequence;
    NSMutableArray<NSData *> *chunks = [NSMutableArray array];
    double captured = [[NSDate date] timeIntervalSince1970], mono = CACurrentMediaTime();
    NSArray *nodes = type == DYYYCEKindTree ? payload[@"nodes"] : nil;
    NSUInteger total = nodes ? MAX((nodes.count + 63) / 64, (NSUInteger)1) : 1;
    const char *batchLimit = DYYYCEBatchReason(&gDYYYCEBudget,type,(unsigned)total);
    if (batchLimit) { DYYYCEStatus(kind,DYYYPPText(batchLimit),record,nil); return NO; }
    @try {
        for (NSUInteger part = 0; part < total; ++part) {
            NSMutableDictionary *d = [payload mutableCopy];
            if (nodes) {
                NSUInteger first = part * 64, n = MIN((NSUInteger)64, nodes.count - first);
                d[@"nodes"] = [nodes subarrayWithRange:NSMakeRange(first,n)];
                d[@"node_offset"] = @(first);
            }
            d[@"schema"] = @"live-preview-carrier-evidence-2"; d[@"version"] = DYYY_VERSION;
            d[@"pid"] = @(getpid()); d[@"session"] = DYYYCESession(); d[@"record"] = @(record);
            d[@"kind"] = kind; d[@"part"] = @(part); d[@"parts"] = @(total);
            d[@"content_identity_known"] = @NO;
            d[@"captured"] = @(captured); d[@"mono"] = @(mono);
            NSError *error = nil;
            NSData *data = [NSJSONSerialization dataWithJSONObject:d options:0 error:&error];
            if (!DYYYCEPartSizeAllowed(data.length)) {
                DYYYCEStatus(kind,error ? @"serialize-error" : @"part-size",record,@{@"part": @(part), @"bytes": @(data.length)});
                return NO;
            }
            [chunks addObject:data];
        }
    } @catch (__unused NSException *e) { DYYYCEStatus(kind,@"serialize-exception",record,nil); return NO; }
    NSString *home = [NSHomeDirectory() copy], *session = DYYYCESession();
    if (!home.length) { DYYYCEStatus(kind,@"home-missing",record,nil); return NO; }
    if (!gDYYYCEWriter) {
        dispatch_queue_attr_t attr = dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,QOS_CLASS_UTILITY,0);
        gDYYYCEWriter = dispatch_queue_create("com.dyyy.carrier-evidence",attr);
    }
    DYYYCEBudgetAdmit(&gDYYYCEBudget,type,(unsigned)total);
    DYYYCEStatus(kind,@"queued-not-written",record,@{@"parts": @(total), @"session": session});
    NSArray *immutableChunks = [chunks copy];
    dispatch_async(gDYYYCEWriter, ^{
        @autoreleasepool {
            NSUInteger saved = 0; int lastError = 0; const char *stage = "exception";
            @try {
                for (NSUInteger i=0;i<immutableChunks.count;i++) {
                    NSString *name = [NSString stringWithFormat:@"carrier-evidence-%@-r%llu-p%lu.json",session,
                        (unsigned long long)record,(unsigned long)i];
                    NSData *b = immutableChunks[i];
                    if (!DYYYCarrierEvidenceStoreSave(home.fileSystemRepresentation,name.UTF8String,b.bytes,b.length,&stage,&lastError)) break;
                    saved++;
                }
            } @catch (__unused NSException *e) { stage="worker-exception"; lastError=EIO; }
            NSString *fixedStage = DYYYPPText(stage);
            dispatch_async(dispatch_get_main_queue(), ^{
                DYYYCEBudgetComplete(&gDYYYCEBudget);
                DYYYCEStatus(kind,saved == total ? @"written" : @"write-failed",record,
                    @{@"parts": @(total), @"saved_parts": @(saved), @"errno": @(lastError),
                      @"stage": fixedStage, @"session": session});
            });
        }
    });
    return YES;
}
static BOOL DYYYCEViewInActivePage(UIView *v, UIView *page) {
    if (!v || !page || !page.window || v.window != page.window) return NO;
    if (!DYYYPPCandidateVisible(page,nil) || !CGRectIntersectsRect([page convertRect:page.bounds toView:page.window],page.window.bounds)) return NO;
    return v == page || [v isDescendantOfView:page];
}
static NSString *DYYYCEGestureState(UIView *v) { return [NSString stringWithFormat:@"g=%lu", (unsigned long)v.gestureRecognizers.count]; }
static void DYYYCEFlushHits(NSString *reason) {
    if (!gDYYYCEGestureHits.count) return;
    NSArray *hits = [gDYYYCEGestureHits copy];
    [gDYYYCEGestureHits removeAllObjects]; ++gDYYYCEHitEpoch;
    (void)DYYYCESaveRecord(DYYYCEKindHits,@"hits",@{@"flush": reason,@"event_id": @(gDYYYCEHitEventID),
        @"event_timestamp": @(gDYYYCEHitStamp),@"page_id": @(gDYYYCEHitPageID),@"count": @(hits.count),@"entries": hits});
}
void DYYYCarrierEvidenceSetPage(UIView *page) {
    if (!DYYYCEEnabled(@"page") || !DYYYCEViewInActivePage(page,page)) return;
    if (!gDYYYCEStart) gDYYYCEStart = CACurrentMediaTime();
    if (gDYYYCEPage != page) {
        DYYYCEFlushHits(@"page-change"); gDYYYCEPage = page;
        DYYYCEStatus(@"page",@"observed-not-content-bound",0,@{@"page_id": @(DYYYPPID(page))});
    }
}

void DYYYCarrierEvidenceTree(UIView *root, UIView *page, const char *reason) {
    if (!DYYYCEEnabled(@"tree")) return;
    if (!root || !page || !DYYYCEViewInActivePage(root,page)) {
        DYYYCEStatus(@"tree",@"root-outside-visible-page",0,nil); return;
    }
    if (!gDYYYCEStart) gDYYYCEStart = CACurrentMediaTime();
    const char *limit = DYYYCEBudgetReason(&gDYYYCEBudget,DYYYCEKindTree);
    if (limit) { DYYYCEStatus(@"tree",DYYYPPText(limit),0,nil); return; }
    uint64_t rootID = DYYYPPID(root);
    if (!gDYYYCETreeRoots) gDYYYCETreeRoots = [NSMutableSet set];
    if ([gDYYYCETreeRoots containsObject:@(rootID)]) return;
    gDYYYCEPage = page;
    UIView *queue[256];
    unsigned depth[256];
    unsigned head = 0, tail = 0;
    queue[tail] = root; depth[tail] = 0; tail++;
    NSMutableArray *nodes = [NSMutableArray arrayWithCapacity:128];
    BOOL truncated = NO;
    unsigned visibleCount = 0, hiddenCount = 0, zeroAreaCount = 0, scrollCount = 0, playerLikeCount = 0, controlCount = 0;
    DYYYCEStatus(@"tree",@"trigger",0,@{@"root_id": @(rootID), @"page_id": @(DYYYPPID(page)), @"reason": DYYYPPText(reason)});
    gDYYYPPReading = YES;
    @try {
        while (head < tail) {
            UIView *v = queue[head];
            unsigned d = depth[head];
            head++;
            CGRect w = v.window ? [v convertRect:v.bounds toView:v.window] : CGRectNull;
            BOOL vis = DYYYPPCandidateVisible(v, page);
            BOOL zeroArea = !isfinite(w.size.width) || !isfinite(w.size.height) || w.size.width <= 0.5 || w.size.height <= 0.5;
            if (vis) visibleCount++; else hiddenCount++;
            if (zeroArea) zeroAreaCount++;
            if ([v isKindOfClass:UIScrollView.class]) scrollCount++;
            if ([v isKindOfClass:UIControl.class]) controlCount++;
            NSString *clsName = DYYYPPType(v);
            if ([clsName containsString:@"Player"] || [clsName containsString:@"Video"] || [clsName containsString:@"Media"] || [clsName containsString:@"Render"])
                playerLikeCount++;
            [nodes addObject:@{
                @"id": @(DYYYPPID(v)), @"parent": @(DYYYPPID(v.superview)), @"depth": @(d),
                @"type": clsName, @"frame": DYYYPPRect(v.frame), @"bounds": DYYYPPRect(v.bounds),
                @"wrect": DYYYPPRect(w), @"vis": @(vis), @"hidden": @(v.hidden),
                @"alpha": @(DYYYPPNumber(v.alpha)), @"clip": @(v.clipsToBounds),
                @"input": @(v.userInteractionEnabled), @"sub": @(v.subviews.count),
                @"gest": DYYYCEGestureState(v)
            }];
            if (d >= 18) { truncated = YES; continue; }
            for (UIView *sub in v.subviews) {
                if (tail >= 256) { truncated = YES; break; }
                queue[tail] = sub; depth[tail] = d + 1; tail++;
            }
        }
        NSMutableArray *ancestors = [NSMutableArray arrayWithCapacity:12];
        for (UIView *a = root.superview; a && ancestors.count < 12; a = a.superview) {
            CGRect aw = a.window ? [a convertRect:a.bounds toView:a.window] : CGRectNull;
            [ancestors addObject:@{
                @"id": @(DYYYPPID(a)), @"parent": @(DYYYPPID(a.superview)), @"type": DYYYPPType(a),
                @"bounds": DYYYPPRect(a.bounds), @"wrect": DYYYPPRect(aw),
                @"clip": @(a.clipsToBounds), @"input": @(a.userInteractionEnabled),
                @"sub": @(a.subviews.count), @"gest": DYYYCEGestureState(a)
            }];
            if (a == page) break;
        }
        BOOL ancestorsComplete = ancestors.count && [ancestors.lastObject[@"id"] unsignedLongLongValue] == DYYYPPID(page);
        BOOL queued = DYYYCESaveRecord(DYYYCEKindTree,@"tree", @{
            @"reason": DYYYPPText(reason), @"page_id": @(DYYYPPID(page)), @"root_id": @(rootID),
            @"root_type": DYYYPPType(root), @"node_count": @(nodes.count), @"limit": @256,
            @"truncated": @(truncated), @"ancestors_complete": @(ancestorsComplete), @"visible_count": @(visibleCount), @"hidden_count": @(hiddenCount),
            @"zero_area_count": @(zeroAreaCount), @"scroll_count": @(scrollCount),
            @"player_like_count": @(playerLikeCount), @"control_count": @(controlCount),
            @"ancestors": ancestors, @"nodes": nodes
        });
        if (queued) [gDYYYCETreeRoots addObject:@(rootID)];
    } @catch (__unused NSException *e) {
        DYYYCEStatus(@"tree",@"capture-exception",0,nil);
    } @finally { gDYYYPPReading = NO; }
}

static void DYYYCETouchRecord(UIView *page, UITouch *touch, UIWindow *window, NSString *stage) {
    UIView *view = touch.view;
    if (!view || !DYYYCEViewInActivePage(view,page)) {
        DYYYCEStatus(@"touch",view ? @"touch-outside-page" : @"view-not-yet-available",0,
                     @{@"stage": stage,@"event_id": @(gDYYYCEGestureEventID)});
        return;
    }
    CGPoint point = [touch locationInView:window];
    NSMutableArray *chain = [NSMutableArray arrayWithCapacity:16];
    gDYYYPPReading = YES;
    @try {
        for (UIView *v=view;v && chain.count<16;v=v.superview) {
            CGRect w = v.window ? [v convertRect:v.bounds toView:v.window] : CGRectNull;
            [chain addObject:@{@"id": @(DYYYPPID(v)),@"parent": @(DYYYPPID(v.superview)),@"type": DYYYPPType(v),
                @"wrect": DYYYPPRect(w),@"clip": @(v.clipsToBounds),@"input": @(v.userInteractionEnabled),
                @"inside_wrect": @(CGRectContainsPoint(w,point)),@"gest": DYYYCEGestureState(v)}];
            if (v==page) break;
        }
        BOOL queued = DYYYCESaveRecord(DYYYCEKindTouch,@"touch",@{@"gesture_id": @(gDYYYCEGestureID),
            @"event_id": @(gDYYYCEGestureEventID),@"event_timestamp": @(gDYYYCEGestureStamp),@"touch_id": @(DYYYPPID(touch)),@"stage": stage,
            @"page_id": @(DYYYPPID(page)),@"point_window": @[@(DYYYPPNumber(point.x)),@(DYYYPPNumber(point.y))],
            @"touch_view_id": @(DYYYPPID(view)),@"touch_view_type": DYYYPPType(view),@"chain": chain});
        if (queued) gDYYYCETouchRecorded=YES;
    } @catch (__unused NSException *e) { DYYYCEStatus(@"touch",@"capture-exception",0,nil); }
    @finally { gDYYYPPReading=NO; }
}
void DYYYCarrierEvidenceTouchBegin(UIWindow *window, UIEvent *event) {
    if (!DYYYCEEnabled(@"touch") || !window || event.type!=UIEventTypeTouches) return;
    UIView *page=gDYYYCEPage;
    if (!page || page.window!=window || !DYYYCEViewInActivePage(page,page)) return;
    if (gDYYYCEInTouch && CACurrentMediaTime()-gDYYYCEGestureStart>1.5) {
        DYYYCEFlushHits(@"gesture-timeout");gDYYYCEInTouch=NO;gDYYYCETouch=nil;
    }
    for (UITouch *touch in event.allTouches) {
        if (touch.window!=window || touch.phase!=UITouchPhaseBegan) continue;
        if (gDYYYCEInTouch && gDYYYCETouch==touch) return;
        if (gDYYYCEGestureCount>=16) { DYYYCEStatus(@"touch",@"gesture-limit",0,nil);return; }
        UIView *candidateView=touch.view;
        if (candidateView && !DYYYCEViewInActivePage(candidateView,page)) return;
        uint64_t eid=DYYYPPID(event); double stamp=event.timestamp;
        if (gDYYYCEGestureHits.count && (gDYYYCEHitEventID!=eid || gDYYYCEHitStamp!=stamp)) DYYYCEFlushHits(@"event-change");
        ++gDYYYCEGestureCount;++gDYYYCEGestureID;gDYYYCEInTouch=YES;
        gDYYYCETouch=touch;gDYYYCEGesturePage=page;gDYYYCEGestureEventID=eid;gDYYYCEGestureStamp=stamp;gDYYYCEGestureStart=CACurrentMediaTime();
        gDYYYCETouchRecorded=NO;
        DYYYCETouchRecord(page,touch,window,@"before-dispatch");
        return;
    }
}
void DYYYCarrierEvidenceTouchEnd(UIWindow *window, UIEvent *event) {
    if (!NSThread.isMainThread || !window || event.type!=UIEventTypeTouches) return;
    /* Never discard pre-dispatch hit results; event_id links them even before a
     * gesture can be identified. No synthesized/repeated hitTest calls. */
    DYYYCEFlushHits(@"after-dispatch");
    if (!gDYYYCEInTouch) return;
    UITouch *touch=gDYYYCETouch;
    if (!touch || touch.window!=window) return;
    if (!gDYYYCETouchRecorded && DYYYCEEnabled(@"touch-after"))
        DYYYCETouchRecord(gDYYYCEGesturePage,touch,window,@"after-dispatch");
    if (touch.phase==UITouchPhaseEnded || touch.phase==UITouchPhaseCancelled ||
        CACurrentMediaTime()-gDYYYCEGestureStart>1.5) {
        DYYYCEStatus(@"touch",touch.phase==UITouchPhaseCancelled ? @"cancelled-not-business-cancel" : @"ended-or-timeout",0,
                     @{@"gesture_id": @(gDYYYCEGestureID),@"event_id": @(gDYYYCEGestureEventID)});
        gDYYYCEInTouch=NO;gDYYYCETouch=nil;
    }
}
void DYYYCarrierEvidenceHitTest(UIView *view, CGPoint point, UIEvent *event, UIView *hit) {
    if (!DYYYCEEnabled(@"hit") || !view || (event && event.type!=UIEventTypeTouches)) return;
    UIView *page=gDYYYCEPage;
    if (!DYYYCEViewInActivePage(view,page)) return;
    if (gDYYYCEHitCount>=160) { DYYYCEStatus(@"hit",@"sample-limit",0,nil);return; }
    uint64_t eid=DYYYPPID(event),pid=DYYYPPID(page); double stamp=event ? event.timestamp : 0;
    if (gDYYYCEGestureHits.count && (gDYYYCEHitEventID!=eid || gDYYYCEHitPageID!=pid || gDYYYCEHitStamp!=stamp)) DYYYCEFlushHits(@"event-change");
    if (gDYYYCEHitEventID!=eid || gDYYYCEHitPageID!=pid || gDYYYCEHitStamp!=stamp) gDYYYCEHitPerGesture=0;
    gDYYYCEHitEventID=eid;gDYYYCEHitPageID=pid;gDYYYCEHitStamp=stamp;
    if (gDYYYCEHitPerGesture>=24) return;
    gDYYYCEInHit=YES;gDYYYPPReading=YES;
    @try {
        ++gDYYYCEHitCount;++gDYYYCEHitPerGesture;
        CGPoint wp=[view convertPoint:point toView:view.window];
        CGRect vw=[view convertRect:view.bounds toView:view.window];
        CGRect hw=hit.window ? [hit convertRect:hit.bounds toView:hit.window] : CGRectNull;
        BOOL inside=CGRectContainsPoint(view.bounds,point);
        if (!gDYYYCEGestureHits) gDYYYCEGestureHits=[NSMutableArray arrayWithCapacity:24];
        BOOL matched=gDYYYCEInTouch && eid && eid==gDYYYCEGestureEventID && stamp==gDYYYCEGestureStamp;
        [gDYYYCEGestureHits addObject:@{@"event_id": @(eid),@"event_timestamp": @(stamp),@"gesture_id": @(matched ? gDYYYCEGestureID : 0),
            @"in_touch": @(matched),@"view_id": @(DYYYPPID(view)),@"view_type": DYYYPPType(view),
            @"view_parent": @(DYYYPPID(view.superview)),@"view_clip": @(view.clipsToBounds),
            @"view_input": @(view.userInteractionEnabled),@"view_bounds": DYYYPPRect(view.bounds),@"view_wrect": DYYYPPRect(vw),
            @"pt_local": @[@(DYYYPPNumber(point.x)),@(DYYYPPNumber(point.y))],
            @"pt_window": @[@(DYYYPPNumber(wp.x)),@(DYYYPPNumber(wp.y))],@"pt_in_bounds": @(inside),
            @"hit_id": @(DYYYPPID(hit)),@"hit_type": DYYYPPType(hit),@"hit_parent": @(DYYYPPID(hit.superview)),
            @"hit_wrect": DYYYPPRect(hw),@"hit_descendant": @(hit && (hit==view || [hit isDescendantOfView:view])),
            @"hit_outside_bounds": @(hit && !inside)}];
        if (gDYYYCEGestureHits.count==1) {
            uint64_t epoch=++gDYYYCEHitEpoch;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (gDYYYCEHitEpoch==epoch) DYYYCEFlushHits(@"next-main-turn");
            });
        }
    } @catch (__unused NSException *e) { DYYYCEStatus(@"hit",@"capture-exception",0,nil); }
    @finally { gDYYYPPReading=NO;gDYYYCEInHit=NO; }
}
void DYYYCarrierEvidenceAction(UIControl *control, SEL action, id target, const char *stage) {
    if (!DYYYCEEnabled(@"action") || !DYYYCEViewInActivePage(control,gDYYYCEPage)) return;
    gDYYYPPReading=YES;
    @try {
        CGRect w=[control convertRect:control.bounds toView:control.window];
        NSString *selector=NSStringFromSelector(action) ?: @"none";
        (void)DYYYCESaveRecord(DYYYCEKindAction,@"action",@{@"gesture_id": @(gDYYYCEGestureID),
            @"event_id": @(gDYYYCEGestureEventID),@"stage": DYYYPPText(stage),@"page_id": @(DYYYPPID(gDYYYCEPage)),
            @"control_id": @(DYYYPPID(control)),@"control_type": DYYYPPType(control),@"control_wrect": DYYYPPRect(w),
            @"selector": selector.length<=96 ? selector : [selector substringToIndex:96],@"target_type": DYYYPPType(target)});
    } @catch (__unused NSException *e) { DYYYCEStatus(@"action",@"capture-exception",0,nil); }
    @finally { gDYYYPPReading=NO; }
}
