#import "CLXIPaths.h"
#import <dispatch/dispatch.h>
#import <dlfcn.h>
#import <limits.h>
#import <stdlib.h>
#import <string.h>
#import <sys/stat.h>

#if defined(THEOS_PACKAGE_SCHEME_ROOTHIDE) && __has_include(<roothide.h>)
#import <roothide.h>
#define CLXI_HAS_JBROOT 1
#else
#define CLXI_HAS_JBROOT 0
#endif

// A data address avoids casting an arm64e authenticated function pointer.
static const unsigned char CLXIImageAnchor = 0x53;
typedef struct {
    dev_t rootDevice;
    ino_t rootInode;
    dev_t mobileDevice;
    ino_t mobileInode;
} CLXIRootIdentity;

static NSArray<NSString *> *CLXIKnownParents(void) {
    return @[@"/var/mobile/Containers/Shared/AppGroup",
             @"/var/containers/Bundle/Application"];
}

static NSString *CLXIRealPath(NSString *path) {
    if (!path.length || !path.isAbsolutePath) return nil;
    char resolved[PATH_MAX];
    if (!realpath(path.fileSystemRepresentation, resolved)) return nil;
    return [[NSFileManager defaultManager] stringWithFileSystemRepresentation:resolved
                                                                      length:strlen(resolved)];
}

