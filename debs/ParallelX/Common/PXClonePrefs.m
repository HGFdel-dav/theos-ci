#import "PXClonePrefs.h"
#import "PXClonePaths.h"
#import "PXCloneRootPolicy.h"
#import "PXCloneIdentifier.h"
#include <limits.h>
#include <stdlib.h>
#import <CoreFoundation/CoreFoundation.h>
#include <errno.h>
#include <fcntl.h>
#include <notify.h>
#include <string.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <unistd.h>

NSString *const PXClonePrefsNotification = @"com.niubiprass.parallelxclone/changed";
NSString *const PXClonePrefsErrorDomain = @"com.niubiprass.parallelxclone.prefs";

static NSString *const PXHiddenKey = @"CXHiddenItems";

static BOOL PXOnWorker(dispatch_queue_t queue) {
    return dispatch_get_specific("com.niubiprass.parallelxclone.worker") ==
           (__bridge void *)queue;
}

static NSError *PXPrefsError(PXClonePrefsError code, NSString *message) {
    return [NSError errorWithDomain:PXClonePrefsErrorDomain code:code
                           userInfo:@{NSLocalizedDescriptionKey: message ?: @"prefs error"}];
}

static id PXDeepImmutable(id value) {
    if ([value isKindOfClass:NSDictionary.class]) {
        NSMutableDictionary *out = [NSMutableDictionary dictionaryWithCapacity:[value count]];
        [(NSDictionary *)value enumerateKeysAndObjectsUsingBlock:^(id key, id obj, BOOL *stop) {
            id copy = PXDeepImmutable(obj);
            if (copy) out[key] = copy;
        }];
        return [out copy];
    }
    if ([value isKindOfClass:NSArray.class]) {
        NSMutableArray *out = [NSMutableArray arrayWithCapacity:[value count]];
        for (id obj in (NSArray *)value) {
            id copy = PXDeepImmutable(obj);
            if (copy) [out addObject:copy];
        }
        return [out copy];
    }
    if ([value isKindOfClass:NSDate.class] || [value isKindOfClass:NSData.class] ||
        [value isKindOfClass:NSString.class] || [value isKindOfClass:NSNumber.class])
        return [value copy];
    return [value copy];
}

static NSString *PXVisibleKey(NSString *bundleID, NSString *containerID) {
    return [NSString stringWithFormat:@"%@#%@", bundleID, containerID];
}

static NSArray<NSString *> *PXHiddenList(NSDictionary *snapshot) {
    id raw = snapshot[PXHiddenKey];
    if (![raw isKindOfClass:NSArray.class]) return @[];
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    for (id item in (NSArray *)raw)
        if ([item isKindOfClass:NSString.class] && [item length]) [out addObject:item];
    return out;
}

static NSDictionary * _Nullable PXReadDictionary(NSString *path, NSError **error) {
    NSData *data = [NSData dataWithContentsOfFile:path options:0 error:error];
    if (!data) return nil;
    id plist = [NSPropertyListSerialization propertyListWithData:data
                                                         options:NSPropertyListImmutable
                                                          format:NULL error:error];
    if (![plist isKindOfClass:NSDictionary.class]) {
        if (error) *error = PXPrefsError(PXClonePrefsErrorCorruptStore, @"root is not a dictionary");
        return nil;
    }
    return (NSDictionary *)plist;
}

static BOOL PXSameDictionary(NSDictionary *a, NSDictionary *b) {
    return a == b || [a isEqualToDictionary:b];
}

// The store lives in a preferences domain, so cfprefsd writes the file into the
// active root's Library/Preferences - the same directory the tweak reads. No path
// is assembled or canonicalised here, which is what the old file store got wrong.
NSString *const PXClonePrefsStoreDomain = @"com.niubiprass.clonex";

static NSString *const PXStoreKey = @"CXStore";

