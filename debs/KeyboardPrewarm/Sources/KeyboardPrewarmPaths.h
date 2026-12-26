#pragma once

#import <Foundation/Foundation.h>
#import <sys/stat.h>
#import <roothide.h>
#import <errno.h>

static inline NSString *kpw_two_resourcePath(NSString *rootfsPath) {
    return jbroot(rootfsPath);

}

static NSString * const KeyboardPrewarmPreferenceRelative = @"var/mobile/Library/Preferences/com.stobhk.keyboardprewarm.plist";
static NSString * const KeyboardPrewarmAppGroupRoot = @"/var/mobile/Containers/Shared/AppGroup";

static inline BOOL kpw_two_regularFile(NSString *path) {
    struct stat st;
    return path.length && lstat(path.fileSystemRepresentation, &st) == 0 &&
           S_ISREG(st.st_mode) && st.st_nlink == 1 && st.st_size > 0 && st.st_size <= 65536;
}

static inline NSDictionary *kpw_two_readPlist(NSString *path) {
    if (!kpw_two_regularFile(path)) return nil;
    id value = [NSDictionary dictionaryWithContentsOfFile:path];
    return [value isKindOfClass:NSDictionary.class] ? value : nil;
}

static inline BOOL kpw_two_sameFile(NSString *a, NSString *b) {
    struct stat x, y;
    return a.length && b.length &&
        lstat(a.fileSystemRepresentation, &x) == 0 &&
        lstat(b.fileSystemRepresentation, &y) == 0 &&
        x.st_dev == y.st_dev && x.st_ino == y.st_ino;
}

static inline NSString *kpw_two_canonicalFile(NSString *path) {
    NSString *parent = [path.stringByDeletingLastPathComponent stringByResolvingSymlinksInPath].stringByStandardizingPath;
    return [parent stringByAppendingPathComponent:path.lastPathComponent];
}

static inline NSString *kpw_two_hiddenRoot(void) {
    static NSString *cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *mapped = [jbroot(@"/") stringByStandardizingPath];
        if ([mapped hasPrefix:@"/private/var/"]) mapped = [mapped substringFromIndex:8];
        struct stat mappedStat;
        if ([mapped.stringByDeletingLastPathComponent isEqualToString:KeyboardPrewarmAppGroupRoot] &&
            [mapped.lastPathComponent hasPrefix:@".jbroot-"] &&
            mapped.lastPathComponent.length > @".jbroot-".length &&
            lstat(mapped.fileSystemRepresentation, &mappedStat) == 0 && S_ISDIR(mappedStat.st_mode)) {
            cached = [mapped copy];
            return;
        }
        NSMutableArray<NSDictionary *> *ranked = [NSMutableArray array];
        for (NSString *name in [fm contentsOfDirectoryAtPath:KeyboardPrewarmAppGroupRoot error:NULL]) {
            if (![name hasPrefix:@".jbroot-"] || name.length <= @".jbroot-".length) continue;
            NSString *root = [KeyboardPrewarmAppGroupRoot stringByAppendingPathComponent:name];
            struct stat st;
            if (lstat(root.fileSystemRepresentation, &st) != 0 || !S_ISDIR(st.st_mode)) continue;
            NSArray<NSString *> *modulePaths = @[
                @"Library/MobileSubstrate/DynamicLibraries/KeyboardPrewarm.dylib",
                @".jbroot/Library/MobileSubstrate/DynamicLibraries/KeyboardPrewarm.dylib",
                @"usr/lib/TweakInject/KeyboardPrewarm.dylib",
                @".jbroot/usr/lib/TweakInject/KeyboardPrewarm.dylib"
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
            NSDate *date = [fm attributesOfItemAtPath:root error:NULL][NSFileModificationDate] ?: NSDate.distantPast;
            [ranked addObject:@{ @"root": root, @"score": @(score), @"date": date }];
        }
        [ranked sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            NSComparisonResult byScore = [b[@"score"] compare:a[@"score"]];
            if (byScore != NSOrderedSame) return byScore;
            NSComparisonResult byDate = [b[@"date"] compare:a[@"date"]];
            return byDate != NSOrderedSame ? byDate : [a[@"root"] compare:b[@"root"]];
        }];
        cached = [ranked.firstObject[@"root"] copy];
    });
    return cached;

}

static inline NSString *kpw_two_preferencesPath(void) {
    NSString *root = kpw_two_hiddenRoot();
    if (!root.length) return nil; // Never silently write the real mobile preferences.
    return [root stringByAppendingPathComponent:KeyboardPrewarmPreferenceRelative];

}

