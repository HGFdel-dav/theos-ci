/* Apple 在严格 POSIX 模式下需显式启用 Darwin 扩展声明。 */
#if defined(__APPLE__) && !defined(_DARWIN_C_SOURCE)
#define _DARWIN_C_SOURCE 1
#endif
#define _POSIX_C_SOURCE 200809L
#include "DYYYRotationTraceStore.h"

#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

/* 使用定宽、在目标 arm64e 上原生无锁的原子类型；不退化成隐藏的锁。 */
_Static_assert(ATOMIC_BOOL_LOCK_FREE == 2, "lock-free bool required");
_Static_assert(ATOMIC_INT_LOCK_FREE == 2, "lock-free int required");
_Static_assert(ATOMIC_LLONG_LOCK_FREE == 2, "lock-free counter required");

enum { DYYYPathMax = 1024, DYYYNameMax = 128, DYYYWriteAttempts = 32 };
typedef struct {
    size_t length;
    char bytes[DYYY_TRACE_LINE_MAX + 1];
} DYYYRecord;
typedef struct {
    char name[DYYYNameMax];
    struct stat info;
} DYYYFile;

static struct {
    atomic_int state; /* 0 未启动，1 配置中，2 线程已启动，3 创建失败。 */
    atomic_bool ready, accepting, done, limit;
    atomic_int error;
    atomic_ullong accepted, written, bytes, dropped;
    pthread_mutex_t queue_lock;
    pthread_cond_t queue_changed;
#ifdef DYYY_TRACE_TESTING
    atomic_ullong waits;
#endif
    pthread_t thread;
    size_t head, count;
    DYYYRecord queue[DYYY_TRACE_QUEUE_CAPACITY];
    char directory[DYYYPathMax], name[DYYYNameMax];
#ifdef DYYY_TRACE_TESTING
    atomic_bool paused;
    size_t chunk;
    unsigned interruptions;
    int failure_after;
    bool zero_write;
#endif
} store = {
    .queue_lock = PTHREAD_MUTEX_INITIALIZER,
    .queue_changed = PTHREAD_COND_INITIALIZER,
#ifdef DYYY_TRACE_TESTING
    .failure_after = -1,
#endif
};

static bool DYYYNameValid(const char *name) {
    size_t length = strnlen(name, DYYYNameMax);
    if (length <= 15 || length >= DYYYNameMax ||
        strncmp(name, "rotation-", 9) != 0 ||
        strcmp(name + length - 6, ".jsonl") != 0 || strstr(name, ".."))
        return false;
    for (size_t i = 9; i < length - 6; ++i) {
        unsigned char c = (unsigned char)name[i];
        if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
              (c >= '0' && c <= '9') || c == '-' || c == '.'))
            return false;
    }
    return true;
}

static bool DYYYPathValid(const char *path) {
    size_t length = strnlen(path, DYYYPathMax);
    if (length < 2 || length >= DYYYPathMax || path[0] != '/' ||
        path[length - 1] == '/') return false;
    size_t start = 1;
    for (size_t i = 1; i <= length; ++i) {
        if (path[i] != '/' && path[i] != '\0') continue;
        size_t n = i - start;
        if (n == 0 || (n == 1 && path[start] == '.') ||
            (n == 2 && path[start] == '.' && path[start + 1] == '.'))
            return false;
        start = i + 1;
    }
    return true;
}

static void DYYYRememberError(int number) {
    if (number == 0) number = EIO;
    int empty = 0;
    atomic_compare_exchange_strong(&store.error, &empty, number);
}