static NSDictionary * _Nullable PXReadDomainStore(NSError **error) {
    if (!CFPreferencesAppSynchronize((__bridge CFStringRef)PXClonePrefsStoreDomain)) {
        if (error) *error = PXPrefsError(PXClonePrefsErrorReadFailed, @"preferences domain synchronization failed");
        return nil;
    }
    CFPropertyListRef raw = CFPreferencesCopyAppValue((__bridge CFStringRef)PXStoreKey,
                                                      (__bridge CFStringRef)PXClonePrefsStoreDomain);
    if (!raw) return nil;
    id value = CFBridgingRelease(raw);
    if (![value isKindOfClass:NSDictionary.class]) {
        if (error) *error = PXPrefsError(PXClonePrefsErrorCorruptStore,
                                         @"preferences domain holds a non-dictionary store");
        return nil;
    }
    return (NSDictionary *)value;
}

static NSNumber *PXCloneNativeMenuContains(NSString *identifier) {
    if (!identifier.length ||
        !CFPreferencesAppSynchronize(CFSTR("com.moxuan.parallelx"))) return nil;
    CFPropertyListRef raw = CFPreferencesCopyAppValue(CFSTR("applications"), CFSTR("com.moxuan.parallelx"));
    if (!raw) return @NO; // No native selection key is a known empty selection.
    id value = CFBridgingRelease(raw);
    if (![value isKindOfClass:NSArray.class]) return nil;
    for (id item in (NSArray *)value) if (![item isKindOfClass:NSString.class]) return nil;
    return @([(NSArray *)value containsObject:identifier]);
}

static NSString *PXVerifiedDomainPath(NSError **error) {
    NSString *path = PXCloneCurrentPrefsPath(error);
    NSString *root = PXCloneActiveRoot(error);
    if (!path.length || !root.length) return nil;
    NSString *directory = path.stringByDeletingLastPathComponent;
    if (!PXCloneRootIsAppGroup(root.fileSystemRepresentation) ||
        !PXClonePathIsContained(root.fileSystemRepresentation, directory.fileSystemRepresentation)) {
        if (error) *error = PXPrefsError(PXClonePrefsErrorWriteFailed, @"当前偏好目录不属于已选隐根，未写入。");
        return nil;
    }
    // Only compare the process's logical view with our shared, resolved root.
    // Neither directory is ever passed to the preferences writer as a path.
    NSString *relative = [directory substringFromIndex:root.length];
    char physical[PATH_MAX], logical[PATH_MAX];
    struct stat chosen, mapped;
    if (!realpath(directory.fileSystemRepresentation, physical) ||
        !realpath(relative.fileSystemRepresentation, logical) ||
        stat(physical, &chosen) != 0 || stat(logical, &mapped) != 0 ||
        chosen.st_dev != mapped.st_dev || chosen.st_ino != mapped.st_ino ||
        !PXClonePathIsUnderAppGroup(physical)) {
        if (error) *error = PXPrefsError(PXClonePrefsErrorWriteFailed, @"偏好目录未确认位于当前隐根，未写入");
        return nil;
    }
    struct stat leaf;
    int status = lstat(path.fileSystemRepresentation, &leaf);
    if ((status < 0 && errno != ENOENT) || (status == 0 && !S_ISREG(leaf.st_mode))) {
        if (error) *error = PXPrefsError(PXClonePrefsErrorWriteFailed, @"偏好目标不是普通文件，未写入");
        return nil;
    }
    return path;
}

static BOOL PXWriteDomainStore(NSDictionary *store, NSError **error) {
    NSString *verifiedPath = PXVerifiedDomainPath(error);
    if (!verifiedPath) return NO;
    CFPreferencesSetAppValue((__bridge CFStringRef)PXStoreKey,
                             (__bridge CFPropertyListRef)store,
                             (__bridge CFStringRef)PXClonePrefsStoreDomain);
    for (int attempt = 0; attempt < 2; attempt++) {
        if (CFPreferencesAppSynchronize((__bridge CFStringRef)PXClonePrefsStoreDomain) &&
            PXSameDictionary(PXReadDomainStore(NULL), store)) {
            NSString *readPath = PXVerifiedDomainPath(NULL);
            NSDictionary *disk = readPath ? PXReadDictionary(readPath, NULL) : nil;
            if ([readPath isEqual:verifiedPath] && [disk[PXStoreKey] isKindOfClass:NSDictionary.class] &&
                PXSameDictionary(disk[PXStoreKey], store)) return YES;
        }
        usleep(20000);
    }
    if (error) *error = PXPrefsError(PXClonePrefsErrorReadbackMismatch,
                                     @"写入后未能确认保存结果，请重新进入此页核对。");
    return NO;
}

