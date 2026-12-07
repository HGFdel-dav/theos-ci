// Independent 0.6.23 suite: real STPaths C primitives, fresh host filesystem only.
#define _GNU_SOURCE 1
#define ST_PATHS_C_TEST_ONLY 1
static int fault;
#ifndef __APPLE__
static unsigned fixture_random(void) { static unsigned n=1000; return ++n; }
#define arc4random fixture_random
#endif
#define ST_PATHS_TEST_FAULT(stage) (fault==(stage))
#include "STPaths.h"
static unsigned checks;
static int dir=-1;
static char root[PATH_MAX];
#define T(c,label) do { checks++; if(!(c)) { fprintf(stderr,"DIAGNOSTIC_PATHS_FAIL %s\n",label); exit(73); } } while(0)
static const char *ordinary[]={"dev.pear.swaptune.settings.plist","dev.pear.swaptune.protect.plist","dev.pear.swaptune.status.plist","dev.pear.swaptune.backup.plist"};
static const char *diagnostic[]={"dev.pear.swaptune.diagnostics-control.plist","dev.pear.swaptune.diagnostics-runtime.plist","dev.pear.swaptune.diagnostics-ui.plist"};
static const char *dlock=".dev.pear.swaptune.diagnostics.lock";
static uid_t user;
static gid_t group;
static void cleanup(void) {
    if(dir>=0) {
        DIR *list=fdopendir(dup(dir)); struct dirent *e;
        if(list) { while((e=readdir(list))) {
            if(!strcmp(e->d_name,".")||!strcmp(e->d_name,".."))continue;
            if(unlinkat(dir,e->d_name,0)) (void)unlinkat(dir,e->d_name,AT_REMOVEDIR);
        } closedir(list); }
        close(dir);dir=-1;
    }
    if(root[0]) (void)rmdir(root);
}
static struct stat info(const char *leaf) {
    struct stat s; T(!fstatat(dir,leaf,&s,AT_SYMLINK_NOFOLLOW),"fixture-stat");return s;
}
static void raw(const char *leaf,const void *bytes,size_t n) {
    int fd=openat(dir,leaf,O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW|O_CLOEXEC,0600);
    T(fd>=0,"fixture-create");size_t at=0;
    while(at<n) { ssize_t w=write(fd,(const char *)bytes+at,n-at);T(w>0,"fixture-write");at+=(size_t)w; }
    T(!close(fd),"fixture-close");
}
static int equal(const char *leaf,const void *bytes,size_t n) {
    void *p=NULL;size_t length=0;
    int r=STPathsCReadAt(dir,leaf,user,&p,&length,NULL);
    int ok=!r&&length==n&&!memcmp(p,bytes,n);free(p);return ok;
}
static int absent(const char *leaf) {
    struct stat s;errno=0;return fstatat(dir,leaf,&s,AT_SYMLINK_NOFOLLOW)<0&&errno==ENOENT;
}
static void no_debris(void) {
    DIR *list=fdopendir(openat(dir,".",O_RDONLY|O_DIRECTORY|O_CLOEXEC));
    T(list!=NULL,"fixture-list");struct dirent *e;int count=0;
    while((e=readdir(list)))if(strstr(e->d_name,".tmp")||strstr(e->d_name,".rollback"))count++;
    closedir(list);T(count==0,"atomic-no-temporary-or-rollback-leak");
}
static void policies(void) {
    for(unsigned i=0;i<4;i++) {
        T(STPathsCLeaf(ordinary[i]),"ordinary-four-accepted");
        T(!STPathsCDiagnosticLimit(ordinary[i]),"ordinary-not-diagnostic");
    }
    for(unsigned i=0;i<3;i++)T(!STPathsCLeaf(diagnostic[i]),"ordinary-diagnostic-rejected");
    T(STPathsCDiagnosticLimit(diagnostic[0])==1024,"control-cap-1024");
    T(STPathsCDiagnosticLimit(diagnostic[1])==65536,"runtime-cap-65536");
    T(STPathsCDiagnosticLimit(diagnostic[2])==65536,"ui-cap-65536");
    const char *bad[]={NULL,"","../dev.pear.swaptune.diagnostics-runtime.plist","/dev.pear.swaptune.diagnostics-ui.plist","dev.pear.swaptune.diagnostics-ui.plist.bak","dev.pear.swaptune.diagnostics-other.plist","DEV.pear.swaptune.diagnostics-ui.plist",".dev.pear.swaptune.diagnostics.lock","dev.pear.swaptune.settings.json"};
    for(unsigned i=0;i<sizeof(bad)/sizeof(bad[0]);i++) {
        T(!STPathsCLeaf(bad[i]),"ordinary-unlisted-rejected");
        T(!STPathsCDiagnosticLimit(bad[i]),"diagnostic-unlisted-rejected");
    }
}
static void locks(void) {
    const char *names[]={".dev.pear.swaptune.paths.lock",".dev.pear.swaptune.mutation.lock",".dev.pear.swaptune.daemon.lock",dlock};
    int locks[4];struct stat stamps[4];
    for(unsigned i=0;i<4;i++) {
        locks[i]=STPathsCLockNamedAt(dir,user,group,names[i]);T(locks[i]>=0,"independent-lock-acquired");
        stamps[i]=info(names[i]);T((stamps[i].st_mode&07777)==0600,"lock-private-mode");
        for(unsigned j=0;j<i;j++)T(!STPathsCIdentity(stamps[i],stamps[j]),"diagnostic-lock-independent-inode");
    }
    errno=0;int duplicate=STPathsCLockNamedAt(dir,user,group,dlock);
    // iSH returns EPERM for real flock contention; require rejection and then
    // successful reacquisition after release, not a platform-specific errno.
    T(duplicate<0&&errno!=0,"diagnostic-lock-contention");
    T(STPathsCLockNamedAt(dir,user,group,".unapproved.lock")<0&&errno==EINVAL,"unlisted-lock-rejected");
    T(absent(".unapproved.lock"),"unlisted-lock-not-created");
    T(!close(locks[3]),"diagnostic-lock-first-release");
    locks[3]=STPathsCLockNamedAt(dir,user,group,dlock);
    T(locks[3]>=0,"diagnostic-lock-reacquire-after-release");
    for(unsigned i=0;i<4;i++){T(!close(locks[i]),"lock-close");T(!unlinkat(dir,names[i],0),"lock-remove");}
    raw("foreign","untouched",9);
    T(!symlinkat("foreign",dir,dlock),"fixture-lock-symlink");
    T(STPathsCLockNamedAt(dir,user,group,dlock)<0,"symlink-lock-refused");
    T(equal("foreign","untouched",9),"symlink-lock-target-preserved");
    T(!unlinkat(dir,dlock,0),"fixture-lock-unlink");
    T(!linkat(dir,"foreign",dir,dlock,0),"fixture-lock-hardlink");
    T(STPathsCLockNamedAt(dir,user,group,dlock)<0,"hardlink-lock-refused");
    T(!unlinkat(dir,dlock,0)&&equal("foreign","untouched",9),"hardlink-lock-target-preserved");
    T(!unlinkat(dir,"foreign",0),"fixture-foreign-remove");
}
static void atomic_leaf(const char *leaf,size_t cap) {
    char *bytes=malloc(cap+1);T(bytes!=NULL,"fixture-buffer");memset(bytes,'X',cap+1);
    T(!STPathsCWriteAtomicAt(dir,leaf,"old",3,user,group),"atomic-diagnostic-write");
    struct stat old=info(leaf);
    T((old.st_mode&07777)==0600&&old.st_uid==user&&old.st_gid==group,"atomic-private-owner-mode");
    T(equal(leaf,"old",3),"atomic-diagnostic-read");
    T(!STPathsCWriteAtomicAt(dir,leaf,"old",3,user,group),"same-bytes-success");
    T(STPathsCStamp(old,info(leaf)),"same-bytes-no-replacement");
    errno=0;T(STPathsCWriteAtomicAt(dir,leaf,bytes,cap+1,user,group)<0&&errno==EINVAL,"oversize-write-rejected");
    T(STPathsCStamp(old,info(leaf))&&equal(leaf,"old",3),"oversize-write-old-preserved");
    for(int stage=1;stage<=2;stage++) {
        fault=stage;errno=0;
        int r=STPathsCWriteAtomicAt(dir,leaf,"new",3,user,group);int e=errno;fault=0;
        T(r<0&&e==EIO,stage==1?"fault-before-rename-rejected":"fault-after-rename-rejected");
        T(STPathsCStamp(old,info(leaf))&&equal(leaf,"old",3),stage==1?"fault-before-rename-old-preserved":"fault-after-rename-old-preserved");
        no_debris();
    }
    T(!STPathsCWriteAtomicAt(dir,leaf,bytes,cap,user,group),"exact-limit-write");
    T(equal(leaf,bytes,cap),"exact-limit-read");
    void *out=NULL;size_t n=0;errno=0;
    T(STPathsCReadBoundedAt(dir,leaf,user,&out,&n,NULL,cap-1)<0&&errno==EPERM,"bounded-read-rejected");
    T(out==NULL&&n==0,"bounded-read-no-partial-output");
    T(!unlinkat(dir,leaf,0),"fixture-remove-limit-file");
    raw(leaf,bytes,cap+1);old=info(leaf);errno=0;
    T(STPathsCReadAt(dir,leaf,user,&out,&n,NULL)<0&&errno==EPERM,"oversize-existing-read-refused");
    T(STPathsCWriteAtomicAt(dir,leaf,"new",3,user,group)<0,"oversize-existing-not-overwritten");
    T(STPathsCStamp(old,info(leaf)),"oversize-existing-inode-preserved");
    T(!unlinkat(dir,leaf,0),"fixture-remove-oversize");
    for(int stage=1;stage<=2;stage++) {
        fault=stage;int r=STPathsCWriteAtomicAt(dir,leaf,"new",3,user,group);fault=0;
        T(r<0&&absent(leaf),"new-file-fault-leaves-no-success");no_debris();
    }
    raw("foreign","secret-sentinel",15);old=info("foreign");
    T(!symlinkat("foreign",dir,leaf),"fixture-leaf-symlink");
    T(STPathsCReadAt(dir,leaf,user,&out,&n,NULL)<0,"symlink-read-refused");
    T(STPathsCWriteAtomicAt(dir,leaf,"new",3,user,group)<0,"symlink-write-refused");
    T(S_ISLNK(info(leaf).st_mode)&&STPathsCStamp(old,info("foreign"))&&equal("foreign","secret-sentinel",15),"symlink-target-preserved");
    T(!unlinkat(dir,leaf,0)&&!linkat(dir,"foreign",dir,leaf,0),"fixture-leaf-hardlink");
    T(STPathsCReadAt(dir,leaf,user,&out,&n,NULL)<0,"hardlink-read-refused");
    T(STPathsCWriteAtomicAt(dir,leaf,"new",3,user,group)<0,"hardlink-write-refused");
    T(STPathsCIdentity(old,info(leaf))&&info(leaf).st_nlink==2,"hardlink-existing-preserved");
    T(!unlinkat(dir,leaf,0)&&equal("foreign","secret-sentinel",15),"hardlink-target-preserved");
    T(!unlinkat(dir,"foreign",0),"fixture-remove-target");
    T(!mkdirat(dir,leaf,0700),"fixture-directory-leaf");
    T(STPathsCReadAt(dir,leaf,user,&out,&n,NULL)<0&&STPathsCWriteAtomicAt(dir,leaf,"new",3,user,group)<0,"directory-leaf-refused");
    T(!unlinkat(dir,leaf,AT_REMOVEDIR),"fixture-remove-directory");
    free(bytes);no_debris();
}
int main(void) {
    policies();user=geteuid();group=getegid();
    const char *base=getenv("TMPDIR");if(!base||!base[0])base="/tmp";
    int n=snprintf(root,sizeof(root),"%s/st-diagnostic-paths-XXXXXX",base);
    T(n>0&&(size_t)n<sizeof(root),"fixture-root-length");T(mkdtemp(root)!=NULL,"fixture-root");
    atexit(cleanup);dir=open(root,O_RDONLY|O_DIRECTORY|O_CLOEXEC|O_NOFOLLOW);T(dir>=0,"fixture-open-root");
    // Darwin may inherit its parent's gid. Normalize only our newly owned temp.
    T(!fchown(dir,(uid_t)-1,group)&&!fchmod(dir,0700),"fixture-private-owner");
    locks();int lock=STPathsCLockNamedAt(dir,user,group,dlock);T(lock>=0,"diagnostic-write-lock");
    for(unsigned i=0;i<3;i++)atomic_leaf(diagnostic[i],i?65536:1024);
    for(unsigned i=0;i<4;i++) {
        T(!STPathsCWriteAtomicAt(dir,ordinary[i],"ordinary",8,user,group),"ordinary-write-still-works");
        T(equal(ordinary[i],"ordinary",8),"ordinary-read-still-works");
    }
    T(STPathsCWriteAtomicAt(dir,"unapproved","no",2,user,group)<0&&errno==EINVAL,"unlisted-write-rejected");
    T(absent("unapproved"),"unlisted-write-no-file");
    T(STPathsCWriteAtomicAt(dir,diagnostic[0],NULL,0,user,group)<0&&errno==EINVAL,"null-bytes-rejected");
    no_debris();T(!close(lock),"diagnostic-lock-release");cleanup();
    printf("DIAGNOSTIC_PATHS_PASS %u checks; REAL_STPATHS_HOST_FS_NOT_DEVICE\n",checks);return 0;
}
