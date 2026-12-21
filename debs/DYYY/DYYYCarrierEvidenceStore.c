/* Synchronous, bounded, immutable evidence records; no Foundation dependency. */
#if defined(__APPLE__) && !defined(_DARWIN_C_SOURCE)
#define _DARWIN_C_SOURCE 1
#endif
#define _POSIX_C_SOURCE 200809L
#include "DYYYCarrierEvidenceStore.h"
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <unistd.h>

enum { CEPathMax = 1024, CEFinalMax = 110, CENameMax = 116,
       CEEntryMax = 64, CERetainMax = 32, CEBytesMax = 65536,
       CEWriteAttempts = 128 };
typedef struct { char name[CENameMax]; struct stat st; } CESlot;
typedef struct { const char *stage; int error; } CEStatus;
static const int ce_directory_flags = O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC;

#ifdef DYYY_CE_STORE_TESTING
static DYYYCarrierEvidenceStoreTestHook ce_hook;
void DYYYCarrierEvidenceStoreSetTestHook(DYYYCarrierEvidenceStoreTestHook hook) {
    ce_hook = hook;
}
#endif
static int ce_fault(const char *op, int fd, const char *name, size_t *length) {
#ifdef DYYY_CE_STORE_TESTING
    int error = ce_hook ? ce_hook(op, fd, name, length) : 0;
    if (error) { errno = error; return -1; }
#else
    (void)op; (void)fd; (void)name; (void)length;
#endif
    return 0;
}
#define CE_CALL(op, fd, name, call) (ce_fault(op, fd, name, NULL) ? -1 : (call))
static bool ce_fail(CEStatus *s, const char *stage, int error) {
    s->stage = stage; s->error = error ? error : EIO; return false;
}
/* Never retry close: after EINTR the descriptor may already have been released. */
static int ce_close(int fd, const char *op) {
    int injected = ce_fault(op, fd, NULL, NULL), saved = errno;
    int result = close(fd);
    if (injected) { errno = saved; return -1; }
    return result;
}
static bool ce_name(const char *name) {
    if (!name) return false;
    size_t n = strnlen(name, CEFinalMax + 1);
    if (n < 23 || n > CEFinalMax || strncmp(name, "carrier-evidence-", 17) ||
        strcmp(name + n - 5, ".json") || strstr(name, "..")) return false;
    for (size_t i = 17; i < n - 5; ++i) {
        unsigned char c = (unsigned char)name[i];
        if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
              (c >= '0' && c <= '9') || c == '-' || c == '_' || c == '.')) return false;
    }
    return true;
}
static bool ce_path(const char *path) {
    if (!path) return false;
    size_t n = strnlen(path, CEPathMax);
    if (n < 2 || n >= CEPathMax || path[0] != '/' || path[n-1] == '/') return false;
    size_t start = 1;
    for (size_t i = 1; i <= n; ++i) if (path[i] == '/' || path[i] == '\0') {
        size_t z = i - start;
        if (!z || (z == 1 && path[start] == '.') ||
            (z == 2 && path[start] == '.' && path[start+1] == '.')) return false;
        start = i + 1;
    }
    return true;
}
static bool ce_directory_policy(const struct stat *st, bool private_leaf) {
    return S_ISDIR(st->st_mode) && st->st_uid == geteuid() &&
           (private_leaf ? (st->st_mode & 07777) == 0700 :
                           (st->st_mode & 07022) == 0);
}
static bool ce_regular(const struct stat *st, nlink_t links) {
    return S_ISREG(st->st_mode) && st->st_uid == geteuid() &&
           st->st_nlink == links && (st->st_mode & 07777) == 0600;
}
/* home originates ONLY from NSHomeDirectory(), matching PreviewPathStore's
 * proven sandbox entry: let the OS resolve trusted upstream aliases, reject a
 * symlink at home itself, then open only fixed Library/leaf components. Never
 * open '/' or sandbox-external ancestor directories from the injected App. */