// Unknown keys are kept (forward compatibility); the hidden list is normalised.
static NSDictionary * _Nullable PXCloneNormalizedStore(NSDictionary *store, NSError **error) {
    id hidden = store[PXHiddenKey];
    if (hidden && ![hidden isKindOfClass:NSArray.class]) {
        if (error) *error = PXPrefsError(PXClonePrefsErrorCorruptStore,
                                         @"hidden list is not an array");
        return nil;
    }
    for (id item in (NSArray *)hidden) {
        if (![item isKindOfClass:NSString.class]) {
            if (error) *error = PXPrefsError(PXClonePrefsErrorCorruptStore,
                                             @"hidden list holds a non-string entry");
            return nil;
        }
    }
    // A malformed off-event map must not disable every menu update silently.
    id resets = store[@"CXSelectionResets"];
    if (resets && ![resets isKindOfClass:NSDictionary.class]) {
        if (error) *error = PXPrefsError(PXClonePrefsErrorCorruptStore, @"菜单状态无法读取，未写入。");
        return nil;
    }
    for (id key in (NSDictionary *)resets) {
        id revision = resets[key];
        if (![key isKindOfClass:NSString.class] || ![key length] ||
            ![revision isKindOfClass:NSString.class] || ![revision length]) {
            if (error) *error = PXPrefsError(PXClonePrefsErrorCorruptStore, @"菜单状态不完整，未写入。");
            return nil;
        }
    }
    NSMutableDictionary *out = [store mutableCopy];
    out[PXHiddenKey] = PXHiddenList(store);
    return [out copy];
}

static NSDictionary * _Nullable PXCloneFileFingerprint(NSString *path) {
    if (![path isKindOfClass:NSString.class] || !path.length) return nil;
    NSDictionary *attributes = [NSFileManager.defaultManager attributesOfItemAtPath:path error:NULL];
    struct stat st;
    if (!attributes || lstat(path.fileSystemRepresentation, &st) != 0 || !S_ISREG(st.st_mode)) return nil;
    return @{ @"mtime": attributes[NSFileModificationDate] ?: NSDate.distantPast,
              @"size": attributes[NSFileSize] ?: @0,
              @"device": @((unsigned long long)st.st_dev), @"inode": @((unsigned long long)st.st_ino) };
}

static BOOL PXCloneFingerprintIsNewer(NSDictionary *a, NSDictionary *b) {
    if (!a) return NO;
    if (!b) return YES;
    NSDate *left = a[@"mtime"];
    NSDate *right = b[@"mtime"];
    if (![left isEqualToDate:right]) return [left laterDate:right] == left;
    return [a[@"size"] longLongValue] > [b[@"size"] longLongValue];
}


@interface PXClonePrefs () {
    dispatch_queue_t _worker;
    NSLock *_lock;
    NSDictionary *_snapshot;
    NSError *_storageError;
    NSString *_loadedRoot;
    BOOL _loaded;
    BOOL _reloadQueued;
    int _notifyToken;
}
@end

@implementation PXClonePrefs

+ (instancetype)shared {
    static PXClonePrefs *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [[PXClonePrefs alloc] init]; });
    return shared;
}

- (instancetype)init {
    self = [super init];
    if (!self) return nil;
    _worker = dispatch_queue_create("com.niubiprass.parallelxclone.worker", DISPATCH_QUEUE_SERIAL);
    dispatch_queue_set_specific(_worker, "com.niubiprass.parallelxclone.worker",
                                (__bridge void *)_worker, NULL);
    _lock = [[NSLock alloc] init];
    _snapshot = @{};
    _loaded = NO;
    _reloadQueued = NO;

    __weak typeof(self) weakSelf = self;
    notify_register_dispatch(PXClonePrefsNotification.UTF8String, &_notifyToken,
                             dispatch_get_main_queue(), ^(int token) {
        [weakSelf _queueReload];
    });

    dispatch_async(_worker, ^{
        NSError *error = nil;
        if (![weakSelf _loadLockedWithError:&error]) {
            [weakSelf _setError:error];
        }
    });
    return self;
}

