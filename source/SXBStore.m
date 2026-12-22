#import "SXBStore.h"
#import "SXBPaths.h"
#import <sys/stat.h>
#import <sys/file.h>
#import <fcntl.h>
#import <unistd.h>
#import <dirent.h>
#import <errno.h>
#import <math.h>
#import <string.h>
#import <stdlib.h>
#import <limits.h>

NSString * const SXBStoreErrorDomain = @"SXBStoreErrorDomain";
static const NSUInteger SXBMaxArchive = 64u * 1024u * 1024u;
static const NSUInteger SXBMaxFile = 16u * 1024u * 1024u;
static const NSUInteger SXBMaxEntries = 2048;
static NSString * const SXBPending = @"pending.plist";
static NSString * const SXBLatest = @"latest.plist";

static BOOL SXBFail(NSError **out, SXBStoreErrorCode code, NSString *message) {
    if (out) *out = [NSError errorWithDomain:SXBStoreErrorDomain code:code
                                  userInfo:@{NSLocalizedDescriptionKey:message}];
    return NO;
}
static BOOL SXBIO(NSError **out) {
    // Do not include filenames, contents, or localized POSIX messages in diagnostics.
    return SXBFail(out, SXBStoreErrorFilesystem, @"无法安全读写或核对文件，请检查储存空间和访问权限。");
}
static BOOL SXBKeys(NSDictionary *d, NSArray *keys) {
    return [d isKindOfClass:NSDictionary.class] && d.count == keys.count &&
        [[NSSet setWithArray:d.allKeys] isEqualToSet:[NSSet setWithArray:keys]];
}
static BOOL SXBName(NSString *s) {
    if (![s isKindOfClass:NSString.class] || !s.length ||
        ![s isEqualToString:s.precomposedStringWithCanonicalMapping] ||
        [s rangeOfCharacterFromSet:[NSCharacterSet controlCharacterSet]].location != NSNotFound ||
        [s containsString:@"\\"] || [s hasPrefix:@"/"] || [s hasSuffix:@"/"]) return NO;
    NSData *bytes = [s dataUsingEncoding:NSUTF8StringEncoding];
    NSArray *parts = [s componentsSeparatedByString:@"/"];
    if (!bytes || bytes.length > 1024 || parts.count > 16) return NO;
    for (NSString *part in parts) {
        if (!part.length || [part isEqual:@"."] || [part isEqual:@".."] ||
            [part lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > 255) return NO;
    }
    return YES;
}
static BOOL SXBRegular(struct stat s) { return S_ISREG(s.st_mode) && s.st_nlink == 1; }
static BOOL SXBSame(struct stat a, struct stat b) {
    return a.st_dev == b.st_dev && a.st_ino == b.st_ino && a.st_mode == b.st_mode &&
        a.st_nlink == b.st_nlink && a.st_size == b.st_size &&
        a.st_mtimespec.tv_sec == b.st_mtimespec.tv_sec &&
        a.st_mtimespec.tv_nsec == b.st_mtimespec.tv_nsec &&
        a.st_ctimespec.tv_sec == b.st_ctimespec.tv_sec &&
        a.st_ctimespec.tv_nsec == b.st_ctimespec.tv_nsec;
}
static int SXBDirAt(int parent, NSString *name, BOOL create, BOOL privateDir, NSError **error) {
    BOOL created = NO;
    if (create) {
        struct stat current;
        if (fstatat(parent,name.fileSystemRepresentation,&current,AT_SYMLINK_NOFOLLOW)) {
            if (errno != ENOENT || mkdirat(parent,name.fileSystemRepresentation,0700)) {
                SXBIO(error); return -1;
            }
            created = YES;
        }
    }
    int fd = openat(parent, name.fileSystemRepresentation, O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
    struct stat s;
    if (fd < 0 || fstat(fd, &s) || !S_ISDIR(s.st_mode) ||
        (privateDir && (s.st_uid != geteuid() || (s.st_mode & 0077)))) {
        if (fd >= 0) close(fd); SXBIO(error); return -1;
    }
    if (created && fsync(parent)) { close(fd); SXBIO(error); return -1; }
    return fd;
}
// Only for a coordinated, picker-provided copy. Never used to select a restore destination.
static int SXBPickerParent(NSString *path, NSError **error) {
    char resolved[PATH_MAX];
    if (!path.isAbsolutePath || !realpath(path.fileSystemRepresentation,resolved)) {
        SXBIO(error); return -1;
    }
    NSString *normal = [[NSFileManager defaultManager] stringWithFileSystemRepresentation:resolved length:strlen(resolved)];
    BOOL alias = ([path hasPrefix:@"/var/"] || [path hasPrefix:@"/tmp/"]) &&
                 [normal isEqualToString:[@"/private" stringByAppendingString:path]];
    if (!alias && ![path isEqualToString:normal]) { SXBIO(error); return -1; }
    int fd = open(resolved,O_RDONLY|O_DIRECTORY|O_CLOEXEC|O_NOFOLLOW_ANY);
    if (fd < 0) SXBFail(error,SXBStoreErrorFilesystem,@"无法打开所选文件夹，请将文件存到本机后再选取。");
    return fd;
}
// Missing paths return -2, unsafe/unreadable paths -1. Never creates ancestors here.
static int SXBParent(int root, NSString *path, NSError **error) {
    NSArray *parts = [path componentsSeparatedByString:@"/"];
    int fd = dup(root);
    if (fd < 0) { SXBIO(error); return -1; }
    for (NSUInteger i = 0; i + 1 < parts.count; i++) {
        struct stat s;
        if (fstatat(fd, [parts[i] fileSystemRepresentation], &s, AT_SYMLINK_NOFOLLOW)) {
            int e = errno; close(fd);
            if (e == ENOENT) return -2;
            SXBIO(error); return -1;
        }
        int next = SXBDirAt(fd, parts[i], NO, NO, error); close(fd); fd = next;
        if (fd < 0) return -1;
    }
    return fd;
}
static NSData *SXBReadAt(int parent, NSString *name, NSUInteger limit, NSError **error) {
    int fd = openat(parent, name.fileSystemRepresentation, O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC);
    struct stat before, after;
    if (fd < 0 || fstat(fd, &before) || !SXBRegular(before) || before.st_size < 0 ||
        (uint64_t)before.st_size > limit) {
        if (fd >= 0) close(fd); SXBIO(error); return nil;
    }
    NSMutableData *data = [NSMutableData dataWithLength:(NSUInteger)before.st_size];
    NSUInteger offset = 0;
    while (offset < data.length) {
        ssize_t n = read(fd, (char *)data.mutableBytes + offset, data.length - offset);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) { close(fd); SXBIO(error); return nil; }
        offset += (NSUInteger)n;
    }
    char extra;
    ssize_t n; do { n = read(fd, &extra, 1); } while (n < 0 && errno == EINTR);
    BOOL good = n == 0 && !fstat(fd, &after) && SXBSame(before, after);
    close(fd);
    if (!good) { SXBIO(error); return nil; }
    return [data copy];
}
// Called under the store lock. Only public exports get a human-readable name.
static NSString *SXBExportName(int exports, NSDate *createdAt, NSTimeZone *zone, NSError **error) {
    NSDateFormatter *format = [NSDateFormatter new];
    format.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    format.calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    format.timeZone = zone;
    format.dateFormat = @"yyyy-MM-dd_HH-mm-ss";
    NSString *stamp = [format stringFromDate:createdAt];
    if (stamp.length != 19 || [stamp containsString:@"/"]) { SXBIO(error); return nil; }
    // Match the existing Exports directory limit. Never follow an occupied name.
    for (unsigned n = 1; n <= 256; n++) {
        NSString *suffix = n == 1 ? @"" : [NSString stringWithFormat:@"-%u",n];
        NSString *name = [NSString stringWithFormat:@"SystemX-设置备份-%@%@.systemxbackup",stamp,suffix];
        if (!SXBName(name)) { SXBIO(error); return nil; }
        struct stat st;
        if (fstatat(exports,name.fileSystemRepresentation,&st,AT_SYMLINK_NOFOLLOW) == 0) continue;
        if (errno == ENOENT) return name;
        SXBIO(error); return nil;
    }
    SXBFail(error,SXBStoreErrorFilesystem,@"同一时间的备份过多，请稍后重试。");
    return nil;
}
static BOOL SXBRequireAbsent(int parent, NSString *name, NSError **error) {
    struct stat st;
    if (!fstatat(parent,name.fileSystemRepresentation,&st,AT_SYMLINK_NOFOLLOW))
        return SXBFail(error,SXBStoreErrorFilesystem,@"私有安全快照名称已存在；为避免覆盖，操作停止。");
    return errno == ENOENT ? YES : SXBIO(error);
}
static BOOL SXBAtomicWrite(int parent, NSString *name, NSData *data, NSError **error) {
    struct stat s;
    if (!fstatat(parent, name.fileSystemRepresentation, &s, AT_SYMLINK_NOFOLLOW)) {
        if (!SXBRegular(s)) return SXBIO(error);
    } else if (errno != ENOENT) return SXBIO(error);
    NSString *temp = [@".write-" stringByAppendingString:NSUUID.UUID.UUIDString];
    int fd = openat(parent, temp.fileSystemRepresentation,
                    O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW|O_CLOEXEC, 0600);
    if (fd < 0) return SXBIO(error);
    NSUInteger offset = 0; BOOL good = YES;
    while (offset < data.length) {
        ssize_t n = write(fd, (const char *)data.bytes + offset, data.length - offset);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) { good = NO; break; }
        offset += (NSUInteger)n;
    }
    if (good && fsync(fd)) good = NO;
    if (close(fd)) good = NO;
    if (good && renameat(parent, temp.fileSystemRepresentation, parent, name.fileSystemRepresentation)) good = NO;
    if (good && fsync(parent)) good = NO;
    if (!good) { unlinkat(parent, temp.fileSystemRepresentation, 0); return SXBIO(error); }
    NSData *readback = SXBReadAt(parent, name, SXBMaxArchive, error);
    return readback && [readback isEqualToData:data] ? YES : SXBIO(error);
}
static NSData *SXBEncode(id value, NSError **error) {
    NSError *ignored = nil;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:value
        format:NSPropertyListBinaryFormat_v1_0 options:0 error:&ignored];
    if (!data || data.length > SXBMaxArchive) {
        SXBFail(error, SXBStoreErrorLimit, @"备份结构不可编码或超过 64 MiB 限制。"); return nil;
    }
    return data;
}
// Bounded binary-plist graph preflight precedes Foundation allocation. Reject cycles,
// excessive nesting/references and oversized scalar payloads, including shared-object bombs.
typedef struct {
    const uint8_t *bytes; uint64_t table, count; unsigned offsetSize, refSize;
    NSUInteger visits, payload; uint8_t *active;
} SXBPlistGraph;
static uint64_t SXBBigEndian(const uint8_t *p, unsigned n) {
    uint64_t value = 0; for (unsigned i = 0; i < n; i++) value = (value << 8) | p[i];
    return value;
}
static BOOL SXBPlistNode(SXBPlistGraph *g, uint64_t object, unsigned depth) {
    if (object >= g->count || depth > 24 || ++g->visits > 32768 || g->active[object]) return NO;
    uint64_t pos = SXBBigEndian(g->bytes + g->table + object * g->offsetSize,g->offsetSize);
    if (pos < 8 || pos >= g->table) return NO;
    uint8_t marker = g->bytes[pos++], type = marker >> 4, low = marker & 15;
    uint64_t count = low, scalar = 0, refs = 0;
    if (type == 4 || type == 5 || type == 6 || type == 0xA || type == 0xD) {
        if (low == 15) {
            if (pos >= g->table || (g->bytes[pos] >> 4) != 1 || (g->bytes[pos] & 15) > 3) return NO;
            unsigned size = 1u << (g->bytes[pos++] & 15);
            if (size > g->table - pos) return NO;
            count = SXBBigEndian(g->bytes + pos,size); pos += size;
        }
    }
    switch (type) {
        case 0: if (marker != 8 && marker != 9) return NO; break;
        case 1: if (low > 3) return NO; scalar = 1u << low; break;
        case 2: if (low != 2 && low != 3) return NO; scalar = 1u << low; break;
        case 3: if (low != 3) return NO; scalar = 8; break;
        case 4: if (count > SXBMaxFile) return NO; scalar = count; break;
        case 5: if (count > 4096) return NO; scalar = count; break;
        case 6: if (count > 4096) return NO; scalar = count * 2; break;
        case 0xA: if (count > 4096) return NO; refs = count; break;
        case 0xD: if (count > 4096) return NO; refs = count * 2; break;
        default: return NO;
    }
    if (scalar > g->table - pos || scalar > SXBMaxArchive - g->payload ||
        refs > (g->table - pos) / g->refSize) return NO;
    g->payload += (NSUInteger)scalar; g->active[object] = 1;
    for (uint64_t i = 0; i < refs; i++) {
        uint64_t ref = SXBBigEndian(g->bytes + pos + i * g->refSize,g->refSize);
        if (!SXBPlistNode(g,ref,depth+1)) { g->active[object] = 0; return NO; }
    }
    g->active[object] = 0; return YES;
}
static BOOL SXBPlistPreflight(NSData *data) {
    if (data.length < 40 || data.length > SXBMaxArchive || memcmp(data.bytes,"bplist00",8)) return NO;
    const uint8_t *bytes = data.bytes, *trailer = bytes + data.length - 32;
    SXBPlistGraph graph = {0}; graph.bytes = bytes;
    graph.offsetSize = trailer[6]; graph.refSize = trailer[7];
    graph.count = SXBBigEndian(trailer+8,8); graph.table = SXBBigEndian(trailer+24,8);
    uint64_t root = SXBBigEndian(trailer+16,8);
    if (!graph.offsetSize || graph.offsetSize > 8 || !graph.refSize || graph.refSize > 8 ||
        !graph.count || graph.count > 32768 || graph.table < 8 || graph.table > data.length-32 ||
        graph.count > (data.length-32-graph.table)/graph.offsetSize) return NO;
    graph.active = calloc((size_t)graph.count,1);
    if (!graph.active) return NO;
    BOOL good = SXBPlistNode(&graph,root,0); free(graph.active); return good;
}
static id SXBDecode(NSData *data, NSError **error) {
    // Read only the documented binary plist envelope, not keyed archives or XML.
    if (!SXBPlistPreflight(data)) {
        SXBFail(error, SXBStoreErrorInvalidArchive, @"不是受支持的二进制备份文件。"); return nil;
    }
    NSError *ignored = nil;
    id result = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable
                                                         format:NULL error:&ignored];
    if (!result) SXBFail(error, SXBStoreErrorInvalidArchive, @"备份文件无法解析。");
    return result;
}

