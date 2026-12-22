#import "SXBPaths.h"
#import <dispatch/dispatch.h>
#import <dlfcn.h>
#import <limits.h>
#import <stdlib.h>
#import <string.h>
#import <sys/stat.h>

#if defined(THEOS_PACKAGE_SCHEME_ROOTHIDE) && __has_include(<roothide.h>)
#import <roothide.h>
#define SXB_HAS_JBROOT 1
#else
#define SXB_HAS_JBROOT 0
#endif

// A data address avoids casting an arm64e authenticated function pointer.
static const unsigned char SXBImageAnchor = 0x53;
typedef struct {
    dev_t rootDevice;
    ino_t rootInode;
    dev_t mobileDevice;
    ino_t mobileInode;
} SXBRootIdentity;

static NSArray<NSString *> *SXBKnownParents(void) {
    return @[@"/var/mobile/Containers/Shared/AppGroup",
             @"/var/containers/Bundle/Application"];
}

static NSString *SXBRealPath(NSString *path) {
    if (!path.length || !path.isAbsolutePath) return nil;
    char resolved[PATH_MAX];
    if (!realpath(path.fileSystemRepresentation, resolved)) return nil;
    return [[NSFileManager defaultManager] stringWithFileSystemRepresentation:resolved
                                                                      length:strlen(resolved)];
}

// Input is canonical. Accept only a direct .jbroot-* child of a known parent.
// /var -> /private/var and .jbroot aliases are resolved, not compared as text.
static NSString *SXBHiddenRootContaining(NSString *canonicalPath) {
    if (!canonicalPath.length) return nil;
    for (NSString *logicalParent in SXBKnownParents()) {
        NSString *parent = SXBRealPath(logicalParent);
        if (!parent) continue;
        NSString *prefix = [parent stringByAppendingString:@"/"];
        if (![canonicalPath hasPrefix:prefix]) {
            // Also recognize a now-missing image named through the /var alias.
            prefix = [logicalParent stringByAppendingString:@"/"];
            if (![canonicalPath hasPrefix:prefix]) continue;
        }
        NSString *name = [[canonicalPath substringFromIndex:prefix.length] pathComponents].firstObject;
        if ([name hasPrefix:@".jbroot-"] && name.length > @".jbroot-".length)
            return [parent stringByAppendingPathComponent:name];
    }
    return nil;
}

static BOOL SXBDirectory(NSString *canonicalPath, struct stat *result) {
    struct stat st;
    if (!canonicalPath.length || lstat(canonicalPath.fileSystemRepresentation, &st) != 0 ||
        !S_ISDIR(st.st_mode)) return NO;
    if (result) *result = st;
    return YES;
}

// Markers may have aliases within this root, but cannot escape it.
static BOOL SXBMarker(NSString *root, NSString *relative, BOOL directory) {
    NSString *path = SXBRealPath([root stringByAppendingPathComponent:relative]);
    if (![path hasPrefix:[root stringByAppendingString:@"/"]]) return NO;
    struct stat st;
    if (lstat(path.fileSystemRepresentation, &st) != 0) return NO;
    return directory ? S_ISDIR(st.st_mode) : S_ISREG(st.st_mode);
}

static NSInteger SXBScoreRoot(NSString *root) {
    if (SXBMarker(root, @"Library/MobileSubstrate/DynamicLibraries/SystemBox.dylib", NO) ||
        SXBMarker(root, @"usr/lib/TweakInject/SystemBox.dylib", NO)) return 3;
    if (SXBMarker(root, @"Library/MobileSubstrate", YES)) return 2;
    if (SXBMarker(root, @"usr/lib", YES)) return 1;
    return 0;
}

// This is discovery only: the store must still nofollow-check each target.
// RootHide may intentionally map root/var into its OTHER hidden root. Accept
// that mapping, but never root/var/mobile -> the actual mobile home.
static NSString *SXBValidatedRoot(NSString *candidate, SXBRootIdentity *identity) {
    NSString *root = SXBRealPath(candidate);
    if (!root || ![SXBHiddenRootContaining(root) isEqualToString:root]) return nil;
    struct stat rootStat, mobileStat;
    if (!SXBDirectory(root, &rootStat)) return nil;
    NSString *mobile = SXBRealPath([root stringByAppendingPathComponent:@"var/mobile"]);
    NSString *mobileHiddenRoot = SXBHiddenRootContaining(mobile);
    if (!mobileHiddenRoot || !SXBDirectory(mobile, &mobileStat)) return nil;
    NSString *suffix = [mobile substringFromIndex:mobileHiddenRoot.length];
    if (![suffix isEqualToString:@"/mobile"] && ![suffix isEqualToString:@"/var/mobile"]) return nil;
    if (identity) {
        identity->rootDevice = rootStat.st_dev;
        identity->rootInode = rootStat.st_ino;
        identity->mobileDevice = mobileStat.st_dev;
        identity->mobileInode = mobileStat.st_ino;
    }
    return root;
}

