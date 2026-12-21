#define _POSIX_C_SOURCE 200809L
#include "DYYYCarrierEvidenceStore.h"
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

static const char *base, *test_name, *stage;
static char fixture[1600], home[1700], library[1800], leaf[1900];
static int error_number, failures, cases, checks, skips, variant;
static unsigned expected_orphans;
static const char record[] = "carrier-evidence-new.json";
static const char payload[] = "{\"x\":1}\n\0binary";
#define T(x) do { ++checks; if (!(x)) { ++failures; \
    fprintf(stderr,"FAIL %s:%d: %s (stage=%s errno=%d)\n",test_name,__LINE__,#x, \
            stage ? stage : "-",error_number); return; } } while (0)
static void must(int ok) { if (!ok) { perror("fixture"); exit(2); } }
static void join(char *out, size_t cap, const char *a, const char *b) {
    int n = snprintf(out, cap, "%s/%s", a, b); must(n > 0 && (size_t)n < cap);
}
static void put(const char *path, const void *bytes, size_t n, mode_t mode) {
    int fd = open(path, O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW, 0600); must(fd >= 0);
    must(fchmod(fd, mode) == 0); must(write(fd, bytes, n) == (ssize_t)n); must(close(fd) == 0);
}
static int exists(const char *path) { struct stat st; return lstat(path, &st) == 0; }
static int equal(const char *path, const void *bytes, size_t n) {
    unsigned char buffer[65537]; struct stat st;
    int fd = open(path, O_RDONLY|O_NOFOLLOW); if (fd < 0) return 0;
    int ok = !fstat(fd, &st) && S_ISREG(st.st_mode) && st.st_size == (off_t)n;
    ssize_t z = ok ? read(fd, buffer, sizeof(buffer)) : -1;
    close(fd); return ok && z == (ssize_t)n && !memcmp(buffer, bytes, n);
}
static void path_for(char *path, const char *name) { join(path, 2100, leaf, name); }
static void put_leaf(const char *name, const char *bytes) {
    char path[2100]; path_for(path, name); put(path, bytes, strlen(bytes), 0600);
}
static void make_leaf(void) { must(mkdir(leaf, 0700) == 0); }
static void begin(void) {
#ifdef DYYY_CE_STORE_TESTING
    DYYYCarrierEvidenceStoreSetTestHook(NULL);
#endif
    join(fixture, sizeof(fixture), base, "case-XXXXXX"); must(mkdtemp(fixture) != NULL);
    join(home, sizeof(home), fixture, "home"); must(mkdir(home, 0700) == 0);
    join(library, sizeof(library), home, "Library"); must(mkdir(library, 0700) == 0);
    join(leaf, sizeof(leaf), library, "DYYYCarrierEvidence");
    stage = "unset"; error_number = -1;
}
static int save(const char *name, const char *bytes, size_t n) {
    stage = "unset"; error_number = -1;
    return DYYYCarrierEvidenceStoreSave(home, name, bytes, n, &stage, &error_number);
}
static int count_suffix(const char *suffix) {
    DIR *dir = opendir(leaf); if (!dir) return 0;
    struct dirent *e; int count = 0; size_t z = strlen(suffix);
    while ((e = readdir(dir))) {
        size_t n = strlen(e->d_name);
        if (n >= z && !strcmp(e->d_name+n-z, suffix)) ++count;
    }
    must(closedir(dir) == 0); return count;
}
static void numbered(char *out, size_t cap, unsigned i) {
    int n = snprintf(out, cap, "carrier-evidence-%03u.json", i);
    must(n > 0 && (size_t)n < cap);
}
static void seed(unsigned n) {
    make_leaf();
    for (unsigned i = 0; i < n; ++i) {
        char name[80], path[2100]; numbered(name, sizeof(name), i);
        put_leaf(name, "old"); path_for(path, name);
        struct timespec ts[2] = { {100+(time_t)i, 0}, {100+(time_t)i, 0} };
        must(utimensat(AT_FDCWD, path, ts, 0) == 0);
    }
}
static void run(const char *name, void (*test)(void)) {
    test_name = name; ++cases; test();
}
static void success(void) {
    begin(); mode_t previous = umask(0077);
    int ok = save(record, payload, sizeof(payload)); umask(previous);
    T(ok); T(!strcmp(stage, "complete") && !error_number);
    char path[2100]; path_for(path, record); T(equal(path, payload, sizeof(payload)));
    struct stat st; T(!stat(path, &st) && (st.st_mode & 07777) == 0600 && st.st_nlink == 1);
    T(!stat(leaf, &st) && (st.st_mode & 07777) == 0700 && st.st_uid == geteuid());
    T(count_suffix(".part") == 0 && count_suffix(".json") == 1);
}
static void boundary(void) {
    begin(); static char bytes[65536]; memset(bytes, 'x', sizeof(bytes));
    char name[111], path[2100]; memcpy(name, "carrier-evidence-", 17);
    memset(name+17, 'a', 88); memcpy(name+105, ".json", 6);
    T(save(name, bytes, sizeof(bytes))); path_for(path, name); T(equal(path, bytes, sizeof(bytes)));
}
static void restart(void) {
    begin(); T(save(record, payload, sizeof(payload)));
    pid_t child = fork(); must(child >= 0);
    if (!child) _exit(save("carrier-evidence-restart.json", "next", 4) ? 0 : 1);
    int status; must(waitpid(child, &status, 0) == child); T(WIFEXITED(status) && WEXITSTATUS(status) == 0);
    char path[2100]; path_for(path, record); T(equal(path, payload, sizeof(payload)));
    T(count_suffix(".json") == 2 && !count_suffix(".part"));
}
static void retention(void) {
    begin(); unsigned n = variant ? 40 : 32; seed(n); put_leaf("unrelated.txt", "keep");
    T(save(record, payload, sizeof(payload))); T(count_suffix(".json") == 32);
    char path[2100], name[80];
    for (unsigned i = 0; i < n; ++i) {
        numbered(name, sizeof(name), i); path_for(path, name);
        if (i < n-31) T(!exists(path)); else T(equal(path, "old", 3));
    }
    path_for(path, "unrelated.txt"); T(equal(path, "keep", 4));
    path_for(path, record); T(equal(path, payload, sizeof(payload)));
}
static void null_arguments(void) {
    begin(); const char *s = NULL; int e = 0;
    T(!DYYYCarrierEvidenceStoreSave(NULL, record, "x", 1, &s, &e) && e == EINVAL);
    T(!DYYYCarrierEvidenceStoreSave(home, NULL, "x", 1, &s, &e) && e == EINVAL);
    T(!DYYYCarrierEvidenceStoreSave(home, record, NULL, 1, &s, &e) && e == EINVAL);
    T(!DYYYCarrierEvidenceStoreSave(home, record, "x", 0, &s, &e) && e == EINVAL);
    T(!DYYYCarrierEvidenceStoreSave(home, record, "x", 1, NULL, &e) && e == EINVAL);
    T(!DYYYCarrierEvidenceStoreSave(home, record, "x", 1, &s, NULL) && !strcmp(s, "arguments"));
    T(!DYYYCarrierEvidenceStoreSave(home, record, "x", 1, NULL, NULL)); T(!exists(leaf));
}
static const char *bad_names[] = {
    "", "x.json", "carrier-evidence-.json", "carrier-evidence-a..b.json",
    "carrier-evidence-../x.json", "carrier-evidence-a/b.json", "carrier-evidence-a\\b.json",
    "carrier-evidence-a b.json", "carrier-evidence-a\n.json", "carrier-evidence-\xc3\xa9.json",
    "carrier-evidence-x.JSON", "carrier-evidence-x.json.part", "carrier-evidence-x:1.json"
};
static void invalid_name(void) {
    begin(); T(!save(bad_names[variant], "x", 1)); T(!strcmp(stage,"name") && error_number == EINVAL);
    T(!exists(leaf));
}
static void long_name(void) {
    begin(); char name[112]; memcpy(name,"carrier-evidence-",17); memset(name+17,'a',89);
    memcpy(name+106,".json",6); T(!save(name,"x",1) && error_number == EINVAL); T(!exists(leaf));
}
static const char *bad_paths[] = { "", "/", "relative", "/a/", "//a", "/a//b", "/a/./b", "/a/../b" };
static void invalid_path(void) {
    begin(); T(!DYYYCarrierEvidenceStoreSave(bad_paths[variant],record,"x",1,&stage,&error_number));
    T(!strcmp(stage,"home-path") && error_number == EINVAL); T(!exists(leaf));
}
static void long_path(void) {
    begin(); char path[1025]; memset(path,'a',sizeof(path)); path[0]='/'; path[1024]='\0';
    T(!DYYYCarrierEvidenceStoreSave(path,record,"x",1,&stage,&error_number));
    T(error_number == EINVAL && !exists(leaf));
}
static void huge(void) {
    begin(); T(!save(record,"x",variant ? SIZE_MAX : 65537));
    T(!strcmp(stage,"record-limit") && error_number == EFBIG && !exists(leaf));
}
static void preexisting(void) {
    begin(); make_leaf(); char name[128], path[2100];
    int n = snprintf(name,sizeof(name),"%s%s",record,variant ? ".part" : ""); must(n > 0);
    put_leaf(name,"untouched"); path_for(path,name); struct stat before, after;
    must(lstat(path,&before) == 0);
    T(!save(record,payload,sizeof(payload)));
    T(error_number == (variant ? EBUSY : EEXIST));
    T(equal(path,"untouched",9) && !lstat(path,&after) && before.st_ino == after.st_ino);
    T(count_suffix(".json") == (variant ? 0 : 1));
}
static void unsafe_entry(void) {
    begin(); seed(40); char path[2100], other[2100];
    path_for(path,variant % 2 ? "unrelated" : "carrier-evidence-unsafe.json");
    join(other,sizeof(other),home,"outside"); put(other,"private",7,0600);
    if (variant < 2) must(symlink(other,path) == 0);
    else if (variant < 4) must(link(other,path) == 0);
    else if (variant < 6) must(mkdir(path,0700) == 0);
    else { put(path,"unsafe",6,variant == 6 ? 0644 : 04600); }
    if (variant == 7) must(chmod(path,04600) == 0);
    struct stat before, after; must(lstat(path,&before) == 0);
    if (variant == 7) T((before.st_mode & 07777) == 04600);
    T(!save(record,payload,sizeof(payload))); T(error_number == EPERM);
    T(!lstat(path,&after) && before.st_ino == after.st_ino && before.st_mode == after.st_mode);
    T(equal(other,"private",7));
    /* All 40 old records survive: no prune occurs before full policy checks. */
    char name[80];
    for (unsigned i=0; i<40; ++i) { numbered(name,sizeof(name),i); path_for(path,name); T(equal(path,"old",3)); }
    path_for(path,record); T(!exists(path));
}
static void owner(void) {
    begin(); seed(32);
    if (geteuid() != 0) { ++skips; return; }
    char path[2100]; path_for(path,"carrier-evidence-000.json"); must(chown(path,1,(gid_t)-1) == 0);
    T(!save(record,"x",1) && error_number == EPERM); T(equal(path,"old",3));
    T(count_suffix(".json") == 32);
}
static void directory_mode(void) {
    begin(); make_leaf(); const char *path = variant == 0 ? home : variant == 1 ? library : leaf;
    must(chmod(path,variant < 2 ? 0777 : 0755) == 0);
    T(!save(record,"x",1) && error_number == EPERM); T(count_suffix(".json") == 0);
}
static void leaf_owner(void) {
    begin(); make_leaf(); if (geteuid() != 0) { ++skips; return; }
    must(chown(leaf,1,(gid_t)-1) == 0); T(!save(record,"x",1) && error_number == EPERM);
}
static void symlink_path(void) {
    begin(); char real[2100];
    if (variant == 0) {
        join(real,sizeof(real),fixture,"real-home"); must(rename(home,real) == 0); must(symlink(real,home) == 0);
    } else if (variant == 1) {
        /* A symlink strictly ABOVE home, not just the final home component. */
        join(real,sizeof(real),fixture,"real-parent"); must(mkdir(real,0700) == 0);
        char nested[2100], alias[2100]; join(nested,sizeof(nested),real,"inside");
        must(rename(home,nested) == 0); join(alias,sizeof(alias),fixture,"alias"); must(symlink(real,alias) == 0);
        join(home,sizeof(home),alias,"inside");
        T(save(record,"alias-ok",8));
        char saved[2300];join(saved,sizeof(saved),home,"Library/DYYYCarrierEvidence/carrier-evidence-new.json");
        T(equal(saved,"alias-ok",8));return; /* trusted system-home upstream alias */
    } else if (variant == 2) {
        join(real,sizeof(real),home,"real-library"); must(rename(library,real) == 0); must(symlink(real,library) == 0);
    } else {
        join(real,sizeof(real),home,"other"); must(mkdir(real,0700) == 0); must(symlink(real,leaf) == 0);
    }
    T(!save(record,"x",1) && error_number != 0);
    if (variant == 3) { char path[2300]; join(path,sizeof(path),real,record); T(!exists(path)); }
}
static void non_directory(void) {
    begin();
    if (variant == 0) { must(rmdir(library) == 0); must(rmdir(home) == 0); put(home,"file",4,0600); }
    else if (variant == 1) { must(rmdir(library) == 0); put(library,"file",4,0600); }
    else put(leaf,"file",4,0600);
    T(!save(record,"x",1) && error_number != 0);
}
static void missing(void) {
    begin(); must(rmdir(library) == 0); if (variant) must(rmdir(home) == 0);
    T(!save(record,"x",1) && error_number == ENOENT);
}
static void bad_existing(void) {
    begin(); make_leaf(); char path[2100];
    const char *name = variant == 0 ? "carrier-evidence-bad.txt" : "carrier-evidence-invalid.json";
    path_for(path,name);
    if (variant == 2) { static char big[65537]; put(path,big,sizeof(big),0600); }
    else put(path,"x",variant == 1 ? 0 : 1,0600);
    T(!save(record,"x",1)); T(error_number == (variant ? EFBIG : EINVAL)); T(exists(path));
}
static void entry_limit(void) {
    begin(); make_leaf(); unsigned n = (unsigned)variant;
    for (unsigned i=0; i<n; ++i) {
        char name[80]; int z = snprintf(name,sizeof(name),"unknown-%03u",i); must(z > 0); put_leaf(name,"safe");
    }
    int ok = save(record,"x",1);
    T(ok == (n <= 62)); if (!ok) T(error_number == E2BIG);
    for (unsigned i=0; i<n; ++i) {
        char name[80], path[2100]; int z=snprintf(name,sizeof(name),"unknown-%03u",i); must(z>0);
        path_for(path,name); T(equal(path,"safe",4));
    }
}
static int raw_busy_lock_errno(void) {
    int fd = open(leaf,O_RDONLY|O_DIRECTORY|O_NOFOLLOW); must(fd>=0);
    errno=0; int result=flock(fd,LOCK_EX|LOCK_NB), error=errno;
    if (!result) (void)flock(fd,LOCK_UN);
    must(close(fd)==0); must(result==-1 && error!=0);
    return error; /* Compare to this host's real syscall; iSH reports EPERM. */
}
static void lock_contention(void) {
    begin(); seed(32); int fd=open(leaf,O_RDONLY|O_DIRECTORY); must(fd>=0 && flock(fd,LOCK_EX|LOCK_NB) == 0);
    pid_t child=fork(); must(child>=0);
    if (!child) {
        close(fd); int expected=raw_busy_lock_errno(); int ok=save(record,"x",1);
        int refused=!ok && !strcmp(stage,"lock") && error_number==expected;
        if (!refused) fprintf(stderr,"LOCK_CHILD ok=%d stage=%s errno=%d\n",ok,stage,error_number);
        _exit(refused ? 0 : 1);
    }
    int status; must(waitpid(child,&status,0) == child);
    T(WIFEXITED(status) && WEXITSTATUS(status) == 0 && count_suffix(".json") == 32);
    T(count_suffix(".part") == 0); must(close(fd) == 0);
    T(save(record,"x",1) && count_suffix(".json") == 32);
}
static void nanosecond_order(void) {
    begin(); seed(32);
    for (unsigned i=0; i<32; ++i) {
        char name[80], path[2100]; numbered(name,sizeof(name),i); path_for(path,name);
        struct timespec ts[2]={{100,(long)i},{100,(long)i}}; must(utimensat(AT_FDCWD,path,ts,0)==0);
    }
    T(save(record,"x",1)); char path[2100]; path_for(path,"carrier-evidence-000.json"); T(!exists(path));
    path_for(path,"carrier-evidence-031.json"); T(equal(path,"old",3));
}
#ifdef DYYY_CE_STORE_TESTING
typedef struct { const char *op; unsigned after, hits; int error; } Fault;
static Fault faults[3];
static unsigned write_calls, read_calls, unlink_calls, interruptions;
static size_t chunk;
static int zero_write, mutation, mutation_done, gate_write, gate_read;
static int hook(const char *op, int fd, const char *name, size_t *length) {
    if (!strcmp(op,"write")) {
        ++write_calls;
        if (gate_write >= 0) {
            must(write(gate_write,"r",1) == 1); char c; must(read(gate_read,&c,1) == 1);
            gate_write = -1;
        }
        if (mutation == 9) _exit(42); /* real process death leaves a .part */
        if (interruptions) { --interruptions; return EINTR; }
        if (zero_write) *length = 0;
        else if (chunk && *length > chunk) *length = chunk;
    }
    if (!strcmp(op,"readdir")) ++read_calls;
    if (!strcmp(op,"retention-unlink")) ++unlink_calls;
    int change = !mutation_done &&
        ((mutation == 1 && !strcmp(op,"cleanup-stat")) ||
         (mutation == 2 && !strcmp(op,"create-part")) ||
         (mutation == 3 && !strcmp(op,"publish")) ||
         (mutation == 4 && !strcmp(op,"retention-stat")) ||
         (mutation == 5 && !strcmp(op,"publish")));
    if (change) {
        mutation_done = 1;
        if (mutation == 1 || mutation == 4) must(renameat(fd,name,fd,"kept-active") == 0);
        if (mutation == 5) {
            char temp[128]; int n=snprintf(temp,sizeof(temp),"%s.part",name); must(n>0);
            must(renameat(fd,temp,fd,"kept-active") == 0);
            int f=openat(fd,temp,O_WRONLY|O_CREAT|O_EXCL,0600); must(f>=0);
            must(write(f,"foreign",7)==7 && close(f)==0);
        } else {
            int f=openat(fd,name,O_WRONLY|O_CREAT|O_EXCL,0600); must(f>=0);
            must(write(f,"foreign",7)==7 && close(f)==0);
        }
    }
    for (unsigned i=0; i<3; ++i) if (faults[i].op && !strcmp(faults[i].op,op)) {
        if (++faults[i].hits == faults[i].after) return faults[i].error;
    }
    return 0;
}
static void controls(void) {
    memset(faults,0,sizeof(faults)); write_calls=read_calls=unlink_calls=interruptions=0;
    chunk=0; zero_write=mutation=mutation_done=0; gate_write=gate_read=-1;
    DYYYCarrierEvidenceStoreSetTestHook(hook);
}
static const char *fault_ops[] = {
    "home","home-stat","library","library-stat","mkdir","leaf","leaf-stat","leaf-mode",
    "library-sync","lock","scan-open","enumerate","readdir","entry-stat","close-enumerate",
    "create-part","part-stat","part-mode","write","file-sync","ready-stat","publish-stat",
    "publish","published-stat","remove-part-stat","remove-part","part-close","directory-sync",
    "directory-close","home-close","library-close"
};
static void syscall_failure(void) {
    begin(); const char *op=fault_ops[variant];
    int fresh=!strcmp(op,"leaf-mode") || !strcmp(op,"library-sync");
    if (!fresh) seed(1);
    controls(); faults[0]=(Fault){op,1,0,EIO};
    T(!save(record,payload,sizeof(payload))); T(faults[0].hits >= 1 && error_number == EIO);
    T(!strcmp(stage,op)); T(unlink_calls == 0);
    char path[2100]; path_for(path,record);
    if (exists(path)) T(equal(path,payload,sizeof(payload)));
    if (!fresh) { path_for(path,"carrier-evidence-000.json"); T(equal(path,"old",3)); }
    unsigned n=(unsigned)count_suffix(".part"); expected_orphans+=n;
    T(n == (unsigned)(!strcmp(op,"part-stat") || !strcmp(op,"published-stat") ||
                      !strcmp(op,"remove-part-stat") || !strcmp(op,"remove-part")));
}
static void writes(void) {
    begin(); controls(); char data[1024]; memset(data,'w',sizeof(data));
    size_t length=sizeof(data); int ok;
    if (variant == 0) chunk=17;
    if (variant == 1) { interruptions=3; length=32; }
    if (variant == 2) zero_write=1;
    if (variant == 3) interruptions=1000;
    if (variant == 4) { chunk=1; length=129; }
    if (variant == 5) { chunk=7; faults[0]=(Fault){"write",2,0,ENOSPC}; }
    if (variant == 6) { interruptions=127; chunk=1; length=2; }
    ok=save(record,data,length);
    T(ok == (variant < 2)); T(write_calls <= 128);
    char path[2100]; path_for(path,record);
    if (ok) T(equal(path,data,length)); else T(!exists(path));
    T(!count_suffix(".part"));
    if (variant == 1) T(write_calls == 4);
    if (variant == 2) T(error_number == EIO && write_calls == 1);
    if (variant == 3) T(error_number == EINTR && write_calls == 128 && !strcmp(stage,"write-limit"));
    if (variant == 4 || variant == 6) T(error_number == EIO && write_calls == 128);
    if (variant == 5) T(error_number == ENOSPC && write_calls == 2);
}
static void cleanup_failure(void) {
    static const char *ops[]={"cleanup-stat","cleanup-unlink","cleanup-sync"};
    begin(); controls(); faults[0]=(Fault){"write",1,0,EIO};
    faults[1]=(Fault){ops[variant],1,0,EACCES};
    T(!save(record,"x",1)); T(error_number == EACCES && !strcmp(stage,ops[variant]));
    unsigned n=(unsigned)count_suffix(".part"); expected_orphans+=n;
    T(n == (unsigned)(variant < 2)); T(!count_suffix(".json"));
}
static void races(void) {
    begin(); if (variant == 4) seed(35); else make_leaf();
    controls(); mutation=variant;
    if (variant == 1) faults[0]=(Fault){"write",1,0,EIO};
    T(!save(record,payload,sizeof(payload))); T(mutation_done);
    char path[2100];
    if (variant == 1) { T(!strcmp(stage,"cleanup-stat") && error_number==EAGAIN); path_for(path,"carrier-evidence-new.json.part"); }
    else if (variant == 2) { T(!strcmp(stage,"create-part") && error_number==EEXIST); path_for(path,"carrier-evidence-new.json.part"); }
    else if (variant == 3) { T(!strcmp(stage,"publish") && error_number==EEXIST); path_for(path,record); }
    else if (variant == 4) { T(!strcmp(stage,"retention-stat") && error_number==EAGAIN && !unlink_calls); path_for(path,"carrier-evidence-003.json"); }
    else { T(!strcmp(stage,"published-stat") && error_number==EAGAIN); path_for(path,record); }
    T(equal(path,"foreign",7));
    if (variant == 1 || variant == 4 || variant == 5) { path_for(path,"kept-active"); T(exists(path)); }
    expected_orphans+=(unsigned)count_suffix(".part");
}
static void retention_failure(void) {
    static const char *ops[]={"retention-stat","retention-check","retention-unlink","retention-sync"};
    begin(); seed(35); controls();
    faults[0]=(Fault){ops[variant],variant == 2 ? 2u : 1u,0,EIO};
    T(!save(record,"new",3)); T(!strcmp(stage,ops[variant]) && error_number==EIO);
    int remaining=count_suffix(".json");
    T(remaining == (variant < 2 ? 36 : variant == 2 ? 35 : 32));
    char path[2100]; path_for(path,record); T(equal(path,"new",3)); T(!count_suffix(".part"));
}
static void active_writer(void) {
    begin(); seed(32); int ready[2], release[2]; must(pipe(ready)==0 && pipe(release)==0);
    pid_t child=fork(); must(child>=0);
    if (!child) {
        close(ready[0]); close(release[1]); controls(); gate_write=ready[1]; gate_read=release[0];
        _exit(save(record,payload,sizeof(payload)) ? 0 : 1);
    }
    close(ready[1]); close(release[0]); char c; must(read(ready[0],&c,1)==1);
    int expected=raw_busy_lock_errno();
    controls(); T(!save("carrier-evidence-competing.json","x",1));
    T(!strcmp(stage,"lock") && error_number==expected);
    T(count_suffix(".part")==1 && count_suffix(".json")==32 && !unlink_calls);
    must(write(release[1],"g",1)==1); close(release[1]); close(ready[0]);
    int status; must(waitpid(child,&status,0)==child); T(WIFEXITED(status) && WEXITSTATUS(status)==0);
    char path[2100]; path_for(path,record); T(equal(path,payload,sizeof(payload)));
    T(!count_suffix(".part") && count_suffix(".json")==32);
}
static void crash_orphan(void) {
    begin(); pid_t child=fork(); must(child>=0);
    if (!child) { controls(); mutation=9; (void)save(record,"x",1); _exit(1); }
    int status; must(waitpid(child,&status,0)==child); T(WIFEXITED(status) && WEXITSTATUS(status)==42);
    T(count_suffix(".part")==1 && count_suffix(".json")==0); ++expected_orphans;
    controls(); T(!save("carrier-evidence-after-crash.json","x",1));
    T(!strcmp(stage,"existing-part") && error_number==EBUSY && !unlink_calls);
    T(count_suffix(".part")==1 && count_suffix(".json")==0);
}
static void scan_bound(void) {
    begin(); make_leaf();
    for (unsigned i=0; i<65; ++i) { char n[80]; int z=snprintf(n,sizeof(n),"unknown-%u",i); must(z>0); put_leaf(n,"x"); }
    controls(); T(!save(record,"x",1)); T(error_number==E2BIG && read_calls<=66 && !unlink_calls);
}
#endif
int main(int argc, char **argv) {
    if (argc != 2) return 2;
    base=argv[1]; alarm(90);
    run("success-bytes-modes",success); run("max-name-and-64KiB",boundary);
    run("restart-preserves",restart);
    for (variant=0; variant<2; ++variant) run("retention32",retention);
    run("null-arguments",null_arguments);
    for (variant=0; (size_t)variant<sizeof(bad_names)/sizeof(*bad_names); ++variant) run("invalid-name",invalid_name);
    run("name111",long_name);
    for (variant=0; (size_t)variant<sizeof(bad_paths)/sizeof(*bad_paths); ++variant) run("invalid-path",invalid_path);
    run("path1024",long_path);
    for (variant=0; variant<2; ++variant) run("huge",huge);
    for (variant=0; variant<2; ++variant) run("no-overwrite",preexisting);
    for (variant=0; variant<8; ++variant) run("unsafe-entry-no-prune",unsafe_entry);
    run("file-owner",owner); run("leaf-owner",leaf_owner);
    for (variant=0; variant<3; ++variant) run("directory-mode",directory_mode);
    for (variant=0; variant<4; ++variant) run("symlink-component",symlink_path);
    for (variant=0; variant<3; ++variant) run("non-directory-component",non_directory);
    for (variant=0; variant<2; ++variant) run("missing-directory",missing);
    for (variant=0; variant<3; ++variant) run("invalid-existing-final",bad_existing);
    for (variant=62; variant<=65; ++variant) run("enumeration-limit",entry_limit);
    run("nonblocking-lock",lock_contention); run("nanosecond-retention",nanosecond_order);
#ifdef DYYY_CE_STORE_TESTING
    for (variant=0; (size_t)variant<sizeof(fault_ops)/sizeof(*fault_ops); ++variant) run(fault_ops[variant],syscall_failure);
    for (variant=0; variant<7; ++variant) run("bounded-writes",writes);
    for (variant=0; variant<3; ++variant) run("cleanup-failure",cleanup_failure);
    for (variant=1; variant<=5; ++variant) run("identity-race",races);
    for (variant=0; variant<4; ++variant) run("retention-failure",retention_failure);
    run("active-writer",active_writer); run("crash-orphan",crash_orphan); run("enumeration-call-bound",scan_bound);
    const char *build="fault-enabled-real-core";
#else
    const char *build="production-no-wrappers";
#endif
    printf("%s: cases=%d checks=%d failures=%d skips=%d expected-orphans=%u\n",
           build,cases,checks,failures,skips,expected_orphans);
    return failures ? 1 : 0;
}
