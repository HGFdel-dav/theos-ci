// SwapTune shared storage. Define ST_PATHS_IMPLEMENTATION in exactly one .m
// per tool/bundle; other translation units include declarations only.
#pragma once
#include <errno.h>
#include <fcntl.h>
#include <dirent.h>
#include <limits.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <unistd.h>

#define ST_PATHS_MAX_BYTES (4u * 1024u * 1024u)
#ifndef ST_PATHS_C_TEST_ONLY
#define ST_SETTINGS_LEAF @"dev.pear.swaptune.settings.plist"
#define ST_PROTECT_LEAF @"dev.pear.swaptune.protect.plist"
#define ST_STATUS_LEAF @"dev.pear.swaptune.status.plist"
#define ST_BACKUP_LEAF @"dev.pear.swaptune.backup.plist"
#endif
#ifndef ST_PATHS_TEST_FAULT
#define ST_PATHS_TEST_FAULT(stage) 0
#endif

// These guards and the atomic transaction are also executed by the Linux C
// tests. No iOS/Foundation compile is required to test this part.
#if defined(__OBJC__)
#define STP_NULLABLE _Nullable
#define STP_NONNULL _Nonnull
#pragma clang assume_nonnull begin
#else
#define STP_NULLABLE
#define STP_NONNULL
#endif
static inline bool STPathsCLeaf(const char * STP_NULLABLE leaf) {
    if (!leaf) return false;
    const char *names[] = { "dev.pear.swaptune.settings.plist",
        "dev.pear.swaptune.protect.plist", "dev.pear.swaptune.status.plist",
        "dev.pear.swaptune.backup.plist" };
    for (size_t i = 0; i < 4; ++i) if (!strcmp(leaf, names[i])) return true;
    return false;
}

// Diagnostic files are NOT ordinary preference/migration leaves.
static inline size_t STPathsCDiagnosticLimit(const char * STP_NULLABLE leaf) {
    if (!leaf) return 0;
    if (!strcmp(leaf,"dev.pear.swaptune.diagnostics-control.plist")) return 1024;
    if (!strcmp(leaf,"dev.pear.swaptune.diagnostics-runtime.plist") ||
        !strcmp(leaf,"dev.pear.swaptune.diagnostics-ui.plist")) return 65536;
    return 0;
}

static inline size_t STPathsCHiddenRootLength(const char * STP_NULLABLE path) {
    if (!path) return 0;
    const char *bases[] = {
        "/var/mobile/Containers/Shared/AppGroup/.jbroot-",
        "/private/var/mobile/Containers/Shared/AppGroup/.jbroot-",
        "/rootfs/var/mobile/Containers/Shared/AppGroup/.jbroot-",
        "/rootfs/private/var/mobile/Containers/Shared/AppGroup/.jbroot-" };
    for (size_t i = 0; i < 4; ++i) {
        size_t n = strlen(bases[i]);
        if (strncmp(path, bases[i], n)) continue;
        size_t end = n;
        while (path[end] && path[end] != '/') {
            char c = path[end++];
            if (!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'z') ||
                  (c >= 'A' && c <= 'Z') || c == '-')) return 0;
        }
        return end > n ? end : 0;
    }
    return 0;
}
static inline bool STPathsCHiddenRoot(const char * STP_NULLABLE path) {
    size_t n = STPathsCHiddenRootLength(path);
    return n && !path[n];
}
static inline bool STPathsCContained(const char * STP_NULLABLE root, const char * STP_NULLABLE path) {
    if (!root || !path || root[0] != '/' || !root[1]) return false;
    size_t n = strlen(root);
    return strlen(path) > n && !strncmp(root, path, n) && path[n] == '/';
}
static inline int STPathsCRank(bool image, bool project, bool substrate, bool libs) {
    return image ? 4 : (project ? 3 : (substrate ? 2 : (libs ? 1 : 0)));
}
static inline bool STPathsCOutranks(int rank, int64_t sec, long ns,
                                   int best, int64_t bestSec, long bestNS) {
    return rank > 0 && (rank > best || (rank == best &&
           (sec > bestSec || (sec == bestSec && ns > bestNS))));
}
static inline struct timespec STPathsCMtime(struct stat s) {
#ifdef __APPLE__
    return s.st_mtimespec;
#else
    return s.st_mtim;
#endif
}
static inline bool STPathsCIdentity(struct stat a, struct stat b) {
    return a.st_dev == b.st_dev && a.st_ino == b.st_ino;
}
static inline bool STPathsCStamp(struct stat a, struct stat b) {
    struct timespec x = STPathsCMtime(a), y = STPathsCMtime(b);
    return STPathsCIdentity(a, b) && a.st_size == b.st_size &&
           x.tv_sec == y.tv_sec && x.tv_nsec == y.tv_nsec;
}
static inline bool STPathsCRegular(struct stat s, uid_t mobile) {
    return S_ISREG(s.st_mode) && s.st_nlink == 1 &&
           (s.st_uid == 0 || s.st_uid == mobile);
}

// The leaf is never followed. Snapshot validation catches replacement or a
// concurrent non-cooperating writer; all cooperating writers use the same lock.
static inline int STPathsCReadBoundedAt(int dir, const char *leaf, uid_t mobile,
                                void * STP_NULLABLE * STP_NONNULL bytes, size_t *length, struct stat * STP_NULLABLE stamp, size_t limit) {
    struct stat before, opened, after, named;
    int fd = -1, saved = 0;
    void *buffer = NULL;
    if (fstatat(dir, leaf, &before, AT_SYMLINK_NOFOLLOW)) return -1;
    if (!STPathsCRegular(before, mobile) || before.st_size < 0 ||
        (uint64_t)before.st_size > limit) { errno = EPERM; return -1; }
    fd = openat(dir, leaf, O_RDONLY | O_NOFOLLOW | O_CLOEXEC);
    if (fd < 0) return -1;
    if (fstat(fd, &opened) || !STPathsCStamp(before, opened) ||
        !STPathsCRegular(opened, mobile)) { saved = EPERM; goto fail; }
    buffer = malloc((size_t)opened.st_size + 1);
    if (!buffer) { saved = ENOMEM; goto fail; }
    size_t offset = 0;
    while (offset < (size_t)opened.st_size) {
        ssize_t n = read(fd, (char *)buffer + offset, (size_t)opened.st_size - offset);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) { saved = n < 0 ? errno : EIO; goto fail; }
        offset += (size_t)n;
    }
    if (fstat(fd, &after) || fstatat(dir, leaf, &named, AT_SYMLINK_NOFOLLOW) ||
        !STPathsCStamp(opened, after) || !STPathsCStamp(opened, named) ||
        !STPathsCRegular(named, mobile)) { saved = EAGAIN; goto fail; }
    close(fd);
    *bytes = buffer; *length = offset;
    if (stamp) *stamp = after;
    return 0;
fail:
    if (fd >= 0) close(fd);
    free(buffer); errno = saved; return -1;
}

static inline int STPathsCReadAt(int dir, const char *leaf, uid_t mobile,
                                void * STP_NULLABLE * STP_NONNULL bytes, size_t *length, struct stat * STP_NULLABLE stamp) {
    size_t limit=STPathsCDiagnosticLimit(leaf);
    return STPathsCReadBoundedAt(dir,leaf,mobile,bytes,length,stamp,limit?:ST_PATHS_MAX_BYTES);
}

static inline int STPathsCLockNamedAt(int dir,uid_t mobile,gid_t group,const char *leaf) {
    if(strcmp(leaf,".dev.pear.swaptune.paths.lock")&&strcmp(leaf,".dev.pear.swaptune.mutation.lock")&&strcmp(leaf,".dev.pear.swaptune.daemon.lock")&&strcmp(leaf,".dev.pear.swaptune.diagnostics.lock")){errno=EINVAL;return -1;}
    int fd = openat(dir, leaf, O_RDWR | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0600);
    bool created = fd >= 0;
    if (fd < 0 && errno == EEXIST)
        fd = openat(dir, leaf, O_RDWR | O_NOFOLLOW | O_CLOEXEC);
    if (fd < 0) return -1;
    struct stat s, named;
    if (fstat(fd, &s) || fstatat(dir, leaf, &named, AT_SYMLINK_NOFOLLOW) ||
        !STPathsCIdentity(s, named) || !STPathsCRegular(s, mobile)) {
        close(fd); errno = EPERM; return -1;
    }
    // Only our validated, single-link lock may be repaired, never a parent.
    if ((created || s.st_uid == 0) && geteuid() == 0 && fchown(fd, mobile, group)) {
        int e = errno; close(fd); errno = e; return -1;
    }
    if (s.st_uid != mobile && geteuid() != 0) { close(fd); errno = EACCES; return -1; }
    if (((s.st_mode & 07777) != 0600 && fchmod(fd, 0600)) || flock(fd, LOCK_EX | LOCK_NB)) {
        int e = errno; close(fd); errno = e; return -1;
    }
    return fd;
}
static inline int STPathsCLockAt(int dir,uid_t mobile,gid_t group) {
    return STPathsCLockNamedAt(dir,mobile,group,".dev.pear.swaptune.paths.lock");
}
static inline int STPathsCSyncDirectory(int dir) {
    if (!fsync(dir)) return 0;
    // Some Darwin filesystems do not implement directory fsync. File fsync,
    // atomic rename and exact readback still apply; do not claim power-loss proof.
    return errno == EINVAL || errno == ENOTSUP ? 0 : -1;
}

