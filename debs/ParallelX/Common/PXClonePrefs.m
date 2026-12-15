#import "PXClonePrefs.h"
#import "PXClonePaths.h"
#import "PXAccountStorageIO.h"
#import "PXWindowMemoryStore.h"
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
    return a == b || (a && b && [a isEqualToDictionary:b]);
}

// The original file name and CXStore wrapper stay compatible with 0.128.
// Account IO has exactly one authority; CFPreferences still owns the distinct
// native ARC menu. Never mix cached domain values with direct file writes.
NSString *const PXClonePrefsStoreDomain = @"com.niubiprass.clonex";
static NSString *const PXStoreKey = @"CXStore";

static void PXAccountDiagnostic(NSString *event, NSDictionary *details) {
    // Existing bounded, user-switchable diagnostics. Never pass a key, name,
    // bundle, container ID, full path or serialized settings here.
    [PXWindowMemoryStore.shared diagnostic:event details:details];
}

static NSError *PXAccountFailure(PXClonePrefsError code, NSInteger step, NSString *message, int status) {
    NSString *text = [NSString stringWithFormat:@"%@（A%02ld，%d）", message,(long)step,status];
    return [NSError errorWithDomain:PXClonePrefsErrorDomain code:code userInfo:@{
        NSLocalizedDescriptionKey:text, @"step":@(step), @"status":@(status)}];
}

static NSDictionary *PXAccountDocument(int directory, NSError **error) {
    void *bytes = NULL; size_t length = 0; int status = 0;
    PXCloneTraceReadResult state = PXCloneReadTraceAt(directory,PX_ACCOUNT_FILE,&bytes,&length,&status);
    if (state == PXCloneTraceReadMissing) return nil;
    if (state != PXCloneTraceReadOK) {
        if (error) *error = PXAccountFailure(PXClonePrefsErrorReadFailed,3,@"账号设置文件无法读取",status);
        return nil;
    }
    NSData *data = [NSData dataWithBytesNoCopy:bytes length:length freeWhenDone:YES];
    id doc = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:NULL];
    if (![doc isKindOfClass:NSDictionary.class] ||
        (doc[PXStoreKey] && ![doc[PXStoreKey] isKindOfClass:NSDictionary.class])) {
        if (error) *error = PXAccountFailure(PXClonePrefsErrorCorruptStore,4,@"账号设置格式异常，未覆盖",EINVAL);
        return nil;
    }
    return doc;
}

