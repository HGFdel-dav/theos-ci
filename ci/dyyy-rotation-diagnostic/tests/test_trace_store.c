#define _POSIX_C_SOURCE 200809L
#include "DYYYRotationTraceStore.h"
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define CHECK(x) do { if (!(x)) { \
    fprintf(stderr, "FAIL %s:%d: %s (errno=%d)\n", __func__, __LINE__, #x, errno); \
    exit(1); } } while (0)
static const char *filename = "rotation-41.1.21-p123-456.jsonl";
static char directory[1200];
static double seconds(void) {
    struct timespec now;
    CHECK(clock_gettime(CLOCK_MONOTONIC, &now) == 0);
    return (double)now.tv_sec + now.tv_nsec / 1000000000.0;
}
static void tick(void) {
    const struct timespec delay = { .tv_sec = 0, .tv_nsec = 1000000 };
    (void)nanosleep(&delay, NULL);
}
static void path_for(char *output, size_t size, const char *name) {
    int result = snprintf(output, size, "%s/%s", directory, name);
    CHECK(result > 0 && (size_t)result < size);
}
static void make_directory(void) { CHECK(mkdir(directory, 0700) == 0); }
static void seed(const char *name, const char *contents, time_t modified) {
    char path[1400]; path_for(path, sizeof(path), name);
    int fd = open(path, O_WRONLY | O_CREAT | O_EXCL, 0600);
    CHECK(fd >= 0);
    CHECK(write(fd, contents, strlen(contents)) == (ssize_t)strlen(contents));
    CHECK(close(fd) == 0);
    struct timespec times[2] = {{modified, 0}, {modified, 0}};
    CHECK(utimensat(AT_FDCWD, path, times, 0) == 0);
}
static bool exists(const char *name) {
    char path[1400]; struct stat info;
    path_for(path, sizeof(path), name);
    return lstat(path, &info) == 0;
}
static char *read_contents(const char *name, size_t *length) {
    char path[1400]; path_for(path, sizeof(path), name);
    int fd = open(path, O_RDONLY); CHECK(fd >= 0);
    struct stat info; CHECK(fstat(fd, &info) == 0);
    *length = (size_t)info.st_size;
    char *data = malloc(*length + 1); CHECK(data != NULL);
    size_t done = 0;
    while (done < *length) {
        ssize_t count = read(fd, data + done, *length - done);
        CHECK(count > 0); done += (size_t)count;
    }
    data[*length] = '\0'; CHECK(close(fd) == 0);
    return data;
}
static size_t own_count(void) {
    DIR *stream = opendir(directory); CHECK(stream != NULL);
    size_t count = 0; struct dirent *entry;
    while ((entry = readdir(stream))) if (!strncmp(entry->d_name, "rotation-", 9)) ++count;
    CHECK(closedir(stream) == 0); return count;
}
static void wait_ready(void) {
    double until = seconds() + 3.0;
    while (!DYYYTraceStoreReady() && !DYYYTraceStoreGetStats().worker_done && seconds() < until) tick();
    CHECK(DYYYTraceStoreReady());
}
static void wait_written(uint64_t count) {
    double until = seconds() + 3.0;
    while (DYYYTraceStoreWritten() < count && !DYYYTraceStoreGetStats().worker_done && seconds() < until) tick();
    CHECK(DYYYTraceStoreWritten() == count);
}
static void wait_done(void) {
    double until = seconds() + 3.0;
    while (!DYYYTraceStoreGetStats().worker_done && seconds() < until) tick();
    CHECK(DYYYTraceStoreGetStats().worker_done);
}
static void stop(void) {
    double before = seconds(); DYYYTraceStoreStopForTests();
    CHECK(seconds() - before < 3.0);
    CHECK(DYYYTraceStoreGetStats().worker_done);
    CHECK(!DYYYTraceStoreReady());
}
static void start_paused(void) {
    DYYYTraceStoreTestPauseWriter(true);
    CHECK(DYYYTraceStoreStart(directory, filename));
    CHECK(!DYYYTraceStoreReady());
    CHECK(!exists(filename)); /* Start 不碰磁盘，worker 也尚未准备目录。 */
    double until = seconds() + 3.0;
    while (DYYYTraceStoreTestWaits() == 0 && seconds() < until) tick();
    CHECK(DYYYTraceStoreTestWaits() > 0);
}
static void test_normal(void) {
    CHECK(DYYYTraceStoreDropped() == 0 && DYYYTraceStoreLastError() == 0);
    CHECK(DYYYTraceStoreWritten() == 0 && !DYYYTraceStoreReady());
    start_paused();
    const char json[] = "{\"session\":\"进程\",\"sequence\":1}";
    CHECK(DYYYTraceStoreEnqueue(json, sizeof(json) - 1));
    CHECK(!DYYYTraceStoreStart(directory, "rotation-again.jsonl"));
    char maximum[DYYY_TRACE_LINE_MAX];
    memset(maximum, 'a', sizeof(maximum)); maximum[0] = '"'; maximum[sizeof(maximum)-1] = '"';
    CHECK(DYYYTraceStoreEnqueue(maximum, sizeof(maximum)));
    stop(); /* 即便暂停，Stop 仍排空。 */
    DYYYTraceStoreStats stats = DYYYTraceStoreGetStats();
    CHECK(stats.accepted == 2 && stats.written == 2 && stats.dropped == 0 && stats.last_errno == 0);
    size_t length; char *data = read_contents(filename, &length);
    CHECK(length == sizeof(json) + sizeof(maximum) + 1);
    CHECK(memcmp(data, json, sizeof(json) - 1) == 0 && data[sizeof(json)-1] == '\n');
    CHECK(memcmp(data + sizeof(json), maximum, sizeof(maximum)) == 0 && data[length-1] == '\n');
    free(data);
    char path[1400]; struct stat info; path_for(path, sizeof(path), filename);
    CHECK(stat(path, &info) == 0 && (info.st_mode & 0777) == 0600);
    CHECK(stat(directory, &info) == 0 && (info.st_mode & 0777) == 0700);
    CHECK(!DYYYTraceStoreEnqueue("{}", 2));
    CHECK(DYYYTraceStoreDropped() == 1);
}
static void test_invalid_lines(void) {
    start_paused();
    char long_line[DYYY_TRACE_LINE_MAX + 1]; memset(long_line, 'x', sizeof(long_line));
    const char embedded[] = {'x', '\0', 'y'};
    CHECK(!DYYYTraceStoreEnqueue(NULL, 1)); CHECK(!DYYYTraceStoreEnqueue("", 0));
    CHECK(!DYYYTraceStoreEnqueue(long_line, sizeof(long_line)));
    CHECK(!DYYYTraceStoreEnqueue("{}\n", 3)); CHECK(!DYYYTraceStoreEnqueue("{}\r", 3));
    CHECK(!DYYYTraceStoreEnqueue(embedded, sizeof(embedded)));
    CHECK(DYYYTraceStoreEnqueue("{\"escaped\":\"\\n\"}", 16));
    stop(); CHECK(DYYYTraceStoreDropped() == 6 && DYYYTraceStoreWritten() == 1);
}
static void test_full_queue(void) {
    start_paused(); double before = seconds();
    for (size_t i = 0; i < DYYY_TRACE_QUEUE_CAPACITY; ++i) CHECK(DYYYTraceStoreEnqueue("{}", 2));
    for (unsigned i = 0; i < 10000; ++i) CHECK(!DYYYTraceStoreEnqueue("{}", 2));
    CHECK(seconds() - before < 1.0);
    CHECK(DYYYTraceStoreDropped() == 10000 && DYYYTraceStoreWritten() == 0);
    stop(); CHECK(DYYYTraceStoreWritten() == DYYY_TRACE_QUEUE_CAPACITY);
}
static void test_lock_busy(void) {
    start_paused(); DYYYTraceStoreTestLockQueue(true); double before = seconds();
    CHECK(!DYYYTraceStoreEnqueue("{}", 2)); CHECK(seconds() - before < 0.2);
    DYYYTraceStoreTestLockQueue(false); CHECK(DYYYTraceStoreEnqueue("{}", 2));
    stop(); CHECK(DYYYTraceStoreDropped() == 1 && DYYYTraceStoreWritten() == 1);
}

static void test_limit(bool exact) {
    char maximum[DYYY_TRACE_LINE_MAX]; memset(maximum, 'z', sizeof(maximum));
    CHECK(DYYYTraceStoreStart(directory, filename)); wait_ready();
    uint64_t written = 0;
    for (unsigned i = 0; i < 127; ++i) {
        CHECK(DYYYTraceStoreEnqueue(maximum, sizeof(maximum)));
        wait_written(++written);
    }
    if (exact) {
        /* 127 * 2049 + (1920 + LF) == 256 KiB。 */
        CHECK(DYYYTraceStoreEnqueue(maximum, 1920)); wait_written(++written);
    } else CHECK(DYYYTraceStoreEnqueue(maximum, sizeof(maximum)));
    wait_done(); stop();
    DYYYTraceStoreStats stats = DYYYTraceStoreGetStats();
    CHECK(stats.file_limit_reached && stats.last_errno == 0 && !stats.accepting);
    CHECK(stats.written == (exact ? 128u : 127u));
    CHECK(stats.dropped == (exact ? 0u : 1u));
    CHECK(stats.bytes_written == (exact ? DYYY_TRACE_FILE_MAX : 127u * 2049u));
    size_t length; char *data = read_contents(filename, &length);
    CHECK(length <= DYYY_TRACE_FILE_MAX && length == stats.bytes_written && data[length-1] == '\n');
    free(data); CHECK(!DYYYTraceStoreEnqueue("{}", 2));
}
static void test_invalid_start(void) {
    const char *bad_names[] = {"rotation-.jsonl", "other-a.jsonl", "rotation-a.txt",
        "rotation-../a.jsonl", "rotation-..a.jsonl", "rotation-a/b.jsonl", "rotation-a\n.jsonl"};
    const char *bad_paths[] = {"relative", "/", "/a/../b", "/a/./b", "/a//b", "/a/"};
    for (size_t i = 0; i < sizeof(bad_names)/sizeof(*bad_names); ++i)
        CHECK(!DYYYTraceStoreStart(directory, bad_names[i]));
    for (size_t i = 0; i < sizeof(bad_paths)/sizeof(*bad_paths); ++i)
        CHECK(!DYYYTraceStoreStart(bad_paths[i], filename));
    CHECK(!DYYYTraceStoreStart(NULL, filename)); CHECK(!DYYYTraceStoreStart(directory, NULL));
    char overlong[1100]; memset(overlong, 'a', sizeof(overlong)); overlong[0] = '/'; overlong[1099] = 0;
    CHECK(!DYYYTraceStoreStart(overlong, filename));
    CHECK(!DYYYTraceStoreStart(directory, overlong + 1));
    CHECK(DYYYTraceStoreStart(directory, filename)); stop();
}
static void expect_worker_error(void) {
    DYYYTraceStoreTestPauseWriter(true); CHECK(DYYYTraceStoreStart(directory, filename));
    CHECK(DYYYTraceStoreEnqueue("{\"first\":1}", 11));
    stop(); DYYYTraceStoreStats stats = DYYYTraceStoreGetStats();
    CHECK(stats.last_errno != 0 && stats.written == 0 && stats.dropped == 1 && !stats.accepting);
    CHECK(DYYYTraceStoreLastError() == stats.last_errno && !DYYYTraceStoreEnqueue("{}", 2));
}
static void test_exclusive(void) {
    make_directory(); seed(filename, "sentinel\n", 10); expect_worker_error();
    CHECK(DYYYTraceStoreLastError() == EEXIST);
    size_t length; char *data = read_contents(filename, &length);
    CHECK(length == 9 && !strcmp(data, "sentinel\n")); free(data); CHECK(own_count() == 1);
}
static void test_symlink_directory(bool ancestor) {
    char target[1400]; CHECK(snprintf(target, sizeof(target), "%s-target", directory) > 0);
    CHECK(mkdir(target, 0700) == 0); CHECK(symlink(target, directory) == 0);
    if (ancestor) {
        size_t n = strlen(directory); CHECK(n + 6 < sizeof(directory));
        memcpy(directory + n, "/child", 7);
    }
    expect_worker_error();
    char path[1600]; CHECK(snprintf(path, sizeof(path), "%s/%s", target, filename) > 0);
    CHECK(access(path, F_OK) != 0);
}
static void test_symlink_file(void) {
    make_directory(); seed("sentinel.txt", "keep\n", 10);
    char path[1400]; path_for(path, sizeof(path), filename);
    CHECK(symlink("sentinel.txt", path) == 0); expect_worker_error();
    size_t length; char *data = read_contents("sentinel.txt", &length);
    CHECK(!strcmp(data, "keep\n") && length == 5); free(data);
    struct stat info; CHECK(lstat(path, &info) == 0 && S_ISLNK(info.st_mode));
}
static void test_directory_error(const char *kind) {
    if (!strcmp(kind, "missing-parent")) {
        size_t n = strlen(directory); CHECK(n + 6 < sizeof(directory));
        memcpy(directory + n, "/child", 7);
    } else if (!strcmp(kind, "regular-directory")) {
        int fd = open(directory, O_WRONLY | O_CREAT | O_EXCL, 0600); CHECK(fd >= 0); CHECK(close(fd) == 0);
    } else {
        make_directory(); CHECK(chmod(directory, 0755) == 0);
    }
    expect_worker_error();
}
static void test_retention(void) {
    make_directory();
    for (unsigned i = 0; i < 12; ++i) {
        char name[80]; CHECK(snprintf(name, sizeof(name), "rotation-40.0-p1-%02u.jsonl", i) > 0);
        seed(name, "old\n", 100 + i);
    }
    seed("notes.jsonl", "unrelated\n", 1); seed("pre-rotation-other.jsonl", "other\n", 1);
    CHECK(DYYYTraceStoreStart(directory, filename)); wait_ready(); stop();
    CHECK(own_count() == 8 && exists(filename));
    for (unsigned i = 0; i < 12; ++i) {
        char name[80]; CHECK(snprintf(name, sizeof(name), "rotation-40.0-p1-%02u.jsonl", i) > 0);
        CHECK(exists(name) == (i >= 5));
    }
    CHECK(exists("notes.jsonl") && exists("pre-rotation-other.jsonl"));
    size_t length; char *data = read_contents("notes.jsonl", &length);
    CHECK(!strcmp(data, "unrelated\n")); free(data);
}
static void test_unsafe_retention(const char *kind) {
    make_directory();
    for (unsigned i = 0; i < 9; ++i) {
        char name[80]; CHECK(snprintf(name, sizeof(name), "rotation-old-%u.jsonl", i) > 0);
        seed(name, "old\n", i + 10);
    }
    size_t expected = 9;
    if (!strcmp(kind, "unknown-shape")) { seed("rotation-unknown.txt", "keep\n", 1); ++expected; }
    else if (!strcmp(kind, "nonregular")) {
        char path[1400]; path_for(path, sizeof(path), "rotation-folder.jsonl"); CHECK(mkdir(path, 0700) == 0); ++expected;
    } else {
        char from[1400], to[1400]; path_for(from, sizeof(from), "rotation-old-0.jsonl");
        path_for(to, sizeof(to), "outside-hardlink"); CHECK(link(from, to) == 0);
    }
    expect_worker_error(); CHECK(own_count() == expected && !exists(filename));
    for (unsigned i = 0; i < 9; ++i) {
        char name[80]; CHECK(snprintf(name, sizeof(name), "rotation-old-%u.jsonl", i) > 0); CHECK(exists(name));
    }
}
static void test_enumeration(bool over) {
    make_directory(); unsigned total = over ? 65 : 64;
    for (unsigned i = 0; i < total; ++i) {
        char name[80]; CHECK(snprintf(name, sizeof(name), "unrelated-%u.txt", i) > 0); seed(name, "keep\n", 10);
    }
    if (over) { expect_worker_error(); CHECK(DYYYTraceStoreLastError() == E2BIG && !exists(filename)); }
    else { CHECK(DYYYTraceStoreStart(directory, filename)); wait_ready(); stop(); CHECK(exists(filename)); }
    for (unsigned i = 0; i < total; ++i) {
        char name[80]; CHECK(snprintf(name, sizeof(name), "unrelated-%u.txt", i) > 0); CHECK(exists(name));
    }
}

static void test_io(const char *kind) {
    bool success = !strcmp(kind, "partial-eintr");
    if (success) CHECK(DYYYTraceStoreTestConfigureIO(3, 3, -1, false));
    else if (!strcmp(kind, "write-error")) CHECK(DYYYTraceStoreTestConfigureIO(3, 0, 1, false));
    else if (!strcmp(kind, "zero-write")) CHECK(DYYYTraceStoreTestConfigureIO(0, 0, -1, true));
    else CHECK(DYYYTraceStoreTestConfigureIO(0, 1000000, -1, false));
    start_paused(); const char record[] = "{\"sequence\":1,\"value\":\"hello\"}";
    CHECK(DYYYTraceStoreEnqueue(record, sizeof(record)-1));
    CHECK(DYYYTraceStoreEnqueue(record, sizeof(record)-1));
    stop();
    DYYYTraceStoreStats stats = DYYYTraceStoreGetStats();
    size_t length; char *data = read_contents(filename, &length);
    if (success) {
        CHECK(stats.last_errno == 0 && stats.written == 2 && stats.dropped == 0);
        CHECK(length == 2 * sizeof(record) && data[length-1] == '\n');
    } else {
        CHECK(stats.last_errno == EIO && stats.written == 0 && stats.dropped == 2);
        CHECK(length == 0); /* 短写后错误必须截掉半行。 */
        CHECK(!DYYYTraceStoreEnqueue("{}", 2));
    }
    free(data);
}
static atomic_uint producers_started;
static void *produce(void *unused) {
    (void)unused; atomic_fetch_add(&producers_started, 1);
    for (unsigned i = 0; i < 10000; ++i) (void)DYYYTraceStoreEnqueue("{}", 2);
    return NULL;
}
static void test_concurrent_stop(void) {
    CHECK(DYYYTraceStoreStart(directory, filename)); wait_ready();
    pthread_t threads[4];
    for (size_t i = 0; i < 4; ++i) CHECK(pthread_create(&threads[i], NULL, produce, NULL) == 0);
    double until = seconds() + 3.0;
    while (atomic_load(&producers_started) != 4 && seconds() < until) tick();
    CHECK(atomic_load(&producers_started) == 4); stop();
    for (size_t i = 0; i < 4; ++i) CHECK(pthread_join(threads[i], NULL) == 0);
    DYYYTraceStoreStats stats = DYYYTraceStoreGetStats();
    CHECK(stats.last_errno == 0 && stats.accepted == stats.written);
    CHECK(stats.written + stats.dropped == 40000);
    size_t length; char *data = read_contents(filename, &length);
    CHECK(length == stats.written * 3);
    for (size_t i = 0; i < length; i += 3) CHECK(!memcmp(data+i, "{}\n", 3));
    free(data);
}
static void test_idle_wait(void) {
    CHECK(DYYYTraceStoreStart(directory, filename));wait_ready();
    double until=seconds()+3.0;
    while (!DYYYTraceStoreTestWaits() && seconds()<until) tick();
    CHECK(DYYYTraceStoreTestWaits()>0);
    uint64_t waits=DYYYTraceStoreTestWaits();
    const struct timespec quiet={.tv_sec=0,.tv_nsec=120000000};
    (void)nanosleep(&quiet,NULL);
    /* Permit one spurious wake; no periodic 5ms polling. */
    CHECK(DYYYTraceStoreTestWaits()<=waits+1);
    CHECK(DYYYTraceStoreEnqueue("{}",2));wait_written(1);stop();
    size_t length;char *data=read_contents(filename,&length);
    CHECK(length==3 && !memcmp(data,"{}\n",3));free(data);
}
static void test_restart(void) {
    for (unsigned i = 1; i <= 2; ++i) {
        pid_t child = fork(); CHECK(child >= 0);
        if (!child) {
            char name[80]; CHECK(snprintf(name, sizeof(name), "rotation-41.1.21-p%u-100.jsonl", i) > 0);
            DYYYTraceStoreTestPauseWriter(true); CHECK(DYYYTraceStoreStart(directory, name));
            CHECK(DYYYTraceStoreEnqueue("{\"session\":1}", 13)); stop();
            CHECK(DYYYTraceStoreWritten() == 1 && DYYYTraceStoreLastError() == 0); _exit(0);
        }
        int status; CHECK(waitpid(child, &status, 0) == child);
        CHECK(WIFEXITED(status) && WEXITSTATUS(status) == 0);
    }
    CHECK(own_count() == 2);
    size_t length; char *data = read_contents("rotation-41.1.21-p1-100.jsonl", &length);
    CHECK(length == 14 && !strcmp(data, "{\"session\":1}\n")); free(data);
}
int main(int argc, char **argv) {
    CHECK(argc == 3);
    CHECK(strlen(argv[2]) < sizeof(directory)); strcpy(directory, argv[2]);
    const char *name = argv[1];
    if (!strcmp(name, "normal")) test_normal();
    else if (!strcmp(name, "invalid-lines")) test_invalid_lines();
    else if (!strcmp(name, "full-queue")) test_full_queue();
    else if (!strcmp(name, "lock-busy")) test_lock_busy();
    else if (!strcmp(name, "file-limit")) test_limit(false);
    else if (!strcmp(name, "exact-limit")) test_limit(true);
    else if (!strcmp(name, "invalid-start")) test_invalid_start();
    else if (!strcmp(name, "exclusive")) test_exclusive();
    else if (!strcmp(name, "symlink-directory")) test_symlink_directory(false);
    else if (!strcmp(name, "symlink-ancestor")) test_symlink_directory(true);
    else if (!strcmp(name, "symlink-file")) test_symlink_file();
    else if (!strcmp(name, "missing-parent") || !strcmp(name, "regular-directory") || !strcmp(name, "public-directory")) test_directory_error(name);
    else if (!strcmp(name, "retention")) test_retention();
    else if (!strcmp(name, "unknown-shape") || !strcmp(name, "nonregular") || !strcmp(name, "hardlink")) test_unsafe_retention(name);
    else if (!strcmp(name, "enumeration-over")) test_enumeration(true);
    else if (!strcmp(name, "enumeration-exact")) test_enumeration(false);
    else if (!strcmp(name, "partial-eintr") || !strcmp(name, "write-error") || !strcmp(name, "zero-write") || !strcmp(name, "endless-eintr")) test_io(name);
    else if (!strcmp(name, "concurrent-stop")) test_concurrent_stop();
    else if (!strcmp(name, "idle-wait")) test_idle_wait();
    else if (!strcmp(name, "restart")) test_restart();
    else CHECK(false);
    printf("PASS %s\n", name); return 0;
}
