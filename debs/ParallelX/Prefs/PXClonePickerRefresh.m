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
static BOOL PXPickerRequestQueued, PXPickerEditPending;
static dispatch_queue_t PXPickerIO;
static void PXPickerChanged(void);
// Confined to PXPickerIO. Compare native membership only, never names,
// titles, images, or page content. No CFPreferences reads on the UI thread.
static NSArray *PXPickerLastSelection;
static NSArray *PXPickerSelection(void) {
    id value = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("applications"), CFSTR("com.moxuan.parallelx")));
    if (!value) return @[];
    return [value isKindOfClass:NSArray.class] ? [value copy] : nil;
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
        PXPickerEditPending = PXPickerRequestQueued = NO;
        dispatch_async(PXPickerIO, ^{
            if (!CFPreferencesAppSynchronize(CFSTR("com.moxuan.parallelx"))) return;
            NSArray *selection = PXPickerSelection();
            BOOL changed = invalidate && selection &&
                (!PXPickerLastSelection || ![PXPickerLastSelection isEqualToArray:selection]);
            PXPickerLastSelection = selection;
            if (changed) {
                notify_post("com.moxuan.parallelx.dock-updated");
                // Native '-' may leave the definition intact. Refresh this page
                // once even when SpringBoard correctly has no repair to write.
                dispatch_async(dispatch_get_main_queue(), ^{ PXPickerChanged(); });
            }
            notify_post(PXClonePickerEdited);
        });
    });
}
static void PXPickerEdit(id object, SEL command, UITableView *table,
                         UITableViewCellEditingStyle style, NSIndexPath *index) {
    PXPickerOriginalEdit(object, command, table, style, index);
    if (style == UITableViewCellEditingStyleInsert || style == UITableViewCellEditingStyleDelete)
        PXPickerRequest(YES);
}

static void (*PXPickerOriginalAppear)(id, SEL, BOOL);
static void (*PXPickerOriginalDisappear)(id, SEL, BOOL);
static NSHashTable<UIViewController *> *PXPickerVisible;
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
                UITableView *table = [controller isKindOfClass:UITableViewController.class] ?
                    ((UITableViewController *)controller).tableView : nil;
                if (table.hasUncommittedUpdates || table.isDragging || table.isDecelerating) {
                    deferred = YES;
                    continue;
                }
                // Consume only the observed version. A deferred or disappearing
                // page is never marked as refreshed.
                objc_setAssociatedObject(controller, PXPickerSeenKey, @(revision), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                PXPickerOriginalAppear(controller, @selector(viewWillAppear:), NO);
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
                    if (!CFPreferencesAppSynchronize(CFSTR("com.moxuan.parallelx"))) return;
                    PXPickerLastSelection = PXPickerSelection();
                    dispatch_async(dispatch_get_main_queue(), ^{ PXPickerChanged(); });
                }) != NOTIFY_STATUS_OK) PXPickerNotifyToken = -1;
    });
}
__attribute__((destructor)) static void PXPickerStop(void) {
    if (PXPickerNotifyToken >= 0) notify_cancel(PXPickerNotifyToken);
}