// Readers never create directories, files or locks. Only the Settings worker
// can commit; it rechecks the previous value while holding the on-disk lock.
static NSDictionary *PXAccountAccess(NSDictionary *replacement, NSDictionary *expected, NSError **error) {
    BOOL writer = replacement != nil;
#if defined(PXWM_STORE_RUNTIME_ONLY)
    if (writer) {
        if (error) *error = PXAccountFailure(PXClonePrefsErrorWriteFailed,1,@"账号设置仅允许由设置页保存",EPERM);
        return nil;
    }
#endif
    NSString *root = PXCloneActiveRoot(NULL);
    NSString *file = PXCloneCurrentPrefsPath(NULL);
    NSString *parent = file.stringByDeletingLastPathComponent;
    if (!root.length || !parent.length || ![file.lastPathComponent isEqualToString:@PX_ACCOUNT_FILE] ||
        !PXCloneValidateRoot(root,NULL)) {
        if (error) *error = PXAccountFailure(PXClonePrefsErrorReadFailed,1,@"无法确认账号保存位置",EINVAL);
        return nil;
    }
    const char *base = root.fileSystemRepresentation, *folder = parent.fileSystemRepresentation;
    if (!base || !folder) {
        if (error) *error = PXAccountFailure(PXClonePrefsErrorReadFailed,1,@"账号设置位置无法解析",EINVAL);
        return nil;
    }
    PXAccountFiles files;
    int rc = PXAccountOpen(&files,base,folder,writer);
    if (rc) {
        if (error) *error = PXAccountFailure(writer ? PXClonePrefsErrorWriteFailed : PXClonePrefsErrorReadFailed,
            writer ? 2 : 10,writer ? @"无法锁定账号设置目录" : @"无法打开账号设置目录",rc);
        return nil;
    }
    @try {
        NSError *failure = nil;
        NSDictionary *document = PXAccountDocument(files.directory,&failure);
        if (failure) { if (error) *error = failure; return nil; }
        NSDictionary *old = document[PXStoreKey] ?: document;
        rc = PXAccountCheck(&files,base,folder);
        if (rc) {
            if (error) *error = PXAccountFailure(PXClonePrefsErrorReadFailed,5,@"账号目录已变化，请重新进入",rc);
            return nil;
        }
        if (!writer) return old;
        if (!PXSameDictionary(expected,old)) {
            if (error) *error = PXAccountFailure(PXClonePrefsErrorWriteFailed,6,@"账号设置已变化，未覆盖，请重新进入",EAGAIN);
            return nil;
        }
        NSMutableDictionary *next = [document mutableCopy] ?: [NSMutableDictionary dictionary];
        next[PXStoreKey] = replacement;
        if (!document[PXStoreKey]) {
            // A flat legacy file is promoted once. Keep unknown sibling keys.
            [next removeObjectForKey:PXHiddenKey];
            [next removeObjectForKey:@"CXSelectionResets"];
        }
        NSData *data = [NSPropertyListSerialization dataWithPropertyList:next
                         format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
        if (!data.length || data.length > PXCloneTraceReadLimit) {
            if (error) *error = PXAccountFailure(PXClonePrefsErrorWriteFailed,7,@"账号设置不能编码或超出大小限制",data.length ? EFBIG : EINVAL);
            return nil;
        }
        bool afterWrite = false;
        rc = PXAccountCommit(&files,base,folder,data.bytes,data.length,&afterWrite);
        if (rc) {
            if (error) *error = afterWrite ?
                PXAccountFailure(PXClonePrefsErrorReadbackMismatch,9,@"写入后未确认，请重新进入核对",rc) :
                PXAccountFailure(PXClonePrefsErrorWriteFailed,8,@"账号设置未写入",rc);
            return nil;
        }
        NSDictionary *verified = PXAccountDocument(files.directory,&failure);
        rc = PXAccountCheck(&files,base,folder);
        if (rc || failure || !verified || ![next isEqualToDictionary:verified]) {
            if (error) *error = PXAccountFailure(PXClonePrefsErrorReadbackMismatch,9,@"读回不一致，请重新进入核对",rc ?: EIO);
            return nil;
        }
        return verified[PXStoreKey];
    } @finally {
        PXAccountClose(&files);
    }
}

static NSDictionary *PXReadDomainStore(NSError **error) {
    return PXAccountAccess(nil,nil,error);
}
static BOOL PXWriteDomainStore(NSDictionary *store, NSDictionary *expected, NSError **error) {
    if (!store) return NO;
    NSDictionary *verified = PXAccountAccess(store,expected,error);
    return verified && [store isEqualToDictionary:verified];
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
    NSUInteger _tapSerial;
    BOOL _legacyPreview; // worker only: waiting for the Settings importer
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
        NSUInteger serial = ++self->_tapSerial;
        PXAccountDiagnostic(@"account_switch_request",@{@"serial":@(serial),@"on":@(visible)});
        BOOL ok = [self _mutateVisibility:visible key:key selectionID:identifier error:&error];
        int posted = -1;
        if (ok) {
            posted = notify_post(PXClonePrefsNotification.UTF8String);
        } else {
            [self _setError:error];
        }
        NSNumber *revision = self.snapshot[@"CXAccountRevision"];
        PXAccountDiagnostic(ok ? @"account_switch_verified" : @"account_switch_failed",
            @{@"serial":@(serial),@"on":@(visible),@"code":@(error.code),@"post":@(posted),
              @"revision":ok && [revision isKindOfClass:NSNumber.class] ? revision : @0,
              @"step":error.userInfo[@"step"] ?: @0,@"status":error.userInfo[@"status"] ?: @0});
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
        BOOL ok = [self _loadLockedWithError:&error];
        if (!ok) [self _setError:error];
#if defined(PXWM_STORE_RUNTIME_ONLY)
        NSNumber *revision = self.snapshot[@"CXAccountRevision"];
        PXAccountDiagnostic(@"account_runtime_reload",@{@"loaded":@(ok),@"code":@(error.code),
            @"revision":ok && [revision isKindOfClass:NSNumber.class] ? revision : @0,
            @"step":error.userInfo[@"step"] ?: @0,@"status":error.userInfo[@"status"] ?: @0});
#endif
    });
}