// Caller holds STPathsCLockAt. The previous inode is retained until post-rename
// readback succeeds. A failed commit restores it, or retains the rollback link
// if another actor replaced the destination. No migration source is touched.
static inline int STPathsCWriteAtomicAt(int dir, const char * STP_NULLABLE leaf,
                                       const void * STP_NULLABLE bytes, size_t length,
                                       uid_t mobile, gid_t group) {
    size_t diagnosticLimit=STPathsCDiagnosticLimit(leaf);
    if ((!STPathsCLeaf(leaf) && !diagnosticLimit) || !bytes || length > (diagnosticLimit?:ST_PATHS_MAX_BYTES)) {
        errno = EINVAL; return -1;
    }
    void *old = NULL, *readback = NULL;
    size_t oldLength = 0, readLength = 0;
    struct stat prior = {0}, fresh = {0}, now = {0};
    bool hadOld = false, tempExists = false, rollbackExists = false, renamed = false;
    char temp[112] = {0}, rollback[112] = {0};
    int fd = -1, saved = 0;
    if (!STPathsCReadAt(dir, leaf, mobile, &old, &oldLength, &prior)) hadOld = true;
    else if (errno != ENOENT) return -1;
    if (hadOld && prior.st_uid == mobile && (prior.st_mode & 0777) == 0600 &&
        oldLength == length && !memcmp(old, bytes, length)) { free(old); return 0; }
    for (unsigned i = 0; i < 32; ++i) {
        snprintf(temp, sizeof(temp), ".dev.pear.swaptune.%ld.%08x.tmp",
                 (long)getpid(), arc4random());
        fd = openat(dir, temp, O_RDWR | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0600);
        if (fd >= 0) { tempExists = true; break; }
        if (errno != EEXIST) break;
    }
    if (fd < 0) { saved = errno; goto fail; }
    if ((geteuid() == 0 && fchown(fd, mobile, group)) || fchmod(fd, 0600)) {
        saved = errno; goto fail;
    }
    size_t offset = 0;
    while (offset < length) {
        ssize_t n = write(fd, (const char *)bytes + offset, length - offset);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) { saved = n < 0 ? errno : EIO; goto fail; }
        offset += (size_t)n;
    }
    if (fsync(fd) || fstat(fd, &fresh) || !STPathsCRegular(fresh, mobile) ||
        fresh.st_uid != mobile || fresh.st_gid != group) { saved = errno ?: EPERM; goto fail; }
    close(fd); fd = -1;
    if (STPathsCReadAt(dir, temp, mobile, &readback, &readLength, &now) ||
        !STPathsCIdentity(now, fresh) || readLength != length ||
        memcmp(readback, bytes, length)) { saved = errno ?: EIO; goto fail; }
    free(readback); readback = NULL;
    if (ST_PATHS_TEST_FAULT(1)) { saved = EIO; goto fail; }
    if (hadOld) {
        if (fstatat(dir, leaf, &now, AT_SYMLINK_NOFOLLOW) ||
            !STPathsCRegular(now, mobile) || !STPathsCStamp(now, prior)) {
            saved = EAGAIN; goto fail;
        }
        for (unsigned i = 0; i < 32; ++i) {
            snprintf(rollback, sizeof(rollback), ".dev.pear.swaptune.%ld.%08x.rollback",
                     (long)getpid(), arc4random());
            if (!linkat(dir, leaf, dir, rollback, 0)) { rollbackExists = true; break; }
            if (errno != EEXIST) break;
        }
        if (!rollbackExists) { saved = errno; goto fail; }
        if (fstatat(dir, leaf, &now, AT_SYMLINK_NOFOLLOW) ||
            !S_ISREG(now.st_mode) || now.st_nlink != 2 || !STPathsCStamp(now, prior)) {
            saved = EAGAIN; goto fail;
        }
    } else {
        if (!fstatat(dir, leaf, &now, AT_SYMLINK_NOFOLLOW) || errno != ENOENT) {
            saved = EAGAIN; goto fail;
        }
    }
    if (renameat(dir, temp, dir, leaf)) { saved = errno; goto fail; }
    tempExists = false; renamed = true;
    if (ST_PATHS_TEST_FAULT(2)) { saved = EIO; goto fail; }
    if (STPathsCReadAt(dir, leaf, mobile, &readback, &readLength, &now) ||
        !STPathsCIdentity(now, fresh) || readLength != length ||
        memcmp(readback, bytes, length) || STPathsCSyncDirectory(dir)) {
        saved = errno ?: EIO; goto fail;
    }
    free(old); free(readback);
    if (rollbackExists) unlinkat(dir, rollback, 0);
    return 0;
fail:
    if (fd >= 0) close(fd);
    free(old); free(readback);
    if (renamed) {
        if (!fstatat(dir, leaf, &now, AT_SYMLINK_NOFOLLOW) && STPathsCIdentity(now, fresh)) {
            if (rollbackExists) {
                if (!renameat(dir, rollback, dir, leaf)) rollbackExists = false;
            } else {
                unlinkat(dir, leaf, 0);
            }
            STPathsCSyncDirectory(dir);
        }
        // A rollback link is intentionally retained if rollback did not succeed.
    } else if (rollbackExists) {
        unlinkat(dir, rollback, 0);
    }
    if (tempExists) unlinkat(dir, temp, 0);
    errno = saved ?: EIO; return -1;
}

#if defined(__OBJC__)
#pragma clang assume_nonnull end
#endif
#undef STP_NULLABLE
#undef STP_NONNULL

#include "STMigrationCore.h"
#include "STMigrationBatchCore.h"

#ifndef ST_PATHS_C_TEST_ONLY
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import "STKeyboard.h"
#import <dispatch/dispatch.h>
#ifdef ST_PATHS_IMPLEMENTATION
#include <dlfcn.h>
#include <pwd.h>
#ifdef __APPLE__
#include <mach-o/dyld.h>
#endif
#if __has_include(<roothide.h>) && !defined(ST_PATHS_TESTING)
#import <roothide.h>
#define ST_PATHS_HAS_ROOTHIDE 1
#else
#define ST_PATHS_HAS_ROOTHIDE 0
#endif
#endif
NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSString *const STPathsErrorDomain;
FOUNDATION_EXPORT NSString *const STPathsSettingsChangedNotification;
FOUNDATION_EXPORT NSString *const STPathsRuntimeChangedNotification;
FOUNDATION_EXPORT NSString *const STPathsDiagnosticsChangedNotification;
// Separate leaves/lock/notification: never migrate, replay or edit tuning files.
FOUNDATION_EXPORT NSDictionary * _Nullable STPathsReadDiagnostic(NSString *leaf, NSError * _Nullable * _Nullable error);
FOUNDATION_EXPORT BOOL STPathsUpdateDiagnostic(NSString *leaf,
    NSDictionary * _Nullable (^transform)(NSDictionary * _Nullable current),
    NSError * _Nullable * _Nullable error);
// Nullable getters never create directories, migrate, or repeatedly rediscover.
FOUNDATION_EXPORT NSString * _Nullable STPathsBootstrapRoot(void);
FOUNDATION_EXPORT NSString * _Nullable STPathsPreferencesDirectory(void);
FOUNDATION_EXPORT NSString * _Nullable STPathsPreference(NSString *leaf);
FOUNDATION_EXPORT NSError * _Nullable STPathsResolutionError(void);
FOUNDATION_EXPORT BOOL STPathsEnsureWritable(NSError * _Nullable * _Nullable error);
FOUNDATION_EXPORT int STPathsMutationLock(NSError * _Nullable * _Nullable error);
FOUNDATION_EXPORT int STPathsDaemonLock(NSError * _Nullable * _Nullable error);
/// Explicit read-only inventory; never implies a completed migration.
FOUNDATION_EXPORT NSDictionary *STPathsMigrationInventory(NSError * _Nullable * _Nullable error);
FOUNDATION_EXPORT BOOL STPathsMigrate(NSError * _Nullable * _Nullable error);
FOUNDATION_EXPORT BOOL STPathsMaintenanceRuntimeAvailable(void);
FOUNDATION_EXPORT BOOL STPathsMaintenancePending(void);
/// Explicit maintenance only; normal Settings saves do not invoke this.
FOUNDATION_EXPORT NSDictionary *STPathsRunMaintenance(NSString *action,BOOL (^permit)(void),BOOL (^cancel)(void),NSError * _Nullable * _Nullable error);
FOUNDATION_EXPORT BOOL STPathsWriteDataAtomic(NSData *data, NSString *leaf,
                                            NSError * _Nullable * _Nullable error);