- (void)dealloc {
    if (_notifyToken) notify_cancel(_notifyToken);
}

#pragma mark - Public

- (BOOL)reloadSnapshot:(NSError **)error {
    if (NSThread.isMainThread) {
        if (error) *error = PXPrefsError(PXClonePrefsErrorMainThreadLoad, @"reload on main thread");
        return NO;
    }

    __block BOOL ok = NO;
    __block NSError *result = nil;
    void (^work)(void) = ^{
        ok = [self _loadLockedWithError:&result];
        if (!ok) [self _setError:result];
    };
    if (PXOnWorker(_worker)) work();
    else dispatch_sync(_worker, work);

    if (!ok && error) *error = result;
    return ok;
}

- (NSDictionary *)snapshot {
    [_lock lock];
    NSDictionary *snapshot = _snapshot;
    [_lock unlock];
    return snapshot;
}

- (BOOL)isLoaded {
    [_lock lock]; BOOL loaded = _loaded; [_lock unlock]; return loaded;
}

- (BOOL)isVisibleBundle:(NSString *)bundleID container:(NSString *)containerID {
    if (!bundleID.length || !containerID.length) return NO;
    [_lock lock];
    BOOL loaded = _loaded;
    NSDictionary *snapshot = _snapshot;
    [_lock unlock];
    if (!loaded) return NO;
    return ![PXHiddenList(snapshot) containsObject:PXVisibleKey(bundleID, containerID)];
}

- (void)setVisible:(BOOL)visible
            bundle:(NSString *)bundleID
         container:(NSString *)containerID
        completion:(void (^)(BOOL, NSError *))completion {
    NSString *bundle = [bundleID copy];
    NSString *container = [containerID copy];
    void (^done)(BOOL, NSError *) = [completion copy];

    if (!bundle.length || !container.length) {
        NSError *error = PXPrefsError(PXClonePrefsErrorWriteFailed, @"empty bundle/container");
        [self _finishOnMain:done ok:NO error:error];
        return;
    }

    dispatch_async(_worker, ^{
        NSString *key = PXVisibleKey(bundle, container);
        NSString *identifier = PXCloneVirtualIdentifierForBundle(bundle, container);
        NSError *error = nil;
        BOOL ok = [self _mutateVisibility:visible key:key selectionID:identifier error:&error];
        if (ok) {
            int token = 0;
            notify_post(PXClonePrefsNotification.UTF8String);
            (void)token;
        } else {
            [self _setError:error];
        }
        [self _finishOnMain:done ok:ok error:error];
    });
}

- (NSError *)storageError {
    [_lock lock];
    NSError *error = _storageError;
    [_lock unlock];
    return error;
}

#pragma mark - Worker

- (void)_queueReload {
    [_lock lock];
    if (_reloadQueued) { [_lock unlock]; return; }
    _reloadQueued = YES;
    [_lock unlock];

    // Notifications received during an in-progress read must get one more
    // pass. Clear the flag before reading, not after publishing.
    dispatch_async(self->_worker, ^{
        [_lock lock];
        _reloadQueued = NO;
        [_lock unlock];
        NSError *error = nil;
        if (![self _loadLockedWithError:&error]) [self _setError:error];
    });
}

- (void)_finishOnMain:(void (^)(BOOL, NSError *))completion ok:(BOOL)ok error:(NSError *)error {
    if (!completion) return;
    dispatch_async(dispatch_get_main_queue(), ^{ completion(ok, error); });
}

- (void)_setError:(NSError *)error {
    [_lock lock];
    _storageError = error;
    [_lock unlock];
}

- (void)_publish:(NSDictionary *)snapshot root:(NSString *)root {
    NSDictionary *immutable = PXDeepImmutable(snapshot ?: @{});
    [_lock lock];
    _snapshot = immutable;
    _loaded = YES;
    _storageError = nil;
    _loadedRoot = root;
    [_lock unlock];
}

