// Native Foundation runner. Only platform services use fixtures; all account
// code, including disk IO, snapshot publication and the worker, is production.
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <dispatch/dispatch.h>
#import <notify.h>
#import "Common/PXClonePaths.h"
#import "Common/PXWindowMemoryStore.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define VERIFY(test) do { if (!(test)) { fprintf(stderr, "account fixture failure: %d\n", __LINE__); exit(81); } } while (0)
static NSString *baseDirectory;
static NSUInteger posts;
static BOOL denyMenu;
static NSMutableArray *recorded;
static NSDictionary *lastDetails;
@interface PXTestEvents : NSObject
+ (instancetype)shared;
- (void)diagnostic:(NSString *)event details:(NSDictionary *)details;
@end
@implementation PXTestEvents
+ (instancetype)shared { static PXTestEvents *sink; if (!sink) sink = [self new]; return sink; }
- (void)diagnostic:(NSString *)event details:(NSDictionary *)details {
    for (id key in details) VERIFY([details[key] isKindOfClass:NSNumber.class]);
    [recorded addObject:event]; lastDetails = details;
}
@end
NSString *PXCloneActiveRoot(NSError **error) { (void)error; return baseDirectory; }
NSString *PXCloneCurrentPrefsPath(NSError **error) {
    return [PXCloneActiveRoot(error) stringByAppendingPathComponent:@"var/mobile/Library/Preferences/com.niubiprass.clonex.plist"];
}
BOOL PXCloneValidateRoot(NSString *root,NSError **error) { (void)error; return [root isEqual:baseDirectory]; }
NSArray<NSString *> *PXCloneLegacyPrefsSources(NSError **error) {
    (void)error;
    return @[[baseDirectory stringByAppendingPathComponent:@"fixture.legacy"]];
}
BOOL PXCloneIsCurrentPrefsFile(NSString *path) { return [path isEqual:PXCloneCurrentPrefsPath(NULL)]; }
static uint32_t postToFixture(const char *name) {
    VERIFY(!strcmp(name,"com.niubiprass.parallelxclone/changed"));
    VERIFY(!NSThread.isMainThread); ++posts; return 0;
}
static Boolean testMenu(CFStringRef domain) {
    VERIFY([(__bridge NSString *)domain isEqual:@"com.moxuan.parallelx"]);
    return !denyMenu;
}
#define CFPreferencesAppSynchronize testMenu
#define CFPreferencesCopyAppValue(k,d) ((CFPropertyListRef)NULL)
#define notify_post postToFixture
#define notify_register_dispatch(name,tok,queue,cb) do { (void)(name); (void)(tok); (void)(queue); (void)(cb); } while (0)
#define notify_cancel(tok) ((void)(tok))
#define PXWindowMemoryStore PXTestEvents
#import "Common/PXClonePrefs.m"

static BOOL reloadStore(PXClonePrefs *prefs) {
    __block BOOL loaded = NO;
    dispatch_semaphore_t wait = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
        NSError *e = nil;
        loaded = [prefs reloadSnapshot:&e];
        VERIFY(loaded == (e == nil));
        dispatch_semaphore_signal(wait);
    });
    VERIFY(dispatch_semaphore_wait(wait,dispatch_time(DISPATCH_TIME_NOW,5*NSEC_PER_SEC)) == 0);
    return loaded;
}
static void tap(PXClonePrefs *prefs, BOOL on, BOOL expectOK) {
    NSUInteger before = posts;
    __block BOOL replied = NO;
    [prefs setVisible:on bundle:@"book" container:@"cat" completion:^(BOOL ok, NSError *err) {
        VERIFY(NSThread.isMainThread && !replied && ok == expectOK && ok == (err == nil));
        replied = YES;
    }];
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:5];
    while (!replied && end.timeIntervalSinceNow>0)
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.005]];
    VERIFY(replied && posts == before + (expectOK ? 1 : 0));
    VERIFY([recorded containsObject:@"account_switch_request"]);
    VERIFY([recorded.lastObject isEqual:(expectOK ? @"account_switch_verified" : @"account_switch_failed")]);
    if (expectOK) {
        VERIFY([prefs isVisibleBundle:@"book" container:@"cat"] == on);
        VERIFY([lastDetails[@"revision"] isEqual:prefs.snapshot[@"CXAccountRevision"]]);
        VERIFY([lastDetails[@"post"] intValue] == 0);
    } else VERIFY([lastDetails[@"post"] intValue] == -1);
}

int main(int argc, const char *argv[]) { @autoreleasepool {
    VERIFY(argc==3);
    baseDirectory = [NSString stringWithUTF8String:argv[1]];
    VERIFY([baseDirectory.lastPathComponent isEqual:@".jbroot-fixture"]);
    NSString *op = [NSString stringWithUTF8String:argv[2]];
    recorded = [NSMutableArray array];
    PXClonePrefs *prefs = [PXClonePrefs new];
    if ([op isEqual:@"corrupt"]) {
        VERIFY(!reloadStore(prefs) && !prefs.isLoaded);
        tap(prefs,NO,NO);
    } else {
        VERIFY(reloadStore(prefs) && reloadStore(prefs));
        BOOL current = [prefs isVisibleBundle:@"book" container:@"cat"];
        if ([op isEqual:@"off"]) { VERIFY(current); tap(prefs,NO,YES); }
        else if ([op isEqual:@"on"]) { VERIFY(!current); tap(prefs,YES,YES); }
        else if ([op isEqual:@"shown"]) { VERIFY(current && !posts); }
        else if ([op isEqual:@"hidden"]) { VERIFY(!current && !posts); }
        else if ([op isEqual:@"blocked"]) {
            denyMenu = YES; tap(prefs,NO,NO);
            VERIFY(current == [prefs isVisibleBundle:@"book" container:@"cat"]);
        } else if ([op isEqual:@"no-write"]) {
            tap(prefs,!current,NO); VERIFY([lastDetails[@"step"] integerValue]==1);
        } else if ([op isEqual:@"migration"]) {
            VERIFY(!current && posts==1);
        } else if ([op isEqual:@"stale"]) {
            NSError *e=nil; NSDictionary *next=@{@"CXHiddenItems":@[]};
            VERIFY(!PXWriteDomainStore(next, nil, &e));
            VERIFY([e.userInfo[@"step"] integerValue]==6 && !posts);
        } else VERIFY(NO);
    }
    printf("ACCOUNT_OK %s\n",argv[2]);
    return 0;
} }