// Prefer these read helpers to dataWithContentsOfFile: a leaf symlink is refused.
FOUNDATION_EXPORT NSData * _Nullable STPathsReadData(NSString *leaf,
                                                   NSError * _Nullable * _Nullable error);
FOUNDATION_EXPORT id _Nullable STPathsReadObject(NSString *leaf,
                                             NSError * _Nullable * _Nullable error);
/// Parsed value and validated bytes from the SAME read, for bound authorization.
FOUNDATION_EXPORT id _Nullable STPathsReadObjectSnapshot(NSString *leaf,
    NSData * _Nullable * _Nullable snapshot, NSError * _Nullable * _Nullable error);
FOUNDATION_EXPORT BOOL STPathsStrictBoolean(id _Nullable value);
FOUNDATION_EXPORT NSString * _Nullable STPathsMigrationWarning(void);
// Explicit user-write entry: migrate, read/merge/write under ONE interprocess
// lock. A nil transform result means no change. Notify only when didWrite=YES.
FOUNDATION_EXPORT BOOL STPathsUpdateObject(NSString *leaf,
    id _Nullable (^transform)(id _Nullable current), BOOL * _Nullable didWrite,
    NSError * _Nullable * _Nullable error);

#ifdef ST_PATHS_IMPLEMENTATION
NSString *const STPathsErrorDomain = @"dev.pear.swaptune.paths";
NSString *const STPathsSettingsChangedNotification = @"dev.pear.swaptune.settings-changed";
NSString *const STPathsRuntimeChangedNotification = @"dev.pear.swaptune.runtime-changed";
NSString *const STPathsDiagnosticsChangedNotification = @"dev.pear.swaptune.diagnostics-changed";
static NSString *stpRoot, *stpDirectory, *stpAnchor;
static NSError *stpResolutionError;
static struct stat stpAnchorInfo;
static uid_t stpMobile;
static gid_t stpGroup;
static BOOL stpAccountValid;
static dispatch_once_t stpOnce, stpAccountOnce;

static BOOL STPathsFail(NSError **error, NSInteger code, NSString *message) {
    if (error) *error = [NSError errorWithDomain:STPathsErrorDomain code:code
                             userInfo:@{NSLocalizedDescriptionKey: message}];
    return NO;
}
static BOOL STPathsIOError(NSError **error, NSString *action) {
    int e = errno;
    return STPathsFail(error, e, [NSString stringWithFormat:@"%@：%s", action, strerror(e)]);
}
static NSString * _Nullable STPathsCanonical(NSString *path) {
    char real[PATH_MAX];
    return path.length && realpath(path.fileSystemRepresentation, real)
        ? [NSString stringWithUTF8String:real] : nil;
}
static NSArray<NSString *> *STPathsLeaves(void) {
    return @[ @"dev.pear.swaptune.settings.plist", @"dev.pear.swaptune.protect.plist",
              @"dev.pear.swaptune.status.plist", @"dev.pear.swaptune.backup.plist" ];
}
static BOOL STPathsAccount(NSError **error) {
    dispatch_once(&stpAccountOnce, ^{
        struct passwd result, *found = NULL;
        char buffer[16384];
        if (!getpwnam_r("mobile", &result, buffer, sizeof(buffer), &found) && found &&
            !strcmp(found->pw_name, "mobile") && found->pw_uid > 0 && found->pw_gid > 0 &&
            (geteuid() == 0 || geteuid() == found->pw_uid)) {
            stpMobile = found->pw_uid; stpGroup = found->pw_gid; stpAccountValid = YES;
        }
    });
    return stpAccountValid || STPathsFail(error, EPERM, @"无法核实 mobile 帐户；拒绝保存");
}

#ifdef ST_PATHS_TESTING
// Native Foundation harness only, compiled out of release builds. Configure
// before the first getter; each cache test runs in a fresh process.
static NSArray<NSString *> *stpTestBases;
static NSString *stpTestRootless, *stpTestImage;
static void STPathsTestingConfigure(NSArray<NSString *> *bases, NSString *rootless,
                                    NSString * _Nullable image) {
    stpTestBases = bases; stpTestRootless = rootless; stpTestImage = image;
    stpMobile = getuid(); stpGroup = getgid(); stpAccountValid = YES;
    dispatch_once(&stpAccountOnce, ^{});
}
#endif
static size_t STPathsUserRootLength(NSString * _Nullable path) {
    // Missing candidates are not filesystem paths; Foundation rejects @"".
    if (!path.length) return 0;
#ifdef ST_PATHS_TESTING
    for (NSString *base in stpTestBases) {
        NSString *prefix = [base stringByAppendingString:@"/.jbroot-"];
        if ([path hasPrefix:prefix]) {
            NSRange slash = [path rangeOfString:@"/" options:0
                                       range:NSMakeRange(prefix.length, path.length - prefix.length)];
            NSUInteger n = slash.location == NSNotFound ? path.length : slash.location;
            return n > prefix.length ? n : 0;
        }
    }
    return 0;
#else
    return STPathsCHiddenRootLength(path.fileSystemRepresentation);
#endif
}
static BOOL STPathsUserRoot(NSString * _Nullable path) {
    size_t n = STPathsUserRootLength(path);
    return n && n == path.length;
}
static NSArray<NSString *> *STPathsBases(void) {
#ifdef ST_PATHS_TESTING
    return stpTestBases;
#else
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *suffix in @[ @"mobile/Containers/Shared/AppGroup",
                                @"containers/Bundle/Application",
                                @"mobile/Containers/Bundle/Application" ]) {
        for (NSString *prefix in @[ @"/var/", @"/private/var/", @"/rootfs/var/",
                                    @"/rootfs/private/var/" ]) {
            NSString *base = [prefix stringByAppendingString:suffix];
            if (![out containsObject:base]) [out addObject:base];
#if ST_PATHS_HAS_ROOTHIDE
            for (NSString *mapped in @[ rootfs(base) ?: @"", jbroot(rootfs(base)) ?: @"" ])
                if (mapped.length && ![out containsObject:mapped]) [out addObject:mapped];
#endif
        }
    }
    return out;
#endif
}
static NSString *STPathsRootlessPath(void) {
#ifdef ST_PATHS_TESTING
    return stpTestRootless;
#else
    return @"/var/jb";
#endif
}
static NSString * _Nullable STPathsToken(NSString *path) {
    for (NSString *part in path.pathComponents)
        if ([part hasPrefix:@".jbroot-"] && part.length > 8) return part;
    return nil;
}
static BOOL STPathsMarker(NSString *root, NSString *relative, BOOL directory) {
    struct stat s;
    if (stat([root stringByAppendingPathComponent:relative].fileSystemRepresentation, &s)) return NO;
    return directory ? S_ISDIR(s.st_mode) : S_ISREG(s.st_mode);
}
static int STPathsMarkerRank(NSString *root, BOOL image) {
    BOOL project = NO, substrate = NO, libs = NO;
    for (NSString *prefix in @[ @"", @".jbroot/" ]) {
        project |= STPathsMarker(root, [prefix stringByAppendingString:@"usr/bin/swaptune"], NO) ||
            STPathsMarker(root, [prefix stringByAppendingString:
                @"Library/PreferenceBundles/SwapTunePrefs.bundle/SwapTunePrefs"], NO);
        substrate |= STPathsMarker(root, [prefix stringByAppendingString:@"Library/MobileSubstrate"], YES);
        libs |= STPathsMarker(root, [prefix stringByAppendingString:@"usr/lib"], YES);
    }
    return STPathsCRank(image, project, substrate, libs);
}
static NSArray<NSString *> *STPathsImages(void) {
#ifdef ST_PATHS_TESTING
    return stpTestImage.length ? @[ stpTestImage ] : @[];
#else
    NSMutableArray *images = [NSMutableArray array];
    Dl_info info = {0};
    if (dladdr((const void *)&STPathsBootstrapRoot, &info) && info.dli_fname)
        [images addObject:[NSString stringWithUTF8String:info.dli_fname]];
#ifdef __APPLE__
    for (uint32_t i = 0, count = _dyld_image_count(); i < count; ++i) {
        const char *name = _dyld_get_image_name(i);
        NSString *path = name ? [NSString stringWithUTF8String:name] : nil;
        if ([path.lastPathComponent isEqual:@"swaptune"] ||
            [path containsString:@"/SwapTunePrefs.bundle/"])
            if (![images containsObject:path]) [images addObject:path];
    }
#endif
    return images;
#endif
}
static NSString * _Nullable STPathsDiscover(BOOL *hidden, NSError **error) {
    NSArray *bases = STPathsBases();
    NSMutableSet *roots = [NSMutableSet set], *imageRoots = [NSMutableSet set],
                 *imageTokens = [NSMutableSet set];
    BOOL sawHidden = NO;
    for (NSString *image in STPathsImages()) {
        NSString *physical = STPathsCanonical(image) ?: image;
        NSString *token = STPathsToken(physical) ?: STPathsToken(image);
        if (token) { [imageTokens addObject:token]; sawHidden = YES; }
        NSString *alias = STPathsCanonical([image.stringByDeletingLastPathComponent
                                           stringByAppendingPathComponent:@".jbroot"]);
        if (STPathsUserRoot(alias ?: @"")) { [roots addObject:alias]; [imageRoots addObject:alias]; }
    }
#if ST_PATHS_HAS_ROOTHIDE
    NSString *mapped = STPathsCanonical(jbroot(@"/"));
    if (STPathsUserRoot(mapped ?: @"")) { [roots addObject:mapped]; sawHidden = YES; }
#endif
    for (NSString *base in bases) {
        for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:base error:NULL]) {
            if (![name hasPrefix:@".jbroot-"] || name.length <= 8) continue;
            sawHidden = YES;
            NSString *root = STPathsCanonical([base stringByAppendingPathComponent:name]);
            if (!STPathsUserRoot(root ?: @"")) continue; // Reject // and real-var aliases.
            [roots addObject:root];
            if ([imageTokens containsObject:name]) [imageRoots addObject:root];
        }
    }
    NSString *chosen = nil;
    int best = 0; int64_t seconds = 0; long nanos = 0;
    for (NSString *root in [roots.allObjects sortedArrayUsingSelector:@selector(compare:)]) {
        struct stat s;
        if (stat(root.fileSystemRepresentation, &s) || !S_ISDIR(s.st_mode)) continue;
        int rank = STPathsMarkerRank(root, [imageRoots containsObject:root]);
        struct timespec time = STPathsCMtime(s);
        if (!STPathsCOutranks(rank, time.tv_sec, time.tv_nsec, best, seconds, nanos)) continue;
        chosen = root; best = rank; seconds = time.tv_sec; nanos = time.tv_nsec;
    }
    if (chosen) { *hidden = YES; return chosen; }
    if (!sawHidden) {
        NSString *rootless = STPathsCanonical(STPathsRootlessPath());
        struct stat s;
        if (rootless.length && ![rootless isEqual:@"/"] &&
            !stat(rootless.fileSystemRepresentation, &s) && S_ISDIR(s.st_mode)) {
            *hidden = NO; return rootless;
        }
    }
    STPathsFail(error, ENOENT, @"未找到当前可用隐根；不会写真实 var 或猜测 UUID");
    return nil;
}