static inline BOOL kpw_two_writablePreferencePath(NSString *path) {
    if (!path.length) return NO;
    struct stat st;
    if (lstat(path.fileSystemRepresentation, &st) == 0) {
        if (!S_ISREG(st.st_mode) || st.st_nlink != 1) return NO;
    } else if (errno != ENOENT) return NO;
    NSString *root = kpw_two_hiddenRoot();
    if (!root.length || ![path isEqualToString:[root stringByAppendingPathComponent:KeyboardPrewarmPreferenceRelative]]) return NO;
    NSString *canonicalBase = [KeyboardPrewarmAppGroupRoot stringByResolvingSymlinksInPath].stringByStandardizingPath;
    NSString *realRoot = [root stringByResolvingSymlinksInPath].stringByStandardizingPath;
    NSString *parent = [path.stringByDeletingLastPathComponent stringByResolvingSymlinksInPath].stringByStandardizingPath;
    return [realRoot.stringByDeletingLastPathComponent isEqualToString:canonicalBase] &&
           [realRoot.lastPathComponent hasPrefix:@".jbroot-"] &&
           realRoot.lastPathComponent.length > @".jbroot-".length &&
           [parent hasPrefix:[realRoot stringByAppendingString:@"/"]];

}

// Explicit one-time migration only; never run this in an injected process constructor.
static inline BOOL kpw_two_migratePreferences(NSError **error) {
    NSString *target = kpw_two_preferencesPath();
    if (!kpw_two_writablePreferencePath(target)) {
        if (error) *error = [NSError errorWithDomain:@"com.stobhk.keyboardprewarm" code:1
            userInfo:@{NSLocalizedDescriptionKey: @"未找到当前隐根，未写入真实偏好目录"}];
        return NO;
    }
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableArray<NSString *> *sources = [NSMutableArray array];
    for (NSString *name in [fm contentsOfDirectoryAtPath:KeyboardPrewarmAppGroupRoot error:NULL]) {
        if (![name hasPrefix:@".jbroot-"]) continue;
        NSString *root = [KeyboardPrewarmAppGroupRoot stringByAppendingPathComponent:name];
        struct stat st;
        if (lstat(root.fileSystemRepresentation, &st) == 0 && S_ISDIR(st.st_mode))
            [sources addObject:[root stringByAppendingPathComponent:KeyboardPrewarmPreferenceRelative]];
    }
    [sources addObject:@"/var/jb/var/mobile/Library/Preferences/com.stobhk.keyboardprewarm.plist"];
    [sources addObject:@"/var/mobile/Library/Preferences/com.stobhk.keyboardprewarm.plist"];
    [sources addObject:target];
    NSString *winner = nil;
    NSDate *newest = NSDate.distantPast;
    NSMutableDictionary *snapshots = [NSMutableDictionary dictionary];
    for (NSString *candidate in sources) {
        NSDictionary *values = kpw_two_readPlist(candidate);
        if (!values) continue;
        struct stat sourceStat;
        if (lstat(candidate.fileSystemRepresentation, &sourceStat) != 0) continue;
        NSDate *date = [fm attributesOfItemAtPath:candidate error:NULL][NSFileModificationDate] ?: NSDate.distantPast;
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
    // Legacy records are not treated as proof of a v2 run.
    NSDictionary *desired = snapshots[winner][@"values"];
    if (![kpw_two_readPlist(winner) isEqual:desired]) return NO;
    if (![winner isEqualToString:target]) {
        if (![fm createDirectoryAtPath:target.stringByDeletingLastPathComponent
                 withIntermediateDirectories:YES attributes:nil error:error] ||
            !kpw_two_writablePreferencePath(target)) return NO;
        if (![desired writeToFile:target atomically:YES]) {
            if (error) *error = [NSError errorWithDomain:@"com.stobhk.keyboardprewarm" code:2
                userInfo:@{NSLocalizedDescriptionKey: @"旧配置迁移失败，原文件已保留"}];
            return NO;
        }
    }
    if (![kpw_two_readPlist(target) isEqual:desired]) return NO;
    if (![desired[@"Enabled"] isKindOfClass:NSNumber.class] && ![desired[@"KeyboardBundleID"] isKindOfClass:NSString.class]) return YES;
    BOOL cleaned = YES;
    for (NSString *candidate in snapshots) {
        if ([candidate isEqualToString:target] ||
            [kpw_two_canonicalFile(candidate) isEqualToString:kpw_two_canonicalFile(target)] ||
            kpw_two_sameFile(candidate, target)) continue;
        NSDictionary *now = kpw_two_readPlist(candidate);
        NSDate *date = [fm attributesOfItemAtPath:candidate error:NULL][NSFileModificationDate];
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
    if (!cleaned && error && !*error) *error = [NSError errorWithDomain:@"com.stobhk.keyboardprewarm" code:4
        userInfo:@{NSLocalizedDescriptionKey: @"旧配置未全部清理，原文件已保留"}];
    return cleaned;

}
