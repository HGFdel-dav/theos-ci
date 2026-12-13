#if defined(__APPLE__) && !defined(_DARWIN_C_SOURCE)
#define _DARWIN_C_SOURCE 1
#endif
#define _POSIX_C_SOURCE 200809L
#include "DYYYRotationTraceStore.h"
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#define CHECK(x) do { if (!(x)) { fprintf(stderr, "FAIL %s:%d: %s errno=%d\n", __func__, __LINE__, #x, errno); return 1; } } while (0)

static char root[1024], home[1200], library[1200], leaf[1200], file[1400];
static pthread_t main_thread, callback_thread;
static int callback_count, callback_errors, callback_ready;
static char callback_stages[4][32];
static int callback_codes[4];

static void path(char *out, size_t cap, const char *a, const char *b) {
    int n = snprintf(out, cap, "%s/%s", a, b);
    if (n < 0 || (size_t)n >= cap) { fprintf(stderr, "path overflow\n"); exit(2); }
}
static void make_dir(const char *p, mode_t mode) {
    if (mkdir(p, mode) != 0) { perror("mkdir"); exit(2); }
}
static void setup_home(bool with_library) {
    path(home, sizeof(home), root, "home"); make_dir(home, 0700);
    path(library, sizeof(library), home, "Library");
    if (with_library) make_dir(library, 0700);
    path(leaf, sizeof(leaf), library, "DYYYRotationDiagnostics");
    path(file, sizeof(file), leaf, "rotation-home-1.jsonl");
}
static void callback(const char *stage, int error) {
    if (!callback_count) callback_thread = pthread_self();
    if (callback_count >= 4) return;
    snprintf(callback_stages[callback_count], sizeof(callback_stages[0]), "%s", stage);
    callback_codes[callback_count] = error;
    if (!strcmp(stage, "ready") && error == 0) ++callback_ready;
    else ++callback_errors;
    ++callback_count;
}
static void tick(void) {
    struct timespec t = {0, 1000000}; nanosleep(&t, NULL);
}
static int wait_done(void) {
    double until = (double)time(NULL) + 8.0;
    for (int i = 0; i < 8000 && !DYYYTraceStoreGetStats().worker_done; ++i) {
        tick();
        if ((double)time(NULL) > until) break;
    }
    return DYYYTraceStoreGetStats().worker_done;
}
static int start_wait(void) {
    CHECK(DYYYTraceStoreStartInHome(home, "rotation-home-1.jsonl", callback));
    CHECK(wait_done());
    DYYYTraceStoreStopForTests();
    return 0;
}
static int test_ancestor_link(void) {
    char actual[1200], alias[1200], actual_home[1400], actual_lib[1600];
    path(actual, sizeof(actual), root, "real-parent"); make_dir(actual, 0700);
    path(actual_home, sizeof(actual_home), actual, "home"); make_dir(actual_home, 0700);
    path(actual_lib, sizeof(actual_lib), actual_home, "Library"); make_dir(actual_lib, 0700);
    path(alias, sizeof(alias), root, "parent-alias"); CHECK(symlink(actual, alias) == 0);
    path(home, sizeof(home), alias, "home");
    path(library, sizeof(library), home, "Library");
    path(leaf, sizeof(leaf), library, "DYYYRotationDiagnostics");
    path(file, sizeof(file), leaf, "rotation-home-1.jsonl");
    CHECK(DYYYTraceStoreStartInHome(home, "rotation-home-1.jsonl", callback));
    for (unsigned i=0;i<3000 && !DYYYTraceStoreReady() && !DYYYTraceStoreGetStats().worker_done;i++) tick();
    CHECK(DYYYTraceStoreReady());
    DYYYTraceStoreStopForTests();
    CHECK(DYYYTraceStoreGetStats().worker_done);
    CHECK(callback_count == 1 && callback_ready == 1 && callback_errors == 0);
    CHECK(!strcmp(callback_stages[0], "ready") && callback_codes[0] == 0);
    CHECK(!pthread_equal(callback_thread, main_thread));
    struct stat st; CHECK(stat(leaf, &st) == 0 && (st.st_mode & 0777) == 0700);
    CHECK(stat(file, &st) == 0 && (st.st_mode & 0777) == 0600);
    return 0;
}
static int expect_failure(const char *stage, int err) {
    CHECK(start_wait() == 0);
    CHECK(callback_count == 1 && callback_errors == 1 && callback_ready == 0);
    fprintf(stderr, "expected=%s:%d callback=%s:%d stored=%d\n", stage, err,
            callback_stages[0], callback_codes[0], DYYYTraceStoreLastError());
    CHECK(!strcmp(callback_stages[0], stage));
    CHECK(callback_codes[0] == err);
    CHECK(!pthread_equal(callback_thread, main_thread));
    CHECK(DYYYTraceStoreLastError() == err);
    return 0;
}
/* Probe the platform independently on the same real directory link. Darwin may
 * check O_DIRECTORY before O_NOFOLLOW. Never accept an arbitrary failure or
 * choose an expected errno from the callback being tested. */
