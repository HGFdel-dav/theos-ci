// CI macOS Foundation fixture. Production STPaths implementation; actual
// filesystem in a fresh temp directory. Never uses a user's real preferences.
#define ST_PATHS_TESTING 1
#define ST_PATHS_IMPLEMENTATION 1
#import "STPaths.h"
#include <assert.h>
static void directory(NSString *p){assert([NSFileManager.defaultManager createDirectoryAtPath:p withIntermediateDirectories:YES attributes:nil error:NULL]);}
static void file(NSString *p,NSData *b){directory(p.stringByDeletingLastPathComponent);assert([b writeToFile:p atomically:YES]);chmod(p.fileSystemRepresentation,0600);}
int main(int argc,char **argv) {
    @autoreleasepool {
        assert(argc==2);NSString *mode=@(argv[1]);
        NSString *temp=[NSTemporaryDirectory() stringByAppendingPathComponent:[@"swaptune-native-" stringByAppendingString:NSUUID.UUID.UUIDString]];
        directory(temp);temp=[NSString stringWithUTF8String:realpath(temp.fileSystemRepresentation,NULL)];
        NSString *base=[temp stringByAppendingPathComponent:@"roots"],*current=[base stringByAppendingPathComponent:@".jbroot-current"],*old=[base stringByAppendingPathComponent:@".jbroot-old"];
        NSString *pref=[current stringByAppendingPathComponent:@"var/mobile/Library/Preferences"];
        if([mode isEqual:@"failed_cache"]||[mode isEqual:@"no_root_missing_image"]) {
            directory(base);
            NSString *missing=[mode isEqual:@"no_root_missing_image"]?[base stringByAppendingPathComponent:@"missing.bundle/SwapTunePrefs"]:nil;
            STPathsTestingConfigure(@[base],[temp stringByAppendingPathComponent:@"absent"],missing);
            assert(STPathsPreferencesDirectory()==nil);
            if([mode isEqual:@"no_root_missing_image"]) {
                assert(STPathsReadObject(ST_SETTINGS_LEAF,NULL)==nil);
                assert(STPathsResolutionError()!=nil);
                assert(![NSFileManager.defaultManager fileExistsAtPath:[base stringByAppendingPathComponent:@"missing.bundle"]]);
            }
            file([current stringByAppendingPathComponent:@"usr/bin/swaptune"],[NSData data]);
            assert(STPathsPreferencesDirectory()==nil);assert(![NSFileManager.defaultManager fileExistsAtPath:pref]);
        } else {
            file([current stringByAppendingPathComponent:@"usr/bin/swaptune"],[NSData data]);
            STPathsTestingConfigure(@[base],[temp stringByAppendingPathComponent:@"absent"],[current stringByAppendingPathComponent:@"usr/bin/swaptune"]);
            NSString *alias=[current stringByAppendingPathComponent:@"usr/bin/.jbroot"];
            if([mode isEqual:@"save_broken_alias"])
                assert(symlink([temp stringByAppendingPathComponent:@"missing-target"].fileSystemRepresentation,alias.fileSystemRepresentation)==0);
            assert(STPathsCanonical(alias)==nil); // Both missing and dangling aliases are normal candidates.
            if([mode isEqual:@"unsafe_parent"]) {
                directory([current stringByAppendingPathComponent:@"var/mobile/Library"]);
                NSString *foreign=[temp stringByAppendingPathComponent:@"foreign"];directory(foreign);
                assert(!symlink(foreign.fileSystemRepresentation,pref.fileSystemRepresentation));
                assert(STPathsPreferencesDirectory()==nil);
                BOOL changed=NO;assert(!STPathsUpdateObject(ST_SETTINGS_LEAF,^id(id prior){(void)prior;return @{@"tuning_enabled":@YES};},&changed,NULL));
                assert([NSFileManager.defaultManager contentsOfDirectoryAtPath:foreign error:NULL].count==0);
            } else {
                assert([STPathsPreferencesDirectory() isEqual:pref]);
                assert(![NSFileManager.defaultManager fileExistsAtPath:pref]); // resolving is pure
                if([mode isEqual:@"migrate"]) {
                    NSString *legacy=[old stringByAppendingPathComponent:@"var/mobile/Library/Preferences/dev.pear.swaptune.settings.json"];
                    file(legacy,[NSJSONSerialization dataWithJSONObject:@{@"capacity_mb":@640,@"tuning_enabled":@YES,@"targets":@{@"untrusted":@1}} options:0 error:NULL]);
                    BOOL changed=NO;NSError *error=nil;
                    NSData *before=[NSData dataWithContentsOfFile:legacy];
                    assert(!STPathsUpdateObject(ST_SETTINGS_LEAF,^id(id prior){(void)prior;assert(!"legacy cleanup must block before user transform");return nil;},&changed,&error));
                    assert(!changed&&error);assert([[NSData dataWithContentsOfFile:legacy] isEqual:before]);
                    assert(STPathsReadObject(ST_SETTINGS_LEAF,NULL)==nil);
                } else if([mode isEqual:@"cancel"]) {
                    BOOL changed=YES;__block BOOL called=NO;NSError *error=nil;
                    assert(STPathsUpdateObject(ST_SETTINGS_LEAF,^id(id prior){(void)prior;called=YES;return nil;},&changed,&error));
                    assert(called&&!changed&&!error);
                    assert(STPathsReadObject(ST_SETTINGS_LEAF,NULL)==nil);
                    assert(![NSFileManager.defaultManager fileExistsAtPath:[pref stringByAppendingPathComponent:ST_SETTINGS_LEAF]]);
                } else if([mode isEqual:@"save"]||[mode isEqual:@"save_broken_alias"]) {
                    BOOL changed=NO;assert(STPathsUpdateObject(ST_SETTINGS_LEAF,^id(id prior){(void)prior;return @{@"tuning_enabled":@YES,@"capacity_mb":@640};},&changed,NULL));assert(changed);
                    id read=STPathsReadObject(ST_SETTINGS_LEAF,NULL);assert(STPathsStrictBoolean(read[@"tuning_enabled"]));assert([read[@"tuning_enabled"] boolValue]);
                    assert(STPathsUpdateObject(ST_SETTINGS_LEAF,^id(id prior){NSMutableDictionary *next=[prior mutableCopy];next[@"tuning_enabled"]=@NO;return next;},&changed,NULL));
                    assert(![STPathsReadObject(ST_SETTINGS_LEAF,NULL)[@"tuning_enabled"] boolValue]);
                } else if([mode isEqual:@"bad_current"]) {
                    NSString *dest=[pref stringByAppendingPathComponent:ST_SETTINGS_LEAF];NSData *bad=[@"not-a-plist" dataUsingEncoding:NSUTF8StringEncoding];file(dest,bad);
                    NSString *legacy=[old stringByAppendingPathComponent:@"var/mobile/Library/Preferences/dev.pear.swaptune.settings.json"];
                    NSData *valid=[NSJSONSerialization dataWithJSONObject:@{@"capacity_mb":@640} options:0 error:NULL];file(legacy,valid);
                    BOOL changed=NO;assert(!STPathsUpdateObject(ST_SETTINGS_LEAF,^id(id prior){(void)prior;return @{};},&changed,NULL));
                    assert([[NSData dataWithContentsOfFile:dest] isEqual:bad]&&[[NSData dataWithContentsOfFile:legacy] isEqual:valid]);
                } else if([mode isEqual:@"journal"]) {
                    NSString *dest=[pref stringByAppendingPathComponent:ST_BACKUP_LEAF];
                    NSData *record=[NSPropertyListSerialization dataWithPropertyList:@{@"schema":@3,@"boot":@{@"seconds":@1}} format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];file(dest,record);
                    NSString *legacy=[old stringByAppendingPathComponent:@"var/mobile/Library/Preferences/dev.pear.swaptune.backup.json"];
                    file(legacy,[@"{\"schema\":1}" dataUsingEncoding:NSUTF8StringEncoding]);
                    assert(!STPathsMigrate(NULL));
                    NSData *replace=[NSPropertyListSerialization dataWithPropertyList:@{@"schema":@1} format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
                    assert(!STPathsWriteDataAtomic(replace,ST_BACKUP_LEAF,NULL));
                    assert(!STPathsUpdateObject(ST_BACKUP_LEAF,^id(id prior){(void)prior;return @{@"schema":@1};},NULL,NULL));
                    assert([[NSData dataWithContentsOfFile:dest] isEqual:record]);
                } else if([mode isEqual:@"coexist"]) {
                    NSString *dest=[pref stringByAppendingPathComponent:ST_SETTINGS_LEAF];
                    NSData *currentBytes=[NSPropertyListSerialization dataWithPropertyList:@{@"capacity_mb":@256} format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];file(dest,currentBytes);
                    NSString *legacy=[old stringByAppendingPathComponent:@"var/mobile/Library/Preferences/dev.pear.swaptune.plist"];
                    NSData *legacyBytes=[NSPropertyListSerialization dataWithPropertyList:@{@"capacity_mb":@640} format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];file(legacy,legacyBytes);
                    NSDictionary *report=STPathsMigrationInventory(NULL);assert([report[@"state"] isEqual:@"blocked_preserved"]);
                    assert(!STPathsMigrate(NULL));assert([[NSData dataWithContentsOfFile:dest] isEqual:currentBytes]&&[[NSData dataWithContentsOfFile:legacy] isEqual:legacyBytes]);
                } else if([mode isEqual:@"old_type"]) {
                    NSString *legacy=[old stringByAppendingPathComponent:@"var/mobile/Library/Preferences/dev.pear.swaptune.settings.json"];
                    NSData *bad=[@"[]" dataUsingEncoding:NSUTF8StringEncoding];file(legacy,bad);BOOL changed=NO;
                    assert(!STPathsUpdateObject(ST_SETTINGS_LEAF,^id(id previous){(void)previous;assert(!"bad legacy input must not be skipped");return nil;},&changed,NULL));
                    assert(!changed&&[[NSData dataWithContentsOfFile:legacy] isEqual:bad]);
                } else if([mode isEqual:@"pending"]) {
                    BOOL changed=NO;assert(STPathsUpdateObject(ST_SETTINGS_LEAF,^id(id previous){(void)previous;return @{@"capacity_mb":@256};},&changed,NULL));
                    // Cache is already successful. New interrupted evidence must
                    // nevertheless block the next save before the transform.
                    directory([pref stringByAppendingPathComponent:@".dev.pear.swaptune.migration"]);
                    assert(!STPathsUpdateObject(ST_SETTINGS_LEAF,^id(id previous){(void)previous;assert(!"pending vault must defeat successful cache");return nil;},&changed,NULL));
                    assert(!changed&&[STPathsReadObject(ST_SETTINGS_LEAF,NULL)[@"capacity_mb"] intValue]==256);
                    assert([STPathsMigrationInventory(NULL)[@"state"] isEqual:@"blocked_preserved"]);
                } else if([mode isEqual:@"inventory"]) {
                    NSDictionary *report=STPathsMigrationInventory(NULL);
                    assert([report[@"state"] isEqual:@"current_only"]&&[report[@"complete"] boolValue]&&![report[@"writesPerformed"] boolValue]);
                    assert(![NSFileManager.defaultManager fileExistsAtPath:pref]);
                } else if([mode isEqual:@"invalid"]) {
                    BOOL changed=NO;assert(!STPathsUpdateObject(ST_SETTINGS_LEAF,^id(id prior){(void)prior;return @{@"tuning_enabled":@1};},&changed,NULL));
                    assert(STPathsReadObject(ST_SETTINGS_LEAF,NULL)==nil);
                } else assert(!"unknown case");
            }
        }
        assert([NSFileManager.defaultManager removeItemAtPath:temp error:NULL]);
        printf("NATIVE_PATH_CASE_PASS %s\n",mode.UTF8String);
    }
    return 0;
}
