#import "SXBPaths.h"
#import <dispatch/dispatch.h>
#import <dlfcn.h>
#import <limits.h>
#import <stdlib.h>
#import <string.h>
#import <sys/stat.h>
#import <fcntl.h>
#import <unistd.h>
#import <errno.h>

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
    dev_t peerDevice;
    ino_t peerInode;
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

// Authorize only the exact AppGroup peer of this installation. The primary
// root may alias it via var -> private/var -> <paired root>/var.
static NSString *SXBValidatedRoot(NSString *candidate, SXBRootIdentity *identity) {
    NSString *root = SXBRealPath(candidate);
    if (!root || ![SXBHiddenRootContaining(root) isEqualToString:root]) return nil;
    NSString *group = SXBRealPath(SXBKnownParents().firstObject);
    NSString *peer = [group stringByAppendingPathComponent:root.lastPathComponent];
    NSString *mobile = [peer stringByAppendingPathComponent:@"var/mobile"];
    NSString *mapped = SXBRealPath([root stringByAppendingPathComponent:@"var/mobile"]);
    struct stat a, b, c;
    if (![mapped isEqualToString:mobile] || !SXBDirectory(root,&a) ||
        !SXBDirectory(peer,&b) || !SXBDirectory(mobile,&c) || c.st_uid != geteuid()) return nil;
    if (identity) *identity = (SXBRootIdentity){a.st_dev,a.st_ino,b.st_dev,b.st_ino,c.st_dev,c.st_ino};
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

static NSError *SXBPathError(NSInteger code) {
    NSString *message = code == 2 ?
        @"已缓存的隐根或设置目录已变化，已停止访问；请重新打开设置后再试。" :
        @"无法确认当前 RootHide 隐根，已停止访问；不会改用真实设置目录。";
    return [NSError errorWithDomain:@"SXBPaths" code:code
                          userInfo:@{NSLocalizedDescriptionKey: message}];
}

static BOOL SXBSameRoots(SXBRootIdentity a, SXBRootIdentity b) {
    return a.rootDevice == b.rootDevice && a.rootInode == b.rootInode &&
           a.peerDevice == b.peerDevice && a.peerInode == b.peerInode &&
           a.mobileDevice == b.mobileDevice && a.mobileInode == b.mobileInode;
}

int SXBOpenMobile(NSString **canonical, NSError **error) {
    static dispatch_once_t once;
    static NSString *root, *home;
    static SXBRootIdentity pinned;
    if (canonical) *canonical = nil;
    if (error) *error = nil;
    dispatch_once(&once, ^{
        BOOL recognized = NO;
        NSString *candidate = SXBRootFromLoadedImage(&recognized);
#if SXB_HAS_JBROOT
        if (!candidate && !recognized) candidate = SXBValidatedRoot(jbroot(@"/"), NULL);
#endif
        // Never authorize writes based solely on a stale installation found by scanning.
        if (candidate && SXBScoreRoot(candidate) == 3) {
            root = [SXBValidatedRoot(candidate,&pinned) copy];
            if (root) home = [[SXBRealPath(SXBKnownParents().firstObject)
                stringByAppendingPathComponent:root.lastPathComponent] stringByAppendingPathComponent:@"var/mobile"];
        }
    });
    if (!root || !home) { if (error) *error = SXBPathError(1); return -1; }
    SXBRootIdentity now = {0};
    if (![SXBValidatedRoot(root,&now) isEqualToString:root] || !SXBSameRoots(now,pinned) || SXBScoreRoot(root) != 3) {
        if (error) *error = SXBPathError(2);
        return -1;
    }
    // Do not require listing every system ancestor. The canonical path has no links;
    // pin the open handle to the object validated at discovery, including on races.
    int fd = open(home.fileSystemRepresentation,O_RDONLY|O_DIRECTORY|O_CLOEXEC|O_NOFOLLOW_ANY);
    int e = fd < 0 ? errno : 0;
    struct stat st;
    if (fd < 0 || fstat(fd,&st) || !S_ISDIR(st.st_mode) || st.st_uid != geteuid() ||
        st.st_dev != pinned.mobileDevice || st.st_ino != pinned.mobileInode ||
        ![SXBValidatedRoot(root,&now) isEqualToString:root] || !SXBSameRoots(now,pinned)) {
        if (fd >= 0) close(fd);
        if (error) *error = e ? [NSError errorWithDomain:@"SXBPaths" code:3 userInfo:@{
            NSLocalizedDescriptionKey:[NSString stringWithFormat:@"无法打开当前插件的设置目录（P3-%d）。",e]}] : SXBPathError(2);
        return -1;
    }
    if (canonical) *canonical = home;
    return fd;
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
