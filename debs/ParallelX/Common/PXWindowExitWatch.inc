/* Private to PXWindowMemory.m. All calls and dispatch callbacks run on main. */
static pid_t PXWMScenePID(id scene) {
    id process = PXWMObject(scene, @"clientProcess");
    SEL sel = @selector(pid);
    NSInteger value = 0;
    if (PXCloneInstanceMethodMatches(process, sel, @encode(int), @[]))
        value = ((int (*)(id, SEL))objc_msgSend)(process, sel);
    else if (PXCloneInstanceMethodMatches(process, sel, @encode(NSInteger), @[]))
        value = ((NSInteger (*)(id, SEL))objc_msgSend)(process, sel);
    return value > 1 && value <= INT_MAX && value != getpid() ? (pid_t)value : 0;
}

static BOOL PXWMExitBindingMatches(PXWMContext *c) {
    return PXWMBindingIsActive(c) && c.canvas && PXWMObject(c.bridge, @"canvas") == c.canvas &&
        [PXWMObject(c.bridge, @"bundleID") isEqual:c.bundle];
}

static void PXWMArmExit(PXWMContext *c, unsigned attempt) {
    if (!PXWMExitBindingMatches(c) || c.exitSource) return;
    __weak PXWMContext *weak = c;
    id scene = PXWMObject(c.bridge, @"scene");
    pid_t pid = PXWMScenePID(scene);
    if (!pid) {
        if (attempt < 8) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 4),
            dispatch_get_main_queue(), ^{ PXWMArmExit(weak, attempt + 1); });
        else PXWMLog(c, @"exit_watch_pid_unknown", @{});
        return;
    }
    dispatch_source_t source = dispatch_source_create(DISPATCH_SOURCE_TYPE_PROC, (uintptr_t)pid,
        DISPATCH_PROC_EXIT, dispatch_get_main_queue());
    NSDictionary *details = @{@"appPID":@(pid), @"openSerial":@(c->native.serial)};
    if (!source) { PXWMLog(c, @"exit_watch_create_failed", details); return; }
    c.exitSource = source;
    __weak dispatch_source_t weakSource = source;
    __weak id weakScene = scene;
    dispatch_source_set_registration_handler(source, ^{
        PXWMLog(weak, @"exit_watch_armed", details);
    });
    dispatch_source_set_event_handler(source, ^{
        dispatch_source_t fired = weakSource;
        if (!fired || !(dispatch_source_get_data(fired) & DISPATCH_PROC_EXIT)) return;
        PXWMContext *ticket = weak;
        PXWMLog(ticket, @"host_process_exit", details);
        dispatch_source_cancel(fired);
        BOOL currentSource = ticket.exitSource == fired;
        if (currentSource) ticket.exitSource = nil;
        id liveScene = PXWMObject(ticket.bridge, @"scene");
        pid_t livePID = PXWMScenePID(liveScene);
        if (!currentSource || !PXWMExitBindingMatches(ticket) || !liveScene ||
            liveScene != weakScene || livePID != pid) {
            PXWMLog(ticket, @"exit_stale_or_unmatched_no_teardown", details);
            return;
        }
        // A matching PID establishes identity, never who requested termination.
        PXWMLog(ticket, @"exit_without_user_quit_no_close_request", details);
    });
    dispatch_resume(source);
}
