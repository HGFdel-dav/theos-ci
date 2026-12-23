#import "CLXIStore.h"
#import "CLXIPaths.h"
#import <CoreFoundation/CoreFoundation.h>
#import <fcntl.h>
#import <unistd.h>
#import <sys/stat.h>
#import <errno.h>

static NSString *const CLXIDomain = @"com.wkk.copylogx.preferences";
static NSString *const CLXIName = @"com.wkk.copylogx.preferences.plist";
static void CLXIError(NSError **e, NSString *why) {
    if (e) *e = [NSError errorWithDomain:@"com.wkk.copylogx.integratedui" code:10
                               userInfo:@{NSLocalizedDescriptionKey:why}];
}

// Only read the physical file. No plist creation, replacement, or mirror writer.
// Bind the domain to the open Preferences directory inside this installation.
static NSString *CLXIFolder(void) {
    NSString *root = CLXIResolveRoot(NULL);
    if (!root.length) return nil;
    NSString *home = [[root stringByAppendingPathComponent:@"var/mobile"] stringByResolvingSymlinksInPath];
    NSString *base = home.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent;
    if (!home.isAbsolutePath || ![base.lastPathComponent hasPrefix:@".jbroot-"] ||
        ![base.lastPathComponent isEqual:root.lastPathComponent] ||
        ![home isEqual:[base stringByAppendingPathComponent:@"var/mobile"]] ||
        ![base.stringByDeletingLastPathComponent.lastPathComponent isEqual:@"AppGroup"]) return nil;
    return [home stringByAppendingPathComponent:@"Library/Preferences"];
}
static int CLXIDirectory(NSString *folder) {
    if (!folder || ![CLXIFolder() isEqual:folder]) return -1;
    int flags = O_RDONLY|O_CLOEXEC|O_DIRECTORY|O_NOFOLLOW;
    int h = open(folder.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent.fileSystemRepresentation,flags);
    if (h < 0) return -1;
    int l = openat(h,"Library",flags); close(h);
    if (l < 0) return -1;
    int d = openat(l,"Preferences",flags); close(l);
    if (d < 0) return -1;
    if (![CLXIFolder() isEqual:folder]) { close(d); return -1; }
    return d;
}
static BOOL CLXIStillCurrent(int d, NSString *target) {
    if (d < 0 || ![target.lastPathComponent isEqual:CLXIName]) return NO;
    int other = CLXIDirectory(target.stringByDeletingLastPathComponent);
    if (other < 0) return NO;
    struct stat a,b;
    BOOL ok = !fstat(d,&a) && !fstat(other,&b) && a.st_dev==b.st_dev && a.st_ino==b.st_ino;
    close(other); return ok;
}
static NSDictionary *CLXISnapshot(int d, NSString *target, NSData **snapshot) {
    if (!CLXIStillCurrent(d,target)) return nil;
    int f = openat(d,CLXIName.fileSystemRepresentation,O_RDONLY|O_CLOEXEC|O_NONBLOCK|O_NOFOLLOW);
    if (f < 0) {
        if (errno!=ENOENT) return nil;
        struct stat missing;
        if (fstatat(d,CLXIName.fileSystemRepresentation,&missing,AT_SYMLINK_NOFOLLOW)==0 || errno!=ENOENT) return nil;
        return CLXIStillCurrent(d,target) ? @{} : nil;
    }
    @try {
        struct stat st, now;
        if (fstat(f,&st) || !S_ISREG(st.st_mode) || st.st_uid!=getuid() || st.st_nlink!=1 || st.st_size<=0 || st.st_size>1048576) return nil;
        NSMutableData *data = [NSMutableData dataWithLength:(NSUInteger)st.st_size];
        NSUInteger pos = 0;
        while (pos<data.length) {
            ssize_t n = read(f,(char *)data.mutableBytes+pos,data.length-pos);
            if (n<0 && errno==EINTR) continue;
            if (n<=0) return nil;
            pos += (NSUInteger)n;
        }
        char c;
        if (read(f,&c,1)!=0 || lstat(target.fileSystemRepresentation,&now) || !S_ISREG(now.st_mode) ||
            now.st_nlink!=1 || st.st_dev!=now.st_dev || st.st_ino!=now.st_ino ||
            st.st_size!=now.st_size || st.st_mtimespec.tv_sec!=now.st_mtimespec.tv_sec ||
            st.st_mtimespec.tv_nsec!=now.st_mtimespec.tv_nsec || !CLXIStillCurrent(d,target)) return nil;
        if (snapshot) *snapshot=[data copy];
        id v = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:NULL];
        return [v isKindOfClass:NSDictionary.class] ? v : nil;
    } @finally { close(f); }
}

