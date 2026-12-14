// Apple Foundation only. test_picker_sync.py injects production methods verbatim.
#import <Foundation/Foundation.h>
#import <dispatch/dispatch.h>
#import <CoreFoundation/CoreFoundation.h>
#import "PXCloneMenu.h"
#import "PXCloneIdentifier.h"
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#define REQUIRE(x) do { if (!(x)) { fprintf(stderr, "MENU_FAIL %d: %s\n", __LINE__, #x); exit(72); } } while (0)
static NSArray *catalogInput;
static NSDictionary *input;
static BOOL loaded = YES;
@interface PXCloneCrane : NSObject
+ (NSArray *)cachedCatalog;
@end
@implementation PXCloneCrane
+ (NSArray *)cachedCatalog { return catalogInput; }
@end
@interface PXClonePrefs : NSObject
+ (instancetype)shared;
- (BOOL)isLoaded;
- (NSError *)storageError;
- (NSDictionary *)snapshot;
- (BOOL)isVisibleBundle:(NSString *)bundle container:(NSString *)container;
@end
@implementation PXClonePrefs
+ (instancetype)shared { static PXClonePrefs *p; if (!p) p = [self new]; return p; }
- (BOOL)isLoaded { return loaded; }
- (NSError *)storageError { return nil; }
- (NSDictionary *)snapshot { return input; }
- (BOOL)isVisibleBundle:(NSString *)bundle container:(NSString *)container {
    return loaded && ![input[@"CXHiddenItems"] containsObject:[NSString stringWithFormat:@"%@#%@",bundle,container]];
}
@end
/* REAL_MODEL */
static NSMutableDictionary *domain;
static NSMutableArray *writes, *events;
static NSUInteger attempts, roundNumber, conflict;
static id PXRead(NSString *key) { return domain[key]; }
static void PXWrite(NSString *key, id value) {
    REQUIRE(![key isEqual:@"searchFavorites"]); [writes addObject:key]; domain[key] = [value copy];
}
static BOOL Flush(CFStringRef name) {
    REQUIRE([(__bridge NSString *)name isEqual:PXPXDomain]);
    if (++roundNumber == conflict) {
        if (roundNumber == 3) domain[@"customActions"] = @[@{@"id":@"external-after-write"}];
        else domain[@"applications"] = @[@"external"];
    }
    return YES;
}
#define CFPreferencesAppSynchronize Flush
static void Record(const char *name) { [events addObject:[NSString stringWithUTF8String:name]]; }
#define notify_post Record
@class UIImage;
static UIImage *PXBadgedIcon(NSString *bundle, BOOL isDefault) { (void)bundle; (void)isDefault; ++attempts; return nil; }
static NSData *UIImagePNGRepresentation(UIImage *image) { (void)image; return nil; }
/* REAL_SYNC */
static void Run(void) { [writes removeAllObjects]; [events removeAllObjects]; roundNumber=0; PXCloneSyncMenu(); }
static BOOL Defined(NSString *key) {
    NSUInteger count=0;
    for (NSDictionary *row in domain[@"customActions"]) if ([row[@"id"] isEqual:key]) {
        REQUIRE([row[@"type"] isEqual:@"clonex.open"] && [row[@"kind"] isEqual:@"quick"] && [row[@"title"] length]);
        ++count;
    }
    REQUIRE(count <= 1); return count==1;
}
static BOOL Candidate(NSString *key) {
    return Defined(key) && ![domain[@"applications"] containsObject:key] && ![domain[@"searchFavorites"] containsObject:key];
}
static void Drop(NSString *key) {
    NSMutableArray *remaining = [NSMutableArray array];
    for (NSDictionary *r in domain[@"customActions"]) if (![r[@"id"] isEqual:key]) [remaining addObject:r];
    domain[@"customActions"]=remaining;
}
static NSDictionary *App(NSString *bundle) {
    return @{@"bundle":bundle,@"name":bundle,@"containers":@[@{@"container":@"d",@"name":@"Default",@"isDefault":@YES},
        @{@"container":@"x",@"name":@"Other",@"isDefault":@NO}]};
}
int main(void) { @autoreleasepool {
    writes=[NSMutableArray array]; events=[NSMutableArray array]; input=@{};
    NSArray *all=@[App(@"books"),App(@"chat")]; catalogInput=all;
    NSString *mine=PXVirtualIdentifier(@"books",@"x"), *chat=PXVirtualIdentifier(@"chat",@"d");
    NSArray *keep=@[@"normal",chat,@"px.custom.foreign",@"end"];
    NSArray *plus=[keep arrayByAddingObject:mine];
    NSDictionary *foreign=@{@"id":@"px.custom.foreign",@"title":@"saved",@"kind":@"group"};
    domain=[@{@"applications":keep,@"customActions":@[foreign],@"searchFavorites":@[@"favorite"]} mutableCopy];
    Run(); REQUIRE(Candidate(mine) && Defined(chat) && [domain[@"applications"] isEqual:keep]);
    REQUIRE(![writes containsObject:@"applications"] && events.count==2 && attempts==4);
    NSArray *initialKeys = @[@"customActions", @"applicationNames", @"shortcutSymbols"];
    REQUIRE([writes isEqual:initialKeys]);
    REQUIRE([domain[@"customActions"][1][@"id"] isEqual:PXVirtualIdentifier(@"books",@"d")]);
    REQUIRE([domain[@"customActions"][2][@"id"] isEqual:mine]);
    REQUIRE([domain[@"customActions"][3][@"id"] isEqual:chat]);
    REQUIRE([events.firstObject isEqual:PXPXDockNotification]);
    REQUIRE([events.lastObject isEqual:[NSString stringWithUTF8String:PXClonePickerUpdated]]);
    Run(); REQUIRE(!writes.count && !events.count && attempts==4);
    domain[@"applications"]=plus; Run(); REQUIRE(!Candidate(mine) && !writes.count);
    domain[@"applications"]=keep; Drop(mine); Run(); REQUIRE(Candidate(mine) && [domain[@"applications"] isEqual:keep]);
    REQUIRE(![writes containsObject:@"applications"] && events.count==2);
    [PXMap() removeAllObjects]; Run(); REQUIRE(Candidate(mine) && !writes.count && !events.count);
    domain[@"applications"]=plus;
    NSDictionary *off=@{@"books#x":@"first"};
    input=@{@"CXSelectionResets":off,@"CXHiddenItems":@[@"books#x"]};
    Run(); REQUIRE(!Defined(mine) && [domain[@"applications"] isEqual:keep]);
    REQUIRE(!PXCloneIsVirtualIdentifier(mine) && PXCloneIsVirtualIdentifier(chat));
    input=@{@"CXSelectionResets":off}; Run(); REQUIRE(Candidate(mine));
    domain[@"applications"]=plus; Run(); REQUIRE([domain[@"applications"] isEqual:plus] && !writes.count);
    input=@{@"CXSelectionResets":@{@"books#x":@"coalesced"}};
    Run(); REQUIRE(Candidate(mine) && [domain[@"applications"] isEqual:keep]);
    domain[@"applications"]=plus; Run(); REQUIRE([domain[@"applications"] isEqual:plus] && !writes.count);
    domain[@"applications"]=keep; domain[@"searchFavorites"]=@[mine]; Run();
    REQUIRE(Defined(mine) && !Candidate(mine) && !writes.count);
    input=@{@"CXHiddenItems":@[@"books#x"],@"CXSelectionResets":@{@"books#x":@"third"}};
    Run(); REQUIRE(Defined(mine) && !PXCloneIsVirtualIdentifier(mine));
    REQUIRE([domain[@"searchFavorites"] isEqual:@[mine]]);
    domain[@"searchFavorites"]=@[]; Drop(mine); input=@{};
    catalogInput=@[]; Run(); REQUIRE(!writes.count && !events.count);
    catalogInput=all; loaded=NO; Run(); REQUIRE(!writes.count && !events.count); loaded=YES;
    catalogInput=@[App(@"books")]; Run(); REQUIRE([domain[@"applications"] isEqual:keep] && Defined(chat));
    REQUIRE([domain[@"customActions"][0] isEqual:foreign]);
    // One missing container, not an entire missing app. No OFF was recorded.
    NSMutableDictionary *partial=[App(@"books") mutableCopy];
    partial[@"containers"]=@[partial[@"containers"][0],@{@"container":@"z",@"name":@"Third"}];
    catalogInput=@[partial,App(@"chat")]; domain[@"applications"]=plus;
    Run(); REQUIRE(Defined(mine) && [domain[@"applications"] isEqual:plus]);
    REQUIRE(![writes containsObject:@"applications"]);
    catalogInput=all; Drop(mine); conflict=2; Run();
    REQUIRE(!writes.count && !events.count && [domain[@"applications"] isEqual:@[@"external"]]);
    conflict=0; Run(); REQUIRE(Candidate(mine) && [domain[@"applications"] isEqual:@[@"external"]]);
    Drop(mine); conflict=3; Run();
    REQUIRE([writes isEqual:@[@"customActions"]] && !events.count && !Defined(mine));
    REQUIRE([domain[@"customActions"][0][@"id"] isEqual:@"external-after-write"]);
    conflict=0; Run(); REQUIRE(Candidate(mine) && events.count==2);
    REQUIRE([domain[@"customActions"][0][@"id"] isEqual:@"external-after-write"]);
    domain[@"customActions"]=@[@{@"id":mine,@"type":@"user"}]; Run();
    REQUIRE(!writes.count && !events.count);
    domain[@"customActions"]=@[@42]; Run(); REQUIRE(!writes.count && !events.count);
    puts("MENU_OK manual-minus reload favorites off-on coalesced order conflict corrupt");
} return 0; }
