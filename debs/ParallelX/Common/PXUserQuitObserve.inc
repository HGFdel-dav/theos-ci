// Synchronous diagnostic scope, never an authorization to close a window.
typedef void (*PXUQReasonIMP)(id, SEL, id, NSInteger);
static IMP PXUQKillOriginal, PXUQQuitOriginal;
static id PXUQScopedLayout; // Main thread only, restored even on exceptions.
static uint64_t PXUQSequence;

static void PXUQObserve(id layout, NSInteger reason, BOOL delegate);

static void PXUQKill(id self, SEL cmd, id container, NSInteger reason) {
    if (!NSThread.isMainThread) {
        ((PXUQReasonIMP)PXUQKillOriginal)(self,cmd,container,reason);
        return;
    }
    id previous = PXUQScopedLayout;
    @try {
        PXUQScopedLayout = nil;
        @try { PXUQScopedLayout = PXWMObject(container,@"appLayout"); PXUQObserve(PXUQScopedLayout,reason,YES); }
        @catch (__unused NSException *exception) {}
        ((PXUQReasonIMP)PXUQKillOriginal)(self,cmd,container,reason);
    } @finally { PXUQScopedLayout = previous; }
}

static void PXUQObserve(id layout, NSInteger reason, BOOL delegate) {
    if (![PXWindowMemoryStore.shared.snapshot[@"diagnostics"] boolValue]) return;
    uint64_t call = ++PXUQSequence;
    id items = PXWMObject(layout,@"allItems");
    NSMutableSet *bundles = [NSMutableSet set];
    if ([items isKindOfClass:NSArray.class] || [items isKindOfClass:NSSet.class] ||
        [items isKindOfClass:NSOrderedSet.class]) {
        for (id item in items) {
            NSString *bundle = PXWMObject(item,@"bundleIdentifier") ?: PXWMObject(item,@"displayIdentifier");
            if ([bundle isKindOfClass:NSString.class] && bundle.length) [bundles addObject:bundle];
        }
    }
    NSUInteger matches = 0;
    for (PXWMContext *c in PXWMContexts.allObjects) {
        if (!PXWMBindingIsActive(c) || !c.bundle || ![bundles containsObject:c.bundle]) continue;
        ++matches;
        PXWMLog(c,@"switcher_quit_window_candidate",@{@"quitCall":@(call)});
    }
    PXWMLog(nil,delegate ? @"switcher_kill_delegate_observed" : @"switcher_quit_observed",@{@"quitCall":@(call), @"reason":@(reason),
        @"sameScopedLayout":@(!delegate && layout && layout == PXUQScopedLayout),
        @"appCount":@(bundles.count), @"windowCount":@(matches), @"closeRequested":@NO});
}

static void PXUQQuit(id self, SEL cmd, id layout, NSInteger reason) {
    if (NSThread.isMainThread) {
        @try { PXUQObserve(layout,reason,NO); } @catch (__unused NSException *exception) {}
    }
    ((PXUQReasonIMP)PXUQQuitOriginal)(self,cmd,layout,reason);
}

static void PXUQInstallOne(NSString *name, NSString *method, IMP replacement, IMP *slot) {
    Class cls = NSClassFromString(name);
    SEL sel = NSSelectorFromString(method);
    if (!*slot && PXCloneClassInstanceMethodMatches(cls,sel,@encode(void),
            @[@"@",[NSString stringWithUTF8String:@encode(NSInteger)]]))
        PXCloneHookMessage(cls,sel,replacement,slot);
}
static void PXUQInstall(void) {
    PXUQInstallOne(@"SBMainSwitcherViewController",@"_quitAppsRepresentedByAppLayout:forReason:",
                   (IMP)PXUQQuit,&PXUQQuitOriginal);
    PXUQInstallOne(@"SBFluidSwitcherViewController",@"killContainer:forReason:",
                                        (IMP)PXUQKill,&PXUQKillOriginal);
}