static int expect_link_rejected(const char *stage, const char *link_path,
                                const char *parent, const char *component,
                                const char *forbidden) {
    struct stat st;
    CHECK(lstat(link_path, &st) == 0 && S_ISLNK(st.st_mode));
    CHECK(stat(link_path, &st) == 0 && S_ISDIR(st.st_mode));
    CHECK(lstat(forbidden, &st) == -1 && errno == ENOENT);
    const int flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC;
    int dir = -1;
    if (parent) { dir = open(parent, flags); CHECK(dir >= 0); }
    int fd = parent ? openat(dir, component, flags) : open(link_path, flags);
    int expected = errno;
    if (dir >= 0) CHECK(close(dir) == 0);
    if (fd >= 0) close(fd);
    CHECK(fd == -1);
    CHECK(expected == ELOOP || expected == ENOTDIR);
    CHECK(expect_failure(stage, expected) == 0);
    CHECK(lstat(link_path, &st) == 0 && S_ISLNK(st.st_mode));
    CHECK(lstat(forbidden, &st) == -1 && errno == ENOENT);
    return 0;
}
static int test_home_link(void) {
    setup_home(true);
    char alias[1200]; path(alias, sizeof(alias), root, "home-link"); CHECK(symlink(home, alias) == 0);
    snprintf(home, sizeof(home), "%s", alias);
    return expect_link_rejected("home", home, NULL, NULL, leaf);
}
static int test_library_link(void) {
    setup_home(false);
    char target[1200]; path(target, sizeof(target), root, "library-target"); make_dir(target, 0700);
    CHECK(symlink(target, library) == 0);
    return expect_link_rejected("library", library, home, "Library", leaf);
}
static int test_leaf_link(void) {
    setup_home(true);
    char target[1200]; path(target, sizeof(target), root, "leaf-target"); make_dir(target, 0700);
    CHECK(symlink(target, leaf) == 0);
    return expect_link_rejected("leaf", leaf, library, "DYYYRotationDiagnostics", file);
}
static int test_public_leaf(void) {
    setup_home(true); make_dir(leaf, 0755);
    return expect_failure("leaf", EPERM);
}
static int test_missing_library(void) {
    setup_home(false);
    return expect_failure("library", ENOENT);
}
static int test_exclusive(void) {
    setup_home(true); make_dir(leaf, 0700);
    int fd = open(file, O_WRONLY | O_CREAT | O_EXCL, 0600); CHECK(fd >= 0);
    const char sentinel[] = "preserve\n"; CHECK(write(fd, sentinel, sizeof(sentinel)-1) == (ssize_t)(sizeof(sentinel)-1)); CHECK(close(fd) == 0);
    CHECK(expect_failure("enumerate", EEXIST) == 0);
    char data[32] = {0}; fd = open(file, O_RDONLY); CHECK(fd >= 0);
    ssize_t n = read(fd, data, sizeof(data)); CHECK(n == (ssize_t)(sizeof(sentinel)-1)); CHECK(close(fd) == 0);
    CHECK(memcmp(data, sentinel, sizeof(sentinel)-1) == 0);
    return 0;
}
static int test_write_error(void) {
    setup_home(true);
    CHECK(DYYYTraceStoreTestConfigureIO(0, 0, 0, false));
    CHECK(DYYYTraceStoreStartInHome(home, "rotation-home-1.jsonl", callback));
    double until = (double)time(NULL) + 8.0;
    while (!DYYYTraceStoreReady() && !DYYYTraceStoreGetStats().worker_done && (double)time(NULL) <= until) tick();
    CHECK(DYYYTraceStoreReady()); CHECK(DYYYTraceStoreEnqueue("{}", 2)); CHECK(wait_done());
    DYYYTraceStoreStopForTests();
    CHECK(callback_count == 2 && callback_ready == 1 && callback_errors == 1);
    CHECK(!strcmp(callback_stages[0], "ready") && callback_codes[0] == 0);
    CHECK(!strcmp(callback_stages[1], "write") && callback_codes[1] == EIO);
    CHECK(pthread_equal(callback_thread, main_thread) == 0);
    CHECK(DYYYTraceStoreLastError() == EIO);
    return 0;
}
int main(int argc, char **argv) {
    if (argc != 3 || strlen(argv[2]) >= sizeof(root)) { fprintf(stderr, "usage: test_home CASE TEMP_ROOT\n"); return 2; }
    snprintf(root, sizeof(root), "%s", argv[2]); main_thread = pthread_self();
    if (!strcmp(argv[1], "ancestor-link")) return test_ancestor_link();
    if (!strcmp(argv[1], "home-link")) return test_home_link();
    if (!strcmp(argv[1], "library-link")) return test_library_link();
    if (!strcmp(argv[1], "leaf-link")) return test_leaf_link();
    if (!strcmp(argv[1], "public-leaf")) return test_public_leaf();
    if (!strcmp(argv[1], "exclusive")) return test_exclusive();
    if (!strcmp(argv[1], "write-error")) return test_write_error();
    if (!strcmp(argv[1], "missing-library")) return test_missing_library();
    fprintf(stderr, "unknown case %s\n", argv[1]); return 2;
}
