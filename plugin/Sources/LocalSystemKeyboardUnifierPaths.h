#pragma once

#import <Foundation/Foundation.h>
#import <sys/stat.h>
#import <dispatch/dispatch.h>
#include <errno.h>
#ifdef THEOS_PACKAGE_SCHEME_ROOTHIDE
#import <roothide.h>
#else
#import <rootless.h>
#endif

static inline NSString *local_systemkeyboardunifier_resourcePath(NSString *rootfsPath) {
#ifdef THEOS_PACKAGE_SCHEME_ROOTHIDE
    return jbroot(rootfsPath);
#else
    return ROOT_PATH_NS_VAR(rootfsPath);
#endif
}

static NSString * const LocalSystemKeyboardUnifierPreferenceRelative = @"var/mobile/Library/Preferences/com.local.systemkeyboardunifier.plist";
static NSString * const LocalSystemKeyboardUnifierAppGroupRoot = @"/var/mobile/Containers/Shared/AppGroup";

static inline BOOL local_systemkeyboardunifier_regularFile(NSString *path) {
    struct stat st;
    return path.length && lstat(path.fileSystemRepresentation, &st) == 0 &&
           S_ISREG(st.st_mode) && st.st_nlink == 1 && st.st_size > 0 && st.st_size <= 65536;
}

static inline NSDictionary *local_systemkeyboardunifier_readPlist(NSString *path) {
    if (!local_systemkeyboardunifier_regularFile(path)) return nil;
    id value = [NSDictionary dictionaryWithContentsOfFile:path];
    return [value isKindOfClass:NSDictionary.class] ? value : nil;
}

static inline BOOL local_systemkeyboardunifier_sameFile(NSString *a, NSString *b) {
    struct stat x, y;
    return a.length && b.length &&
        lstat(a.fileSystemRepresentation, &x) == 0 &&
        lstat(b.fileSystemRepresentation, &y) == 0 &&
        x.st_dev == y.st_dev && x.st_ino == y.st_ino;
}

static inline NSString *local_systemkeyboardunifier_canonicalFile(NSString *path) {
    NSString *parent = [path.stringByDeletingLastPathComponent stringByResolvingSymlinksInPath].stringByStandardizingPath;
    return [parent stringByAppendingPathComponent:path.lastPathComponent];
}

static inline NSString *local_systemkeyboardunifier_findRoot(void) {
#ifdef THEOS_PACKAGE_SCHEME_ROOTHIDE
        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *mapped = [jbroot(@"/") stringByStandardizingPath];
        struct stat mappedStat;
        if ([mapped.stringByDeletingLastPathComponent isEqualToString:LocalSystemKeyboardUnifierAppGroupRoot] &&
            [mapped.lastPathComponent hasPrefix:@".jbroot-"] &&
            mapped.lastPathComponent.length > @".jbroot-".length &&
            lstat(mapped.fileSystemRepresentation, &mappedStat) == 0 && S_ISDIR(mappedStat.st_mode)) {
            return [mapped copy];
        }
        NSMutableArray<NSDictionary *> *ranked = [NSMutableArray array];
        BOOL foundHiddenRoot = NO;
        for (NSString *name in [fm contentsOfDirectoryAtPath:LocalSystemKeyboardUnifierAppGroupRoot error:nil]) {
            if (![name hasPrefix:@".jbroot-"] || name.length <= @".jbroot-".length) continue;
            NSString *root = [LocalSystemKeyboardUnifierAppGroupRoot stringByAppendingPathComponent:name];
            struct stat st;
            if (lstat(root.fileSystemRepresentation, &st) != 0 || !S_ISDIR(st.st_mode)) continue;
            foundHiddenRoot = YES;
            NSArray<NSString *> *modulePaths = @[
                @"Library/MobileSubstrate/DynamicLibraries/LocalSystemKeyboardUnifier.dylib",
                @".jbroot/Library/MobileSubstrate/DynamicLibraries/LocalSystemKeyboardUnifier.dylib",
                @"usr/lib/TweakInject/LocalSystemKeyboardUnifier.dylib",
                @".jbroot/usr/lib/TweakInject/LocalSystemKeyboardUnifier.dylib"
            ];
            BOOL hasPlugin = NO;
            for (NSString *relative in modulePaths) {
                if ([fm fileExistsAtPath:[root stringByAppendingPathComponent:relative]]) {
                    hasPlugin = YES; break;
                }
            }
            BOOL hasSubstrate = [fm fileExistsAtPath:[root stringByAppendingPathComponent:@"Library/MobileSubstrate"]] ||
                [fm fileExistsAtPath:[root stringByAppendingPathComponent:@".jbroot/Library/MobileSubstrate"]];
            BOOL hasLib = [fm fileExistsAtPath:[root stringByAppendingPathComponent:@"usr/lib"]] ||
                [fm fileExistsAtPath:[root stringByAppendingPathComponent:@".jbroot/usr/lib"]];
            NSInteger score = hasPlugin ? 3 : (hasSubstrate ? 2 : (hasLib ? 1 : 0));
            if (!score) continue;
            NSDate *date = [fm attributesOfItemAtPath:root error:nil][NSFileModificationDate] ?: NSDate.distantPast;
            [ranked addObject:@{ @"root": root, @"score": @(score), @"date": date }];
        }
        [ranked sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            NSComparisonResult byScore = [b[@"score"] compare:a[@"score"]];
            if (byScore != NSOrderedSame) return byScore;
            NSComparisonResult byDate = [b[@"date"] compare:a[@"date"]];
            return byDate != NSOrderedSame ? byDate : [a[@"root"] compare:b[@"root"]];
        }];
        NSString *cached = [ranked.firstObject[@"root"] copy];
        if (!cached.length && !foundHiddenRoot) {
            BOOL directory=NO;
            if([fm fileExistsAtPath:@"/var/jb" isDirectory:&directory] && directory)
                cached=@"/var/jb";
        }
        return cached;

