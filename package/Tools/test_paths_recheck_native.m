// Actual Foundation/filesystem regression for a successful save followed by
// late legacy input. Only temporary roots; no user's preferences or CF sync.
#define ST_PATHS_TESTING 1
#define ST_PATHS_IMPLEMENTATION 1
#import "STPaths.h"
#include <stdio.h>
#include <stdlib.h>
#include <sys/stat.h>
static const char *caseName="arguments";
static unsigned checks;
static void must(BOOL condition,const char *label) {
    checks++;
    if(!condition){fprintf(stderr,"PATHS_RECHECK_FAIL %s %s\n",caseName,label);abort();}
}
static void directory(NSString *path) {
    must([NSFileManager.defaultManager createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:NULL],"create-temp-directory");
}
static void file(NSString *path,NSData *bytes) {
    directory(path.stringByDeletingLastPathComponent);
    must([bytes writeToFile:path atomically:YES],"create-temp-file");
    must(chmod(path.fileSystemRepresentation,0600)==0,"temp-file-mode");
}
static NSData *plist(id object) {
    NSData *bytes=[NSPropertyListSerialization dataWithPropertyList:object format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
    must(bytes!=nil,"encode-plist");return bytes;
}
static NSData *json(id object) {
    NSData *bytes=[NSJSONSerialization dataWithJSONObject:object options:0 error:NULL];
    must(bytes!=nil,"encode-json");return bytes;
}
static NSDictionary *snapshot(NSArray<NSString *> *paths) {
    NSMutableDictionary *result=[NSMutableDictionary dictionary];
    for(NSString *path in paths) {
        struct stat info;
        if(lstat(path.fileSystemRepresentation,&info)) {
            must(errno==ENOENT,"snapshot-absence");result[path]=NSNull.null;continue;
        }
        must(S_ISREG(info.st_mode),"snapshot-regular");
        NSData *bytes=[NSData dataWithContentsOfFile:path];must(bytes!=nil,"snapshot-readable");
        result[path]=@{ @"bytes":bytes,@"stamp":[NSData dataWithBytes:&info length:sizeof(info)] };
    }
    return result;
}
static void unchanged(NSDictionary *expected) {
    for(NSString *path in expected) {
        id saved=expected[path];struct stat actual;
        if(saved==NSNull.null){must(lstat(path.fileSystemRepresentation,&actual)<0&&errno==ENOENT,"absent-file-not-created");continue;}
        struct stat before;NSData *stamp=saved[@"stamp"];[stamp getBytes:&before length:sizeof(before)];
        must(lstat(path.fileSystemRepresentation,&actual)==0&&STPathsCStamp(actual,before),"file-identity-stamp-unchanged");
        must([[NSData dataWithContentsOfFile:path] isEqual:saved[@"bytes"]],"file-bytes-unchanged");
    }
}
static BOOL saveCapacity(int capacity,BOOL *changed,NSError **error) {
    return STPathsUpdateObject(ST_SETTINGS_LEAF,^id(id previous){
        NSMutableDictionary *next=[previous isKindOfClass:NSDictionary.class]?[previous mutableCopy]:[NSMutableDictionary dictionary];
        next[@"capacity_mb"]=@(capacity);next[@"tuning_enabled"]=@NO;return next;
    },changed,error);
}
int main(int argc,char **argv) {
    @autoreleasepool {
        must(argc==2,"one-case-required");caseName=argv[1];NSString *mode=@(caseName);
        NSArray *modes=@[@"late_domain_current",@"late_domain_old",@"late_json_current",@"late_json_old",@"late_new_root",@"late_rootless",@"late_protect_json",@"late_backup_json",@"late_bad_json",@"late_bad_current",@"migrate_then_legacy",@"retry_after_remove",@"consecutive",@"nochange",@"cancel",@"read_with_legacy"];
        must([modes containsObject:mode],"known-case");
        NSString *parent=NSProcessInfo.processInfo.environment[@"ST_PATHS_RECHECK_TEMP_PARENT"];
        BOOL isDirectory=NO;
        must(parent.length>0&&[NSFileManager.defaultManager fileExistsAtPath:parent isDirectory:&isDirectory]&&isDirectory,"runner-owned-temp-parent-required");
        NSString *temp=[parent stringByAppendingPathComponent:[@"swaptune-recheck-" stringByAppendingString:NSUUID.UUID.UUIDString]];
        directory(temp);char *resolved=realpath(temp.fileSystemRepresentation,NULL);must(resolved!=NULL,"resolve-temp");temp=@(resolved);free(resolved);
        NSString *base=[temp stringByAppendingPathComponent:@"roots"],*current=[base stringByAppendingPathComponent:@".jbroot-current"],*old=[base stringByAppendingPathComponent:@".jbroot-old"],*rootless=[temp stringByAppendingPathComponent:@"rootless"];
        NSString *pref=[current stringByAppendingPathComponent:@"var/mobile/Library/Preferences"],*oldPref=[old stringByAppendingPathComponent:@"var/mobile/Library/Preferences"];
        NSString *executable=[current stringByAppendingPathComponent:@"usr/bin/swaptune"];file(executable,[NSData data]);directory(old);
        STPathsTestingConfigure(@[base],rootless,executable);
        must([STPathsPreferencesDirectory() isEqual:pref],"resolve-current-root");
        must(![NSFileManager.defaultManager fileExistsAtPath:pref],"resolution-does-not-create-prefs");
        BOOL changed=NO;NSError *error=nil;
        if([mode isEqual:@"migrate_then_legacy"]) {
            must(STPathsMigrate(&error)&&!error,"initial-empty-preflight");
        } else {
            must(saveCapacity(256,&changed,&error)&&changed&&!error,"initial-settings-save");
            must(STPathsUpdateObject(ST_PROTECT_LEAF,^id(id previous){(void)previous;return @[@"org.example.original"];},&changed,&error)&&changed&&!error,"initial-protect-save");
        }
        NSString *settings=[pref stringByAppendingPathComponent:ST_SETTINGS_LEAF],*protect=[pref stringByAppendingPathComponent:ST_PROTECT_LEAF];
        NSDictionary *before=snapshot(@[settings,protect]);
        if([mode isEqual:@"consecutive"]) {
            must(saveCapacity(640,&changed,&error)&&changed&&!error,"second-settings-save");
            must([STPathsReadObject(ST_SETTINGS_LEAF,NULL)[@"capacity_mb"] intValue]==640,"second-settings-readback");
            must(saveCapacity(768,&changed,&error)&&changed&&!error,"third-settings-save");
            must([STPathsReadObject(ST_SETTINGS_LEAF,NULL)[@"capacity_mb"] intValue]==768,"third-settings-readback");
        } else if([mode isEqual:@"nochange"]||[mode isEqual:@"cancel"]) {
            BOOL cancel=[mode isEqual:@"cancel"];
            for(NSString *leaf in @[ST_SETTINGS_LEAF,ST_PROTECT_LEAF]) {
                changed=YES;error=nil;__block BOOL called=NO;
                must(STPathsUpdateObject(leaf,^id(id previous){called=YES;return cancel?nil:[previous copy];},&changed,&error),"nochange-cancel-returns-success");
                must(called&&!changed&&!error,"nochange-cancel-no-write");unchanged(before);
            }
        } else {
            NSString *legacy=nil;
            NSData *legacyBytes=json(@{@"capacity_mb":@640});
            if([mode isEqual:@"late_domain_current"]||[mode isEqual:@"retry_after_remove"]) {
                legacy=[pref stringByAppendingPathComponent:@"dev.pear.swaptune.plist"];legacyBytes=plist(@{@"capacity_mb":@640});
            } else if([mode isEqual:@"late_domain_old"]||[mode isEqual:@"migrate_then_legacy"]) {
                legacy=[oldPref stringByAppendingPathComponent:@"dev.pear.swaptune.plist"];legacyBytes=plist(@{@"capacity_mb":@640});
            } else if([mode isEqual:@"late_json_current"]) {
                legacy=[pref stringByAppendingPathComponent:@"dev.pear.swaptune.settings.json"];
            } else if([mode isEqual:@"late_json_old"]||[mode isEqual:@"read_with_legacy"]) {
                legacy=[oldPref stringByAppendingPathComponent:@"dev.pear.swaptune.settings.json"];
            } else if([mode isEqual:@"late_new_root"]) {
                NSString *newRoot=[base stringByAppendingPathComponent:@".jbroot-new"];
                file([newRoot stringByAppendingPathComponent:@"usr/bin/swaptune"],[NSData data]);
                legacy=[[newRoot stringByAppendingPathComponent:@"var/mobile/Library/Preferences"] stringByAppendingPathComponent:ST_SETTINGS_LEAF];legacyBytes=plist(@{@"capacity_mb":@640});
            } else if([mode isEqual:@"late_rootless"]) {
                legacy=[rootless stringByAppendingPathComponent:@"var/mobile/Library/Preferences/dev.pear.swaptune.settings.json"];
            } else if([mode isEqual:@"late_protect_json"]) {
                legacy=[oldPref stringByAppendingPathComponent:@"dev.pear.swaptune.protect.json"];legacyBytes=json(@[@"org.example.legacy"]);
            } else if([mode isEqual:@"late_backup_json"]) {
                legacy=[oldPref stringByAppendingPathComponent:@"dev.pear.swaptune.backup.json"];legacyBytes=json(@{@"schema":@1});
            } else if([mode isEqual:@"late_bad_json"]) {
                legacy=[oldPref stringByAppendingPathComponent:@"dev.pear.swaptune.settings.json"];legacyBytes=[@"broken-json" dataUsingEncoding:NSUTF8StringEncoding];
            } else if([mode isEqual:@"late_bad_current"]) {
                legacy=settings;legacyBytes=[@"broken-plist" dataUsingEncoding:NSUTF8StringEncoding];
            } else must(NO,"late-mode-has-fixture");
            must(legacy!=nil,"legacy-path-required");file(legacy,legacyBytes);
            // Snapshot AFTER injecting the external test input; refusal must
            // preserve both current outputs and the new old-location input.
            NSDictionary *guarded=snapshot(@[settings,protect,legacy]);
            must([STPathsPreferencesDirectory() isEqual:pref],"root-remains-original");
            if([mode isEqual:@"read_with_legacy"]) {
                must([STPathsReadObject(ST_SETTINGS_LEAF,NULL)[@"capacity_mb"] intValue]==256,"ordinary-read-does-not-import");unchanged(guarded);
            } else {
                // A late input in ANY leaf must block BOTH ordinary save paths.
                for(NSString *leaf in @[ST_SETTINGS_LEAF,ST_PROTECT_LEAF]) {
                    changed=YES;error=nil;__block unsigned calls=0;
                    BOOL ok=STPathsUpdateObject(leaf,^id(id previous){
                        (void)previous;calls++;
                        if([leaf isEqual:ST_SETTINGS_LEAF])return @{@"capacity_mb":@512};
                        return @[@"org.example.changed"];
                    },&changed,&error);
                    must(calls==0,"transform-reached-after-late-input");
                    must(!ok&&error!=nil&&!changed,"late-input-must-block-save");unchanged(guarded);
                }
                error=nil;must(!STPathsMigrate(&error)&&error!=nil,"explicit-preflight-also-refuses-late-input");unchanged(guarded);
                if([mode isEqual:@"retry_after_remove"]) {
                    // Test owns this temporary source. Product never deletes it.
                    must([NSFileManager.defaultManager removeItemAtPath:legacy error:NULL],"test-remove-legacy");
                    must(saveCapacity(640,&changed,&error)&&changed&&!error,"retry-after-input-gone");
                    must(STPathsMigrationWarning()==nil,"stale-warning-cleared");
                    must([STPathsReadObject(ST_SETTINGS_LEAF,NULL)[@"capacity_mb"] intValue]==640,"retry-readback");
                }
            }
            must(![NSFileManager.defaultManager fileExistsAtPath:[pref stringByAppendingPathComponent:@".dev.pear.swaptune.migration"]],"no-migration-transaction-created");
        }
        must([STPathsPreferencesDirectory() isEqual:pref],"root-still-original-at-end");
        must([NSFileManager.defaultManager removeItemAtPath:temp error:NULL],"remove-test-root");
        printf("NATIVE_PATHS_RECHECK_PASS %s %u checks; TEMPORARY_ROOTS_NOT_DEVICE\n",caseName,checks);
    }
    return 0;
}
