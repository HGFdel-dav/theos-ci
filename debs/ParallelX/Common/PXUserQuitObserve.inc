// Exact native source->delegate call chain and object actions:
// research/exact-object-close/RESULT.md. No PID/reason/card deletion grants closure.
@interface PXCloneQuitInventory : NSObject
+ (BOOL)dockOwns:(id)panel bundle:(NSString *)bundle window:(id)w card:(id)card canvas:(id)canvas bridge:(id)bridge;
@end
typedef void (*PXUQSourceIMP)(id, SEL, id);
typedef void (*PXUQConfirmIMP)(id, SEL, id, id);
static IMP PXUQSourceOriginal, PXUQConfirmOriginal;
static uint64_t PXUQSequence;
static unsigned PXUQHookStatus[2];
// Immutable pre-call window snapshots, retained only for this native invocation.
enum { UQContext, UQBridge, UQScene, UQCanvas, UQCard, UQWindow, UQGeneration, UQSerial, UQRoot };
typedef struct {
    __unsafe_unretained id source;
    __strong NSArray<NSArray *> *windows;
    __strong NSString *bundle;
    uint64_t call, opening;
    BOOL conflict;
} PXUQScope;
static PXUQScope *PXUQCurrent; // Main-thread stack, never queued.
static void PXUQLog(PXWMContext *c, NSString *event, NSDictionary *details) {
    @try { PXWMLog(c,event,details); } @catch (__unused NSException *e) {}
}
static void PXUQSkip(PXWMContext *c, uint64_t call, unsigned why) {
    @try { PXUQLog(c,@"switcher_close_skipped",@{@"quitCall":@(call),@"cause":@(why)}); }
    @catch (__unused NSException *e) {}
}
static NSString *PXUQBundle(id app) {
    id value = [app isKindOfClass:NSString.class] ? app : PXWMObject(app,@"bundleIdentifier");
    if (![value isKindOfClass:NSString.class]) value=PXWMObject(app,@"displayIdentifier");
    return [value isKindOfClass:NSString.class] && [value length] && [value length]<=255 ? [value copy] : nil;
}
static Class PXUQClass(NSString *name) {
    return NSClassFromString(name) ?: NSClassFromString([@"ParallelX." stringByAppendingString:name]);
}
// Native panel targets for the engine's own dock buttons. Read only public
// UIControl target/action data; do not inspect the hosted app's remote content.
static __weak id PXUQPanelOwner;
static id PXUQOwner(NSArray *row) {
    id cached=PXUQPanelOwner;
    if (cached) return cached;
    Class cls=PXUQClass(@"PXPanelEntry"); UIWindow *w=row[UQWindow];
    NSMutableArray *todo=[NSMutableArray arrayWithObject:w];
    for (NSUInteger n=0;todo.count && n<192;n++) {
        UIView *v=todo.lastObject; [todo removeLastObject];
        if (v!=w && v.window!=w) continue;
        if ([v isKindOfClass:UIControl.class]) {
            UIControl *control=(UIControl *)v;
            for (id t in control.allTargets) if ([t isKindOfClass:cls] &&
                [[control actionsForTarget:t forControlEvent:UIControlEventTouchUpInside] containsObject:@"dockTapped:"]) {
                    PXUQPanelOwner=t; return t;
                }
        }
        if (v!=row[UQCanvas]) {
            NSArray *children=v.subviews; if (children.count+todo.count+n>192) return nil;
            [todo addObjectsFromArray:children];
        }
    }
    return nil;
}
static NSArray *PXUQCapture(void) {
    NSArray *contexts=PXWMContexts.allObjects;
    if (contexts.count>32) return nil;
    NSMutableArray *result=[NSMutableArray array];
    for (PXWMContext *c in contexts) {
        if (!PXWMExitBindingMatches(c)) continue;
        id bridge=c.bridge; UIView *canvas=c.canvas, *card=c.card ?: PXWMFindCard(canvas);
        UIWindow *window=card.window; id root=window.rootViewController;
        if (!bridge || !canvas || !card || !window || canvas.window!=window || !root) continue;
        [result addObject:@[c,bridge,PXWMObject(bridge,@"scene") ?: NSNull.null,canvas,card,window,
                            @(c.generation),@(c->native.serial),root]];
    }
    return result;
}
// Exact pure guard below is compiled and exercised by the host rejection tests.
static unsigned PXUQDecision(BOOL confirmed, BOOL consumed, BOOL sameOpening, BOOL noPending,
                             BOOL sameBinding, BOOL sameScene, BOOL sameWindow) {
    if (!confirmed) return 1;
    if (consumed) return 12;
    if (!sameOpening || !noPending) return 7;
    if (!sameBinding || !sameScene) return 8;
    if (!sameWindow) return 9;
    return 0;
}
static unsigned PXUQValidate(NSArray *row, PXUQScope *scope) {
    PXWMContext *c=row[UQContext]; id bridge=row[UQBridge];
    id live=objc_getAssociatedObject(bridge,PXWMContextKey), scene=PXWMObject(bridge,@"scene");
    id canvas=PXWMObject(bridge,@"canvas"); UIView *card=row[UQCard]; UIWindow *window=row[UQWindow];
    BOOL detached=live==nil && scene==nil && canvas==nil;
    BOOL bound=live==c && c.generation==[row[UQGeneration] unsignedIntegerValue] && canvas==row[UQCanvas] &&
        [PXWMObject(bridge,@"bundleID") isEqual:scope->bundle];
    return PXUQDecision(scope->bundle && !scope->conflict && [c.bundle isEqual:scope->bundle],c->userQuitConsumed,
        PXWMNextSerial==scope->opening && c->native.serial==[row[UQSerial] unsignedLongLongValue],
        objc_getAssociatedObject(bridge,PXWMOpenTicketKey)==nil,bound || detached,
        scene==nil || scene==row[UQScene],card.window==window && window.rootViewController==row[UQRoot]);
}
static void PXUQNote(PXWMContext *c, NSString *event, uint64_t call, unsigned cause, unsigned mode) {
    @try { PXUQLog(c,event,@{@"quitCall":@(call),@"cause":@(cause),@"mode":@(mode)}); }
    @catch (__unused NSException *e) {}
}
// The guarded URL-return implementation checks BOTH source bundle and the exact
// old UIWindow before closing. The dock-removal implementation has a synchronous
// (non-animated) branch. Only use it if the engine's complete matching inventory
// contains exactly our captured dock, and no expanded host matches that bundle.
static void PXUQClose(NSArray *row, PXUQScope *scope, unsigned mode) {
    PXWMContext *c=row[UQContext]; unsigned why=PXUQValidate(row,scope);
    if (why) { if (mode==1 || why!=12) PXUQSkip(c,scope->call,why); return; }
    NSString *bundle=scope->bundle; UIWindow *w=row[UQWindow]; UIView *card=row[UQCard];
    Class panel=PXUQClass(@"PXPanelEntry"); SEL close=NULL;
    if (mode==1) {
        close=NSSelectorFromString(@"completeURLReturnFromSource:window:");
        if (!PXCloneClassMethodMatches(panel,close,@encode(void),@[@"@",@"@"],NULL)) { PXUQSkip(c,scope->call,10); return; }
    } else {
        id owner=PXUQOwner(row);
        if (!owner || object_getClass(owner)!=panel) { PXUQSkip(c,scope->call,10); return; }
        close=NSSelectorFromString(@"switcherRemovedApplication:");
        if (!PXCloneClassMethodMatches(panel,close,@encode(void),@[@"@"],NULL)) { PXUQSkip(c,scope->call,10); return; }
        if (![PXCloneQuitInventory dockOwns:owner bundle:bundle window:w card:card canvas:row[UQCanvas] bridge:row[UQBridge]]) {
            PXUQSkip(c,scope->call,11); return;
        }
    }
    why=PXUQValidate(row,scope); if (why) { PXUQSkip(c,scope->call,why); return; }
    BOOL hidden=w.hidden, input=w.userInteractionEnabled; id root=w.rootViewController;
    c->userQuitConsumed=YES; // lock before native reentry; never retry on an exception
    @try {
        if (mode==1) ((void (*)(id,SEL,id,id))objc_msgSend)((id)panel,close,bundle,w);
        else ((void (*)(id,SEL,id))objc_msgSend)((id)panel,close,bundle);
    } @catch (__unused NSException *e) { PXUQNote(c,@"switcher_close_exception",scope->call,13,mode); return; }
    BOOL started=(!hidden && w.hidden) || (input && !w.userInteractionEnabled) ||
        w.rootViewController!=root || card.window!=w;
    if (!started) {
        c->userQuitConsumed=NO;
        PXUQNote(c,@"switcher_close_native_declined",scope->call,15,mode); return;
    }
    PXUQNote(c,@"switcher_close_started",scope->call,0,mode);
    if (![PXWindowMemoryStore.shared.snapshot[@"diagnostics"] boolValue]) return;
    uint64_t call=scope->call, opening=scope->opening;
    __weak UIWindow *oldWindow=w; __weak UIView *oldCard=card;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(), ^{
        @try {
            UIWindow *w=oldWindow; UIView *v=oldCard;
            BOOL shellGone=!w || (w.hidden && w.rootViewController==nil);
            PXUQLog(c,@"switcher_close_readback",@{@"quitCall":@(call),@"mode":@(mode),
                @"hostShellGone":@(shellGone),@"oldCardAttached":@(v.window!=nil),
                @"oldWindowInputEnabled":@(w && !w.hidden && w.userInteractionEnabled),
                @"bindingPresent":@(PXWMBindingIsActive(c)),@"superseded":@(PXWMNextSerial!=opening),
                @"effectVerified":@NO}); // Host state only, not a remote input acknowledgement.
        } @catch (__unused NSException *e) { PXUQSkip(c,call,13); }
    }); // One readback of OLD objects. No close, hide, or reschedule here.
}
static void PXUQConfirm(id self, SEL cmd, id source, id application) {
    PXUQScope *scope=NSThread.isMainThread ? PXUQCurrent : NULL;
    NSString *bundle=nil;
    @try { if (scope && source==scope->source) bundle=PXUQBundle(application); }
    @catch (__unused NSException *e) {}
    ((PXUQConfirmIMP)PXUQConfirmOriginal)(self,cmd,source,application);
    // Original exceptions propagate. A reentrant source must restore this exact scope.
    if (!scope || PXUQCurrent!=scope || source!=scope->source) { PXUQSkip(nil,0,3); return; }
    if (!bundle) { scope->conflict=YES; PXUQSkip(nil,scope->call,2); return; }
    if (scope->bundle && ![scope->bundle isEqual:bundle]) scope->conflict=YES;
    else scope->bundle=bundle;
    PXUQNote(nil,@"switcher_user_quit_confirmed",scope->call,scope->conflict ? 2 : 0,0);
}
static void PXUQSource(id self, SEL cmd, id notification) {
    if (!NSThread.isMainThread) {
        ((PXUQSourceIMP)PXUQSourceOriginal)(self,cmd,notification);
        PXUQSkip(nil,0,4); return;
    }
    PXUQScope scope={self,nil,nil,++PXUQSequence,PXWMNextSerial,NO};
    @try {
        // A retained/replayed native notification must keep its ORIGINAL open epoch.
        // A replay after a reopen never adopts the replacement's window snapshot.
        static char firstOpeningKey;
        if ([notification isKindOfClass:NSNotification.class]) {
            NSNumber *first=objc_getAssociatedObject(notification,&firstOpeningKey);
            if (!first) objc_setAssociatedObject(notification,&firstOpeningKey,@(scope.opening),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (!first || first.unsignedLongLongValue==scope.opening) scope.windows=PXUQCapture();
            else PXUQSkip(nil,scope.call,7);
        }
    } @catch (__unused NSException *e) { PXUQSkip(nil,scope.call,5); }
    PXUQScope *previous=PXUQCurrent;
    @try {
        PXUQCurrent=&scope;
        ((PXUQSourceIMP)PXUQSourceOriginal)(self,cmd,notification);
    } @finally { PXUQCurrent=previous; }
    // The saved 15.5 function directly invokes its delegates before returning.
    // Missing confirmation, original exception, cancellation or a foreign source
    // cannot leave a ticket to be consumed by a later notification.
    if (!scope.windows || !scope.bundle || scope.conflict) { PXUQSkip(nil,scope.call,1); return; }
    BOOL matched=NO;
    for (unsigned mode=1;mode<=2;mode++) for (NSArray *row in scope.windows) {
        @try {
            PXWMContext *c=row[UQContext];
            if ([c.bundle isEqual:scope.bundle]) { matched=YES; PXUQClose(row,&scope,mode); }
        } @catch (__unused NSException *e) { PXUQSkip(nil,scope.call,13); }
    }
    if (!matched) PXUQSkip(nil,scope.call,6);
}
// 1 class absent, 2 method absent, 3 ABI mismatch, 4 install failed, 5 ready.
static BOOL PXUQInstallOne(NSString *name, NSString *method, IMP replacement, IMP *slot, unsigned hookID) {
    Class cls=NSClassFromString(name); SEL sel=NSSelectorFromString(method); unsigned status=5;
    if (!*slot) {
        if (!cls) status=1;
        else if (!class_getInstanceMethod(cls,sel)) status=2;
        else if (!PXCloneClassInstanceMethodMatches(cls,sel,@encode(void),hookID==1 ? @[@"@"] : @[@"@",@"@"])) status=3;
        else if (!PXCloneHookMessage(cls,sel,replacement,slot) || !*slot) status=4;
    }
    @try {
        if (PXUQHookStatus[hookID-1]!=status && [PXWindowMemoryStore.shared.snapshot[@"diagnostics"] boolValue]) {
            PXUQLog(nil,@"switcher_hook_status",@{@"hookID":@(hookID),@"status":@(status)});
            PXUQHookStatus[hookID-1]=status;
        }
    } @catch (__unused NSException *e) {}
    return status==5;
}
static BOOL PXUQInstall(void) {
    if (![PXWindowMemoryStore.shared.snapshot[@"diagnostics"] boolValue]) PXUQHookStatus[0]=PXUQHookStatus[1]=0;
    BOOL source=PXUQInstallOne(@"SBMainDisplayWorkspaceAppInteractionEventSource",@"_userQuitApplication:",
                              (IMP)PXUQSource,&PXUQSourceOriginal,1);
    BOOL confirmed=PXUQInstallOne(@"SBRecentDisplayItemsController",@"eventSource:userQuitApplicationInSwitcher:",
                                 (IMP)PXUQConfirm,&PXUQConfirmOriginal,2);
    return source && confirmed;
}
