// alpha481 PXAppPickerController.viewWillAppear: is the verified data reload
// boundary (loads defaults, filters current selected/addable, reloads table).
// Never write Swift ivars or call a guessed private Swift helper by address.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <mach-o/dyld.h>
#import <notify.h>
#import <stdatomic.h>
#include <stdbool.h>
#import "../Common/PXCloneRuntime.h"
#import "../Common/PXCloneMenu.h"
#import <CoreFoundation/CoreFoundation.h>

// A native '+'/'-' edits ParallelX's own domain first. The preference process
// only flushes and invalidates; it never rewrites selection or customActions.
static void (*PXPickerOriginalEdit)(id, SEL, UITableView *, UITableViewCellEditingStyle, NSIndexPath *);
static BOOL PXPickerRequestQueued, PXPickerEditPending, PXPickerDeletePending;
static NSHashTable<UIViewController *> *PXPickerVisible;
static NSMapTable<UIViewController *, UITableView *> *PXPickerTables;
static dispatch_queue_t PXPickerIO;
static void PXPickerChanged(void);
#import "PXPickerReconcile.h"
#import "../Common/PXWindowMemoryStore.h"

// Serial PXPickerIO only. CF reads stay off the UI thread. Retain only IDs,
// never titles, images or row indices. No captured rows are ever written back.
static NSArray *PXPickerLastSelection;
static NSSet *PXPickerDefinitions;
static NSMutableSet *PXPickerOutstanding;
static uint64_t PXPickerTicket;
static BOOL PXPickerNeedsConfirmation;
static NSArray *PXPickerSelection(void) {
    id value = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("applications"), CFSTR("com.moxuan.parallelx")));
    if (!value) return @[];
    if (![value isKindOfClass:NSArray.class]) return nil;
    for (id key in value) if (![key isKindOfClass:NSString.class] || ![key length]) return nil;
    return [value copy];
}
static NSSet *PXPickerCloneIDs(void) {
    id rows = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("customActions"), CFSTR("com.moxuan.parallelx")));
    if (!rows) return [NSSet set];
    if (![rows isKindOfClass:NSArray.class] || [rows count] > 4096) return nil;
    NSMutableSet *keys = [NSMutableSet set];
    for (NSDictionary *row in rows) {
        if (![row isKindOfClass:NSDictionary.class]) return nil;
        if (![row[@"type"] isEqual:@"clonex.open"]) continue;
        NSString *key = row[@"id"];
        if (![key isKindOfClass:NSString.class] || ![key hasPrefix:@"px.custom."] ||
            [keys containsObject:key]) return nil;
        [keys addObject:key];
    }
    return [keys copy];
}
static void PXPickerObserve(uint64_t ticket, unsigned pass, BOOL edited, BOOL receipt) {
    if (ticket != PXPickerTicket) return;
    BOOL synced = CFPreferencesAppSynchronize(CFSTR("com.moxuan.parallelx"));
    NSArray *selection = synced ? PXPickerSelection() : nil;
    NSSet *definitions = selection ? PXPickerCloneIDs() : nil;
    BOOL valid = definitions != nil;
    BOOL changed = valid && edited && PXPickerLastSelection &&
        ![PXPickerLastSelection isEqualToArray:selection];
    BOOL drift = valid && edited && PXPickerDefinitions &&
        ![PXPickerDefinitions isEqualToSet:definitions];
    BOOL first = valid && edited && !PXPickerLastSelection;
    // A late acknowledgment must never swallow the next edit's delta.
    // Only a fresh observation advances the edit baseline. Carry missing IDs
    // across rapid edits; an OFF is authoritative in the runtime, not here.
    if (valid && !receipt) {
        if (edited && PXPickerDefinitions) [PXPickerOutstanding unionSet:PXPickerDefinitions];
        [PXPickerOutstanding minusSet:definitions];
        PXPickerLastSelection = selection;
        PXPickerDefinitions = definitions;
    }
    BOOL missing = PXPickerOutstanding.count != 0;
    PXPickerDecision action = PXPickerDecide(PXPickerTicket, ticket, pass, valid,
                                              changed, drift || first, missing, receipt);
    // A rapid + / - can end with exactly the same selection AND definitions
    // as the initial snapshot. Confirm this committed delete once after the
    // vendor animation even if no net change or repair acknowledgment arrives.
    if (edited && !receipt && PXPickerNeedsConfirmation && valid) {
        if (pass >= 2) {
            action.repaint = true;
            action.request = true;
            PXPickerNeedsConfirmation = NO;
        } else if (action.repaint && !missing && (changed || drift)) {
            PXPickerNeedsConfirmation = NO;
        }
    }
    if (action.dock) notify_post("com.moxuan.parallelx.dock-updated");
    if (action.repaint) dispatch_async(dispatch_get_main_queue(), ^{ PXPickerChanged(); });
    int status = action.request ? (int)notify_post(PXClonePickerEdited) : -1;
    if (receipt || (edited && (!pass || !action.next || changed || drift || status > 0))) {
        [PXWindowMemoryStore.shared diagnostic:receipt ? @"picker_received" : @"picker_check"
            details:@{@"serial":@(ticket), @"pass":@(pass), @"read":@(valid), @"post":@(status),
                      @"changed":@(changed), @"drift":@(drift), @"pending":@(missing),
                      @"count":@(definitions.count), @"selected":@(selection.count)}];
    }
    if (!edited || !action.next) {
        if (!receipt) [PXPickerOutstanding removeAllObjects];
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, PXPickerWaitMS(pass + 1) * NSEC_PER_MSEC),
                   PXPickerIO, ^{ PXPickerObserve(ticket, pass + 1, YES, NO); });
}
static void PXPickerRequest(BOOL edited) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ PXPickerRequest(edited); });
        return;
    }
    PXPickerEditPending |= edited;
    if (PXPickerRequestQueued) return;
    PXPickerRequestQueued = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        BOOL invalidate = PXPickerEditPending;
        BOOL deleted = PXPickerDeletePending;
        PXPickerDeletePending = PXPickerEditPending = PXPickerRequestQueued = NO;
        dispatch_async(PXPickerIO, ^{
            if (!PXPickerOutstanding) PXPickerOutstanding = [NSMutableSet set];
            PXPickerNeedsConfirmation = deleted;
            PXPickerObserve(++PXPickerTicket, 0, invalidate, NO);
        });
    });
}
static void PXPickerEdit(id object, SEL command, UITableView *table,
                         UITableViewCellEditingStyle style, NSIndexPath *index) {
    PXPickerOriginalEdit(object, command, table, style, index);
    if (style != UITableViewCellEditingStyleInsert && style != UITableViewCellEditingStyleDelete) return;
    if (NSThread.isMainThread) {
        if (table.window && [object isKindOfClass:UIViewController.class]) {
            [PXPickerVisible addObject:object];
            [PXPickerTables setObject:table forKey:object];
        }
        PXPickerDeletePending |= style == UITableViewCellEditingStyleDelete;
    }
    PXPickerRequest(YES);
}