static int ce_home(const char *home, CEStatus *s) {
    int fd = CE_CALL("home", -1, NULL, open(home, ce_directory_flags));
    if (fd < 0) ce_fail(s,"home",errno);
    return fd;
}
static int ce_open_directory(const char *home, CEStatus *s) {
    int h = ce_home(home, s), l = -1, d = -1;
    struct stat st;
    if (h < 0) return -1;
    if (CE_CALL("home-stat", h, NULL, fstat(h, &st))) { ce_fail(s, "home-stat", errno); goto out; }
    if (!ce_directory_policy(&st, false)) { ce_fail(s, "home-policy", EPERM); goto out; }
    l = CE_CALL("library", h, "Library", openat(h, "Library", ce_directory_flags));
    if (l < 0) { ce_fail(s, "library", errno); goto out; }
    if (CE_CALL("library-stat", l, NULL, fstat(l, &st))) { ce_fail(s, "library-stat", errno); goto out; }
    if (!ce_directory_policy(&st, false)) { ce_fail(s, "library-policy", EPERM); goto out; }
    bool made = CE_CALL("mkdir", l, "DYYYCarrierEvidence", mkdirat(l, "DYYYCarrierEvidence", 0700)) == 0;
    if (!made && errno != EEXIST) { ce_fail(s, "mkdir", errno); goto out; }
    d = CE_CALL("leaf", l, "DYYYCarrierEvidence", openat(l, "DYYYCarrierEvidence", ce_directory_flags));
    if (d < 0) { ce_fail(s, "leaf", errno); goto out; }
    if (CE_CALL("leaf-stat", d, NULL, fstat(d, &st))) { ce_fail(s, "leaf-stat", errno); goto out; }
    if (!S_ISDIR(st.st_mode) || st.st_uid != geteuid() || (st.st_mode & 0077)) {
        ce_fail(s, "leaf-policy", EPERM); goto out;
    }
    if (made && CE_CALL("leaf-mode", d, NULL, fchmod(d, 0700))) { ce_fail(s, "leaf-mode", errno); goto out; }
    if (!made && !ce_directory_policy(&st, true)) { ce_fail(s, "leaf-policy", EPERM); goto out; }
    if (made && CE_CALL("library-sync", l, NULL, fsync(l))) { ce_fail(s, "library-sync", errno); goto out; }
    if (CE_CALL("lock", d, NULL, flock(d, LOCK_EX|LOCK_NB))) { ce_fail(s, "lock", errno); goto out; }
out:
    if (h >= 0 && ce_close(h, "home-close") && !s->error) ce_fail(s, "home-close", errno);
    if (l >= 0 && ce_close(l, "library-close") && !s->error) ce_fail(s, "library-close", errno);
    if (s->error && d >= 0) { close(d); d = -1; }
    return d;
}
static int ce_newest(const void *a, const void *b) {
    const CESlot *x = a, *y = b;
    if (x->st.st_mtime != y->st.st_mtime) return x->st.st_mtime > y->st.st_mtime ? -1 : 1;
#if defined(__APPLE__)
    long xn = x->st.st_mtimespec.tv_nsec, yn = y->st.st_mtimespec.tv_nsec;
#else
    long xn = x->st.st_mtim.tv_nsec, yn = y->st.st_mtim.tv_nsec;
#endif
    if (xn != yn) return xn > yn ? -1 : 1;
    return strcmp(x->name, y->name);
}
/* Compare descriptor metadata to descriptor metadata, including st_dev. Some
 * host filesystems expose different st_dev spellings through path-only stat.
 * NONBLOCK avoids a FIFO replacement hanging this check; NOFOLLOW rejects links.
 * The directory lock excludes cooperating rename/unlink races. */