#else
    return nil;
#endif
}

#include "LocalSystemKeyboardUnifierRecovery.h"
static inline NSString *LKUResolveRoot(BOOL invalidate) {
    static NSString *cached;
    static NSTimeInterval next;
    static NSObject *lock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ lock=[NSObject new]; });
    @synchronized(lock) {
        if (invalidate) { cached=nil; next=0; return nil; }
        if (cached.length) {
            struct stat live;
            if (!lstat(cached.fileSystemRepresentation,&live) && S_ISDIR(live.st_mode)) return cached;
            cached=nil;
        }
        NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
        if (!LKUCanResolve(now,next)) return nil;
        next=now+0.15;
        NSString *candidate=local_systemkeyboardunifier_findRoot();
        if (!candidate.length) return nil;
        NSString *base=[LocalSystemKeyboardUnifierAppGroupRoot stringByResolvingSymlinksInPath].stringByStandardizingPath;
        NSString *real=[candidate stringByResolvingSymlinksInPath].stringByStandardizingPath;
        if (![real.stringByDeletingLastPathComponent isEqualToString:base] ||
            ![real.lastPathComponent hasPrefix:@".jbroot-"] || real.lastPathComponent.length<=@".jbroot-".length) return nil;
        cached=[candidate copy];
        return cached;
    }
}

static inline NSString *local_systemkeyboardunifier_hiddenRoot(void) { return LKUResolveRoot(NO); }
static inline NSString *local_systemkeyboardunifier_preferencesPath(void) {
#ifdef THEOS_PACKAGE_SCHEME_ROOTHIDE
    NSString *root = local_systemkeyboardunifier_hiddenRoot();
    if (!root.length) return nil; // Never silently write the real mobile preferences.
    return [root stringByAppendingPathComponent:LocalSystemKeyboardUnifierPreferenceRelative];
#else
    // This project never writes a real-var fallback, including accidentally wrong schemes.
    return @"/var/jb/var/mobile/Library/Preferences/com.local.systemkeyboardunifier.plist";
#endif
}

static inline BOOL LKUCheckedFile(NSString *path,BOOL diagnostic) {
    if (!path.length) return NO;
    struct stat st;
    if (lstat(path.fileSystemRepresentation, &st) == 0) {
        if (!S_ISREG(st.st_mode) || st.st_nlink != 1) return NO;
    } else if (errno != ENOENT) {
        return NO;
    }
#ifdef THEOS_PACKAGE_SCHEME_ROOTHIDE
    NSString *root = local_systemkeyboardunifier_hiddenRoot();
    NSString *expected=[root stringByAppendingPathComponent:LocalSystemKeyboardUnifierPreferenceRelative];
    if(diagnostic) expected=[expected.stringByDeletingLastPathComponent stringByAppendingPathComponent:@"com.local.systemkeyboardunifier.diagnostics019.plist"];
    if (!root.length || ![path isEqualToString:expected]) return NO;
    NSString *canonicalBase = [LocalSystemKeyboardUnifierAppGroupRoot stringByResolvingSymlinksInPath].stringByStandardizingPath;
    NSString *realRoot = [root stringByResolvingSymlinksInPath].stringByStandardizingPath;
    NSString *parent = [path.stringByDeletingLastPathComponent stringByResolvingSymlinksInPath].stringByStandardizingPath;
    if (root.length == 0) return NO;
    if([root isEqualToString:@"/var/jb"]) {
        // A compatibility alias may resolve only inside a verified current hidden root.
        if (![realRoot.stringByDeletingLastPathComponent isEqualToString:canonicalBase] ||
            ![realRoot.lastPathComponent hasPrefix:@".jbroot-"]) return NO;
    }
    return [realRoot.stringByDeletingLastPathComponent isEqualToString:canonicalBase] &&
           [realRoot.lastPathComponent hasPrefix:@".jbroot-"] &&
           realRoot.lastPathComponent.length > @".jbroot-".length &&
           [parent hasPrefix:[realRoot stringByAppendingString:@"/"]];
#else
    return YES;
#endif
}

static inline BOOL local_systemkeyboardunifier_writablePreferencePath(NSString *path) {
    return LKUCheckedFile(path,NO);
}

