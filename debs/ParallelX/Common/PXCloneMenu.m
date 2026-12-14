#import "PXCloneMenu.h"
#import "PXCloneCrane.h"
#import "PXClonePrefs.h"
#import "PXCloneIdentifier.h"
#import <CoreFoundation/CoreFoundation.h>
#import <UIKit/UIKit.h>
#import <notify.h>
#import <objc/message.h>
#include <string.h>

// The ParallelX menu model lives in exactly one preference domain. On device
// com.moxuan.parallelx.plist holds applications / customActions /
// applicationNames / shortcutSymbols / shortcutImages, and that is the whole
// menu. bottomSwipeUp/Down/Left/Right are *values* of the gesture action keys
// (back / close / quit), not preference domains - writing to such a domain is
// invisible to ParallelX forever.
static NSString *const PXPXDomain = @"com.moxuan.parallelx";
static NSString *const PXPXDockNotification = @"com.moxuan.parallelx.dock-updated";

// Virtual records are written in the exact shape ParallelX uses for its own
// custom actions (id/title/app/appTitle/kind/type) so its renderer resolves
// them like any other entry instead of skipping an unknown id prefix.
NSString *const PXCloneVirtualPrefix = @"px.custom.";
NSString *const PXCloneRecordType = @"clonex.open";

// Prefix used by this plugin's earlier builds; swept during every sync so an
// old install cannot leave dead rows behind.
static NSString *const PXCloneLegacyPrefix = @"px.clone.";

enum { PXMaxCleanupSweep = 4096 };

#pragma mark - Identifier

static NSString *PXVirtualIdentifier(NSString *bundleID, NSString *containerID) {
    return PXCloneVirtualIdentifierForBundle(bundleID, containerID);
}

static NSMutableDictionary<NSString *, NSDictionary *> *PXMap(void) {
    static NSMutableDictionary *map;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ map = [NSMutableDictionary dictionary]; });
    return map;
}

// Rebuild from enabled containers; registration does not depend on ARC menu
// membership. A disabled container must not be reclaimed by a cache miss.
static void PXRebuildMap(void) {
    NSMutableDictionary *map = PXMap();
    [map removeAllObjects];
    for (NSDictionary *app in PXCloneCrane.cachedCatalog) {
        NSString *bundle = app[@"bundle"];
        NSArray<NSDictionary *> *containers = app[@"containers"];
        if (![bundle isKindOfClass:NSString.class] || !bundle.length) continue;
        if (![containers isKindOfClass:NSArray.class] || containers.count < 2) continue;
        for (NSDictionary *container in containers) {
            NSString *containerID = container[@"container"];
            if (![containerID isKindOfClass:NSString.class] || !containerID.length) continue;
            if (![PXClonePrefs.shared isVisibleBundle:bundle container:containerID]) continue;
            map[PXVirtualIdentifier(bundle, containerID)] = @{@"bundle": bundle,
                                                              @"container": containerID};
        }
    }
}

NSDictionary<NSString *, NSString *> *PXCloneItemForIdentifier(NSString *identifier) {
    if (![identifier isKindOfClass:NSString.class]) return nil;
    if (![identifier hasPrefix:PXCloneVirtualPrefix]) return nil;
    NSDictionary *hit = PXMap()[identifier];
    if (hit && [PXClonePrefs.shared isVisibleBundle:hit[@"bundle"] container:hit[@"container"]]) return hit;
    PXRebuildMap();
    return PXMap()[identifier];
}

BOOL PXCloneIsVirtualIdentifier(NSString *identifier) {
    return PXCloneItemForIdentifier(identifier) != nil;
}

#pragma mark - Preferences

static id PXRead(NSString *key) {
    // One explicit synchronize per snapshot, never between staged writes.
    CFPropertyListRef value = CFPreferencesCopyAppValue((__bridge CFStringRef)key,
                                                        (__bridge CFStringRef)PXPXDomain);
    return value ? (__bridge_transfer id)value : nil;
}

static void PXWrite(NSString *key, id value) {
    CFPreferencesSetAppValue((__bridge CFStringRef)key,
                             (__bridge CFPropertyListRef)value,
                             (__bridge CFStringRef)PXPXDomain);
}