/* 从根逐分量 openat；不依赖先检查、再跟随路径的易竞态流程。 */
static int DYYYOpenDirectory(void) {
    char path[DYYYPathMax + 8];
#if defined(__APPLE__)
    /* 仅识别系统 /var -> /private/var；不 realpath 用户目录或跟随其他软链。 */
    if (strncmp(store.directory, "/var/", 5) == 0) {
        memcpy(path, "/private", 8);
        memcpy(path + 8, store.directory, strlen(store.directory) + 1);
    } else
#endif
    memcpy(path, store.directory, strlen(store.directory) + 1);
    int parent = open("/", O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    if (parent < 0) return -1;
    char *part = path + 1;
    for (;;) {
        char *slash = strchr(part, '/');
        if (slash) *slash = '\0';
        bool last = slash == NULL, created = false;
        if (last) {
            if (mkdirat(parent, part, 0700) == 0) created = true;
            else if (errno != EEXIST) goto fail;
        }
        int next = openat(parent, part,
                          O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
        if (next < 0) goto fail;
        if (last) {
            struct stat info;
            if (fstat(next, &info) != 0) {
                int saved = errno; close(next); errno = saved; goto fail;
            }
            if (info.st_uid != geteuid() || (info.st_mode & 0077) != 0) {
                close(next); errno = EPERM; goto fail;
            }
            if (created && fchmod(next, 0700) != 0) {
                int saved = errno; close(next); errno = saved; goto fail;
            }
        }
        close(parent);
        if (last) return next;
        parent = next;
        part = slash + 1;
    }
fail: {
        int saved = errno; close(parent); errno = saved; return -1;
    }
}

static int DYYYNewestFirst(const void *left, const void *right) {
    const DYYYFile *a = left, *b = right;
    if (a->info.st_mtime != b->info.st_mtime)
        return a->info.st_mtime > b->info.st_mtime ? -1 : 1;
#if defined(__APPLE__)
    long an = a->info.st_mtimespec.tv_nsec, bn = b->info.st_mtimespec.tv_nsec;
#else
    long an = a->info.st_mtim.tv_nsec, bn = b->info.st_mtim.tv_nsec;
#endif
    if (an != bn) return an > bn ? -1 : 1;
    return strcmp(a->name, b->name);
}

/* 完整检查先于任何清理；未知 rotation- 形状、符号链接、过大目录拒绝。 */
static bool DYYYPrepareFiles(int directory, DYYYFile *files, size_t *count) {
    int scan = dup(directory);
    if (scan < 0) return false;
    DIR *stream = fdopendir(scan);
    if (!stream) { int saved = errno; close(scan); errno = saved; return false; }
    bool ok = true;
    size_t seen = 0;
    *count = 0;
    for (;;) {
        errno = 0;
        struct dirent *entry = readdir(stream);
        if (!entry) { if (errno) ok = false; break; }
        if (!strcmp(entry->d_name, ".") || !strcmp(entry->d_name, "..")) continue;
        if (++seen > DYYY_TRACE_DIRECTORY_ENTRY_MAX) { errno = E2BIG; ok = false; break; }
        if (strncmp(entry->d_name, "rotation-", 9)) continue;
        if (!DYYYNameValid(entry->d_name)) { errno = EINVAL; ok = false; break; }
        DYYYFile *file = &files[*count];
        if (fstatat(directory, entry->d_name, &file->info, AT_SYMLINK_NOFOLLOW)) {
            ok = false; break;
        }
        if (!S_ISREG(file->info.st_mode) || file->info.st_uid != geteuid() ||
            file->info.st_nlink != 1 || (file->info.st_mode & 0077) != 0) {
            errno = EPERM; ok = false; break;
        }
        if (!strcmp(entry->d_name, store.name)) { errno = EEXIST; ok = false; break; }
        memcpy(file->name, entry->d_name, strlen(entry->d_name) + 1);
        ++*count;
    }
    int saved = errno;
    if (closedir(stream) != 0 && ok) { saved = errno; ok = false; }
    errno = saved;
    if (ok) qsort(files, *count, sizeof(*files), DYYYNewestFirst);
    return ok;
}

static bool DYYYPruneFiles(int directory, DYYYFile *files, size_t count) {
    for (size_t i = DYYY_TRACE_RETAIN_MAX - 1; i < count; ++i) {
        struct stat now;
        if (fstatat(directory, files[i].name, &now, AT_SYMLINK_NOFOLLOW)) return false;
        if (!S_ISREG(now.st_mode) || now.st_dev != files[i].info.st_dev ||
            now.st_ino != files[i].info.st_ino || now.st_nlink != 1) {
            errno = EAGAIN; return false;
        }
        if (unlinkat(directory, files[i].name, 0)) return false;
    }
    return true;
}

/* 条件等待始终在队列锁内检查谓词；被唤醒后重新检查，空闲无周期唤醒。 */
static bool DYYYAwaitChange(void) {
#ifdef DYYY_TRACE_TESTING
    atomic_fetch_add(&store.waits, 1);
#endif
    int result = pthread_cond_wait(&store.queue_changed, &store.queue_lock);
    if (result) { DYYYRememberError(result); atomic_store(&store.accepting, false); }
    return result == 0;
}

#ifdef DYYY_TRACE_TESTING
static void DYYYWaitTestGate(void) {
    pthread_mutex_lock(&store.queue_lock);
    while (atomic_load(&store.paused) && atomic_load(&store.accepting)) {
        if (!DYYYAwaitChange()) break;
    }
    pthread_mutex_unlock(&store.queue_lock);
}
#endif

static bool DYYYTakeRecord(DYYYRecord *record) {
    pthread_mutex_lock(&store.queue_lock);
    while (atomic_load(&store.accepting)) {
        bool waiting = store.count == 0;
#ifdef DYYY_TRACE_TESTING
        waiting = waiting || atomic_load(&store.paused);
#endif
        if (!waiting || !DYYYAwaitChange()) break;
    }
    bool found = store.count != 0;
    if (found) {
        *record = store.queue[store.head];
        store.head = (store.head + 1) % DYYY_TRACE_QUEUE_CAPACITY;
        --store.count;
    }
    pthread_mutex_unlock(&store.queue_lock);
    return found;
}

static void DYYYDiscardQueue(void) {
    atomic_store(&store.accepting, false);
    pthread_mutex_lock(&store.queue_lock);
    atomic_fetch_add(&store.dropped, store.count);
    store.count = 0;
    pthread_mutex_unlock(&store.queue_lock);
}

static ssize_t DYYYWriteBytes(int file, const char *bytes, size_t length) {
#ifdef DYYY_TRACE_TESTING
    if (store.interruptions) { --store.interruptions; errno = EINTR; return -1; }
    if (store.zero_write) return 0;
    if (store.failure_after == 0) { errno = EIO; return -1; }
    if (store.failure_after > 0) --store.failure_after;
    if (store.chunk && length > store.chunk) length = store.chunk;
#endif
    return write(file, bytes, length);
}

static bool DYYYWriteRecord(int file, const DYYYRecord *record, size_t offset) {
    size_t complete = 0;
    for (unsigned attempt = 0; attempt < DYYYWriteAttempts; ++attempt) {
        ssize_t result = DYYYWriteBytes(file, record->bytes + complete,
                                       record->length - complete);
        if (result > 0) {
            complete += (size_t)result;
            if (complete == record->length) return true;
        } else if (result == 0 || errno != EINTR) {
            DYYYRememberError(result == 0 ? EIO : errno);
            break;
        }
    }
    DYYYRememberError(EIO); /* 反复 EINTR/极短写到达上限，失败收敛。 */
    /* 正常错误后尽力移除半行。若介质也拒绝 truncate，尾行可能不完整。 */
    if (complete && ftruncate(file, (off_t)offset) != 0) DYYYRememberError(errno);
    return false;
}

static void *DYYYWriter(void *unused) {
    (void)unused;
    int directory = -1, file = -1;
    size_t file_bytes = 0, prior_count = 0;
    DYYYFile prior[DYYY_TRACE_DIRECTORY_ENTRY_MAX];
    DYYYRecord record;
#ifdef DYYY_TRACE_TESTING
    DYYYWaitTestGate();
#endif
    directory = DYYYOpenDirectory();
    if (directory < 0 || !DYYYPrepareFiles(directory, prior, &prior_count)) goto failure;
    file = openat(directory, store.name,
                  O_WRONLY | O_NOFOLLOW | O_APPEND | O_CREAT | O_EXCL | O_CLOEXEC, 0600);
    if (file < 0) goto failure;
    struct stat current;
    if (fstat(file, &current)) goto failure;
    if (!S_ISREG(current.st_mode) || current.st_uid != geteuid() ||
        current.st_nlink != 1) { errno = EPERM; goto failure; }
    if (fchmod(file, 0600) || !DYYYPruneFiles(directory, prior, prior_count)) {
        int saved = errno;
        /* 未 Ready 的新文件不保留，避免失败启动突破保留上限。 */
        (void)unlinkat(directory, store.name, 0);
        errno = saved;
        goto failure;
    }
    atomic_store(&store.ready, true);
    for (;;) {
        if (!DYYYTakeRecord(&record)) break;
        if (record.length > DYYY_TRACE_FILE_MAX - file_bytes) {
            atomic_store(&store.limit, true);
            atomic_fetch_add(&store.dropped, 1);
            break;
        }
        if (!DYYYWriteRecord(file, &record, file_bytes)) {
            atomic_fetch_add(&store.dropped, 1);
            break;
        }
        file_bytes += record.length;
        atomic_fetch_add(&store.bytes, record.length);
        atomic_fetch_add(&store.written, 1);
        if (file_bytes == DYYY_TRACE_FILE_MAX) {
            atomic_store(&store.limit, true);
            break;
        }
    }
    goto finished;
failure:
    DYYYRememberError(errno);
finished:
    atomic_store(&store.ready, false);
    DYYYDiscardQueue();
    /* close 的 EINTR 不重试：部分系统已经关闭，重试可能误关复用 fd。 */
    if (file >= 0 && close(file)) DYYYRememberError(errno);
    if (directory >= 0 && close(directory)) DYYYRememberError(errno);
    atomic_store(&store.done, true);
    return NULL;
}

bool DYYYTraceStoreStart(const char *directory, const char *process_name) {
    if (!directory || !process_name || !DYYYPathValid(directory) ||
        !DYYYNameValid(process_name)) return false;
    int initial = 0;
    if (!atomic_compare_exchange_strong(&store.state, &initial, 1)) return false;
    memcpy(store.directory, directory, strlen(directory) + 1);
    memcpy(store.name, process_name, strlen(process_name) + 1);
    atomic_store(&store.accepting, true);
    int result = pthread_create(&store.thread, NULL, DYYYWriter, NULL);
    if (result) {
        DYYYRememberError(result);
        DYYYDiscardQueue();
        atomic_store(&store.done, true);
        atomic_store(&store.state, 3);
        return false;
    }
    atomic_store(&store.state, 2);
    return true;
}

bool DYYYTraceStoreEnqueue(const char *line, size_t length) {
    if (!line || length == 0 || length > DYYY_TRACE_LINE_MAX) goto rejected;
    for (size_t i = 0; i < length; ++i) {
        if (line[i] == '\0' || line[i] == '\r' || line[i] == '\n') goto rejected;
    }
    if (!atomic_load(&store.accepting)) goto rejected;
    if (pthread_mutex_trylock(&store.queue_lock) != 0) goto rejected;
    if (!atomic_load(&store.accepting) || store.count == DYYY_TRACE_QUEUE_CAPACITY) {
        pthread_mutex_unlock(&store.queue_lock);
        goto rejected;
    }
    size_t tail = (store.head + store.count) % DYYY_TRACE_QUEUE_CAPACITY;
    memcpy(store.queue[tail].bytes, line, length);
    store.queue[tail].bytes[length] = '\n';
    store.queue[tail].length = length + 1;
    ++store.count;
    atomic_fetch_add(&store.accepted, 1);
#ifdef DYYY_TRACE_TESTING
    if (!atomic_load(&store.paused))
#endif
    pthread_cond_signal(&store.queue_changed);
    pthread_mutex_unlock(&store.queue_lock);
    return true;
rejected:
    atomic_fetch_add(&store.dropped, 1);
    return false;
}

uint64_t DYYYTraceStoreDropped(void) { return atomic_load(&store.dropped); }
bool DYYYTraceStoreReady(void) { return atomic_load(&store.ready); }
int DYYYTraceStoreLastError(void) { return atomic_load(&store.error); }
uint64_t DYYYTraceStoreWritten(void) { return atomic_load(&store.written); }

DYYYTraceStoreStats DYYYTraceStoreGetStats(void) {
    return (DYYYTraceStoreStats){
        .accepted = atomic_load(&store.accepted),
        .written = DYYYTraceStoreWritten(),
        .bytes_written = atomic_load(&store.bytes),
        .dropped = DYYYTraceStoreDropped(),
        .last_errno = DYYYTraceStoreLastError(),
        .ready = DYYYTraceStoreReady(),
        .accepting = atomic_load(&store.accepting),
        .file_limit_reached = atomic_load(&store.limit),
        .worker_done = atomic_load(&store.done),
    };
}

#ifdef DYYY_TRACE_TESTING
void DYYYTraceStoreTestPauseWriter(bool paused) {
    pthread_mutex_lock(&store.queue_lock);
    atomic_store(&store.paused, paused);
    pthread_cond_signal(&store.queue_changed);
    pthread_mutex_unlock(&store.queue_lock);
}
uint64_t DYYYTraceStoreTestWaits(void) { return atomic_load(&store.waits); }
void DYYYTraceStoreTestLockQueue(bool locked) {
    if (locked) pthread_mutex_lock(&store.queue_lock);
    else pthread_mutex_unlock(&store.queue_lock);
}

bool DYYYTraceStoreTestConfigureIO(size_t chunk, unsigned interruptions,
                                  int failure_after, bool zero_write) {
    if (atomic_load(&store.state) != 0) return false;
    store.chunk = chunk;
    store.interruptions = interruptions;
    store.failure_after = failure_after;
    store.zero_write = zero_write;
    return true;
}

void DYYYTraceStoreStopForTests(void) {
    if (atomic_load(&store.state) != 2) return;
    atomic_store(&store.accepting, false);
    /* 与已开始入队的生产者同步；之后 worker 的空队列判断才可结束。 */
    pthread_mutex_lock(&store.queue_lock);
    pthread_cond_signal(&store.queue_changed);
    pthread_mutex_unlock(&store.queue_lock);
    int result = pthread_join(store.thread, NULL);
    if (result) DYYYRememberError(result);
    atomic_store(&store.state, 3);
}
#endif