static NSString *SXBRootFromLoadedImage(BOOL *recognized) {
    *recognized = NO;
    Dl_info info = {0};
    if (!dladdr((const void *)&SXBImageAnchor, &info) || !info.dli_fname) return nil;
    NSString *name = [[NSFileManager defaultManager]
        stringWithFileSystemRepresentation:info.dli_fname length:strlen(info.dli_fname)];
    NSString *image = SXBRealPath(name);
    // A removed image must not cause us to silently switch to an old root.
    NSString *parent = SXBRealPath(name.stringByDeletingLastPathComponent);
    NSString *located = image ?: (parent ? [parent stringByAppendingPathComponent:name.lastPathComponent] : nil);
    NSString *root = SXBHiddenRootContaining(located) ?: SXBHiddenRootContaining(name);
    if (!root) return nil;
    *recognized = YES;
    root = SXBValidatedRoot(root, NULL);
    struct stat imageStat;
    if (!image || !root || ![image hasPrefix:[root stringByAppendingString:@"/"]] ||
        lstat(image.fileSystemRepresentation, &imageStat) != 0 || !S_ISREG(imageStat.st_mode) ||
        !SXBMarker(root, @"Library/MobileSubstrate", YES) || SXBScoreRoot(root) != 3) return nil;
    return root;
}

static NSString *SXBFallbackRoot(void) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *best = nil;
    NSInteger bestScore = 0;
    NSDate *bestDate = NSDate.distantPast;
    // Exactly two parents, immediate children only. No recursive discovery.
    for (NSString *parent in SXBKnownParents()) {
        for (NSString *name in [fm contentsOfDirectoryAtPath:parent error:NULL]) {
            if (![name hasPrefix:@".jbroot-"] || name.length <= @".jbroot-".length) continue;
            NSString *root = SXBValidatedRoot([parent stringByAppendingPathComponent:name], NULL);
            if (!root) continue;
            NSInteger score = SXBScoreRoot(root);
            if (!score) continue;
            NSDate *date = [fm attributesOfItemAtPath:root error:NULL][NSFileModificationDate] ?: NSDate.distantPast;
            NSComparisonResult byDate = [date compare:bestDate];
            if (!best || score > bestScore ||
                (score == bestScore && (byDate == NSOrderedDescending ||
                 (byDate == NSOrderedSame && [root compare:best options:NSLiteralSearch] == NSOrderedAscending)))) {
                best = root;
                bestScore = score;
                bestDate = date;
            }
        }
    }
    return best;
}

static NSError *SXBPathError(NSInteger code) {
    NSString *message = code == 2 ?
        @"已缓存的隐根或设置目录已变化，已停止访问；请重新打开设置后再试。" :
        @"无法确认当前 RootHide 隐根，已停止访问；不会改用真实设置目录。";
    return [NSError errorWithDomain:@"SXBPaths" code:code
                          userInfo:@{NSLocalizedDescriptionKey: message}];
}

NSString *SXBResolveRoot(NSError **error) {
    static dispatch_once_t once;
    static NSString *cachedRoot;
    static NSError *cachedError;
    static SXBRootIdentity cachedIdentity;
    dispatch_once(&once, ^{
        BOOL recognized = NO;
        NSString *root = SXBRootFromLoadedImage(&recognized);
        // A recognized but invalid own-image root is authoritative failure.
        // Do not rescue it using a stale mapping or a newer abandoned root.
        if (!root && !recognized) {
#if SXB_HAS_JBROOT
            NSString *mapped = SXBValidatedRoot(jbroot(@"/"), NULL);
            if (mapped && SXBMarker(mapped, @"Library/MobileSubstrate", YES) && SXBScoreRoot(mapped))
                root = mapped;
#endif
            if (!root) root = SXBFallbackRoot();
        }
        if (root && SXBScoreRoot(root)) cachedRoot = [SXBValidatedRoot(root, &cachedIdentity) copy];
        if (!cachedRoot) cachedError = SXBPathError(1);
    });
    if (!cachedRoot) {
        if (error) *error = cachedError;
        return nil;
    }
    // Discovery is once-only; identity rechecks cannot jump to a different root.
    SXBRootIdentity now = {0};
    NSString *verified = SXBValidatedRoot(cachedRoot, &now);
    if (![verified isEqualToString:cachedRoot] || !SXBScoreRoot(cachedRoot) ||
        now.rootDevice != cachedIdentity.rootDevice || now.rootInode != cachedIdentity.rootInode ||
        now.mobileDevice != cachedIdentity.mobileDevice || now.mobileInode != cachedIdentity.mobileInode) {
        if (error) *error = SXBPathError(2);
        return nil;
    }
    if (error) *error = nil;
    return cachedRoot;
}

NSArray<NSString *> *SXBRelativeTargets(void) {
    return @[
        @"Library/Preferences/com.wkk.systembox.plist",
        @"Library/Preferences/com.wkk.systembox.custombadges.plist",
        @"Library/Preferences/com.wkk.systembox.customicons.plist",
        @"Library/Preferences/com.wkk.systembox.iconorder.plist",
        @"Library/Preferences/com.wkk.systembox.openprotection.plist",
        @"Library/Application Support/SystemBox/CustomIcons",
        @"Library/Application Support/SystemBox/CustomIcons.plist",
        @"Documents/SystemBox/BatchIcons",
        @"Documents/SystemBox/IrregularIcons"
    ];
}

NSString *SXBStateRelativePath(void) {
    return @"Library/Application Support/SystemBoxBackup";
}