static NSDictionary *SXBValidate(id input, NSError **error) {
    if (!SXBKeys(input, @[@"format",@"version",@"plugin",@"sourceVersion",@"createdAt",@"targets"])) goto invalid;
    if (![input[@"format"] isEqual:@"SYSTEMX-SETTINGS-BACKUP"] ||
        ![input[@"plugin"] isEqual:@"com.wkk.systembox"] ||
        ![input[@"sourceVersion"] isEqual:@"1.4-7.8"] ||
        ![input[@"version"] isKindOfClass:NSNumber.class] ||
        CFGetTypeID((__bridge CFTypeRef)input[@"version"]) == CFBooleanGetTypeID() ||
        strcmp([input[@"version"] objCType], @encode(double)) == 0 ||
        strcmp([input[@"version"] objCType], @encode(float)) == 0 ||
        ![input[@"version"] isEqual:@1] ||
        ![input[@"createdAt"] isKindOfClass:NSDate.class] ||
        !isfinite([input[@"createdAt"] timeIntervalSinceReferenceDate])) goto invalid;
    {
        NSArray *targets = input[@"targets"], *allowed = SXBRelativeTargets();
        if (![targets isKindOfClass:NSArray.class] || targets.count != allowed.count || allowed.count != 9) goto invalid;
        NSUInteger entries = 0, bytes = 0;
        NSMutableArray *clean = [NSMutableArray arrayWithCapacity:9];
        for (NSUInteger i = 0; i < targets.count; i++) {
            NSDictionary *target = targets[i];
            if (![target isKindOfClass:NSDictionary.class]) goto invalid;
            NSString *kind = target[@"kind"], *path = target[@"path"];
            BOOL directory = [kind isEqual:@"directory"];
            if (!SXBKeys(target, directory ? @[@"path",@"kind",@"files",@"dirs"] : @[@"path",@"kind",@"files"]) ||
                ![path isEqual:allowed[i]] || !SXBName(path)) goto invalid;
            if (![kind isEqual:@"absent"] && directory == [path hasSuffix:@".plist"]) goto invalid;
            NSDictionary *files = target[@"files"];
            NSArray *dirs = directory ? target[@"dirs"] : @[];
            if (![files isKindOfClass:NSDictionary.class] || ![dirs isKindOfClass:NSArray.class] ||
                files.count > SXBMaxEntries || dirs.count > SXBMaxEntries ||
                entries + files.count + dirs.count > SXBMaxEntries) goto invalid;
            entries += files.count + dirs.count;
            if ([kind isEqual:@"absent"]) { if (files.count) goto invalid; }
            else if ([kind isEqual:@"file"]) { if (files.count != 1 || !files[@""]) goto invalid; }
            else if (!directory) goto invalid;
            NSSet *dirSet = [NSSet setWithArray:dirs];
            if (dirSet.count != dirs.count) goto invalid;
            NSMutableDictionary *cleanFiles = [NSMutableDictionary dictionary];
            NSMutableArray *cleanDirs = [NSMutableArray array];
            for (id name in dirs) {
                if (!SXBName(name) || files[name]) goto invalid;
                [cleanDirs addObject:[name copy]];
            }
            for (id name in files) {
                if (![name isKindOfClass:NSString.class] || (directory && !SXBName(name))) goto invalid;
                NSData *data = files[name];
                if (![data isKindOfClass:NSData.class] || data.length > SXBMaxFile ||
                    data.length > SXBMaxArchive - bytes) goto invalid;
                bytes += data.length; cleanFiles[[name copy]] = [data copy];
            }
            if (directory) {
                for (NSString *name in [dirs arrayByAddingObjectsFromArray:files.allKeys]) {
                    NSString *parent = [name stringByDeletingLastPathComponent];
                    while (parent.length) {
                        if (![dirSet containsObject:parent] || files[parent]) goto invalid;
                        parent = [parent stringByDeletingLastPathComponent];
                    }
                }
            }
            NSMutableDictionary *t = [@{@"path":[path copy], @"kind":[kind copy], @"files":[cleanFiles copy]} mutableCopy];
            if (directory) t[@"dirs"] = [cleanDirs sortedArrayUsingSelector:@selector(compare:)];
            [clean addObject:[t copy]];
        }
        NSDictionary *result = @{@"format":@"SYSTEMX-SETTINGS-BACKUP", @"version":@1,
            @"plugin":@"com.wkk.systembox", @"sourceVersion":@"1.4-7.8",
            @"createdAt":[input[@"createdAt"] copy], @"targets":[clean copy]};
        return SXBEncode(result, error) ? result : nil;
    }
invalid:
    SXBFail(error, SXBStoreErrorInvalidArchive, @"备份结构、路径、类型或容量不符合固定白名单。");
    return nil;
}

