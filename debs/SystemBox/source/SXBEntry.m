#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <objc/runtime.h>
#import <substrate.h>
#import "SXBBackupController.h"

// No SpringBoard injection, no replacement of SystemBox's existing controllers.
static id (*SXBOriginalSpecifiers)(id, SEL);
static BOOL SXBInstalled;
static id SXBLoadObserver;
static NSString *const SXBEntryID = @"com.wkk.systembox.backup.entry.v1";

static id SXBSpecifiers(id receiver, SEL selector) {
    id original = SXBOriginalSpecifiers(receiver, selector);
    if (object_getClass(receiver) != NSClassFromString(@"SystemBoxRootListController") ||
        ![NSThread isMainThread] || ![original isKindOfClass:[NSArray class]]) return original;
    for (id item in original) {
        if ([item isKindOfClass:[PSSpecifier class]] && [[item identifier] isEqualToString:SXBEntryID]) return original;
    }
    PSSpecifier *group = [PSSpecifier emptyGroupSpecifier];
    group.identifier = @"com.wkk.systembox.backup.group.v1";
    PSSpecifier *entry = [PSSpecifier preferenceSpecifierNamed:@"备份与恢复" target:receiver set:NULL get:NULL detail:[SXBBackupController class] cell:PSLinkCell edit:Nil];
    entry.identifier = SXBEntryID;
    [entry setProperty:@YES forKey:@"isController"];
    [entry setProperty:@"备份与恢复" forKey:@"label"];
    UIImage *icon = [UIImage systemImageNamed:@"externaldrive"];
    if (icon) [entry setProperty:icon forKey:@"iconImage"];
    if ([original isKindOfClass:[NSMutableArray class]]) {
        [(NSMutableArray *)original addObjectsFromArray:@[group, entry]];
        return original;
    }
    NSMutableArray *combined = [original mutableCopy];
    [combined addObjectsFromArray:@[group, entry]];
    [(PSListController *)receiver setSpecifiers:combined];
    return combined;
}
static void SXBTryInstall(void) {
    if (SXBInstalled || ![NSThread isMainThread]) return;
    Class cls = NSClassFromString(@"SystemBoxRootListController");
    if (!cls || ![cls isSubclassOfClass:[PSListController class]]) return;
    Method method = class_getInstanceMethod(cls, @selector(specifiers));
    if (!method || method_getNumberOfArguments(method) != 2) return;
    char result[8] = {0};
    method_getReturnType(method, result, sizeof(result));
    if (result[0] != '@') return; // id(id, SEL) ABI only.
    SXBInstalled = YES;
    MSHookMessageEx(cls, @selector(specifiers), (IMP)SXBSpecifiers, (IMP *)&SXBOriginalSpecifiers);
}
__attribute__((constructor)) static void SXBEntryInitialize(void) {
    @autoreleasepool {
        if (![[NSBundle mainBundle].bundleIdentifier isEqualToString:@"com.apple.Preferences"] ||
            ![[NSProcessInfo processInfo].processName isEqualToString:@"Preferences"]) return;
        SXBLoadObserver = [[NSNotificationCenter defaultCenter] addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            (void)note;
            if ([NSThread isMainThread]) SXBTryInstall();
            else dispatch_async(dispatch_get_main_queue(), ^{ SXBTryInstall(); });
        }];
        if ([NSThread isMainThread]) SXBTryInstall();
        else dispatch_async(dispatch_get_main_queue(), ^{ SXBTryInstall(); });
    }
}