// Explicit one-time migration only; never run this in an injected process constructor.
static inline BOOL local_systemkeyboardunifier_migratePreferences(NSError **error) {
#ifdef THEOS_PACKAGE_SCHEME_ROOTHIDE
    NSString *target = local_systemkeyboardunifier_preferencesPath();
    if (!local_systemkeyboardunifier_writablePreferencePath(target)) {
        if (error) *error = [NSError errorWithDomain:@"com.local.systemkeyboardunifier" code:1
            userInfo:@{NSLocalizedDescriptionKey: @"未找到当前隐根，未写入真实偏好目录"}];
        return NO;
    }
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableArray<NSString *> *sources = [NSMutableArray array];
    for (NSString *name in [fm contentsOfDirectoryAtPath:LocalSystemKeyboardUnifierAppGroupRoot error:nil]) {
        if (![name hasPrefix:@".jbroot-"]) continue;
        NSString *root = [LocalSystemKeyboardUnifierAppGroupRoot stringByAppendingPathComponent:name];
        struct stat st;
        if (lstat(root.fileSystemRepresentation, &st) == 0 && S_ISDIR(st.st_mode))
            [sources addObject:[root stringByAppendingPathComponent:LocalSystemKeyboardUnifierPreferenceRelative]];
    }
    [sources addObject:@"/var/jb/var/mobile/Library/Preferences/com.local.systemkeyboardunifier.plist"];
    [sources addObject:@"/var/mobile/Library/Preferences/com.local.systemkeyboardunifier.plist"];
    [sources addObject:target];
    NSString *winner = nil;
    NSDate *newest = NSDate.distantPast;
    NSMutableDictionary *snapshots = [NSMutableDictionary dictionary];
    for (NSString *candidate in sources) {
        NSDictionary *values = local_systemkeyboardunifier_readPlist(candidate);
        if (!values) continue;
        struct stat sourceStat;
        if (lstat(candidate.fileSystemRepresentation, &sourceStat) != 0) continue;
        NSDate *date = [fm attributesOfItemAtPath:candidate error:nil][NSFileModificationDate] ?: NSDate.distantPast;
        snapshots[candidate] = @{ @"values": values, @"date": date,
            @"device": @((unsigned long long)sourceStat.st_dev),
            @"inode": @((unsigned long long)sourceStat.st_ino),
            @"size": @((unsigned long long)sourceStat.st_size) };
        if (!winner || [date compare:newest] == NSOrderedDescending ||
            ([date compare:newest] == NSOrderedSame && [candidate isEqualToString:target])) {
            winner = candidate; newest = date;
        }
    }
    if (!winner) return YES;
    NSDictionary *desired = snapshots[winner][@"values"];
    if (![local_systemkeyboardunifier_readPlist(winner) isEqual:desired]) return NO;
    if (![winner isEqualToString:target]) {
        if (![fm createDirectoryAtPath:target.stringByDeletingLastPathComponent
                 withIntermediateDirectories:YES attributes:nil error:error] ||
            !local_systemkeyboardunifier_writablePreferencePath(target)) return NO;
        if (![desired writeToFile:target atomically:YES]) {
            if (error) *error = [NSError errorWithDomain:@"com.local.systemkeyboardunifier" code:2
                userInfo:@{NSLocalizedDescriptionKey: @"旧配置迁移失败，原文件已保留"}];
            return NO;
        }
    }
    if (![local_systemkeyboardunifier_readPlist(target) isEqual:desired]) return NO;
    BOOL cleaned = YES;
    for (NSString *candidate in snapshots) {
        if ([candidate isEqualToString:target] ||
            [local_systemkeyboardunifier_canonicalFile(candidate) isEqualToString:local_systemkeyboardunifier_canonicalFile(target)] ||
            local_systemkeyboardunifier_sameFile(candidate, target)) continue;
        NSDictionary *now = local_systemkeyboardunifier_readPlist(candidate);
        NSDate *date = [fm attributesOfItemAtPath:candidate error:nil][NSFileModificationDate];
        struct stat currentStat;
        if (lstat(candidate.fileSystemRepresentation, &currentStat) != 0 ||
            ![now isEqual:snapshots[candidate][@"values"]] ||
            ![date isEqual:snapshots[candidate][@"date"]] ||
            (unsigned long long)currentStat.st_dev != [snapshots[candidate][@"device"] unsignedLongLongValue] ||
            (unsigned long long)currentStat.st_ino != [snapshots[candidate][@"inode"] unsignedLongLongValue] ||
            (unsigned long long)currentStat.st_size != [snapshots[candidate][@"size"] unsignedLongLongValue]) {
            cleaned = NO; continue;
        }
        NSError *removeError = nil;
        if (![fm removeItemAtPath:candidate error:&removeError]) {
            cleaned = NO;
            if (error) *error = removeError;
        }
    }
    if (!cleaned && error && !*error) *error = [NSError errorWithDomain:@"com.local.systemkeyboardunifier" code:4
        userInfo:@{NSLocalizedDescriptionKey: @"旧配置未全部清理，原文件已保留"}];
    return cleaned;
#else
    (void)error;
    return YES;
#endif
}