typedef struct { NSUInteger entries; NSUInteger bytes; } SXBBudget;
static BOOL SXBCaptureDirectory(int fd, NSString *prefix, NSMutableDictionary *files,
                               NSMutableArray *dirs, SXBBudget *budget, NSError **error) {
    struct stat before, after;
    if (fstat(fd, &before)) return SXBIO(error);
    // dup shares directory offset: this fd is opened solely for this one traversal.
    int copy = dup(fd);
    DIR *stream = copy < 0 ? NULL : fdopendir(copy);
    if (!stream) { if (copy >= 0) close(copy); return SXBIO(error); }
    BOOL good = YES;
    while (good) {
        errno = 0; struct dirent *entry = readdir(stream);
        if (!entry) { if (errno) good = SXBIO(error); break; }
        if (!strcmp(entry->d_name,".") || !strcmp(entry->d_name,"..")) continue;
        NSString *leaf = [[NSString alloc] initWithBytes:entry->d_name length:strlen(entry->d_name) encoding:NSUTF8StringEncoding];
        NSString *name = prefix.length ? [prefix stringByAppendingFormat:@"/%@",leaf] : leaf;
        struct stat st;
        if (!leaf || !SXBName(name) || ++budget->entries > SXBMaxEntries ||
            fstatat(fd, entry->d_name, &st, AT_SYMLINK_NOFOLLOW)) { good = SXBIO(error); break; }
        if (S_ISDIR(st.st_mode)) {
            int child = SXBDirAt(fd, leaf, NO, NO, error);
            if (child < 0) { good = NO; break; }
            struct stat opened;
            good = !fstat(child, &opened) && SXBSame(st, opened);
            if (good) { [dirs addObject:name]; good = SXBCaptureDirectory(child,name,files,dirs,budget,error); }
            close(child); if (!good) SXBIO(error);
        } else if (SXBRegular(st)) {
            NSData *data = SXBReadAt(fd,leaf,SXBMaxFile,error);
            if (!data || data.length > SXBMaxArchive - budget->bytes) { good = SXBIO(error); break; }
            budget->bytes += data.length; files[name] = data;
        } else good = SXBIO(error);
    }
    closedir(stream);
    if (good && (fstat(fd,&after) || !SXBSame(before,after))) good = SXBIO(error);
    return good;
}
static NSDictionary *SXBCaptureAt(int parent, NSString *leaf, NSString *path, SXBBudget *budget, NSError **error) {
    struct stat st;
    if (parent == -2 || (fstatat(parent,leaf.fileSystemRepresentation,&st,AT_SYMLINK_NOFOLLOW) && errno == ENOENT))
        return @{@"path":path,@"kind":@"absent",@"files":@{}};
    if (parent < 0 || fstatat(parent,leaf.fileSystemRepresentation,&st,AT_SYMLINK_NOFOLLOW)) { SXBIO(error); return nil; }
    if (SXBRegular(st)) {
        if (++budget->entries > SXBMaxEntries) { SXBIO(error); return nil; }
        NSData *data = SXBReadAt(parent,leaf,SXBMaxFile,error);
        if (!data || data.length > SXBMaxArchive - budget->bytes) { SXBIO(error); return nil; }
        budget->bytes += data.length;
        return @{@"path":path,@"kind":@"file",@"files":@{@"":data}};
    }
    if (!S_ISDIR(st.st_mode)) { SXBIO(error); return nil; }
    int fd = SXBDirAt(parent,leaf,NO,NO,error);
    if (fd < 0) return nil;
    struct stat opened;
    NSMutableDictionary *files = [NSMutableDictionary dictionary];
    NSMutableArray *dirs = [NSMutableArray array];
    BOOL good = !fstat(fd,&opened) && SXBSame(st,opened) && SXBCaptureDirectory(fd,@"",files,dirs,budget,error);
    close(fd);
    if (!good) { SXBIO(error); return nil; }
    return @{@"path":path,@"kind":@"directory",@"files":[files copy],
             @"dirs":[dirs sortedArrayUsingSelector:@selector(compare:)]};
}
static NSDictionary *SXBSnapshot(int root, NSError **error) {
    SXBBudget budget = {0,0}; NSMutableArray *targets = [NSMutableArray array];
    for (NSString *path in SXBRelativeTargets()) {
        int parent = SXBParent(root,path,error);
        if (parent == -1) {
            SXBFail(error,SXBStoreErrorFilesystem,[NSString stringWithFormat:@"无法打开第 %lu 项的目录。",(unsigned long)targets.count+1]);
            return nil;
        }
        NSDictionary *target = SXBCaptureAt(parent,path.lastPathComponent,path,&budget,error);
        if (parent >= 0) close(parent);
        if (!target) {
            SXBFail(error,SXBStoreErrorFilesystem,[NSString stringWithFormat:@"无法完整读取第 %lu 项，请检查权限和文件大小。",(unsigned long)targets.count+1]);
            return nil;
        }
        [targets addObject:target];
    }
    return SXBValidate(@{@"format":@"SYSTEMX-SETTINGS-BACKUP",@"version":@1,
        @"plugin":@"com.wkk.systembox",@"sourceVersion":@"1.4-7.8",@"createdAt":NSDate.date,
        @"targets":targets},error);
}
static BOOL SXBVerify(int root, NSDictionary *archive, NSError **error) {
    NSDictionary *now = SXBSnapshot(root,error);
    return now && [now[@"targets"] isEqual:archive[@"targets"]] ? YES : SXBIO(error);
}