static bool ce_path_stat(int d, const char *name, struct stat *st,
                         const char *op, CEStatus *s) {
    int fd = CE_CALL(op, d, name, openat(d, name, O_RDONLY|O_NONBLOCK|O_NOFOLLOW|O_CLOEXEC));
    if (fd < 0) return ce_fail(s, op, errno);
    int result = CE_CALL(op, fd, name, fstat(fd, st)), saved = errno;
    int closed = ce_close(fd, op);
    if (result) return ce_fail(s, op, saved);
    if (closed) return ce_fail(s, op, errno);
    return true;
}
static bool ce_scan(int d, const char *target, CESlot *files, size_t *count, CEStatus *s) {
    int copy = CE_CALL("scan-open", d, ".", openat(d, ".", ce_directory_flags));
    if (copy < 0) return ce_fail(s, "scan-open", errno);
    DIR *dir = ce_fault("enumerate", copy, NULL, NULL) ? NULL : fdopendir(copy);
    if (!dir) { int e = errno; close(copy); return ce_fail(s, "enumerate", e); }
    bool ok = true; size_t seen = 0; *count = 0;
    /* At most 66 readdir calls: '.'/'..' and 64 non-dot entries (no 65th probe).
     * A directory with exactly 64 entries therefore also refuses conservatively. */
    for (unsigned step = 0; step < CEEntryMax + 2; ++step) {
        errno = 0;
        struct dirent *e = ce_fault("readdir", d, NULL, NULL) ? NULL : readdir(dir);
        if (!e) { if (errno) ok = ce_fail(s, "readdir", errno); break; }
        if (!strcmp(e->d_name, ".") || !strcmp(e->d_name, "..")) continue;
        if (++seen >= CEEntryMax) { ok = ce_fail(s, "entry-limit", E2BIG); break; }
        struct stat st;
        if (CE_CALL("entry-stat", d, e->d_name, fstatat(d, e->d_name, &st, AT_SYMLINK_NOFOLLOW))) {
            ok = ce_fail(s, "entry-stat", errno); break;
        }
        /* Even unknown entries must be safe, but only our final names are pruned. */
        if (!ce_regular(&st, 1)) { ok = ce_fail(s, "entry-policy", EPERM); break; }
        if (strncmp(e->d_name, "carrier-evidence-", 17)) continue;
        size_t n = strnlen(e->d_name, CENameMax);
        char final[CENameMax];
        if (n < CENameMax && n > 5 && !strcmp(e->d_name+n-5, ".part")) {
            memcpy(final, e->d_name, n-5); final[n-5] = '\0';
            ok = ce_fail(s, ce_name(final) ? "existing-part" : "entry-name",
                         ce_name(final) ? EBUSY : EINVAL); break;
        }
        if (!ce_name(e->d_name)) { ok = ce_fail(s, "entry-name", EINVAL); break; }
        if (st.st_size < 1 || st.st_size > CEBytesMax) { ok = ce_fail(s, "entry-size", EFBIG); break; }
        if (!strcmp(e->d_name, target)) { ok = ce_fail(s, "existing-final", EEXIST); break; }
        if (!ce_path_stat(d, e->d_name, &st, "entry-identity", s)) { ok = false; break; }
        if (!ce_regular(&st, 1) || st.st_size < 1 || st.st_size > CEBytesMax) {
            ok = ce_fail(s, "entry-policy", EPERM); break;
        }
        CESlot *file = &files[(*count)++];
        memcpy(file->name, e->d_name, n+1); file->st = st;
    }
    int injected = ce_fault("close-enumerate", d, NULL, NULL), saved = errno;
    if (closedir(dir) && ok) ok = ce_fail(s, "close-enumerate", errno);
    if (injected && ok) ok = ce_fail(s, "close-enumerate", saved);
    /* Reserve two directory slots: .part and the linkat publication. */
    if (ok && seen > CEEntryMax-2) ok = ce_fail(s, "entry-budget", E2BIG);
    if (ok) qsort(files, *count, sizeof(*files), ce_newest);
    return ok;
}
static bool ce_write_all(int fd, const char *bytes, size_t length, CEStatus *s) {
    size_t done = 0; int last = EIO;
    for (unsigned attempt = 0; attempt < CEWriteAttempts; ++attempt) {
        size_t request = length-done;
        ssize_t n;
        if (ce_fault("write", fd, NULL, &request)) n = -1;
        else if (request > length-done) { errno = EIO; n = -1; }
        else n = request ? write(fd, bytes+done, request) : 0;
        if (n > 0) {
            done += (size_t)n;
            if (done == length) return true;
            last = EIO;
        } else {
            last = n == 0 ? EIO : errno;
            if (last != EINTR) return ce_fail(s, "write", last);
        }
    }
    return ce_fail(s, "write-limit", last);
}
static bool ce_identity(int d, const char *name, const struct stat *was,
                        nlink_t links, const char *op, CEStatus *s) {
    struct stat now;
    if (!ce_path_stat(d, name, &now, op, s)) return false;
    if (!ce_regular(&now, links) || now.st_dev != was->st_dev || now.st_ino != was->st_ino)
        return ce_fail(s, op, EAGAIN);
    return true;
}
static bool ce_remove_part(int d, const char *name, const struct stat *was,
                           bool published, bool cleanup, CEStatus *s) {
    if (!ce_identity(d, name, was, published ? 2 : 1,
                     cleanup ? "cleanup-stat" : "remove-part-stat", s)) return false;
    const char *op = cleanup ? "cleanup-unlink" : "remove-part";
    if (CE_CALL(op, d, name, unlinkat(d, name, 0))) return ce_fail(s, op, errno);
    return true;
}
static bool ce_victim(int d, const CESlot *file, CEStatus *s) {
    struct stat now;
    if (!ce_identity(d, file->name, &file->st, 1, "retention-stat", s)) return false;
    if (!ce_path_stat(d, file->name, &now, "retention-check", s)) return false;
    /* Refuse a completed file changed by an external, non-cooperating writer. */
    if (!ce_regular(&now, 1) || now.st_dev != file->st.st_dev || now.st_ino != file->st.st_ino ||
        now.st_size != file->st.st_size || now.st_mtime != file->st.st_mtime ||
        now.st_ctime != file->st.st_ctime) return ce_fail(s, "retention-race", EAGAIN);
#if defined(__APPLE__)
    if (now.st_mtimespec.tv_nsec != file->st.st_mtimespec.tv_nsec ||
        now.st_ctimespec.tv_nsec != file->st.st_ctimespec.tv_nsec)
#else
    if (now.st_mtim.tv_nsec != file->st.st_mtim.tv_nsec || now.st_ctim.tv_nsec != file->st.st_ctim.tv_nsec)
#endif
        return ce_fail(s, "retention-race", EAGAIN);
    return true;
}
bool DYYYCarrierEvidenceStoreSave(const char *home, const char *name,
                                  const char *bytes, size_t length,
                                  const char **stage, int *error_number) {
    if (stage) *stage = "arguments";
    if (error_number) *error_number = EINVAL;
    if (!stage || !error_number || !home || !name || !bytes || !length) return false;
    if (!ce_name(name)) { *stage = "name"; return false; }
    if (!ce_path(home)) { *stage = "home-path"; return false; }
    if (length > CEBytesMax) { *stage = "record-limit"; *error_number = EFBIG; return false; }
    CEStatus s = { "complete", 0 };
    int d = ce_open_directory(home, &s), fd = -1;
    bool known = false, part = false, published = false;
    struct stat identity;
    if (d < 0) goto out;
    CESlot files[CEEntryMax]; size_t count = 0;
    if (!ce_scan(d, name, files, &count, &s)) goto out;
    char temp[CENameMax]; size_t n = strlen(name);
    memcpy(temp, name, n); memcpy(temp+n, ".part", 6);
    fd = CE_CALL("create-part", d, temp,
                 openat(d, temp, O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW|O_CLOEXEC, 0600));
    if (fd < 0) { ce_fail(&s, "create-part", errno); goto out; }
    part = true;
    if (CE_CALL("part-stat", fd, temp, fstat(fd, &identity))) { ce_fail(&s, "part-stat", errno); goto failed; }
    known = true;
    if (!S_ISREG(identity.st_mode) || identity.st_uid != geteuid() || identity.st_nlink != 1 ||
        (identity.st_mode & 0077)) { ce_fail(&s, "part-policy", EPERM); goto failed; }
    if (CE_CALL("part-mode", fd, temp, fchmod(fd, 0600))) { ce_fail(&s, "part-mode", errno); goto failed; }
    if (!ce_write_all(fd, bytes, length, &s)) goto failed;
    if (CE_CALL("file-sync", fd, temp, fsync(fd))) { ce_fail(&s, "file-sync", errno); goto failed; }
    struct stat ready;
    if (CE_CALL("ready-stat", fd, temp, fstat(fd, &ready))) { ce_fail(&s, "ready-stat", errno); goto failed; }
    if (!ce_regular(&ready, 1) || ready.st_size != (off_t)length ||
        ready.st_dev != identity.st_dev || ready.st_ino != identity.st_ino) {
        ce_fail(&s, "part-identity", EAGAIN); goto failed;
    }
    if (!ce_identity(d, temp, &identity, 1, "publish-stat", &s)) goto failed;
    /* linkat is atomic and NEVER overwrites an existing final name. */
    if (CE_CALL("publish", d, name, linkat(d, temp, d, name, 0))) { ce_fail(&s, "publish", errno); goto failed; }
    published = true;
    if (!ce_identity(d, name, &identity, 2, "published-stat", &s)) goto out;
    if (!ce_remove_part(d, temp, &identity, true, false, &s)) goto out;
    part = false;
    { int result = ce_close(fd, "part-close"); fd = -1;
      if (result) { ce_fail(&s, "part-close", errno); goto out; } }
    if (CE_CALL("directory-sync", d, NULL, fsync(d))) { ce_fail(&s, "directory-sync", errno); goto out; }
    /* The COMPLETE new final stays on later failure: never claim success while
     * retention is incomplete. Validate EVERY selected victim before pruning. */
    size_t first = CERetainMax-1;
    for (size_t i = first; i < count; ++i) if (!ce_victim(d, &files[i], &s)) goto out;
    for (size_t i = first; i < count; ++i) {
        if (!ce_victim(d, &files[i], &s)) goto out;
        if (CE_CALL("retention-unlink", d, files[i].name, unlinkat(d, files[i].name, 0))) {
            ce_fail(&s, "retention-unlink", errno); goto out;
        }
    }
    if (count > first && CE_CALL("retention-sync", d, NULL, fsync(d))) {
        ce_fail(&s, "retention-sync", errno); goto out;
    }
    goto out;
failed:
    /* Without a successful initial fstat there is no identity proof: leave the
     * orphan rather than deleting a possibly replaced path. Keep fd open until
     * identity checking and removal finish to prevent recycling its inode. */
    if (part && known && ce_remove_part(d, temp, &identity, published, true, &s)) {
        part = false;
        if (CE_CALL("cleanup-sync", d, NULL, fsync(d))) ce_fail(&s, "cleanup-sync", errno);
    }
out:
    if (fd >= 0 && ce_close(fd, "part-close") && !s.error) ce_fail(&s, "part-close", errno);
    if (d >= 0 && ce_close(d, "directory-close") && !s.error) ce_fail(&s, "directory-close", errno);
    *stage = s.stage; *error_number = s.error;
    return s.error == 0;
}
