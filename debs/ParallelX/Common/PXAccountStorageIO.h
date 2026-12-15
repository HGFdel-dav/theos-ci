#pragma once
#include "PXCloneRootPolicy.h"
#include "PXCloneTraceIO.h"
#include "PXCloneTraceHistory.h"
#include <limits.h>
#include <sys/file.h>

// Called only with the shared resolver's canonical AppGroup root and its
// Preferences directory. Never infer the file's destination from a second,
// process-relative view of /var. Never create an unverified directory tree.
#define PX_ACCOUNT_FILE "com.niubiprass.clonex.plist"
#define PX_ACCOUNT_LOCK "com.niubiprass.clonex.lock"

typedef struct { int directory, lock; } PXAccountFiles;
static inline void PXAccountClose(PXAccountFiles *f) {
    if (f->lock >= 0) { flock(f->lock, LOCK_UN); close(f->lock); }
    if (f->directory >= 0) close(f->directory);
    f->directory = f->lock = -1;
}
static inline bool PXAccountSame(struct stat a, struct stat b) {
    return a.st_dev == b.st_dev && a.st_ino == b.st_ino;
}
static inline int PXAccountCheck(const PXAccountFiles *f, const char *root, const char *parent) {
    char resolved[PATH_MAX];
    struct stat pinned, named;
    if (!PXCloneRootIsAppGroup(root) || !PXClonePathIsContained(root,parent)) return EINVAL;
    // Check the relative suffix only; never open it as an absolute path.
    if (strcmp(parent + strlen(root) + 1, "var/mobile/Library/Preferences")) return EINVAL;
    if (!realpath(root,resolved)) return errno;
    if (strcmp(root,resolved)) return EPERM;
    // The directory named by the resolver must still be the one we pinned.
    // A canonical match does not require read permission on every ancestor.
    // When the process gives realpath a different spelling, prove identity
    // from the already verified root instead, never through the system plist.
    if (fstat(f->directory,&pinned) || lstat(parent,&named)) return errno;
    if (!S_ISDIR(named.st_mode) || !PXAccountSame(pinned,named)) return ESTALE;
    if (!realpath(parent,resolved) || strcmp(resolved,parent)) {
        const char *parts[] = {"var", "mobile", "Library", "Preferences"};
        int flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC;
        int walker = open(root,flags);
        if (walker < 0) return errno;
        for (unsigned i = 0; i < sizeof(parts)/sizeof(*parts); ++i) {
            int next = openat(walker,parts[i],flags);
            int saved = errno;
            close(walker);
            if (next < 0) return saved;
            walker = next;
        }
        int rc = fstat(walker,&named) ? errno : 0;
        close(walker);
        if (rc) return rc;
        if (!PXAccountSame(pinned,named)) return ESTALE;
    }
    if (f->lock >= 0) {
        if (fstat(f->lock,&pinned) || fstatat(f->directory,PX_ACCOUNT_LOCK,&named,AT_SYMLINK_NOFOLLOW)) return errno;
        if (!S_ISREG(named.st_mode) || named.st_nlink != 1 || !PXAccountSame(pinned,named)) return ESTALE;
    }
    return 0;
}
static inline int PXAccountOpen(PXAccountFiles *f, const char *root, const char *parent, bool writer) {
    *f = (PXAccountFiles){-1,-1};
    if (!PXCloneRootIsAppGroup(root) || !PXClonePathIsContained(root,parent)) return EINVAL;
    f->directory = open(parent,O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
    if (f->directory < 0) return errno;
    int rc = PXAccountCheck(f,root,parent);
    if (!rc && writer) {
        f->lock = openat(f->directory,PX_ACCOUNT_LOCK,O_RDWR|O_CREAT|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC,0600);
        if (f->lock < 0) rc = errno;
        if (!rc) rc = PXAccountCheck(f,root,parent);
        // No unbounded wait behind a suspended process. The user can retry.
        if (!rc && flock(f->lock,LOCK_EX|LOCK_NB)) rc = errno;
        if (!rc) rc = PXAccountCheck(f,root,parent);
    }
    if (rc) PXAccountClose(f);
    return rc;
}

static inline int PXAccountCommit(const PXAccountFiles *f, const char *root, const char *parent,
                                  const void *bytes, size_t length, bool *readbackFailure) {
    *readbackFailure = false;
    if (f->lock < 0) return EPERM;
    if (!length || length > PXCloneTraceReadLimit) return EFBIG;
    int rc = PXAccountCheck(f,root,parent);
    if (rc) return rc;
    PXCloneTraceIOResult result = PXCloneWriteTraceAt(f->directory,PX_ACCOUNT_FILE,bytes,length,&rc);
    if (result != PXCloneTraceIOVerified) {
        *readbackFailure = result == PXCloneTraceIOReadbackFailed;
        return rc ? rc : EIO;
    }
    *readbackFailure = true;
    rc = PXAccountCheck(f,root,parent);
    if (!rc) *readbackFailure = false;
    return rc;
}