static int SXBState(int root, BOOL create, NSError **error) {
    NSString *state = SXBStateRelativePath();
    if (!SXBName(state) || ![state isEqual:@"Library/Application Support/SystemBoxBackup"]) { SXBIO(error); return -1; }
    int fd = dup(root); NSArray *parts = [state componentsSeparatedByString:@"/"];
    for (NSUInteger i = 0; fd >= 0 && i < parts.count; i++) {
        if (!create) {
            struct stat st;
            if (fstatat(fd,[parts[i] fileSystemRepresentation],&st,AT_SYMLINK_NOFOLLOW)) {
                int e = errno; close(fd);
                if (e == ENOENT) return -2;
                SXBIO(error); return -1;
            }
        }
        int next = SXBDirAt(fd,parts[i],create,i + 1 == parts.count,error); close(fd); fd = next;
    }
    return fd;
}
static int SXBLock(int state, NSError **error) {
    int fd = openat(state,"operation.lock",O_RDWR|O_CREAT|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC,0600);
    struct stat st;
    if (fd < 0 || fstat(fd,&st) || !SXBRegular(st) || st.st_uid != geteuid() || (st.st_mode & 0077)) {
        if (fd >= 0) close(fd); SXBIO(error); return -1;
    }
    if (flock(fd,LOCK_EX|LOCK_NB)) {
        close(fd); SXBFail(error,SXBStoreErrorBusy,@"另一个备份或恢复操作正在进行。"); return -1;
    }
    return fd;
}
static SXBRestoreStatus SXBProbe(int state, NSError **error) {
    struct stat st;
    if (fstatat(state,SXBPending.fileSystemRepresentation,&st,AT_SYMLINK_NOFOLLOW)) {
        if (errno == ENOENT) return SXBStatusClear;
    } else if (SXBRegular(st) && st.st_uid == geteuid() && !(st.st_mode & 0077)) {
        return SXBStatusInterrupted;
    }
    SXBFail(error,SXBStoreErrorFilesystem,@"无法核对恢复记录，已停止操作。请勿删除备份文件。");
    return SXBStatusUnavailable;
}
static BOOL SXBDirectoryCapacity(int fd, NSUInteger max, NSError **error) {
    int copy = openat(fd,".",O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
    DIR *stream = copy < 0 ? NULL : fdopendir(copy);
    if (!stream) { if (copy >= 0) close(copy); return SXBIO(error); }
    NSUInteger count = 0; BOOL good = YES;
    for (;;) {
        errno = 0; struct dirent *entry = readdir(stream);
        if (!entry) { if (errno) good = SXBIO(error); break; }
        if (!strcmp(entry->d_name,".") || !strcmp(entry->d_name,"..")) continue;
        if (++count >= max) { good = SXBFail(error,SXBStoreErrorLimit,@"私有备份目录达到保留上限；请先人工归档清理。"); break; }
    }
    closedir(stream); return good;
}
// Only used inside our private transaction directory, never on target ancestors.
static BOOL SXBRemove(int parent, NSString *name, NSUInteger depth, NSUInteger *budget, NSError **error) {
    if (depth > 32 || ++*budget > 16384) return SXBIO(error);
    struct stat st;
    if (fstatat(parent,name.fileSystemRepresentation,&st,AT_SYMLINK_NOFOLLOW))
        return errno == ENOENT ? YES : SXBIO(error);
    if (S_ISDIR(st.st_mode)) {
        int fd = SXBDirAt(parent,name,NO,NO,error);
        if (fd < 0) return NO;
        int copy = dup(fd); DIR *stream = copy < 0 ? NULL : fdopendir(copy);
        if (!stream) { if (copy >= 0) close(copy); close(fd); return SXBIO(error); }
        BOOL good = YES;
        for (;;) {
            errno = 0; struct dirent *entry = readdir(stream);
            if (!entry) { if (errno) good = SXBIO(error); break; }
            if (!strcmp(entry->d_name,".") || !strcmp(entry->d_name,"..")) continue;
            NSString *leaf = [[NSString alloc] initWithBytes:entry->d_name length:strlen(entry->d_name) encoding:NSUTF8StringEncoding];
            if (!leaf || !SXBRemove(fd,leaf,depth+1,budget,error)) { good = NO; break; }
        }
        closedir(stream); close(fd);
        if (!good || unlinkat(parent,name.fileSystemRepresentation,AT_REMOVEDIR)) return SXBIO(error);
    } else if (unlinkat(parent,name.fileSystemRepresentation,0)) return SXBIO(error);
    return fsync(parent) ? SXBIO(error) : YES;
}
static NSArray *SXBMissingParents(int root, NSError **error) {
    NSMutableArray *missing = [NSMutableArray array];
    for (NSString *target in SXBRelativeTargets()) {
        NSArray *parts = [target componentsSeparatedByString:@"/"]; NSString *prefix = @"";
        int fd = dup(root); BOOL absent = NO;
        for (NSUInteger i = 0; i + 1 < parts.count; i++) {
            prefix = prefix.length ? [prefix stringByAppendingFormat:@"/%@",parts[i]] : parts[i];
            if (!absent) {
                struct stat st;
                if (fstatat(fd,[parts[i] fileSystemRepresentation],&st,AT_SYMLINK_NOFOLLOW)) {
                    if (errno != ENOENT) { close(fd); SXBIO(error); return nil; }
                    absent = YES;
                }
            }
            if (absent) { if (![missing containsObject:prefix]) [missing addObject:prefix]; }
            else {
                int next = SXBDirAt(fd,parts[i],NO,NO,error); close(fd); fd = next;
                if (fd < 0) return nil;
            }
        }
        close(fd);
    }
    return [missing copy];
}
static int SXBTargetParent(int root, NSString *path, NSArray *planned, NSError **error) {
    int fd = dup(root); NSArray *parts = [path componentsSeparatedByString:@"/"]; NSString *prefix = @"";
    for (NSUInteger i = 0; fd >= 0 && i + 1 < parts.count; i++) {
        prefix = prefix.length ? [prefix stringByAppendingFormat:@"/%@",parts[i]] : parts[i];
        struct stat st; BOOL create = NO;
        if (fstatat(fd,[parts[i] fileSystemRepresentation],&st,AT_SYMLINK_NOFOLLOW)) {
            if (errno != ENOENT || ![planned containsObject:prefix]) { close(fd); SXBIO(error); return -1; }
            create = YES;
        }
        int next = SXBDirAt(fd,parts[i],create,NO,error); close(fd); fd = next;
    }
    return fd;
}
static BOOL SXBStage(int txn, NSDictionary *archive, NSString *prefix, NSError **error) {
    NSUInteger removeBudget = 0;
    for (NSUInteger i = 0; i < 9; i++) {
        NSDictionary *t = archive[@"targets"][i]; NSString *name = [prefix stringByAppendingFormat:@"-%lu",(unsigned long)i];
        if (!SXBRemove(txn,name,0,&removeBudget,error)) return NO;
        if ([t[@"kind"] isEqual:@"absent"]) continue;
        if ([t[@"kind"] isEqual:@"file"]) {
            if (!SXBAtomicWrite(txn,name,t[@"files"][@""],error)) return NO;
        } else {
            int dir = SXBDirAt(txn,name,YES,YES,error);
            if (dir < 0) return NO;
            NSArray *dirs = [t[@"dirs"] sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
                return a.length < b.length ? NSOrderedAscending : (a.length > b.length ? NSOrderedDescending : [a compare:b]);
            }];
            BOOL good = YES;
            for (NSString *rel in dirs) {
                int parent = SXBParent(dir,rel,error);
                int child = parent < 0 ? -1 : SXBDirAt(parent,rel.lastPathComponent,YES,YES,error);
                if (parent >= 0) close(parent);
                if (child < 0) { good = NO; break; } close(child);
            }
            if (good) for (NSString *rel in t[@"files"]) {
                int parent = SXBParent(dir,rel,error);
                good = parent >= 0 && SXBAtomicWrite(parent,rel.lastPathComponent,t[@"files"][rel],error);
                if (parent >= 0) close(parent);
                if (!good) break;
            }
            if (good && fsync(dir)) good = SXBIO(error);
            close(dir); if (!good) return NO;
        }
        SXBBudget budget = {0,0};
        NSDictionary *check = SXBCaptureAt(txn,name,t[@"path"],&budget,error);
        if (![check isEqual:t]) return SXBIO(error);
    }
    return fsync(txn) ? SXBIO(error) : YES;
}