static NSString * _Nullable STPathsPlanPreferences(NSString *root, BOOL hidden,
                                                   NSString * _Nullable * _Nonnull anchor, NSError * _Nullable * _Nullable error) {
    NSString *wanted = [root stringByAppendingPathComponent:@"var/mobile/Library/Preferences"];
    NSString *probe = wanted, *resolved = nil;
    NSMutableArray *missing = [NSMutableArray array];
    while (!(resolved = STPathsCanonical(probe))) {
        struct stat entry;
        // A dangling symlink is not a missing directory we may create through.
        if (!lstat(probe.fileSystemRepresentation, &entry) ||
            !STPathsCContained(root.fileSystemRepresentation, probe.fileSystemRepresentation)) {
            STPathsFail(error, EPERM, @"偏好目录包含无法验证的别名；拒绝创建"); return nil;
        }
        [missing insertObject:probe.lastPathComponent atIndex:0];
        probe = probe.stringByDeletingLastPathComponent;
    }
    struct stat parent;
    if (stat(resolved.fileSystemRepresentation, &parent) || !S_ISDIR(parent.st_mode)) {
        STPathsFail(error, ENOTDIR, @"偏好目录父级不是目录"); return nil;
    }
    for (NSString *part in missing) resolved = [resolved stringByAppendingPathComponent:part];
    NSString *physicalRoot = root;
    if (hidden) {
        size_t n = STPathsUserRootLength(resolved);
        if (!n) { STPathsFail(error, EPERM, @"偏好目录指向真实 var；拒绝保存"); return nil; }
        physicalRoot = [resolved substringToIndex:n];
        struct stat a, b;
        if (![physicalRoot.lastPathComponent isEqual:root.lastPathComponent] ||
            stat(root.fileSystemRepresentation, &a) || stat(physicalRoot.fileSystemRepresentation, &b) ||
            !STPathsCIdentity(a, b)) {
            STPathsFail(error, EPERM, @"偏好目录不属于选定的当前隐根"); return nil;
        }
    }
    NSString *legal = [physicalRoot stringByAppendingPathComponent:@"var/mobile/Library/Preferences"];
    if (![resolved isEqual:legal]) {
        STPathsFail(error, EPERM, @"偏好目录别名越出获准写入位置"); return nil;
    }
    *anchor = physicalRoot;
    return legal;
}
static void STPathsResolveOnce(void) {
    dispatch_once(&stpOnce, ^{
        BOOL hidden = NO;
        NSError *resolutionError = nil;
        NSString *anchor = nil;
        NSString *root = STPathsDiscover(&hidden, &resolutionError);
        stpRoot = root;
        stpResolutionError = resolutionError;
        if (!root) return;
        NSString *directory = STPathsPlanPreferences(root, hidden, &anchor, &resolutionError);
        stpDirectory = directory;
        stpAnchor = anchor;
        stpResolutionError = resolutionError;
        if (stpDirectory && stat(stpAnchor.fileSystemRepresentation, &stpAnchorInfo)) {
            stpDirectory = nil;
            STPathsIOError(&resolutionError, @"隐根已改变");
            stpResolutionError = resolutionError;
        }
    });
}
NSString * _Nullable STPathsBootstrapRoot(void) { STPathsResolveOnce(); return stpRoot; }
NSString * _Nullable STPathsPreferencesDirectory(void) { STPathsResolveOnce(); return stpDirectory; }
NSError * _Nullable STPathsResolutionError(void) { STPathsResolveOnce(); return stpResolutionError; }
NSString * _Nullable STPathsPreference(NSString *leaf) {
    if (!STPathsCLeaf(leaf.fileSystemRepresentation)) return nil;
    NSString *directory = STPathsPreferencesDirectory();
    return directory ? [directory stringByAppendingPathComponent:leaf] : nil;
}

