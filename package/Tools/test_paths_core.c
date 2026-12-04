#define _GNU_SOURCE 1
#define ST_PATHS_C_TEST_ONLY 1
static int fault;
#ifndef __APPLE__
// musl host fixture only; Darwin production retains the system arc4random.
static unsigned fixture_random(void){static unsigned value=1000;return ++value;}
#define arc4random fixture_random
#endif
#define ST_PATHS_TEST_FAULT(stage) (fault==(stage))
#include <sys/stat.h>
#include <errno.h>
// Fault injection affects only this host fixture's observed regular-file group.
// No production operation, directory or ownership policy is replaced.
static int wrong_group;
static int fixture_fstat(int fd, struct stat *info) {
    int result=fstat(fd,info);
    if(!result && wrong_group && S_ISREG(info->st_mode)) info->st_gid^=1;
    return result;
}
#define fstat fixture_fstat
#include "STPaths.h"
#undef fstat
#include <assert.h>
static int cases;
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s errno %d\n",__LINE__,#x,errno);return 1;}cases++;}while(0)
int main(void) {
    const char *leaf="dev.pear.swaptune.settings.plist";
    CHECK(STPathsCLeaf(leaf));CHECK(!STPathsCLeaf("dev.pear.swaptune.settings.json"));
    CHECK(!STPathsCLeaf("../other.plist"));CHECK(!STPathsCLeaf("/var/mobile/x"));
    CHECK(STPathsCHiddenRoot("/var/mobile/Containers/Shared/AppGroup/.jbroot-ABC123"));
    CHECK(!STPathsCHiddenRoot("/var/containers/Bundle/Application/.jbroot-ABC123"));
    CHECK(!STPathsCHiddenRoot("/var/mobile/Containers/Shared/AppGroup/.jbroot-X/var"));
    CHECK(STPathsCContained("/safe/root","/safe/root/var"));
    CHECK(!STPathsCContained("/safe/root","/safe/root2/var"));
    CHECK(STPathsCRank(true,false,false,false)>STPathsCRank(false,true,true,true));
    CHECK(STPathsCOutranks(2,20,0,2,10,0));CHECK(!STPathsCOutranks(1,30,0,2,10,0));
    const char *base=getenv("TMPDIR");if(!base||!base[0])base="/tmp";
    char root[PATH_MAX];int length=snprintf(root,sizeof(root),"%s/swaptune-path-fixture-XXXXXX",base);
    CHECK(length>0 && (size_t)length<sizeof(root));CHECK(mkdtemp(root)!=NULL);
    int dir=open(root,O_RDONLY|O_DIRECTORY|O_CLOEXEC|O_NOFOLLOW);CHECK(dir>=0);
    uid_t user=geteuid();gid_t group=getegid();struct stat parent;
    CHECK(fstat(dir,&parent)==0 && S_ISDIR(parent.st_mode) && parent.st_uid==user);
    fprintf(stderr,"PATHS_FIXTURE_OWNER before uid=%lu gid=%lu expected=%lu:%lu\n",
            (unsigned long)parent.st_uid,(unsigned long)parent.st_gid,(unsigned long)user,(unsigned long)group);
    // Normalize only our fresh owned fixture directory. Darwin creates files
    // with their parent's group; never weaken the production exact-gid check.
    CHECK(fchown(dir,(uid_t)-1,group)==0);CHECK(fchmod(dir,0700)==0);
    CHECK(fstat(dir,&parent)==0 && parent.st_uid==user && parent.st_gid==group && (parent.st_mode&07777)==0700);
    int probe=openat(dir,"owner-probe",O_RDWR|O_CREAT|O_EXCL|O_NOFOLLOW,0600);CHECK(probe>=0);
    struct stat created;CHECK(fstat(probe,&created)==0);
    fprintf(stderr,"PATHS_FIXTURE_OWNER ready dir=%lu:%lu newfile=%lu:%lu expected=%lu:%lu\n",
            (unsigned long)parent.st_uid,(unsigned long)parent.st_gid,
            (unsigned long)created.st_uid,(unsigned long)created.st_gid,(unsigned long)user,(unsigned long)group);
    CHECK(created.st_uid==user && created.st_gid==group);CHECK(close(probe)==0);CHECK(unlinkat(dir,"owner-probe",0)==0);
    int lock=STPathsCLockAt(dir,user,group);CHECK(lock>=0);
    int blocked=STPathsCLockAt(dir,user,group);CHECK(blocked<0);
    wrong_group=1;CHECK(STPathsCWriteAtomicAt(dir,leaf,"one",3,user,group)<0);wrong_group=0;
    CHECK(fstatat(dir,leaf,&created,AT_SYMLINK_NOFOLLOW)<0 && errno==ENOENT);
    CHECK(STPathsCWriteAtomicAt(dir,leaf,"one",3,user,group)==0);
    void *data=NULL;size_t bytes=0;struct stat original;
    CHECK(STPathsCReadAt(dir,leaf,user,&data,&bytes,&original)==0&&bytes==3&&!memcmp(data,"one",3));free(data);
    CHECK((original.st_mode&0777)==0600&&original.st_uid==user&&original.st_gid==group);
    fault=1;CHECK(STPathsCWriteAtomicAt(dir,leaf,"two",3,user,group)<0);fault=0;
    CHECK(STPathsCReadAt(dir,leaf,user,&data,&bytes,NULL)==0&&bytes==3&&!memcmp(data,"one",3));free(data);
    fault=2;CHECK(STPathsCWriteAtomicAt(dir,leaf,"two",3,user,group)<0);fault=0;
    CHECK(STPathsCReadAt(dir,leaf,user,&data,&bytes,NULL)==0&&bytes==3&&!memcmp(data,"one",3));free(data);
    CHECK(STPathsCWriteAtomicAt(dir,leaf,"two",3,user,group)==0);
    CHECK(STPathsCReadAt(dir,leaf,user,&data,&bytes,NULL)==0&&bytes==3&&!memcmp(data,"two",3));free(data);
    CHECK(linkat(dir,leaf,dir,"held-link",0)==0);
    CHECK(STPathsCWriteAtomicAt(dir,leaf,"bad",3,user,group)<0);
    CHECK(unlinkat(dir,"held-link",0)==0);
    CHECK(unlinkat(dir,leaf,0)==0);CHECK(symlinkat("foreign",dir,leaf)==0);
    CHECK(STPathsCWriteAtomicAt(dir,leaf,"bad",3,user,group)<0);
    CHECK(STPathsCReadAt(dir,leaf,user,&data,&bytes,NULL)<0);
    CHECK(unlinkat(dir,leaf,0)==0);
    CHECK(STPathsCWriteAtomicAt(dir,"unapproved", "bad",3,user,group)<0);
    int mutation=STPathsCLockNamedAt(dir,user,group,".dev.pear.swaptune.mutation.lock");CHECK(mutation>=0);close(mutation);
    close(lock);CHECK(unlinkat(dir,".dev.pear.swaptune.paths.lock",0)==0);
    CHECK(unlinkat(dir,".dev.pear.swaptune.mutation.lock",0)==0);close(dir);CHECK(rmdir(root)==0);
    printf("PATHS_C_PASS %d checks (temporary host filesystem only)\n",cases);return 0;
}