static BOOL SXBApply(int root, int txn, NSDictionary *archive, NSDictionary *expected,
                     NSArray *planned, NSString *prefix, NSString *oldPrefix, NSError **error) {
    NSUInteger removeBudget = 0;
    for (NSUInteger i = 0; i < 9; i++) {
        NSDictionary *t = archive[@"targets"][i]; NSString *path = t[@"path"];
        BOOL absent = [t[@"kind"] isEqual:@"absent"];
        int parent = absent ? SXBParent(root,path,error) : SXBTargetParent(root,path,planned,error);
        if (parent == -1) return NO;
        SXBBudget budget = {0,0};
        NSDictionary *current = SXBCaptureAt(parent,path.lastPathComponent,path,&budget,error);
        if (!current || (expected && ![current isEqual:expected[@"targets"][i]])) {
            if (parent >= 0) close(parent); return SXBIO(error);
        }
        if ([current isEqual:t]) { if (parent >= 0) close(parent); continue; }
        if (parent == -2) { SXBIO(error); return NO; }
        NSString *old = [oldPrefix stringByAppendingFormat:@"-%lu",(unsigned long)i];
        NSString *staged = [prefix stringByAppendingFormat:@"-%lu",(unsigned long)i];
        BOOL good = SXBRemove(txn,old,0,&removeBudget,error);
        if (good && ![current[@"kind"] isEqual:@"absent"])
            good = !renameat(parent,path.lastPathComponent.fileSystemRepresentation,txn,old.fileSystemRepresentation);
        if (good) good = !fsync(parent) && !fsync(txn);
        if (good && !absent)
            good = !renameat(txn,staged.fileSystemRepresentation,parent,path.lastPathComponent.fileSystemRepresentation);
        if (good) good = !fsync(parent) && !fsync(txn);
        close(parent);
        if (!good) return SXBIO(error);
    }
    return SXBVerify(root,archive,error);
}
static BOOL SXBPruneParents(int root, NSArray *planned, NSError **error) {
    NSArray *reverse = [planned sortedArrayUsingComparator:^NSComparisonResult(NSString *a,NSString *b) {
        return a.length > b.length ? NSOrderedAscending : (a.length < b.length ? NSOrderedDescending : [b compare:a]);
    }];
    for (NSString *path in reverse) {
        int parent = SXBParent(root,path,error);
        if (parent == -2) continue;
        if (parent < 0) return NO;
        int result = unlinkat(parent,path.lastPathComponent.fileSystemRepresentation,AT_REMOVEDIR);
        int e = errno;
        BOOL good = result == 0 ? !fsync(parent) : (e == ENOENT || e == ENOTEMPTY || e == EEXIST);
        close(parent); if (!good) return SXBIO(error);
    }
    return YES;
}
static NSDictionary *SXBReadJournal(int state, NSError **error) {
    NSData *data = SXBReadAt(state,SXBPending,65536,error);
    NSDictionary *j = data ? SXBDecode(data,error) : nil;
    if (!SXBKeys(j,@[@"version",@"transaction",@"safety",@"createdParents"]) ||
        ![j[@"version"] isEqual:@1] || ![j[@"transaction"] isKindOfClass:NSString.class] ||
        ![j[@"safety"] isKindOfClass:NSString.class] || ![j[@"createdParents"] isKindOfClass:NSArray.class]) goto invalid;
    {
        NSString *identifier = j[@"transaction"];
        NSUUID *uuid = [[NSUUID alloc] initWithUUIDString:identifier];
        if (!uuid || ![uuid.UUIDString isEqual:identifier] ||
            ![j[@"safety"] isEqual:[identifier stringByAppendingString:@".systemxbackup"]]) goto invalid;
        NSArray *planned = j[@"createdParents"];
        if (planned.count > 64 || [NSSet setWithArray:planned].count != planned.count) goto invalid;
        for (id path in planned) {
            if (!SXBName(path)) goto invalid;
            BOOL allowed = NO;
            for (NSString *target in SXBRelativeTargets())
                if ([target hasPrefix:[path stringByAppendingString:@"/"]]) { allowed = YES; break; }
            if (!allowed) goto invalid;
        }
        return j;
    }
invalid:
    SXBFail(error,SXBStoreErrorInterrupted,@"中断记录无效；为避免误写，保留记录和快照，停止自动处理。"); return nil;
}
static BOOL SXBDeleteJournal(int state, NSDictionary *journal, NSError **error) {
    if (unlinkat(state,SXBPending.fileSystemRepresentation,0)) return SXBIO(error);
    if (!fsync(state)) return YES;
    // A failed directory sync must not silently turn a failed operation into success.
    NSData *data = SXBEncode(journal,NULL);
    if (data) SXBAtomicWrite(state,SXBPending,data,NULL);
    return SXBIO(error);
}
static NSDictionary *SXBLoadSafety(int state, NSDictionary *journal, NSError **error) {
    int safety = SXBDirAt(state,@"Safety",NO,YES,error);
    if (safety < 0) return nil;
    NSData *data = SXBReadAt(safety,journal[@"safety"],SXBMaxArchive,error); close(safety);
    return data ? SXBValidate(SXBDecode(data,error),error) : nil;
}
static BOOL SXBRollback(int root, int state, int txn, NSDictionary *journal, NSError **error) {
    NSDictionary *safety = SXBLoadSafety(state,journal,error);
    if (!safety || !SXBStage(txn,safety,@"rollback",error) ||
        !SXBApply(root,txn,safety,nil,journal[@"createdParents"],@"rollback",@"discard",error) ||
        !SXBPruneParents(root,journal[@"createdParents"],error) || !SXBVerify(root,safety,error)) return NO;
    return SXBDeleteJournal(state,journal,error);
}

