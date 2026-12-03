/* Only called by the serial launch controller after a user's explicit open,
 * with a unique current target and TWO successful empty-process queries.
 * No passive process notification grants this permission. */
static BOOL PXWMOldSplitSame(PXWMContext *c, NSString *bundle, id bridge, id scene,
                            UIView *canvas, UIView *card, UIWindow *w, id root,
                            uint64_t serial, NSUInteger generation, uint64_t opening) {
    return NSThread.isMainThread && PXWMNextSerial == opening && serial &&
        c && c.bridge == bridge && c->native.serial == serial && c.generation == generation &&
        !c.interacting && !c.savePending && PXWMExitBindingMatches(c) &&
        [c.bundle isEqual:bundle] && c.canvas == canvas && c.card == card &&
        PXWMFindCard(canvas) == card && PXWMObject(bridge,@"scene") == scene &&
        canvas.window == w && card.window == w && root && w.rootViewController == root;
}
unsigned PXWindowMemoryCloseOldSplit(NSString *bundle, id bridge, BOOL (^stillRequested)(void),
                                     UIWindow **observedWindow) {
    if (observedWindow) *observedWindow = nil;
    if (!NSThread.isMainThread || ![bundle isKindOfClass:NSString.class] || !bundle.length || !bridge)
        return 0;
    BOOL issued = NO;
    @try {
        PXWMContext *c = objc_getAssociatedObject(bridge,PXWMContextKey);
        if (!c || !PXWMExitBindingMatches(c) || ![c.bundle isEqual:bundle]) return 0;
        id scene = PXWMObject(bridge,@"scene"); UIView *canvas = c.canvas, *card = c.card;
        UIWindow *w = card.window; id root = w.rootViewController;
        if (!scene || !canvas || !card || !w || !root) return 0;
        uint64_t serial = c->native.serial, opening = PXWMNextSerial;
        NSUInteger generation = c.generation;
        Class panel = PXUQClass(@"PXPanelEntry");
        SEL expanded = NSSelectorFromString(@"completeURLReturnFromSource:window:");
        SEL dock = NSSelectorFromString(@"switcherRemovedApplication:");
        if (!PXCloneClassMethodMatches(panel,expanded,@encode(void),@[@"@",@"@"],NULL)) return 0;
        NSArray *row = @[c,bridge,scene,canvas,card,w,@(generation),@(serial),root];
        // For the dock action the original complete inventory must attest ALL
        // matching native objects. The expanded action has its own App+window guard.
        id owner = PXUQOwner(row);
        BOOL exactDock = owner && object_getClass(owner) == panel &&
            PXCloneClassMethodMatches(panel,dock,@encode(void),@[@"@"],NULL) &&
            [PXCloneQuitInventory dockOwns:owner bundle:bundle window:w card:card canvas:canvas bridge:bridge];
        if (!stillRequested || !stillRequested()) return 0;
        if (!PXWMOldSplitSame(c,bundle,bridge,scene,canvas,card,w,root,serial,generation,opening)) return 0;
        if (observedWindow) *observedWindow = w;
        issued = YES;
        if (exactDock) ((void (*)(id,SEL,id))objc_msgSend)((id)panel,dock,bundle);
        else ((void (*)(id,SEL,id,id))objc_msgSend)((id)panel,expanded,bundle,w);
        return exactDock ? 2 : 1;
    } @catch (__unused NSException *e) { return issued ? 3 : 0; }
}