static NSDictionary *CLXIDisk(int d, NSString *target) {
    return CLXISnapshot(d,target,NULL);
}

// A BOOL is not interchangeable with integer 1 in a saved settings plist.
static BOOL CLXISame(id a, id b) {
    if (a==b) return YES;
    if (!a || !b || CFGetTypeID((__bridge CFTypeRef)a)!=CFGetTypeID((__bridge CFTypeRef)b)) return NO;
    if ([a isKindOfClass:NSDictionary.class]) {
        if ([a count]!=[b count]) return NO;
        for (NSString *key in a) if (!CLXISame([a objectForKey:key],[b objectForKey:key])) return NO;
        return YES;
    }
    if ([a isKindOfClass:NSArray.class]) {
        if ([a count]!=[b count]) return NO;
        for (NSUInteger i=0;i<[a count];i++) if (!CLXISame([a objectAtIndex:i],[b objectAtIndex:i])) return NO;
        return YES;
    }
    if (CFGetTypeID((__bridge CFTypeRef)a)==CFNumberGetTypeID() &&
        CFNumberIsFloatType((__bridge CFNumberRef)a)!=CFNumberIsFloatType((__bridge CFNumberRef)b)) return NO;
    return [a isEqual:b];
}

#import "CLXIPolicy.h"
#import <math.h>

