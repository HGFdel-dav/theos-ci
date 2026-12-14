#pragma once

#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import "LocalSystemKeyboardUnifierPaths.h"

#import "LocalSystemKeyboardUnifierConstants.h"
#import "LocalSystemKeyboardUnifierSchema.h"

// The panel writes atomically. Identify that file generation without changing
// the 0.1.8 preference schema or retaining any setting values in the journal.
static inline uint64_t LKUFileGeneration(NSString *path) {
    struct stat st;
    if (!path.length || lstat(path.fileSystemRepresentation,&st) || !S_ISREG(st.st_mode) || st.st_nlink!=1) return 0;
    uint64_t n=(uint64_t)st.st_ino*UINT64_C(11400714819323198485);
    n^=(uint64_t)st.st_mtimespec.tv_sec*UINT64_C(1000000000)+(uint64_t)st.st_mtimespec.tv_nsec;
    return (n & INT64_MAX) ?: 1;
}
static inline NSDictionary *LKUStableRead(NSString *path,uint64_t *revision) {
    *revision=0;
    uint64_t before=LKUFileGeneration(path);
    NSDictionary *values=before?local_systemkeyboardunifier_readPlist(path):nil;
    if(!values || before!=LKUFileGeneration(path))return nil;
    *revision=before;
    return values;
}
static inline NSDictionary *local_systemkeyboardunifier_readPreferences(void) {
    NSString *path=local_systemkeyboardunifier_preferencesPath();
    if(!local_systemkeyboardunifier_writablePreferencePath(path)){LKUResolveRoot(YES);return @{};}
    uint64_t revision;
    NSDictionary *values=LKUStableRead(path,&revision);
    return local_systemkeyboardunifier_validPreferences(values) ? values : @{};
}

static uint64_t LKULastWrittenRevision; // only touched by the panel on its UI thread
// The PreferenceBundle is the only caller allowed to write. All changed keys share one atomic write.
static inline BOOL local_systemkeyboardunifier_writePreferences(NSDictionary *changes, NSArray *removed, NSError **error) {
    if(![changes isKindOfClass:NSDictionary.class]||![removed isKindOfClass:NSArray.class])return NO;
    for(id key in changes) {
        if(![key isKindOfClass:NSString.class]||!local_systemkeyboardunifier_validPreference(key,changes[key])) {
            if(error)*error=[NSError errorWithDomain:LocalSystemKeyboardUnifierPreferencesDomain code:10 userInfo:@{NSLocalizedDescriptionKey:@"设置类型或数值范围不合法，未保存"}];
            return NO;
        }
    }
    for(id key in removed)if(![key isKindOfClass:NSString.class]||![key length])return NO;
    NSString *path = local_systemkeyboardunifier_preferencesPath();
    if (path.length == 0 || !local_systemkeyboardunifier_writablePreferencePath(path)) {
        LKUResolveRoot(YES);
        if (error) {
            *error = [NSError errorWithDomain:LocalSystemKeyboardUnifierPreferencesDomain code:1
                                    userInfo:@{NSLocalizedDescriptionKey: @"设置目录不在当前隐根，已停止保存"}];
        }
        return NO;
    }
    NSFileManager *manager = [NSFileManager defaultManager];
    NSMutableDictionary *values;
    struct stat original;
    BOOL present=lstat(path.fileSystemRepresentation,&original)==0;
    if(!present && errno!=ENOENT)return NO;
    uint64_t previous=LKUFileGeneration(path);
    if(present && !previous)return NO;
    if (present) {
        if(!local_systemkeyboardunifier_regularFile(path)) {
            if(error)*error=[NSError errorWithDomain:LocalSystemKeyboardUnifierPreferencesDomain code:11 userInfo:@{NSLocalizedDescriptionKey:@"原设置文件异常或超出大小限制，未覆盖"}];
            return NO;
        }
        NSData *existing = [NSData dataWithContentsOfFile:path options:0 error:error];
        id decoded = existing ? [NSPropertyListSerialization propertyListWithData:existing
                         options:NSPropertyListMutableContainers format:NULL error:error] : nil;
        if (![decoded isKindOfClass:[NSDictionary class]]) {
            if (error && !*error) {
                *error = [NSError errorWithDomain:LocalSystemKeyboardUnifierPreferencesDomain code:2
                                        userInfo:@{NSLocalizedDescriptionKey: @"Preferences are not a dictionary"}];
            }
            return NO;
        }
        values = [decoded mutableCopy];
    } else {
        values = [local_systemkeyboardunifier_readPreferences() mutableCopy];
    }
    [values addEntriesFromDictionary:changes];
    for(NSString *key in removed)[values removeObjectForKey:key];
    NSString *parent = path.stringByDeletingLastPathComponent;
    if ([manager fileExistsAtPath:parent] && !local_systemkeyboardunifier_writablePreferencePath(path)) {
        if (error && !*error) *error = [NSError errorWithDomain:LocalSystemKeyboardUnifierPreferencesDomain code:4
            userInfo:@{NSLocalizedDescriptionKey: @"设置目录指向了隐根之外，已阻止写入"}];
        return NO;
    }
    if (![manager createDirectoryAtPath:parent
            withIntermediateDirectories:YES attributes:nil error:error] ||
        !local_systemkeyboardunifier_writablePreferencePath(path)) {
        return NO;
    }
    if(!local_systemkeyboardunifier_validPreferences(values)) {
        if(error)*error=[NSError errorWithDomain:LocalSystemKeyboardUnifierPreferencesDomain code:12 userInfo:@{NSLocalizedDescriptionKey:@"原配置包含无效字段，未覆盖"}];
        return NO;
    }
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:values
                         format:NSPropertyListBinaryFormat_v1_0 options:0 error:error];
    if (!data || data.length>65536) {
        if(error && !*error)*error=[NSError errorWithDomain:LocalSystemKeyboardUnifierPreferencesDomain code:13 userInfo:@{NSLocalizedDescriptionKey:@"配置过大，未写入"}];
        return NO;
    }
    if (LKUFileGeneration(path)!=previous || !local_systemkeyboardunifier_writablePreferencePath(path) ||
        ![data writeToFile:path options:NSDataWritingAtomic error:error] ||
        ![LKUStableRead(path,&LKULastWrittenRevision) isEqual:values] || LKULastWrittenRevision==previous) {
        if (error && !*error) *error = [NSError errorWithDomain:LocalSystemKeyboardUnifierPreferencesDomain code:3
            userInfo:@{NSLocalizedDescriptionKey: @"设置保存后读回失败"}];
        return NO;
    }
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
        (__bridge CFStringRef)LocalSystemKeyboardUnifierPreferencesChanged, NULL, NULL, true);
    return YES;
}

static inline BOOL local_systemkeyboardunifier_writePreference(NSString *key,id value,NSError **error) {
    if(![key isKindOfClass:NSString.class]||!key.length)return NO;
    return local_systemkeyboardunifier_writePreferences(value?@{key:value}:@{},value?@[]:@[key],error);
}