// Must run on the worker. Returns NO with an error; never publishes defaults.
- (BOOL)_loadLockedWithError:(NSError **)error {
    NSError *readError = nil;
    NSDictionary *stored = PXReadDomainStore(&readError);
    if (readError) {
        if (error) *error = readError;
        return NO;
    }
    if (stored) {
        NSDictionary *normalized = PXCloneNormalizedStore(stored, error);
        if (!normalized) return NO;
        [self _publish:normalized root:PXClonePrefsStoreDomain];
        return YES;
    }
    // Do not replace a previously populated store on a transient missing read.
    if (self.isLoaded && self.snapshot.count) {
        if (error) *error = PXPrefsError(PXClonePrefsErrorReadFailed, @"原设置暂时读不到，请稍后再试。");
        return NO;
    }
    return [self _importLegacyStoreWithError:error];
}

// The domain is empty, so this is a fresh install or an upgrade from the old
// file-based store. Import the newest readable copy once, then keep using the
// domain. A copy that changed while we were writing is left alone; verified
// copies are removed so a later re-jailbreak cannot resurrect stale data, and any
// failure leaves every source file untouched.
- (BOOL)_importLegacyStoreWithError:(NSError **)error {
    NSString *ownPath = PXCloneCurrentPrefsPath(error);
    if (!ownPath.length) return NO;
    struct stat existing;
    int probe = lstat(ownPath.fileSystemRepresentation, &existing);
    if ((probe < 0 && errno != ENOENT) || (probe == 0 && !S_ISREG(existing.st_mode))) {
        if (error) *error = PXPrefsError(PXClonePrefsErrorReadFailed, @"原设置暂时无法核对，未导入或覆盖。");
        return NO;
    }
    NSMutableArray<NSString *> *sources = [NSMutableArray arrayWithObject:ownPath];
    [sources addObjectsFromArray:PXCloneLegacyPrefsSources(NULL)];

    NSMutableDictionary<NSString *, NSDictionary *> *fingerprints = [NSMutableDictionary dictionary];
    for (NSString *path in sources) {
        NSDictionary *fingerprint = PXCloneFileFingerprint(path);
        if (fingerprint) fingerprints[path] = fingerprint;
    }

    NSString *chosenPath = nil;
    NSDictionary *chosen = nil;
    NSMutableDictionary *sourceSnapshots = [NSMutableDictionary dictionary];
    for (NSString *path in sources) {
        NSDictionary *raw = PXReadDictionary(path, NULL);
        if (!raw && probe == 0 && [path isEqualToString:ownPath]) {
            if (error) *error = PXPrefsError(PXClonePrefsErrorReadFailed, @"当前设置文件无法读取，未覆盖。");
            return NO;
        }
        if (!raw) continue;
        id domainStore = raw[PXStoreKey];
        // A previous CFPreferences file wraps the store under CXStore. Import
        // the actual visibility store, never wrap CXStore a second time.
        NSDictionary *payload = domainStore ? ([domainStore isKindOfClass:NSDictionary.class] ? domainStore : nil) : raw;
        NSDictionary *candidate = payload ? PXCloneNormalizedStore(payload, NULL) : nil;
        if (!candidate && [path isEqualToString:ownPath]) {
            if (error) *error = PXPrefsError(PXClonePrefsErrorCorruptStore, @"当前设置内容不完整，未使用旧副本覆盖。");
            return NO;
        }
        if (!candidate) continue;
        sourceSnapshots[path] = raw;
        if (!chosen || PXCloneFingerprintIsNewer(fingerprints[path], fingerprints[chosenPath])) {
            chosen = candidate;
            chosenPath = path;
        }
    }

    if (!chosen) {
        [self _publish:@{} root:PXClonePrefsStoreDomain];
        return YES;
    }

    NSError *writeError = nil;
    if (!PXWriteDomainStore(chosen, &writeError)) {
        if (error) *error = writeError;
        return NO;
    }

    NSDictionary *readback = PXReadDomainStore(NULL);
    if (!readback || !PXSameDictionary(readback, chosen)) {
        if (error) *error = PXPrefsError(PXClonePrefsErrorReadbackMismatch,
                                         @"migration readback mismatch");
        return NO;
    }

    for (NSString *path in sources) {
        if ([path isEqualToString:ownPath] || PXCloneIsCurrentPrefsFile(path)) continue;
        NSDictionary *before = fingerprints[path];
        NSDictionary *now = PXCloneFileFingerprint(path);
        if (!before || !now || ![before isEqual:now]) continue;
        NSDictionary *reviewed = sourceSnapshots[path];
        if (!reviewed || !PXSameDictionary(reviewed, PXReadDictionary(path, NULL))) continue;
        [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
    }

    [self _publish:readback root:PXClonePrefsStoreDomain];
    return YES;
}

// Must run on the worker. Read-modify-write against the domain; the published
// snapshot only moves once the domain read back what was written.
- (BOOL)_mutateVisibility:(BOOL)visible key:(NSString *)key
             selectionID:(NSString *)identifier error:(NSError **)error {
    // A failed first read/migration is not permission to replace an unknown
    // store. Recheck on the serial worker, never synchronously in the UI.
    if (!self.isLoaded && ![self _loadLockedWithError:error]) return NO;
    NSError *readError = nil;
    NSDictionary *current = PXReadDomainStore(&readError);
    if (readError) { if (error) *error = readError; return NO; }
    if (!current && self.snapshot.count) {
        if (error) *error = PXPrefsError(PXClonePrefsErrorReadFailed, @"原设置暂时读不到，未写入。请重新进入此页确认。");
        return NO;
    }
    if (current && !PXCloneNormalizedStore(current, error)) return NO;
    NSMutableArray<NSString *> *hidden = [PXHiddenList(current) mutableCopy];
    if (visible) {
        [hidden removeObject:key];
    } else if (![hidden containsObject:key]) {
        [hidden addObject:key];
    }

    NSMutableDictionary *dictionary = [(current ?: @{}) mutableCopy];
    // Only create a one-shot removal when the native ARC list actually
    // contains this item. A previous native '-' leaves it absent; recording
    // a reset then would incorrectly eat a later manual '+'. Read this other
    // app's domain on the worker, never from the Settings UI thread.
    if (!visible) {
        NSNumber *selected = PXCloneNativeMenuContains(identifier);
        if (!selected) {
            if (error) *error = PXPrefsError(PXClonePrefsErrorReadFailed,
                @"原版菜单选择暂时无法核对，开关未写入。请稍后重试。");
            return NO;
        }
        NSDictionary *prior = current[@"CXSelectionResets"];
        if (prior && ![prior isKindOfClass:NSDictionary.class]) {
            if (error) *error = PXPrefsError(PXClonePrefsErrorCorruptStore, @"菜单状态无法读取，未写入。");
            return NO;
        }
        NSMutableDictionary *resets = [prior mutableCopy] ?: [NSMutableDictionary dictionary];
        if (selected.boolValue) resets[key] = NSUUID.UUID.UUIDString;
        else [resets removeObjectForKey:key];
        if (resets.count) dictionary[@"CXSelectionResets"] = [resets copy];
        else [dictionary removeObjectForKey:@"CXSelectionResets"];
    }
    dictionary[PXHiddenKey] = [hidden sortedArrayUsingSelector:@selector(compare:)];

    NSError *writeError = nil;
    if (!PXWriteDomainStore(dictionary, &writeError)) {
        if (error) *error = writeError;
        return NO;
    }

    NSDictionary *readback = PXReadDomainStore(NULL);
    if (!readback || !PXSameDictionary(readback, dictionary)) {
        if (error) *error = PXPrefsError(PXClonePrefsErrorReadbackMismatch,
                                         @"保存结果与预期不一致，请重新进入此页核对。");
        // Failed readback never replaces the last confirmed in-memory value.
        return NO;
    }

    [self _publish:readback root:PXClonePrefsStoreDomain];
    return YES;
}
@end