#pragma mark - Icon (app icon + 默/分 badge)

static UIImage *PXBadgedIcon(NSString *bundleID, BOOL isDefault) {
    SEL sel = NSSelectorFromString(@"_applicationIconImageForBundleIdentifier:format:scale:");
    if (![UIImage respondsToSelector:sel]) return nil;
    UIImage *base = ((id (*)(id, SEL, id, long, double))objc_msgSend)(
        UIImage.class, sel, bundleID, 0, (double)UIScreen.mainScreen.scale);
    if (![base isKindOfClass:UIImage.class] || base.size.width <= 0) return nil;

    CGSize size = CGSizeMake(120, 120);
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.opaque = NO;
    UIGraphicsImageRenderer *renderer =
        [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        (void)context;
        [base drawInRect:CGRectMake(0, 0, size.width, size.height)];
        CGFloat diameter = 44;
        CGRect badge = CGRectMake(size.width - diameter - 2, size.height - diameter - 2,
                                  diameter, diameter);
        [[UIColor colorWithWhite:0 alpha:0.78] setFill];
        [[UIBezierPath bezierPathWithOvalInRect:badge] fill];
        NSDictionary *attributes = @{
            NSFontAttributeName: [UIFont systemFontOfSize:24 weight:UIFontWeightBold],
            NSForegroundColorAttributeName: UIColor.whiteColor,
        };
        NSString *mark = isDefault ? @"默" : @"分";
        CGSize textSize = [mark sizeWithAttributes:attributes];
        [mark drawAtPoint:CGPointMake(badge.origin.x + (diameter - textSize.width) / 2,
                                      badge.origin.y + (diameter - textSize.height) / 2)
           withAttributes:attributes];
    }];
}

#pragma mark - Sync