// NSUserDefaults reads the author's suite. The only writer is a batch delta
// addressed to the current hidden path. Never substitute the bare app ID.
static NSDictionary *CLXIPrimary(void) {
    NSUserDefaults *suite = [[NSUserDefaults alloc] initWithSuiteName:CLXIDomain];
    if (!suite || ![suite synchronize]) return nil;
    return [suite persistentDomainForName:CLXIDomain] ?: @{};
}
static NSDictionary *CLXIWriterView(NSString *target) {
    CFStringRef key = (__bridge CFStringRef)target;
    if (!CFPreferencesSynchronize(key,kCFPreferencesCurrentUser,kCFPreferencesAnyHost)) return nil;
    return CFBridgingRelease(CFPreferencesCopyMultiple(NULL,key,kCFPreferencesCurrentUser,kCFPreferencesAnyHost));
}
static BOOL CLXIIsNumber(NSNumber *n) {
    return CFGetTypeID((__bridge CFTypeRef)n)==CFNumberGetTypeID() && isfinite(n.doubleValue);
}
static BOOL CLXIInteger(NSNumber *n, long long low, long long high) {
    return CLXIIsNumber(n) && !CFNumberIsFloatType((__bridge CFNumberRef)n) &&
        [n compare:@(low)]!=NSOrderedAscending && [n compare:@(high)]!=NSOrderedDescending;
}
static BOOL CLXISwitch(NSNumber *n) {
    return CFGetTypeID((__bridge CFTypeRef)n)==CFBooleanGetTypeID() || CLXIInteger(n,0,1);
}
static BOOL CLXIRange(NSNumber *n, double low, double high) {
    return CLXIIsNumber(n) && n.doubleValue>=low && n.doubleValue<=high;
}
static BOOL CLXIChoice(NSNumber *n, NSArray *choices) {
    return CLXIInteger(n,0,5000) && [choices containsObject:n];
}
static BOOL CLXIKnownField(NSString *key, NSNumber *n) {
    if (![key isKindOfClass:NSString.class] || ![n isKindOfClass:NSNumber.class]) return NO;
#include "CLXIFields.inc"
    return NO;
}
BOOL CLXIValidateBackup(NSDictionary *values) {
    if (![values isKindOfClass:NSDictionary.class] || !values.count || values.count>64) return NO;
    for (NSString *k in values) if (!CLXIKnownField(k,values[k])) return NO;
    return YES;
}
NSDictionary *CLXIParsePlist(NSData *data) {
    if (!data.length || data.length>1048576) return nil;
    @try {
        NSPropertyListFormat fmt=0;
        id v=[NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:&fmt error:NULL];
        if (fmt!=NSPropertyListBinaryFormat_v1_0 && fmt!=NSPropertyListXMLFormat_v1_0) return nil;
        return CLXIValidateBackup(v) ? v : nil;
    } @catch (__unused NSException *ex) { return nil; }
}
NSData *CLXIExportPlist(NSError **e) {
    NSString *folder=CLXIFolder(); int d=CLXIDirectory(folder);
    if (d<0) { CLXIError(e,@"找不到当前安装的设置目录。"); return nil; }
    @try {
        NSString *target=[folder stringByAppendingPathComponent:CLXIName];
        NSData *first=nil, *second=nil;
        NSDictionary *values=CLXISnapshot(d,target,&first);
        if (values && !values.count) { CLXIError(e,@"还没有已保存的设置。已有备份可以直接恢复。"); return nil; }
        if (!values || !CLXIValidateBackup(values) || !CLXISame(values,CLXIParsePlist(first))) {
            CLXIError(e,@"文件无法读取，或含有未识别的设置。没有导出不完整的备份。"); return nil;
        }
        if (!CLXISnapshot(d,target,&second) || ![first isEqualToData:second] || !CLXIStillCurrent(d,target)) {
            CLXIError(e,@"设置正在改变，请稍后再导出。"); return nil;
        }
        return first;
    } @catch (__unused NSException *ex) { CLXIError(e,@"读取设置失败。"); return nil; }
    @finally { close(d); }
}
BOOL CLXIReadbackMatches(NSDictionary *expected) {
    @try {
        return expected.count && CLXISame(expected,CLXIParsePlist(CLXIExportPlist(NULL))) &&
            CLXISame(expected,CLXIPrimary());
    } @catch (__unused NSException *ex) { return NO; }
}
static BOOL CLXIConfirm(int d, NSString *target, NSDictionary *expected, BOOL synced) {
    for (NSUInteger i=0;i<6;i++) {
        if (i) [NSThread sleepForTimeInterval:0.08*i];
        if (!CLXIStillCurrent(d,target)) return NO;
        NSDictionary *file=CLXIDisk(d,target), *primary=CLXIPrimary(), *path=CLXIWriterView(target);
        if (CLXICanReport(synced,CLXIStillCurrent(d,target),CLXISame(expected,file),
            CLXISame(expected,primary),CLXISame(expected,path)) && CLXISame(file,CLXIDisk(d,target))) return YES;
    }
    return NO;
}