- (void)_finishOnMain:(void (^)(BOOL, NSError *))completion ok:(BOOL)ok error:(NSError *)error {
    if (!completion) return;
    dispatch_async(dispatch_get_main_queue(), ^{ completion(ok, error); });
}

- (void)_setError:(NSError *)error {
    [_lock lock];
    BOOL changed = !_storageError || _storageError.code != error.code ||
        ![_storageError.localizedDescription isEqual:error.localizedDescription];
    _storageError = error;
    [_lock unlock];
    if (changed && error) PXAccountDiagnostic(@"account_storage_error",@{
        @"code":@(error.code),@"step":error.userInfo[@"step"] ?: @0,@"status":error.userInfo[@"status"] ?: @0});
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

// Only a confirmed absent store may yield fresh-install defaults.
- (BOOL)_loadLockedWithError:(NSError **)error {
    NSError *readError = nil;
    NSDictionary *stored = PXReadDomainStore(&readError);
    if (readError) {
        if (error) *error = readError;
        return NO;
    }
    if (stored) {
        _legacyPreview = NO;
        NSDictionary *normalized = PXCloneNormalizedStore(stored, error);
        if (!normalized) return NO;
        [self _publish:normalized root:PXClonePrefsStoreDomain];
        return YES;
    }
    // A read-only runtime can see a legacy snapshot before Settings opens.
    // Repeated refreshes must keep that preview until a real file appears.
    if (_legacyPreview && self.isLoaded) {
        [self _publish:self.snapshot root:PXClonePrefsStoreDomain];
        return YES;
    }
    // Do not replace a previously populated store on a transient missing read.
    if (self.isLoaded && self.snapshot.count) {
        if (error) *error = PXPrefsError(PXClonePrefsErrorReadFailed, @"原设置暂时读不到，请稍后再试。");
        return NO;
    }
    // A still-empty active file does not justify scanning legacy roots on
    // each menu refresh. A later real file will still be noticed above.
    if (self.isLoaded) { [self _publish:@{} root:PXClonePrefsStoreDomain]; return YES; }
    return [self _importLegacyStoreWithError:error];
}

// The active file is absent. Only Settings may import legacy copies.
// A late arrival in the active location wins over any migration candidate.
// Read back before any cleanup. A copy that changed while we were writing is left alone; verified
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

    // A new active file may have appeared after the initial ENOENT.
    if (probe == 0) {
        NSDictionary *active = PXReadDomainStore(error);
        NSDictionary *checked = active ? PXCloneNormalizedStore(active,error) : nil;
        if (!checked) {
            if (!active && error && !*error) *error = PXPrefsError(PXClonePrefsErrorReadFailed,@"账号设置已变化，请重新进入。");
            return NO;
        }
        [self _publish:checked root:PXClonePrefsStoreDomain];
        return YES;
    }
#if defined(PXWM_STORE_RUNTIME_ONLY)
    _legacyPreview = YES;
    [self _publish:chosen root:PXClonePrefsStoreDomain];
    return YES;
#else
    NSError *writeError = nil;
    if (!PXWriteDomainStore(chosen, nil, &writeError)) {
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
    notify_post(PXClonePrefsNotification.UTF8String);
    return YES;
#endif
}

// Worker-only. Commit against the previously read value and publish only
// after a fresh read of the account document agrees with the requested change.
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
    // Short-lived correlation number only. Not derived from account data.
    dictionary[@"CXAccountRevision"] = @(1ULL + arc4random());

    NSError *writeError = nil;
    if (!PXWriteDomainStore(dictionary, current, &writeError)) {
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