void PXCloneSyncMenu(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ PXCloneSyncMenu(); }); return;
    }
    PXClonePrefs *prefs = PXClonePrefs.shared;
    if (!prefs || !prefs.isLoaded || prefs.storageError) return;
    NSArray<NSDictionary *> *catalog = PXCloneCrane.cachedCatalog;
    if (catalog.count == 0) return; // transient empty catalog never deletes rows
    static NSArray *lastCatalog;
    static NSDictionary *lastVisibility;
    static NSMutableSet *iconAttempts;
    NSDictionary *visibility = prefs.snapshot;
    BOOL sourcesChanged = ![lastCatalog isEqualToArray:catalog] ||
        ![lastVisibility isEqualToDictionary:visibility];
    if (!iconAttempts || sourcesChanged) iconAttempts = [NSMutableSet set];
    if (!CFPreferencesAppSynchronize((__bridge CFStringRef)PXPXDomain)) return;
    NSDictionary *resets = visibility[@"CXSelectionResets"];
    if (resets && ![resets isKindOfClass:NSDictionary.class]) return;
    NSArray *keys = @[@"applications", @"customActions", @"applicationNames", @"shortcutSymbols", @"shortcutImages", @"pxCloneAppliedResets"];
    NSMutableDictionary *before = [NSMutableDictionary dictionary];
    for (NSString *key in keys) {
        id value = PXRead(key);
        BOOL array = [key isEqual:@"applications"] || [key isEqual:@"customActions"];
        if (value && !(array ? [value isKindOfClass:NSArray.class] : [value isKindOfClass:NSDictionary.class])) return;
        before[key] = value ?: (array ? (id)@[] : (id)@{});
    }
    // Refuse corrupt rows rather than normalize and overwrite user content.
    for (id identifier in before[@"applications"])
        if (![identifier isKindOfClass:NSString.class] || ![identifier length]) return;
    // Favorites are a separate native selection. Use them only as a conflict
    // check and a guard against deleting a definition still in use there.
    id savedFavorites = PXRead(@"searchFavorites");
    if (savedFavorites && ![savedFavorites isKindOfClass:NSArray.class]) return;
    NSArray *favorites = savedFavorites ?: @[];
    for (id key in favorites) if (![key isKindOfClass:NSString.class]) return;
    NSArray *rawActions = before[@"customActions"];
    if (rawActions.count > PXMaxCleanupSweep) return;
    for (id row in rawActions) if (![row isKindOfClass:NSDictionary.class]) return;
    NSMutableArray *applications = [before[@"applications"] mutableCopy];
    NSMutableArray *actions = [rawActions mutableCopy];
    NSMutableDictionary *names = [before[@"applicationNames"] mutableCopy];
    NSMutableDictionary *symbols = [before[@"shortcutSymbols"] mutableCopy];
    NSMutableDictionary *images = [before[@"shortcutImages"] mutableCopy];
    // Prefer the real selected state to any previously cached rows. Only a
    // successful off transition invalidates a selection, never a menu refresh.
    NSMutableDictionary *known = [NSMutableDictionary dictionary];
    NSMutableArray *order = [NSMutableArray array];
    NSMutableDictionary *desired = [NSMutableDictionary dictionary];
    for (NSDictionary *app in catalog) {
        if (![app isKindOfClass:NSDictionary.class]) return;
        NSString *bundle = app[@"bundle"];
        NSArray *containers = app[@"containers"];
        if (![bundle isKindOfClass:NSString.class] || !bundle.length ||
            ![containers isKindOfClass:NSArray.class] || containers.count < 2) return;
        for (NSDictionary *container in containers) {
            if (![container isKindOfClass:NSDictionary.class]) return;
            NSString *containerID = container[@"container"];
            if (![containerID isKindOfClass:NSString.class] || !containerID.length) return;
            NSString *identifier = PXVirtualIdentifier(bundle, containerID);
            NSDictionary *item = @{@"bundle":bundle, @"container":containerID};
            if (known[identifier]) return;
            known[identifier] = item;
            if ([prefs isVisibleBundle:bundle container:containerID]) {
                [order addObject:identifier];
                desired[identifier] = item;
            }
        }
    }
    NSMutableSet *stale = [NSMutableSet set];
    NSMutableSet *foreign = [NSMutableSet set];
    NSMutableSet *owned = [NSMutableSet set];
    NSMutableArray *unique = [NSMutableArray array];
    for (NSDictionary *row in actions) {
        id identifier = row[@"id"];
        if (![identifier isKindOfClass:NSString.class] || ![identifier length]) return;
        if ([row[@"type"] isEqual:PXCloneRecordType]) {
            if (![identifier hasPrefix:PXCloneVirtualPrefix] && ![identifier hasPrefix:PXCloneLegacyPrefix]) return;
            if ([owned containsObject:identifier]) continue;
            [owned addObject:identifier];
            // The list can also be incomplete *within* a returned app. Never
            // treat a missing sibling as OFF. Unidentified legacy rows without
            // an owning bundle are still cleaned up as in previous versions.
            if (!desired[identifier] && (known[identifier] || !row[@"app"])) [stale addObject:identifier];
        } else if (![identifier hasPrefix:PXCloneLegacyPrefix]) {
            [foreign addObject:identifier];
        }
        [unique addObject:row];
    }
    for (NSString *identifier in foreign) if (known[identifier] || [owned containsObject:identifier]) return;
    actions = unique;
    // The receipt is scoped to this menu domain. It contains only virtual
    // identifiers and per-off revisions, not app names or container labels.
    NSMutableDictionary *applied = [before[@"pxCloneAppliedResets"] mutableCopy];
    for (NSString *identifier in known) {
        NSDictionary *item = known[identifier];
        NSString *key = [NSString stringWithFormat:@"%@#%@", item[@"bundle"], item[@"container"]];
        NSString *revision = resets[key];
        if (!revision) continue;
        if (![revision isKindOfClass:NSString.class] || !revision.length) return;
        if (![applied[identifier] isEqual:revision]) {
            [applications removeObject:identifier];
            applied[identifier] = revision;
        }
    }
    for (NSString *identifier in applications)
        if ((known[identifier] && !desired[identifier]) || [identifier hasPrefix:PXCloneLegacyPrefix]) [stale addObject:identifier];
    if (stale.count) {
        [applications filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSString *identifier, id unused) {
            (void)unused; return ![stale containsObject:identifier];
        }]];
        // Never change the other list. Its shared definitions stay in use;
        // the disabled clone is nevertheless absent from ARC and our map.
        [stale minusSet:[NSSet setWithArray:favorites]];
        [actions filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *row, id unused) {
            (void)unused; return ![stale containsObject:row[@"id"]];
        }]];
        for (NSString *identifier in stale) {
            [names removeObjectForKey:identifier]; [symbols removeObjectForKey:identifier]; [images removeObjectForKey:identifier];
        }
    }
    NSMutableDictionary *map = PXMap();
    [map removeAllObjects]; [map addEntriesFromDictionary:desired];
    for (NSString *identifier in order) {
        NSDictionary *item = desired[identifier];
        NSString *bundle = item[@"bundle"], *containerID = item[@"container"];
        NSString *appTitle = bundle, *containerName = containerID;
        BOOL isDefault = NO;
        for (NSDictionary *app in catalog) if ([app[@"bundle"] isEqual:bundle]) {
            if ([app[@"name"] isKindOfClass:NSString.class] && [app[@"name"] length]) appTitle = app[@"name"];
            for (NSDictionary *container in app[@"containers"]) if ([container[@"container"] isEqual:containerID]) {
                isDefault = [container[@"isDefault"] boolValue];
                if ([container[@"name"] isKindOfClass:NSString.class] && [container[@"name"] length]) containerName = container[@"name"];
            }
        }
        NSString *title = [NSString stringWithFormat:@"%@ · %@", appTitle, containerName];
        NSDictionary *record = @{@"id":identifier,@"title":title,@"app":bundle,@"appTitle":appTitle,@"kind":@"quick",@"type":PXCloneRecordType};
        BOOL found = NO;
        for (NSUInteger i=0;i<actions.count;i++) if ([actions[i][@"id"] isEqual:identifier]) {
            found = YES;
            NSMutableDictionary *updated = [actions[i] mutableCopy];
            [updated addEntriesFromDictionary:record]; actions[i] = updated; break;
        }
        if (!found) [actions addObject:record];
        names[identifier] = title;
        if (![symbols[identifier] isKindOfClass:NSString.class]) symbols[identifier] = @"square.on.square";
        // An unavailable icon is an optional resource, never an incomplete
        // definition. Try once per input snapshot, then keep the SF fallback.
        if (!images[identifier] && ![iconAttempts containsObject:identifier]) {
            [iconAttempts addObject:identifier];
            UIImage *icon = PXBadgedIcon(bundle, isDefault);
            NSData *png = icon ? UIImagePNGRepresentation(icon) : nil;
            if (png) images[identifier] = png;
        }
        // No applications append: switch-on registers a '+' candidate only.
    }
    NSDictionary *after = @{@"applications":applications,@"customActions":actions,
        @"applicationNames":names,@"shortcutSymbols":symbols,@"shortcutImages":images,
        @"pxCloneAppliedResets":applied};
    NSMutableArray *changed = [NSMutableArray array];
    for (NSString *key in keys) if (![after[key] isEqual:before[key]]) [changed addObject:key];
    if (!changed.count) { lastCatalog=[catalog copy]; lastVisibility=[visibility copy]; return; }
    // Recheck all input keys before writing. This is conflict detection, not a
    // cross-process atomic transaction. Never rewrite membership to repair icons.
    if (!CFPreferencesAppSynchronize((__bridge CFStringRef)PXPXDomain)) return;
    for (NSString *key in keys) {
        id current = PXRead(key);
        BOOL array = [key isEqual:@"applications"] || [key isEqual:@"customActions"];
        if (![(current ?: (array ? (id)@[] : (id)@{})) isEqual:before[key]]) return;
    }
    if (![(PXRead(@"searchFavorites") ?: @[]) isEqual:favorites] || prefs.storageError ||
        ![prefs.snapshot isEqualToDictionary:visibility] ||
        ![catalog isEqualToArray:PXCloneCrane.cachedCatalog]) return;
    for (NSString *key in changed) PXWrite(key,after[key]);
    if (!CFPreferencesAppSynchronize((__bridge CFStringRef)PXPXDomain)) return;
    for (NSString *key in changed) if (![PXRead(key) isEqual:after[key]]) return;
    lastCatalog = [catalog copy]; lastVisibility = [visibility copy];
    notify_post(PXPXDockNotification.UTF8String);
    notify_post(PXClonePickerUpdated);  // distinct from the edit request; no feedback loop
}