// One batch of changed keys; an undo removes only keys introduced by this attempt.
static BOOL CLXIApply(int d, NSString *target, NSDictionary *before, NSDictionary *after,
                      NSDictionary *allowOtherPrimary, BOOL *attempted) {
    NSMutableDictionary *delta=[NSMutableDictionary dictionary];
    NSMutableArray *remove=[NSMutableArray array];
    for (NSString *key in after) if (!CLXISame(before[key],after[key])) delta[key]=after[key];
    for (NSString *key in before) if (!after[key]) [remove addObject:key];
    if (!CLXIStillCurrent(d,target) || (!allowOtherPrimary && remove.count)) return NO;
    NSDictionary *live=CLXIPrimary();
    if (!live || (!CLXISame(live,before) && !CLXISame(live,allowOtherPrimary)) ||
        !CLXISame(before,CLXIWriterView(target)) || !CLXISame(before,CLXIDisk(d,target))) return NO;
    CFStringRef path=(__bridge CFStringRef)target;
    if (attempted) *attempted=YES;
    CFPreferencesSetMultiple((__bridge CFDictionaryRef)delta,(__bridge CFArrayRef)remove,
                             path,kCFPreferencesCurrentUser,kCFPreferencesAnyHost);
    return CFPreferencesSynchronize(path,kCFPreferencesCurrentUser,kCFPreferencesAnyHost);
}
static NSDictionary *CLXICommitAt(int d, NSString *target, NSDictionary *changes, BOOL *restart, NSError **e) {
    NSDictionary *old=CLXIDisk(d,target);
    if (!old) { CLXIError(e,@"当前设置无法安全读取，未写入。"); return nil; }
    NSDictionary *primary=CLXIPrimary(), *writer=CLXIWriterView(target);
    CLXIStart start=CLXIClassify(YES,CLXIValidateBackup(changes) && (!old.count || CLXIValidateBackup(old)),
        CLXIStillCurrent(d,target),old!=nil,old.count==0,CLXISame(old,primary),
        CLXISame(old,writer),CLXISame(old,CLXIDisk(d,target)));
    if (start==CLXIStop) {
        CLXIError(e,@"无法核对 CopylogX 的设置位置或格式，未写入。"); return nil;
    }
    NSMutableDictionary *merged=start==CLXIFirst ? [NSMutableDictionary dictionary] : [old mutableCopy];
    [merged addEntriesFromDictionary:changes];
    NSString *limit=@"MaximumHistoryCount";
    if (changes[limit] && old[limit] && CLXIKeepHigherLimit([changes[limit] longLongValue],[old[limit] longLongValue]))
        merged[limit]=old[limit];
    NSDictionary *next=[merged copy];
    NSData *encoded=[NSPropertyListSerialization dataWithPropertyList:next format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
    if (!encoded.length || encoded.length>1048576 || !CLXIValidateBackup(next) || !CLXISame(next,
        [NSPropertyListSerialization propertyListWithData:encoded options:NSPropertyListImmutable format:NULL error:NULL])) {
        CLXIError(e,@"合并后设置过大或格式不兼容，未写入。"); return nil;
    }
    if (restart) *restart=[old[@"FineGrainedClipboardEnabled"] boolValue]!=[next[@"FineGrainedClipboardEnabled"] boolValue];
    if (CLXISame(old,next)) {
        if (CLXIConfirm(d,target,next,YES)) return next;
        CLXIError(e,@"设置在核对时已变化，未写入。"); return nil;
    }
    BOOL attempted=NO, synced=CLXIApply(d,target,old,next,nil,&attempted);
    if (!attempted) { CLXIError(e,@"写入前设置发生变化，已停止，未覆盖。"); return nil; }
    if (synced && CLXIConfirm(d,target,next,synced)) return next;
    // No blind retry and no rollback if another writer has changed any key.
    BOOL reverted=NO;
    if (CLXIStillCurrent(d,target)) {
        NSDictionary *current=CLXIPrimary();
        if (CLXICanUndo(attempted,CLXIStillCurrent(d,target),CLXISame(CLXIDisk(d,target),next),
            CLXISame(CLXIWriterView(target),next),CLXISame(current,old)||CLXISame(current,next))) {
            reverted=CLXIApply(d,target,next,old,old,NULL) && CLXIConfirm(d,target,old,YES);
        }
    }
    CLXIError(e,reverted ? @"同步或核对失败，已核对并恢复操作前的设置。" :
        @"无法确认保存结果，已停止写入。请先返回 CopylogX 核对，不要重复导入。");
    return nil;
}
NSDictionary *CLXICommitSettings(NSDictionary *changes, BOOL *restart, NSError **e) {
    if ([NSThread isMainThread] || !CLXIValidateBackup(changes)) {
        CLXIError(e,@"设置验证失败，未写入。"); return nil;
    }
    NSString *folder=CLXIFolder(); int d=CLXIDirectory(folder);
    if (d<0) { CLXIError(e,@"无法确认当前 CopylogX 设置目录，未写入。"); return nil; }
    @try { return CLXICommitAt(d,[folder stringByAppendingPathComponent:CLXIName],changes,restart,e); }
    @catch (__unused NSException *exception) { CLXIError(e,@"系统保存中断，结果待核对。请勿重复导入。"); return nil; }
    @finally { close(d); }
}