static BOOL STPathsDirectorySafe(struct stat s, BOOL writable) {
    if (!S_ISDIR(s.st_mode) || (s.st_uid != 0 && s.st_uid != stpMobile) ||
        (s.st_mode & S_IWOTH)) return NO;
    unsigned bits = s.st_uid == stpMobile ? (s.st_mode >> 6) :
                    (s.st_gid == stpGroup ? (s.st_mode >> 3) : s.st_mode);
    return (bits & (writable ? 3 : 1)) == (writable ? 3 : 1);
}
static int STPathsOpenDirectory(BOOL create, NSError **error) {
    STPathsResolveOnce();
    if (!stpDirectory) {
        if (error) *error = stpResolutionError;
        return -1;
    }
    if (!STPathsAccount(error)) return -1;
    int fd = open(stpAnchor.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    struct stat s;
    if (fd < 0) { STPathsIOError(error, @"无法打开当前隐根"); return -1; }
    if (fstat(fd, &s) || !STPathsCIdentity(s, stpAnchorInfo) || !STPathsDirectorySafe(s, NO)) {
        close(fd); STPathsFail(error, EPERM, @"隐根已改变或所有者不可信；拒绝重新猜测"); return -1;
    }
    for (NSString *part in @[ @"var", @"mobile", @"Library", @"Preferences" ]) {
        BOOL made = NO;
        int next = openat(fd, part.fileSystemRepresentation,
                          O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
        if (next < 0 && errno == ENOENT && create) {
            if (!mkdirat(fd, part.fileSystemRepresentation, 0755)) made = YES;
            else if (errno != EEXIST) { STPathsIOError(error, @"无法创建隐根偏好目录"); close(fd); return -1; }
            next = openat(fd, part.fileSystemRepresentation,
                          O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
        }
        close(fd);
        if (next < 0) { STPathsIOError(error, @"无法打开隐根偏好目录"); return -1; }
        fd = next;
        // Only directories THIS call created may be handed to mobile.
        if (made && geteuid() == 0 && fchown(fd, stpMobile, stpGroup)) {
            STPathsIOError(error, @"无法交还新目录给 mobile"); close(fd); return -1;
        }
        BOOL last = [part isEqual:@"Preferences"];
        if (fstat(fd, &s) || !STPathsDirectorySafe(s, create && last)) {
            close(fd); STPathsFail(error, EACCES, @"目录权限不安全或 mobile 无法保存；不会修改既有父目录权限");
            return -1;
        }
    }
    return fd;
}
int STPathsMutationLock(NSError **error) {
    int dir=STPathsOpenDirectory(YES,error);if(dir<0)return -1;
    int lock=STPathsCLockNamedAt(dir,stpMobile,stpGroup,".dev.pear.swaptune.mutation.lock");
    if(lock<0)STPathsIOError(error,@"另一调参操作仍在执行");
    close(dir);return lock;
}
int STPathsDaemonLock(NSError **error) {
    int dir=STPathsOpenDirectory(YES,error);if(dir<0)return -1;
    int lock=STPathsCLockNamedAt(dir,stpMobile,stpGroup,".dev.pear.swaptune.daemon.lock");
    if(lock<0)STPathsIOError(error,@"已有守护进程或守护锁不可用");
    close(dir);return lock;
}
static int STPathsBeginWrite(int *lock, NSError **error) {
    int dir = STPathsOpenDirectory(YES, error);
    if (dir < 0) return -1;
    *lock = STPathsCLockAt(dir, stpMobile, stpGroup);
    if (*lock < 0) { STPathsIOError(error, @"保存锁不可用（可能有另一进程正在保存）"); close(dir); return -1; }
    return dir;
}
static void STPathsEndWrite(int dir, int lock) { close(lock); close(dir); }
BOOL STPathsEnsureWritable(NSError **error) {
    if (error) *error = nil;
    int lock = -1, dir = STPathsBeginWrite(&lock, error);
    if (dir < 0) return NO;
    STPathsEndWrite(dir, lock); return YES;
}
BOOL STPathsStrictBoolean(id _Nullable value) {
    return [value isKindOfClass:NSNumber.class] &&
           CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID();
}
static BOOL STPathsCapacity(id value) {
    if (![value isKindOfClass:NSNumber.class] || STPathsStrictBoolean(value)) return NO;
    long long n = [value longLongValue];
    return n >= 128 && n <= 4096 && n % 128 == 0 && [value doubleValue] == (double)n;
}
static id _Nullable STPathsDecode(NSData *data, NSString *leaf, NSError **error) {
    id object = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:NULL];
    BOOL valid = [object isKindOfClass:NSDictionary.class];
    if ([leaf isEqual:@"dev.pear.swaptune.protect.plist"]) {
        valid = [object isKindOfClass:NSArray.class];
        if (valid) for (id entry in object) {
            if (![entry isKindOfClass:NSString.class] || ![entry length] || [entry length] > 255 ||
                [entry rangeOfString:@"/"].location != NSNotFound ||
                [entry rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location != NSNotFound) {
                valid = NO; break;
            }
        }
    } else if (valid && [leaf isEqual:@"dev.pear.swaptune.settings.plist"]) {
        id capacity = object[@"capacity_mb"], tuning = object[@"tuning_enabled"], swap = object[@"swap_all_apps"], targets=object[@"targets"], core=object[@"core_tuning_selected"];
        valid = STKSettingsValid(object) && (!capacity || STPathsCapacity(capacity)) && (!tuning || STPathsStrictBoolean(tuning)) &&
            (!core || STPathsStrictBoolean(core)) &&
            (!swap || ([swap isKindOfClass:NSNumber.class] &&
                       ([swap doubleValue] == 0 || [swap doubleValue] == 1))) &&
            (!targets || ([targets isKindOfClass:NSDictionary.class] && [targets count]<=32));
        if(valid && targets)for(id key in targets) {
            id n=targets[key];
            if(![key isKindOfClass:NSString.class]||![n isKindOfClass:NSNumber.class]||STPathsStrictBoolean(n)||[n doubleValue]!=(double)[n longLongValue]){valid=NO;break;}
        }
    }
    if (!valid) { STPathsFail(error, EINVAL, @"配置 plist 格式或字段类型无效；未保存"); return nil; }
    return object;
}
static NSData * _Nullable STPathsReadAt(int dir, NSString *leaf, struct stat * _Nullable stamp, NSError * _Nullable * _Nullable error) {
    void *bytes = NULL; size_t length = 0;
    if (STPathsCReadAt(dir, leaf.fileSystemRepresentation, stpMobile, &bytes, &length, stamp)) {
        STPathsIOError(error, @"无法安全读取配置文件"); return nil;
    }
    return [NSData dataWithBytesNoCopy:bytes length:length freeWhenDone:YES];
}
NSData * _Nullable STPathsReadData(NSString *leaf, NSError **error) {
    if (error) *error = nil;
    if (!STPathsCLeaf(leaf.fileSystemRepresentation)) {
        STPathsFail(error, EINVAL, @"配置文件名不在白名单内"); return nil;
    }
    int dir = STPathsOpenDirectory(NO, error);
    if (dir < 0) return nil;
    NSData *data = STPathsReadAt(dir, leaf, NULL, error);
    close(dir); return data;
}
id _Nullable STPathsReadObjectSnapshot(NSString *leaf, NSData * _Nullable * _Nullable snapshot, NSError * _Nullable * _Nullable error) {
    if(snapshot)*snapshot=nil;
    NSData *data=STPathsReadData(leaf,error);
    id value=data?STPathsDecode(data,leaf,error):nil;
    if(value&&snapshot)*snapshot=data;
    return value;
}
id _Nullable STPathsReadObject(NSString *leaf, NSError **error) {
    return STPathsReadObjectSnapshot(leaf,NULL,error);
}
static BOOL STPathsWriteAt(int dir, NSData *data, NSString *leaf, NSError **error) {
    if (!STPathsDecode(data, leaf, error)) return NO;
    if (STPathsCWriteAtomicAt(dir, leaf.fileSystemRepresentation, data.bytes, data.length, stpMobile, stpGroup))
        return STPathsIOError(error, @"原子保存或读回失败；旧源文件未清理");
    return YES;
}
BOOL STPathsWriteDataAtomic(NSData *data, NSString *leaf, NSError **error) {
    if (error) *error = nil;
    if (!STPathsCLeaf(leaf.fileSystemRepresentation) || data.length > ST_PATHS_MAX_BYTES ||
        !STPathsDecode(data, leaf, error))
        return (error && *error) ? NO : STPathsFail(error, EINVAL, @"配置数据或文件名无效");
    int lock = -1, dir = STPathsBeginWrite(&lock, error);
    if (dir < 0) return NO;
    NSError *priorError=nil;NSData *prior=STPathsReadAt(dir,leaf,NULL,&priorError);
    id previous=prior?STPathsDecode(prior,leaf,error):nil;
    BOOL ok=(!prior&&priorError.code==ENOENT)||(prior&&previous);
    if(!ok&&priorError&&error)*error=priorError;
    if(ok&&[leaf isEqual:ST_BACKUP_LEAF]&&[previous[@"schema"] intValue]==3) {
        id next=STPathsDecode(data,leaf,error);
        ok=[next[@"schema"] intValue]==4&&[next[@"journal"] isEqual:previous]&&
           [next[@"state"] isEqual:@"restored_and_readback"];
        if(!ok)STPathsFail(error,EBUSY,@"未关闭的事务记录必须保留，不允许覆盖");
    }
    if(ok&&[leaf isEqual:ST_BACKUP_LEAF]&&[previous[@"schema"] intValue]==5) {
        id next=STPathsDecode(data,leaf,error);
        ok=[previous[@"kind"] isEqual:@"smooth_runtime"]&&[next[@"schema"] isEqual:@5]&&[next[@"kind"] isEqual:@"smooth_runtime"];
        if(!ok)STPathsFail(error,EBUSY,@"运行防重记录不得被旧快照或旧事务覆盖");
    }
    if(ok)ok=STPathsWriteAt(dir,data,leaf,error);
    STPathsEndWrite(dir, lock);
    if(ok && [leaf isEqual:ST_STATUS_LEAF])
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
            (__bridge CFStringRef)STPathsRuntimeChangedNotification,NULL,NULL,YES);
    return ok;
}

// Diagnostic access shares the verified root and atomic primitive, not the
// ordinary preference lock, update/migration flow or settings notification.
NSDictionary * _Nullable STPathsReadDiagnostic(NSString *leaf,NSError **error) {
    if(error)*error=nil;
    if(!STPathsCDiagnosticLimit(leaf.UTF8String)){STPathsFail(error,EINVAL,@"诊断文件名无效");return nil;}
    int dir=STPathsOpenDirectory(NO,error);if(dir<0)return nil;
    NSData *data=nil;
    @try { data=STPathsReadAt(dir,leaf,NULL,error); }
    @finally { close(dir); }
    if(!data)return nil;
    id object=[NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:NULL];
    if(![object isKindOfClass:NSDictionary.class]){STPathsFail(error,EINVAL,@"诊断记录损坏；原件保留");return nil;}
    return object;
}
BOOL STPathsUpdateDiagnostic(NSString *leaf,NSDictionary * _Nullable (^transform)(NSDictionary * _Nullable),NSError **error) {
    if(error)*error=nil;
    size_t limit=STPathsCDiagnosticLimit(leaf.UTF8String);
    if(!limit||!transform)return STPathsFail(error,EINVAL,@"诊断请求无效");
    int dir=STPathsOpenDirectory(YES,error);if(dir<0)return NO;
    int lock=STPathsCLockNamedAt(dir,stpMobile,stpGroup,".dev.pear.swaptune.diagnostics.lock");
    if(lock<0){int saved=errno;close(dir);return STPathsFail(error,saved?:EIO,@"诊断保存锁不可用；没有重试");}
    BOOL ok=NO,changed=NO;
    @try {
        NSError *readError=nil;NSData *old=STPathsReadAt(dir,leaf,NULL,&readError);
        if(!old&&readError.code!=ENOENT){if(error)*error=readError;return NO;}
        id current=old?[NSPropertyListSerialization propertyListWithData:old options:NSPropertyListImmutable format:NULL error:NULL]:nil;
        if(old&&![current isKindOfClass:NSDictionary.class])return STPathsFail(error,EINVAL,@"诊断记录损坏；未覆盖");
        NSDictionary *next=transform(current);
        if(![next isKindOfClass:NSDictionary.class])return STPathsFail(error,EINVAL,@"诊断字段无效；未覆盖");
        if([next isEqual:current])return YES;
        NSData *data=[NSPropertyListSerialization dataWithPropertyList:next format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
        if(!data||data.length>limit)return STPathsFail(error,EFBIG,@"诊断记录超限；未覆盖");
        ok=STPathsCWriteAtomicAt(dir,leaf.UTF8String,data.bytes,data.length,stpMobile,stpGroup)==0;
        if(!ok)STPathsFail(error,errno?:EIO,@"诊断保存或读回失败；不重试调优");
        changed=ok;
    } @finally {close(lock);close(dir);}
    if(changed)CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
        (__bridge CFStringRef)STPathsDiagnosticsChangedNotification,NULL,NULL,YES);
    return ok;
}

@interface STPathsSource : NSObject {
@public
    NSString *directory;
    NSString *leaf;
    NSString *sourceLeaf;
    NSData *data;
    NSData *originalData;
    struct stat fileInfo, directoryInfo;
    BOOL current, removable;
}
@end
@implementation STPathsSource
@end
static NSString *stpMigrationWarning;
// This warning reports a blocked migration; it is not a successful save.
// Existing inputs remain intact and callers must not display applied/saved.
NSString * _Nullable STPathsMigrationWarning(void) { return stpMigrationWarning; }

static NSArray<NSString *> * _Nullable STPathsLegacyDirectories(NSError **error) {
    NSMutableSet *dirs = [NSMutableSet set], *explicitLegacy = [NSMutableSet set];
#ifdef ST_PATHS_TESTING
    NSArray *legacyRoots=@[STPathsRootlessPath()]; // NEVER inspect a runner/user's real preferences.
#else
    NSArray *legacyRoots=@[ STPathsRootlessPath(), @"/var/mobile/Library/Preferences",
        @"/private/var/mobile/Library/Preferences", @"/rootfs/var/mobile/Library/Preferences",
        @"/rootfs/private/var/mobile/Library/Preferences" ];
#endif
    for (NSString *legacyRoot in legacyRoots) {
        NSString *path = legacyRoot;
        if ([legacyRoot isEqual:STPathsRootlessPath()])
            path = [legacyRoot stringByAppendingPathComponent:@"var/mobile/Library/Preferences"];
        NSString *physical = STPathsCanonical(path);
        if (physical) { [explicitLegacy addObject:physical]; [dirs addObject:physical]; }
    }
    [dirs addObject:stpDirectory];
    for (NSString *base in STPathsBases()) {
        NSError *listError = nil;
        NSArray *names = [NSFileManager.defaultManager contentsOfDirectoryAtPath:base error:&listError];
        if (!names && STPathsCanonical(base)) {
            STPathsFail(error, EACCES, @"无法完整扫描旧隐根；保留全部旧配置"); return nil;
        }
        for (NSString *name in names) {
            if (![name hasPrefix:@".jbroot-"] || name.length <= 8) continue;
            NSString *path = [[base stringByAppendingPathComponent:name]
                              stringByAppendingPathComponent:@"var/mobile/Library/Preferences"];
            NSString *physical = STPathsCanonical(path);
            if (!physical) continue;
            size_t n = STPathsUserRootLength(physical);
            BOOL hiddenPrefs = n && [[physical substringFromIndex:n]
                                     isEqual:@"/var/mobile/Library/Preferences"];
            if (hiddenPrefs || [explicitLegacy containsObject:physical]) [dirs addObject:physical];
        }
    }
    return [dirs.allObjects sortedArrayUsingSelector:@selector(compare:)];
}
// Collect the current plist, old same-named plists, and legacy JSON separately.
// Source bytes/name remain intact until destination readback and cleanup.
static NSArray<STPathsSource *> * _Nullable STPathsCollect(NSString *leaf, BOOL domain,
    NSArray<NSString *> *directories, int currentDir, NSError **error) {
    NSMutableArray *out=[NSMutableArray array];NSMutableSet *seen=[NSMutableSet set];
    struct stat currentDirectory;
    if(fstat(currentDir,&currentDirectory)){STPathsIOError(error,@"当前目录已失效");return nil;}
    NSArray *names=domain?@[@"dev.pear.swaptune.plist"]:
        @[leaf,[[leaf stringByDeletingPathExtension] stringByAppendingPathExtension:@"json"]];
    for(NSString *directory in directories) {
        int fd=open(directory.fileSystemRepresentation,O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
        if(fd<0){if(errno==ENOENT||errno==ENOTDIR)continue;STPathsIOError(error,@"旧目录不可读取");return nil;}
        struct stat ds;
        if(fstat(fd,&ds)||!S_ISDIR(ds.st_mode)||(ds.st_uid!=0&&ds.st_uid!=stpMobile)) {
            close(fd);STPathsFail(error,EPERM,@"旧目录身份不可信，不能忽略后继续迁移");return nil;
        }
        for(NSString *name in names) {
            struct stat fs;
            if(fstatat(fd,name.fileSystemRepresentation,&fs,AT_SYMLINK_NOFOLLOW)) {
                if(errno==ENOENT)continue;close(fd);STPathsIOError(error,@"旧文件状态不可读");return nil;
            }
            BOOL current=STPathsCIdentity(ds,currentDirectory)&&[name isEqual:leaf];
            if(!STPathsCRegular(fs,stpMobile)) {
                close(fd);STPathsFail(error,EPERM,@"已有配置不是安全普通文件；原件保留且拒绝保存");return nil;
            }
            NSString *identity=[NSString stringWithFormat:@"%llu:%llu",(unsigned long long)fs.st_dev,(unsigned long long)fs.st_ino];
            if([seen containsObject:identity])continue;
            NSData *original=STPathsReadAt(fd,name,&fs,error);if(!original){close(fd);return nil;}
            id object=[name.pathExtension isEqual:@"json"]?
                [NSJSONSerialization JSONObjectWithData:original options:0 error:NULL]:
                [NSPropertyListSerialization propertyListWithData:original options:NSPropertyListImmutable format:NULL error:NULL];
            if(!object) {
                close(fd);STPathsFail(error,EINVAL,@"已有配置损坏；禁止自动覆盖或迁移");return nil;
            }
            if([leaf isEqual:ST_SETTINGS_LEAF] && !current) {
                if(![object isKindOfClass:NSDictionary.class]) {
                    close(fd);STPathsFail(error,EINVAL,@"旧设置不是字典；原件保留且拒绝保存");return nil;
                }
                // Never import another installation's consent or old aggressive
                // tuning targets. Capacity/list choices are preserved separately.
                NSMutableDictionary *converted=[NSMutableDictionary dictionaryWithObject:@NO forKey:@"tuning_enabled"];
                if(object[@"capacity_mb"])converted[@"capacity_mb"]=object[@"capacity_mb"];
                if(object[@"swap_all_apps"])converted[@"swap_all_apps"]=object[@"swap_all_apps"];
                object=converted;
            }
            NSData *bytes=current?original:[NSPropertyListSerialization dataWithPropertyList:object format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
            if(!bytes||!STPathsDecode(bytes,leaf,NULL)) {
                close(fd);STPathsFail(error,EINVAL,@"已有配置字段无效；禁止自动覆盖或迁移");return nil;
            }
            [seen addObject:identity];STPathsSource *source=[STPathsSource new];
            source->directory=directory;source->leaf=leaf;source->sourceLeaf=name;
            source->data=bytes;source->originalData=original;source->fileInfo=fs;source->directoryInfo=ds;
            source->current=current;
            source->removable=!current&&(!STPathsCContained(stpAnchor.fileSystemRepresentation,directory.fileSystemRepresentation)||STPathsCIdentity(ds,currentDirectory));
            [out addObject:source];
        }
        close(fd);
    }
    return out;
}
static STPathsSource * _Nullable STPathsNewest(NSArray<STPathsSource *> *sources) {
    STPathsSource *best = nil;
    for (STPathsSource *source in sources) {
        struct timespec a = STPathsCMtime(source->fileInfo), b = best ? STPathsCMtime(best->fileInfo) : (struct timespec){0};
        if (!best || a.tv_sec > b.tv_sec || (a.tv_sec == b.tv_sec && a.tv_nsec > b.tv_nsec) ||
            (a.tv_sec == b.tv_sec && a.tv_nsec == b.tv_nsec && source->current && !best->current)) best = source;
    }
    return best;
}

// Read-only migration inventory. Never decode user values into the report,
// move/remove a source, create a directory, initialize primitives or consent.
static NSArray<NSString *> *STPathsLegacyNames(void) {
    return @[ST_SETTINGS_LEAF,ST_PROTECT_LEAF,ST_STATUS_LEAF,ST_BACKUP_LEAF,
        @"dev.pear.swaptune.settings.json",@"dev.pear.swaptune.protect.json",
        @"dev.pear.swaptune.status.json",@"dev.pear.swaptune.backup.json",@"dev.pear.swaptune.plist"];
}
static NSString *STPathsCaptureLabel(STCaptureState state) {
    switch(state) {
        case STCaptureVerified:return @"captured_matches_snapshot_not_committed";
        case STCaptureSourceIntact:return @"source_intact_intent_pending";
        case STCaptureConflict:return @"conflict_preserved";
        case STCaptureInvalid:return @"invalid_intent_preserved";
        default:return @"unconfirmed_preserved";
    }
}
static NSDictionary * _Nullable STPathsBatchMetadata(int vault,NSString *name) {
    BOOL plan=[name isEqual:@"plan.plist"],checkpoint=[name hasPrefix:@"checkpoint-"]&&name.length==19;
    BOOL target=[name hasPrefix:@"target-"]&&name.length==15;
    if(!plan&&!checkpoint&&!target)return nil;
    BOOL valid=YES,domain=NO;
    if(target) {
        int fd=openat(vault,name.fileSystemRepresentation,O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
        valid=fd>=0&&STCapturePrivateDirectory(fd,stpMobile,NULL);if(fd>=0)close(fd);
    } else {
        NSData *bytes=STPathsReadAt(vault,name,NULL,NULL);
        id object=bytes?[NSPropertyListSerialization propertyListWithData:bytes options:NSPropertyListImmutable format:NULL error:NULL]:nil;
        valid=[object isKindOfClass:NSDictionary.class]&&[object[@"schema"] isEqual:@1]&&[object[@"planID"] isKindOfClass:NSString.class];
        if(valid&&plan) {
            id rows=object[@"sources"];valid=[rows isKindOfClass:NSArray.class]&&[rows count]<=32;
            if(valid)for(id row in rows) {
                if(![row isKindOfClass:NSDictionary.class]){valid=NO;break;}
                if([row[@"sourceLeaf"] isEqual:@"dev.pear.swaptune.plist"])domain=YES;
            }
        }
    }
    return @{@"slot":name,@"state":valid?@"batch_metadata_preserved":@"invalid_batch_metadata_preserved",@"legacyDomainRecorded":domain?@YES:@NO};
}
static NSArray<NSString *> *STPathsUnsealedArchives(int dir);
static NSArray *STPathsCaptureInventory(NSArray<NSString *> *approved,BOOL *blocked) {
    *blocked=NO;
    NSError *rootError=nil;int parent=STPathsOpenDirectory(NO,&rootError);
    if(parent<0) {
        if(rootError.code==ENOENT)return @[];
        *blocked=YES;return @[@{@"state":@"current_directory_unverifiable",@"errno":@(rootError.code)}];
    }
    NSArray *unsealed=STPathsUnsealedArchives(parent);
    if(!unsealed||unsealed.count) {
        close(parent);*blocked=YES;NSMutableArray *rows=[NSMutableArray array];
        for(NSString *name in unsealed?:@[@"unreadable-archive-index"])[rows addObject:@{@"slot":name,@"state":@"unsealed_archive_preserved"}];
        return rows;
    }
    int vault=openat(parent,".dev.pear.swaptune.migration",O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
    int openedError=errno;close(parent);errno=openedError;
    if(vault<0) {
        if(errno==ENOENT)return @[];*blocked=YES;
        return @[@{@"state":@"vault_unreadable_preserved",@"errno":@(errno)}];
    }
    *blocked=YES; // Even an empty intent vault needs explicit review; never infer a fresh install.
    if(!STCapturePrivateDirectory(vault,stpMobile,NULL)){close(vault);return @[@{@"state":@"vault_unsafe_preserved"}];}
    DIR *listing=fdopendir(dup(vault));if(!listing){close(vault);*blocked=YES;return @[@{@"state":@"vault_listing_failed"}];}
    NSMutableArray *rows=[NSMutableArray array];struct dirent *entry;
    while((entry=readdir(listing))) {
        if(!strcmp(entry->d_name,".")||!strcmp(entry->d_name,".."))continue;
        *blocked=YES;NSString *name=[NSString stringWithUTF8String:entry->d_name]?:@"invalid-name";
        NSDictionary *metadata=STPathsBatchMetadata(vault,name);
        if(metadata){[rows addObject:metadata];if(rows.count>=512)break;continue;}
        NSMutableDictionary *row=[@{@"slot":name,@"state":@"invalid_slot_preserved"} mutableCopy];
        if(STCaptureSlotName(entry->d_name)) {
            int slot=openat(vault,entry->d_name,O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
            if(slot>=0&&STCapturePrivateDirectory(slot,stpMobile,NULL)) {
                void *bytes=NULL;size_t length=0;
                if(!STPathsCReadAt(slot,"intent",stpMobile,&bytes,&length,NULL)&&length==sizeof(STCaptureIntent)) {
                    STCaptureIntent record;memcpy(&record,bytes,sizeof(record));
                    // A recorded path is untrusted until it is one of the
                    // already approved physical legacy/current directories.
                    if(memchr(record.directory,0,sizeof(record.directory))) {
                        NSString *source=[NSString stringWithUTF8String:record.directory];
                        if(source&&[approved containsObject:source]) {
                            int fd=open(source.fileSystemRepresentation,O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
                            if(fd>=0){STCaptureResult result=STCaptureInspect(slot,fd,stpMobile);row[@"state"]=STPathsCaptureLabel(result.state);row[@"errno"]=@(result.error);
                                if(STCaptureIntentValid(&record,fd))row[@"sourceLeaf"]=[NSString stringWithUTF8String:record.leaf];
                                close(fd);}
                        }
                    }
                }
                free(bytes);
            }
            if(slot>=0)close(slot);
        }
        [rows addObject:row];if(rows.count>=512){[rows addObject:@{@"state":@"inventory_limit_reached"}];break;}
    }
    closedir(listing);close(vault);return rows;
}
NSDictionary *STPathsMigrationInventory(NSError **error) {
    if(error)*error=nil;
    if(!STPathsPreferencesDirectory()) {
        if(error)*error=STPathsResolutionError();
        return @{@"state":@"root_unresolved",@"complete":@NO,@"writesPerformed":@NO,@"migrationAvailable":@NO,@"sources":@[],@"captures":@[]};
    }
    NSArray *dirs=STPathsLegacyDirectories(error);if(!dirs)return @{@"state":@"scan_failed",@"complete":@NO,@"writesPerformed":@NO,@"migrationAvailable":@NO,@"sources":@[],@"captures":@[]};
    NSMutableArray *sources=[NSMutableArray array];NSMutableSet *seen=[NSMutableSet set];BOOL blocked=NO,complete=YES;
    int current=open(stpDirectory.fileSystemRepresentation,O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);struct stat currentInfo={0};BOOL hasCurrent=current>=0&&!fstat(current,&currentInfo);if(current>=0)close(current);
    for(NSString *directory in dirs) {
        int fd=open(directory.fileSystemRepresentation,O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
        if(fd<0){if(errno==ENOENT)continue;complete=NO;blocked=YES;[sources addObject:@{@"directory":directory,@"state":@"directory_unreadable",@"errno":@(errno)}];continue;}
        struct stat parent;if(fstat(fd,&parent)||!S_ISDIR(parent.st_mode)||(parent.st_uid!=0&&parent.st_uid!=stpMobile)) {complete=NO;blocked=YES;[sources addObject:@{@"directory":directory,@"state":@"directory_unsafe"}];close(fd);continue;}
        for(NSString *leaf in STPathsLegacyNames()) {
            struct stat info;
            if(fstatat(fd,leaf.fileSystemRepresentation,&info,AT_SYMLINK_NOFOLLOW)) {
                if(errno==ENOENT)continue;complete=NO;blocked=YES;[sources addObject:@{@"directory":directory,@"leaf":leaf,@"state":@"unreadable",@"errno":@(errno)}];continue;
            }
            NSString *identity=[NSString stringWithFormat:@"%llu:%llu",(unsigned long long)info.st_dev,(unsigned long long)info.st_ino];
            BOOL duplicate=[seen containsObject:identity];[seen addObject:identity];
            BOOL active=hasCurrent&&STPathsCIdentity(parent,currentInfo)&&STPathsCLeaf(leaf.fileSystemRepresentation);
            NSString *state=active?@"current":@"legacy_blocked";
            if(!STPathsCRegular(info,stpMobile))state=@"unsafe_preserved";
            else {
                NSData *data=STPathsReadAt(fd,leaf,NULL,NULL);
                id object=data?([leaf.pathExtension isEqual:@"json"]?[NSJSONSerialization JSONObjectWithData:data options:0 error:NULL]:[NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:NULL]):nil;
                if(!object)state=@"invalid_preserved";
                else if(active&&!STPathsDecode(data,leaf,NULL))state=@"invalid_preserved";
                else if([leaf isEqual:ST_BACKUP_LEAF]&&[object isKindOfClass:NSDictionary.class]&&[object[@"schema"] intValue]==3)state=@"open_journal_preserved";
            }
            if(!active||![state isEqual:@"current"])blocked=YES;
            [sources addObject:@{@"directory":directory,@"leaf":leaf,@"state":state,@"bytes":@((long long)info.st_size),@"alias":@(duplicate),@"current":@(active)}];
            if(sources.count>=512){complete=NO;blocked=YES;break;}
        }
        close(fd);if(!complete&&sources.count>=512)break;
    }
    BOOL capturesPending=NO;NSArray *captures=STPathsCaptureInventory(dirs,&capturesPending);blocked=blocked||capturesPending;
    return @{@"state":blocked?@"blocked_preserved":@"current_only",@"complete":@(complete),@"writesPerformed":@NO,@"migrationAvailable":@NO,@"captureRuntimeAvailable":@NO,@"sources":sources,@"captures":captures};
}

// A renamed archive without its final verified seal is still pending. Normal
// saves must not infer success merely because the active directory name moved.
static NSArray<NSString *> *STPathsUnsealedArchives(int dir) {
    DIR *list=fdopendir(openat(dir,".",O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC));if(!list)return nil;
    NSMutableArray *pending=[NSMutableArray array];struct dirent *entry;
    while((entry=readdir(list))) {
        NSString *name=[NSString stringWithUTF8String:entry->d_name];
        if(![name hasPrefix:@".dev.pear.swaptune.migration.committed."]&&![name hasPrefix:@".dev.pear.swaptune.migration.rolledback."])continue;
        int archive=openat(dir,entry->d_name,O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
        BOOL safe=archive>=0&&STCapturePrivateDirectory(archive,stpMobile,NULL);
        NSData *bytes=safe?STPathsReadAt(archive,@"sealed.plist",NULL,NULL):nil;
        id record=bytes?[NSPropertyListSerialization propertyListWithData:bytes options:NSPropertyListImmutable format:NULL error:NULL]:nil;
        NSString *identifier=[record isKindOfClass:NSDictionary.class]?record[@"planID"]:nil;
        if(![identifier isKindOfClass:NSString.class]||![[NSUUID alloc] initWithUUIDString:identifier]||
           ![record[@"schema"] isEqual:@1]||![name hasSuffix:[@"." stringByAppendingString:identifier]]||
           ![name isEqual:[NSString stringWithFormat:@".dev.pear.swaptune.migration.%@.%@",record[@"phase"],identifier]])[pending addObject:name];
        if(archive>=0)close(archive);
        if(pending.count>32)break;
    }
    closedir(list);return pending;
}
BOOL STPathsMaintenancePending(void) {
    NSError *error=nil;int dir=STPathsOpenDirectory(NO,&error);
    if(dir<0)return error.code!=ENOENT;
    struct stat info;BOOL pending=!fstatat(dir,".dev.pear.swaptune.migration",&info,AT_SYMLINK_NOFOLLOW)||errno!=ENOENT;
    NSArray *archives=STPathsUnsealedArchives(dir);close(dir);return pending||!archives||archives.count>0;
}
static BOOL STPathsMigrateLocked(int dir, BOOL *changed, NSError **error) {
    if (changed) *changed = NO;
    // Every explicit save/preflight rechecks retained evidence and legacy
    // inputs. A previous success cannot prove that an old writer stayed quiet.
    // This does not re-resolve the cached root or add work to ordinary reads.
    struct stat pending;
    if(!fstatat(dir,".dev.pear.swaptune.migration",&pending,AT_SYMLINK_NOFOLLOW)||errno!=ENOENT)
        return STPathsFail(error,EBUSY,@"存在未完成迁移证据；原件保持，禁止继续保存");
    NSArray *unsealed=STPathsUnsealedArchives(dir);
    if(!unsealed||unsealed.count)return STPathsFail(error,EBUSY,@"存在尚未封存的迁移收据；保存被阻断，需恢复核查");
    stpMigrationWarning = nil;
    NSArray *directories = STPathsLegacyDirectories(error);
    if (!directories) return NO;
    NSMutableDictionary<NSString *, STPathsSource *> *plan = [NSMutableDictionary dictionary];
    NSMutableArray<STPathsSource *> *cleanup = [NSMutableArray array];
    for (NSString *leaf in STPathsLeaves()) {
        NSArray *sources = STPathsCollect(leaf, NO, directories, dir, error);
        if (!sources) return NO;
        STPathsSource *winner = STPathsNewest(sources);
        if ([leaf isEqual:@"dev.pear.swaptune.settings.plist"]) {
            NSArray *plists = STPathsCollect(leaf, YES, directories, dir, error);
            if (!plists) return NO;
            if(!winner)winner=STPathsNewest(plists);
            [cleanup addObjectsFromArray:plists];
        }
        if (winner) plan[leaf] = winner;
        [cleanup addObjectsFromArray:sources];
    }
    // No safe conditional deletion is proven for non-cooperating legacy
    // writers. Do NOT perform a partial migration or overwrite current data.
    // Fresh/current-only storage may continue; legacy input is left byte-for-
    // byte intact and saving is blocked until an approved migration is proven.
    for(STPathsSource *source in cleanup) {
        if(!source->current) {
            stpMigrationWarning=@"旧配置清理尚未验证；原件全部保留，本次未迁移或保存";
            return STPathsFail(error,ENOTSUP,stpMigrationWarning);
        }
    }
    return YES;
}

BOOL STPathsMigrate(NSError **error) {
    if (error) *error = nil;
    int lock = -1, dir = STPathsBeginWrite(&lock, error);
    if (dir < 0) return NO;
    BOOL committed=NO;BOOL ok=STPathsMigrateLocked(dir,&committed,error);
    STPathsEndWrite(dir,lock);
    if(committed)CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
        (__bridge CFStringRef)STPathsSettingsChangedNotification,NULL,NULL,YES);
    return ok;
}
BOOL STPathsUpdateObject(NSString *leaf, id _Nullable (^transform)(id _Nullable current),
                       BOOL * _Nullable didWrite, NSError * _Nullable * _Nullable error) {
    if (error) *error = nil;
    if (didWrite) *didWrite = NO;
    if (!STPathsCLeaf(leaf.fileSystemRepresentation) || !transform ||
        ![@[ST_SETTINGS_LEAF,ST_PROTECT_LEAF] containsObject:leaf])
        return STPathsFail(error, EINVAL, @"普通保存仅允许设置或名单，禁止改写事务证据");
    int lock = -1, dir = STPathsBeginWrite(&lock, error);
    if (dir < 0) return NO;
    BOOL migrated=NO,ok=STPathsMigrateLocked(dir,&migrated,error),committed=migrated;
    if (ok) {
        NSError *readError = nil;
        NSData *prior = STPathsReadAt(dir, leaf, NULL, &readError);
        if (!prior && readError.code != ENOENT) {
            if (error) *error = readError; ok = NO;
        } else {
            id current = prior ? STPathsDecode(prior, leaf, error) : nil;
            if (prior && !current) ok = NO;
            else {
                id next = transform(current);
                if (!next || [next isEqual:current]) { if (didWrite) *didWrite = migrated; }
                else {
                    NSData *bytes = [NSPropertyListSerialization dataWithPropertyList:next format:NSPropertyListBinaryFormat_v1_0 options:0 error:error];
                    ok = bytes && STPathsWriteAt(dir, bytes, leaf, error);
                    if(ok){committed=YES;if(didWrite)*didWrite=YES;}
                }
            }
        }
    }
    STPathsEndWrite(dir, lock);
    if(committed)
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
            (__bridge CFStringRef)STPathsSettingsChangedNotification, NULL, NULL, YES);
    return ok;
}
NS_ASSUME_NONNULL_END
#include "STMigrationTransaction.inc"
NS_ASSUME_NONNULL_BEGIN
#endif // ST_PATHS_IMPLEMENTATION
NS_ASSUME_NONNULL_END
#endif // !ST_PATHS_C_TEST_ONLY