// Verifying the complete record avoids offering destructive recovery for a
// mere I/O error, unrelated file, or missing snapshot. No writes in preflight.
static SXBRestoreStatus SXBInspect(int state, NSError **error) {
    SXBRestoreStatus result = SXBProbe(state,error);
    if (result != SXBStatusInterrupted) return result;
    NSDictionary *journal = SXBReadJournal(state,error);
    if (!journal || !SXBLoadSafety(state,journal,error)) {
        SXBFail(error,SXBStoreErrorFilesystem,@"恢复记录或安全快照无法核验，已保留原文件。");
        return SXBStatusUnavailable;
    }
    return SXBStatusInterrupted;
}
static BOOL SXBClear(int state, NSError **error) {
    SXBRestoreStatus status = SXBInspect(state,error);
    if (status == SXBStatusInterrupted)
        return SXBFail(error,SXBStoreErrorInterrupted,@"检测到上次中断的恢复，请先确认是否回退。");
    return status == SXBStatusClear;
}
@implementation SXBStore
- (NSDictionary *)readArchiveAtURL:(NSURL *)url error:(NSError **)error {
    if (error) *error = nil;
    @try {
        if (![url isKindOfClass:NSURL.class] || !url.isFileURL) { SXBIO(error); return nil; }
        NSString *path = url.path;
        if (!path.isAbsolutePath || !SXBName(path.lastPathComponent)) { SXBIO(error); return nil; }
        int parent = SXBPickerParent(path.stringByDeletingLastPathComponent,error);
        if (parent < 0) return nil;
        NSData *data = SXBReadAt(parent,path.lastPathComponent,SXBMaxArchive,error); close(parent);
        return data ? SXBValidate(SXBDecode(data,error),error) : nil;
    } @catch (__unused NSException *exception) {
        SXBFail(error,SXBStoreErrorInvalidArchive,@"备份解析失败；没有写入设置。"); return nil;
    }
}
- (SXBRestoreStatus)restoreStatusWithError:(NSError **)error {
    @synchronized(self) {
        int root = -1, state = -1;
        @try {
            root = SXBOpenMobile(NULL,error);
            if (root < 0) return SXBStatusUnavailable;
            state = SXBState(root,NO,error);
            if (state == -2) return SXBStatusClear;
            if (state < 0) {
                SXBFail(error,SXBStoreErrorFilesystem,@"无法读取备份目录，请检查目录权限（S1）。");
                return SXBStatusUnavailable;
            }
            return SXBInspect(state,error);
        } @catch (__unused NSException *exception) {
            SXBIO(error); return SXBStatusUnavailable;
        } @finally {
            if (state >= 0) close(state);
            if (root >= 0) close(root);
        }
    }
}
+ (NSString *)summaryForArchive:(NSDictionary *)archive {
    @try {
        NSDictionary *valid = SXBValidate(archive,NULL);
        if (!valid) return @"无效备份";
        NSUInteger files = 0, dirs = 0, absent = 0, bytes = 0;
        for (NSDictionary *t in valid[@"targets"]) {
            files += [t[@"files"] count]; dirs += [t[@"dirs"] count] + ([t[@"kind"] isEqual:@"directory"] ? 1 : 0);
            absent += [t[@"kind"] isEqual:@"absent"] ? 1 : 0;
            for (NSData *data in [t[@"files"] allValues]) bytes += data.length;
        }
        return [NSString stringWithFormat:@"9 项设置与资源，%lu 个文件、%lu 个目录、%lu 项原本不存在，共 %lu 字节",
                (unsigned long)files,(unsigned long)dirs,(unsigned long)absent,(unsigned long)bytes];
    } @catch (__unused NSException *exception) { return @"无效备份"; }
}

