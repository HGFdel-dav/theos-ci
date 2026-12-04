#define _GNU_SOURCE 1
#define ST_PATHS_C_TEST_ONLY 1
static int fault;
#ifndef __APPLE__
// musl host fixture only; Darwin production retains the system arc4random.
static unsigned fixture_random(void){static unsigned value=1000;return ++value;}
#define arc4random fixture_random
#endif
#define ST_PATHS_TEST_FAULT(stage) (fault==(stage))
#include "STPaths.h"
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
    char root[]="/tmp/swaptune-path-fixture-XXXXXX";CHECK(mkdtemp(root)!=NULL);
    int dir=open(root,O_RDONLY|O_DIRECTORY|O_CLOEXEC);CHECK(dir>=0);
    uid_t user=getuid();gid_t group=getgid();int lock=STPathsCLockAt(dir,user,group);CHECK(lock>=0);
    int blocked=STPathsCLockAt(dir,user,group);CHECK(blocked<0);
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