// Input is canonical. Accept only a direct .jbroot-* child of a known parent.
// /var -> /private/var and .jbroot aliases are resolved, not compared as text.
static NSString *CLXIHiddenRootContaining(NSString *canonicalPath) {
    if (!canonicalPath.length) return nil;
    for (NSString *logicalParent in CLXIKnownParents()) {
        NSString *parent = CLXIRealPath(logicalParent);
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

static BOOL CLXIDirectory(NSString *canonicalPath, struct stat *result) {
    struct stat st;
    if (!canonicalPath.length || lstat(canonicalPath.fileSystemRepresentation, &st) != 0 ||
        !S_ISDIR(st.st_mode)) return NO;
    if (result) *result = st;
    return YES;
}

// Markers may have aliases within this root, but cannot escape it.
static BOOL CLXIMarker(NSString *root, NSString *relative, BOOL directory) {
    NSString *path = CLXIRealPath([root stringByAppendingPathComponent:relative]);
    if (![path hasPrefix:[root stringByAppendingString:@"/"]]) return NO;
    struct stat st;
    if (lstat(path.fileSystemRepresentation, &st) != 0) return NO;
    return directory ? S_ISDIR(st.st_mode) : S_ISREG(st.st_mode);
}

static NSInteger CLXIScoreRoot(NSString *root) {
    if (CLXIMarker(root, @"Library/MobileSubstrate/DynamicLibraries/CopylogX.dylib", NO) ||
        CLXIMarker(root, @"usr/lib/TweakInject/CopylogX.dylib", NO)) return 3;
    if (CLXIMarker(root, @"Library/MobileSubstrate", YES)) return 2;
    if (CLXIMarker(root, @"usr/lib", YES)) return 1;
    return 0;
}

// This is discovery only: the store must still nofollow-check each target.
// RootHide may intentionally map root/var into its OTHER hidden root. Accept
// that mapping, but never root/var/mobile -> the actual mobile home.
static NSString *CLXIValidatedRoot(NSString *candidate, CLXIRootIdentity *identity) {
    NSString *root = CLXIRealPath(candidate);
    if (!root || ![CLXIHiddenRootContaining(root) isEqualToString:root]) return nil;
    struct stat rootStat, mobileStat;
    if (!CLXIDirectory(root, &rootStat)) return nil;
    NSString *mobile = CLXIRealPath([root stringByAppendingPathComponent:@"var/mobile"]);
    NSString *mobileHiddenRoot = CLXIHiddenRootContaining(mobile);
    if (!mobileHiddenRoot || !CLXIDirectory(mobile, &mobileStat)) return nil;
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

static NSString *CLXIRootFromLoadedImage(BOOL *recognized) {
    *recognized = NO;
    Dl_info info = {0};
    if (!dladdr((const void *)&CLXIImageAnchor, &info) || !info.dli_fname) return nil;
    NSString *name = [[NSFileManager defaultManager]
        stringWithFileSystemRepresentation:info.dli_fname length:strlen(info.dli_fname)];
    NSString *image = CLXIRealPath(name);
    // A removed image must not cause us to silently switch to an old root.
    NSString *parent = CLXIRealPath(name.stringByDeletingLastPathComponent);
    NSString *located = image ?: (parent ? [parent stringByAppendingPathComponent:name.lastPathComponent] : nil);
    NSString *root = CLXIHiddenRootContaining(located) ?: CLXIHiddenRootContaining(name);
    if (!root) return nil;
    *recognized = YES;
    root = CLXIValidatedRoot(root, NULL);
    struct stat imageStat;
    if (!image || !root || ![image hasPrefix:[root stringByAppendingString:@"/"]] ||
        lstat(image.fileSystemRepresentation, &imageStat) != 0 || !S_ISREG(imageStat.st_mode) ||
        !CLXIMarker(root, @"Library/MobileSubstrate", YES) || CLXIScoreRoot(root) != 3) return nil;
    return root;
}

static NSString *CLXIFallbackRoot(void) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *best = nil;
    NSInteger bestScore = 0;
    NSDate *bestDate = NSDate.distantPast;
    // Exactly two parents, immediate children only. No recursive discovery.
    for (NSString *parent in CLXIKnownParents()) {
        for (NSString *name in [fm contentsOfDirectoryAtPath:parent error:NULL]) {
            if (![name hasPrefix:@".jbroot-"] || name.length <= @".jbroot-".length) continue;
            NSString *root = CLXIValidatedRoot([parent stringByAppendingPathComponent:name], NULL);
            if (!root) continue;
            NSInteger score = CLXIScoreRoot(root);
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

static NSError *CLXIPathError(NSInteger code) {
    NSString *message = code == 2 ?
        @"已缓存的隐根或设置目录已变化，已停止访问；请重新打开设置后再试。" :
        @"无法确认当前 RootHide 隐根，已停止访问；不会改用真实设置目录。";
    return [NSError errorWithDomain:@"CLXIPaths" code:code
                          userInfo:@{NSLocalizedDescriptionKey: message}];
}

NSString *CLXIResolveRoot(NSError **error) {
    static dispatch_once_t once;
    static NSString *cachedRoot;
    static NSError *cachedError;
    static CLXIRootIdentity cachedIdentity;
    dispatch_once(&once, ^{
        BOOL recognized = NO;
        NSString *root = CLXIRootFromLoadedImage(&recognized);
        // A recognized but invalid own-image root is authoritative failure.
        // Do not rescue it using a stale mapping or a newer abandoned root.
        if (!root && !recognized) {
#if CLXI_HAS_JBROOT
            NSString *mapped = CLXIValidatedRoot(jbroot(@"/"), NULL);
            if (mapped && CLXIMarker(mapped, @"Library/MobileSubstrate", YES) && CLXIScoreRoot(mapped))
                root = mapped;
#endif
            if (!root) root = CLXIFallbackRoot();
        }
        if (root && CLXIScoreRoot(root)==3 &&
            CLXIMarker(root, @"Library/PreferenceBundles/CopylogXPreferences.bundle/CopylogXPreferences", NO) &&
            CLXIMarker(root, @"Library/PreferenceBundles/CLXISettings.bundle/CLXISettings", NO))
            cachedRoot = [CLXIValidatedRoot(root, &cachedIdentity) copy];
        if (!cachedRoot) cachedError = CLXIPathError(1);
    });
    if (!cachedRoot) {
        if (error) *error = cachedError;
        return nil;
    }
    // Discovery is once-only; identity rechecks cannot jump to a different root.
    CLXIRootIdentity now = {0};
    NSString *verified = CLXIValidatedRoot(cachedRoot, &now);
    if (![verified isEqualToString:cachedRoot] || !CLXIScoreRoot(cachedRoot) ||
        now.rootDevice != cachedIdentity.rootDevice || now.rootInode != cachedIdentity.rootInode ||
        now.mobileDevice != cachedIdentity.mobileDevice || now.mobileInode != cachedIdentity.mobileInode) {
        if (error) *error = CLXIPathError(2);
        return nil;
    }
    if (error) *error = nil;
    return cachedRoot;
}