- (NSURL *)exportArchiveWithError:(NSError **)error {
    @synchronized(self) {
        if (error) *error = nil;
        int root = -1, state = -1, lock = -1, exports = -1;
        NSURL *result = nil;
        @try {
            do {
                NSString *home = nil;
                root = SXBOpenMobile(&home,error); if (root < 0) break;
                state = SXBState(root,YES,error); if (state < 0) {
                    SXBFail(error,SXBStoreErrorFilesystem,@"无法创建或打开备份目录（S2）。"); break;
                }
                lock = SXBLock(state,error); if (lock < 0) break;
                if (!SXBClear(state,error)) break;
                NSDictionary *archive = SXBSnapshot(root,error); if (!archive) break;
                NSData *data = SXBEncode(archive,error); if (!data) break;
                exports = SXBDirAt(state,@"Exports",YES,YES,error); if (exports < 0) { SXBFail(error,SXBStoreErrorFilesystem,@"无法打开导出目录（S3）。"); break; }
                if (!SXBDirectoryCapacity(exports,256,error)) break;
                NSString *name = SXBExportName(exports,archive[@"createdAt"],NSTimeZone.localTimeZone,error);
                if (!name) break;
                if (!SXBVerify(root,archive,error)) break;
                if (!SXBRequireAbsent(exports,name,error) || !SXBAtomicWrite(exports,name,data,error)) break;
                NSData *stored = SXBReadAt(exports,name,SXBMaxArchive,error);
                NSDictionary *check = stored ? SXBValidate(SXBDecode(stored,error),error) : nil;
                if (!check || ![check[@"targets"] isEqual:archive[@"targets"]]) {
                    SXBFail(error,SXBStoreErrorFilesystem,@"导出文件读回不一致，已停止导出。"); break;
                }
                result = [NSURL fileURLWithPath:[[[home stringByAppendingPathComponent:SXBStateRelativePath()]
                    stringByAppendingPathComponent:@"Exports"] stringByAppendingPathComponent:name]];
            } while (0);
        } @catch (__unused NSException *exception) { SXBIO(error); }
        @finally {
            if (exports >= 0) close(exports); if (lock >= 0) close(lock);
            if (state >= 0) close(state); if (root >= 0) close(root);
        }
        return result;
    }
}
- (BOOL)restoreArchive:(NSDictionary *)archive error:(NSError **)error {
    @synchronized(self) {
        if (error) *error = nil;
        int root = -1, state = -1, lock = -1, safety = -1, transactions = -1, txn = -1;
        BOOL success = NO, armed = NO; NSDictionary *journal = nil; NSString *identifier = nil;
        NSError *failure = nil;
        @try {
            @try {
                do {
                    NSDictionary *valid = SXBValidate(archive,&failure); if (!valid) break;
                    root = SXBOpenMobile(NULL,&failure); if (root < 0) break;
                    state = SXBState(root,YES,&failure); if (state < 0) break;
                    lock = SXBLock(state,&failure); if (lock < 0) break;
                    if (!SXBClear(state,&failure)) break;
                    NSDictionary *before = SXBSnapshot(root,&failure); if (!before) break;
                    NSData *beforeData = SXBEncode(before,&failure); if (!beforeData) break;
                    safety = SXBDirAt(state,@"Safety",YES,YES,&failure); if (safety < 0) break;
                    transactions = SXBDirAt(state,@"Transactions",YES,YES,&failure); if (transactions < 0) break;
                    if (!SXBDirectoryCapacity(safety,256,&failure) || !SXBDirectoryCapacity(transactions,32,&failure)) break;
                    identifier = NSUUID.UUID.UUIDString;
                    NSString *safetyName = [identifier stringByAppendingString:@".systemxbackup"];
                    if (!SXBRequireAbsent(safety,safetyName,&failure)) break;
                    if (!SXBAtomicWrite(safety,safetyName,beforeData,&failure)) break;
                    NSData *saved = SXBReadAt(safety,safetyName,SXBMaxArchive,&failure);
                    NSDictionary *verified = saved ? SXBValidate(SXBDecode(saved,&failure),&failure) : nil;
                    if (!verified || ![verified[@"targets"] isEqual:before[@"targets"]]) {
                        SXBFail(&failure,SXBStoreErrorFilesystem,@"安全快照无法读回核对，未覆盖设置。"); break;
                    }
                    // Never overwrite/delete older safety snapshots. The pointer is only a convenience.
                    NSData *pointer = SXBEncode(@{@"file":safetyName},&failure);
                    if (!pointer || !SXBAtomicWrite(state,SXBLatest,pointer,&failure)) break;
                    NSArray *planned = SXBMissingParents(root,&failure); if (!planned) break;
                    if (mkdirat(transactions,identifier.fileSystemRepresentation,0700) || fsync(transactions)) { SXBIO(&failure); break; }
                    txn = SXBDirAt(transactions,identifier,NO,YES,&failure); if (txn < 0) break;
                    if (!SXBStage(txn,valid,@"incoming",&failure) || !SXBVerify(root,before,&failure)) break;
                    journal = @{@"version":@1,@"transaction":identifier,@"safety":safetyName,@"createdParents":planned};
                    NSData *journalData = SXBEncode(journal,&failure); if (!journalData) break;
                    // Arm before writing: atomic write may fail after the journal rename.
                    armed = YES;
                    if (!SXBAtomicWrite(state,SXBPending,journalData,&failure)) break;
                    if (!SXBApply(root,txn,valid,before,planned,@"incoming",@"original",&failure)) break;
                    if (!SXBDeleteJournal(state,journal,&failure)) break;
                    armed = NO; success = YES;
                } while (0);
            } @catch (__unused NSException *exception) { SXBIO(&failure); }
            if (!success && armed) {
                BOOL rolledBack = NO;
                @try {
                    // Re-publish a missing journal before rollback as deletion may have
                    // succeeded just before a directory-sync failure. Never infer that
                    // targets are unchanged merely because the journal is now absent.
                    SXBRestoreStatus current = SXBProbe(state,NULL);
                    BOOL ready = current == SXBStatusInterrupted && [SXBReadJournal(state,NULL) isEqual:journal];
                    if (current == SXBStatusClear) {
                        NSData *data = SXBEncode(journal,NULL);
                        ready = data && SXBAtomicWrite(state,SXBPending,data,NULL);
                    }
                    if (ready) rolledBack = SXBRollback(root,state,txn,journal,NULL);
                } @catch (__unused NSException *exception) { rolledBack = NO; }
                SXBFail(&failure,rolledBack ? SXBStoreErrorRestoreRolledBack : SXBStoreErrorRollbackIncomplete,
                    rolledBack ? @"恢复失败；已读回核验并恢复到操作前的安全快照。" :
                    @"恢复失败，且安全回退未能完整核验。不要继续修改设置；已保留中断记录及安全快照，请再次打开备份页核对状态。");
            }
            // State-only garbage collection is best effort, never the basis for claiming target success.
            // Preserve an unfinished transaction for explicit recovery. Never delete any safety snapshot.
            if (transactions >= 0 && identifier && SXBProbe(state,NULL) == SXBStatusClear) {
                NSUInteger budget = 0;
                @try { SXBRemove(transactions,identifier,0,&budget,NULL); } @catch (__unused NSException *exception) {}
            }
        } @finally {
            if (txn >= 0) close(txn); if (transactions >= 0) close(transactions);
            if (safety >= 0) close(safety); if (lock >= 0) close(lock);
            if (state >= 0) close(state); if (root >= 0) close(root);
        }
        if (!success && error) *error = failure ?: [NSError errorWithDomain:SXBStoreErrorDomain code:SXBStoreErrorFilesystem
            userInfo:@{NSLocalizedDescriptionKey:@"恢复未完成。"}];
        return success;
    }
}
- (BOOL)recoverInterruptedRestoreWithError:(NSError **)error {
    @synchronized(self) {
        if (error) *error = nil;
        int root = -1, state = -1, lock = -1, transactions = -1, txn = -1;
        BOOL success = NO; NSDictionary *journal = nil; NSError *failure = nil;
        @try {
            do {
                root = SXBOpenMobile(NULL,&failure); if (root < 0) break;
                state = SXBState(root,NO,&failure);
                if (state == -2) { SXBFail(&failure,SXBStoreErrorFilesystem,@"恢复记录已变化，未执行回退。"); break; }
                if (state < 0) break;
                lock = SXBLock(state,&failure); if (lock < 0) break;
                if (SXBInspect(state,&failure) != SXBStatusInterrupted) break;
                journal = SXBReadJournal(state,&failure); if (!journal) break;
                if (!SXBLoadSafety(state,journal,&failure)) break;
                transactions = SXBDirAt(state,@"Transactions",NO,YES,&failure); if (transactions < 0) break;
                txn = SXBDirAt(transactions,journal[@"transaction"],YES,YES,&failure); if (txn < 0) break;
                success = SXBRollback(root,state,txn,journal,&failure);
                if (success) {
                    NSUInteger budget = 0; SXBRemove(transactions,journal[@"transaction"],0,&budget,NULL);
                }
            } while (0);
        } @catch (__unused NSException *exception) { success = NO; SXBIO(&failure); }
        @finally {
            if (txn >= 0) close(txn); if (transactions >= 0) close(transactions);
            if (lock >= 0) close(lock); if (state >= 0) close(state); if (root >= 0) close(root);
        }
        if (!success) {
            if (failure.code == SXBStoreErrorBusy) { if (error) *error = failure; }
            else SXBFail(error,SXBStoreErrorRollbackIncomplete,@"中断回退未完成或未能核验；保留中断记录和安全快照，不能认定原设置完整。");
        }
        return success;
    }
}
@end