static void (*PXPickerOriginalAppear)(id, SEL, BOOL);
static void (*PXPickerOriginalDisappear)(id, SEL, BOOL);
static BOOL PXPickerRefreshQueued;
static BOOL PXPickerRefreshing;
static int PXPickerNotifyToken = -1;
static atomic_bool PXPickerInstallQueued, PXPickerInstalled;
static uint64_t PXPickerRevision;
static const void *PXPickerSeenKey = &PXPickerSeenKey;

static void PXPickerQueueRefresh(void);
static NSUInteger PXPickerRetries;
static void PXPickerChanged(void) {
    // Main queue only. A short delay lets the native edit finish its table
    // updates and lets the local edit and any repaired definition coalesce.
    ++PXPickerRevision;
    PXPickerRetries = 16;
    PXPickerQueueRefresh();
}
static void PXPickerAppear(id object, SEL command, BOOL animated) {
    if (NSThread.isMainThread) {
        [PXPickerVisible addObject:object];
        objc_setAssociatedObject(object, PXPickerSeenKey, @(PXPickerRevision), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (PXPickerOriginalAppear) PXPickerOriginalAppear(object, command, animated);
    if (NSThread.isMainThread && !PXPickerRefreshing) PXPickerRequest(NO);
}
static void PXPickerDisappear(id object, SEL command, BOOL animated) {
    if (NSThread.isMainThread) [PXPickerVisible removeObject:object];
    if (PXPickerOriginalDisappear) PXPickerOriginalDisappear(object, command, animated);
}
static void PXPickerQueueRefresh(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ PXPickerQueueRefresh(); }); return; }
    if (PXPickerRefreshQueued || PXPickerRefreshing || !PXPickerOriginalAppear) return;
    PXPickerRefreshQueued = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 180 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        PXPickerRefreshQueued = NO;
        PXPickerRefreshing = YES;
        BOOL deferred = NO;
        uint64_t revision = PXPickerRevision;
        @try {
            for (UIViewController *controller in PXPickerVisible.allObjects) {
                uint64_t seen = [objc_getAssociatedObject(controller, PXPickerSeenKey) unsignedLongLongValue];
                if (seen == revision) continue;
                if (!controller.isViewLoaded || !controller.view.window || controller.presentedViewController ||
                    controller.isBeingDismissed || controller.isMovingFromParentViewController ||
                    controller.transitionCoordinator) {
                    deferred = YES;
                    continue;
                }
                UITableView *table = [PXPickerTables objectForKey:controller];
                if (!table && [controller isKindOfClass:UITableViewController.class])
                    table = ((UITableViewController *)controller).tableView;
                if (table.hasUncommittedUpdates || table.isTracking || table.isDragging || table.isDecelerating) {
                    deferred = YES;
                    continue;
                }
                // Consume only the observed version. A deferred or disappearing
                // page is never marked as refreshed.
                PXPickerOriginalAppear(controller, @selector(viewWillAppear:), NO);
                objc_setAssociatedObject(controller, PXPickerSeenKey, @(revision), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                // Section 1 is the vendor's addable action list. Count only;
                // never log a row title or infer that a particular row is visible.
                NSInteger count = table.numberOfSections > 1 ? [table numberOfRowsInSection:1] : -1;
                [PXWindowMemoryStore.shared diagnostic:@"picker_reloaded"
                    details:@{@"revision":@(revision), @"count":@(count)}];
            }
        } @finally { PXPickerRefreshing = NO; }
        if (PXPickerRevision != revision) PXPickerQueueRefresh();
        else if (deferred && PXPickerRetries) {
            --PXPickerRetries;
            PXPickerQueueRefresh();
        }
    });
}
static void PXPickerInstall(void) {
    if (!NSThread.isMainThread || PXPickerOriginalAppear) return;
    Class cls = NSClassFromString(@"PXAppPickerController");
    if (!cls || ![cls isSubclassOfClass:UIViewController.class]) return;
    // Disassembled original method is v20@0:8B16. Hooking an inherited
    // superclass implementation is explicitly refused.
    SEL appear = @selector(viewWillAppear:), disappear = @selector(viewWillDisappear:);
    Method own = class_getInstanceMethod(cls, appear);
    Method inherited = class_getInstanceMethod(class_getSuperclass(cls), appear);
    if (!own || (inherited && method_getImplementation(own) == method_getImplementation(inherited))) return;
    NSArray *args = @[[NSString stringWithUTF8String:@encode(BOOL)]];
    if (!PXCloneClassInstanceMethodMatches(cls, appear, @encode(void), args) ||
        !PXCloneClassInstanceMethodMatches(cls, disappear, @encode(void), args)) return;
    SEL edit = @selector(tableView:commitEditingStyle:forRowAtIndexPath:);
    Method editMethod = class_getInstanceMethod(cls, edit);
    Method parentEdit = class_getInstanceMethod(class_getSuperclass(cls), edit);
    NSArray *editArgs = @[@"@", [NSString stringWithUTF8String:@encode(UITableViewCellEditingStyle)], @"@"];
    if (!editMethod || editMethod == parentEdit ||
        !PXCloneClassInstanceMethodMatches(cls, edit, @encode(void), editArgs)) return;
    if (!PXPickerVisible) PXPickerVisible = [NSHashTable weakObjectsHashTable];
    if (!PXPickerTables) PXPickerTables = [NSMapTable weakToWeakObjectsMapTable];
    IMP original = NULL;
    if (!PXCloneHookMessage(cls, appear, (IMP)PXPickerAppear, &original)) return;
    PXPickerOriginalAppear = (void (*)(id,SEL,BOOL))original;
    IMP originalEdit = NULL;
    if (PXCloneHookMessage(cls, edit, (IMP)PXPickerEdit, &originalEdit))
        PXPickerOriginalEdit = (void (*)(id, SEL, UITableView *, UITableViewCellEditingStyle, NSIndexPath *))originalEdit;
    atomic_store(&PXPickerInstalled, true);
    // Add an own method for inherited disappearance; never hook UIViewController.
    IMP nativeDisappear = class_getMethodImplementation(cls, disappear);
    const char *types = method_getTypeEncoding(class_getInstanceMethod(cls, disappear));
    PXPickerOriginalDisappear = (void (*)(id,SEL,BOOL))nativeDisappear;
    if (!class_addMethod(cls, disappear, (IMP)PXPickerDisappear, types)) {
        IMP old = NULL;
        if (PXCloneHookMessage(cls, disappear, (IMP)PXPickerDisappear, &old))
            PXPickerOriginalDisappear = (void (*)(id,SEL,BOOL))old;
    }
}
static void PXPickerImageAdded(const struct mach_header *header, intptr_t slide) {
    (void)header; (void)slide;
    // Start observing only when the picker can be loaded. Do not enqueue
    // work for every subsequent framework loaded by Settings.
    if (atomic_load(&PXPickerInstalled) || atomic_exchange(&PXPickerInstallQueued, true)) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        atomic_store(&PXPickerInstallQueued, false);
        PXPickerInstall();
    });
}
__attribute__((constructor)) static void PXPickerStart(void) {
    if (![NSBundle.mainBundle.bundleIdentifier isEqual:@"com.apple.Preferences"]) return;
    PXPickerIO = dispatch_queue_create("com.niubiprass.parallelxclone.picker", DISPATCH_QUEUE_SERIAL);
    _dyld_register_func_for_add_image(PXPickerImageAdded);
    dispatch_async(dispatch_get_main_queue(), ^{
        PXPickerInstall();
        if (PXPickerNotifyToken < 0 &&
            notify_register_dispatch(PXClonePickerUpdated, &PXPickerNotifyToken,
                PXPickerIO, ^(int token) {
                    (void)token;
                    PXPickerObserve(PXPickerTicket, 0, NO, YES);
                }) != NOTIFY_STATUS_OK) PXPickerNotifyToken = -1;
    });
}
__attribute__((destructor)) static void PXPickerStop(void) {
    if (PXPickerNotifyToken >= 0) notify_cancel(PXPickerNotifyToken);
}
