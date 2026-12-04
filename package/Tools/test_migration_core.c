#define _GNU_SOURCE 1
#define ST_PATHS_C_TEST_ONLY 1
#ifndef __APPLE__
static unsigned fixture_random(void){static unsigned value=9000;return ++value;}
#define arc4random fixture_random
#endif
static void hook(int,int,int);
#define ST_MIGRATION_HOOK(stage,source,slot) hook(stage,source,slot)
#include "STPaths.h"
#include <sys/wait.h>
#include <dirent.h>
#include <signal.h>
static int stageMode,canceled;
static const char *name="dev.pear.swaptune.settings.json";
static int checks;
#define CHECK(x) do {if(!(x)){fprintf(stderr,"MIGRATION_FAIL line %d: %s errno=%d\n",__LINE__,#x,errno);exit(1);}checks++;}while(0)
static void put(int dir,const char *leaf,const char *value) {
    int fd=openat(dir,leaf,O_WRONLY|O_CREAT|O_TRUNC|O_NOFOLLOW|O_CLOEXEC,0600);CHECK(fd>=0);
    size_t n=strlen(value);CHECK(write(fd,value,n)==(ssize_t)n);CHECK(!fsync(fd));close(fd);
}
static int equal(int dir,const char *leaf,const char *value) {
    void *bytes=NULL;size_t length=0;
    if(STPathsCReadAt(dir,leaf,getuid(),&bytes,&length,NULL))return 0;
    int result=length==strlen(value)&&!memcmp(bytes,value,length);free(bytes);return result;
}
static void writer(int source,int slot,int operation) {
    if(operation==1){put(source,"replacement","NEW");CHECK(!renameat(source,"replacement",source,name));}
    if(operation==2)put(source,name,"NEW");
    if(operation==3){put(slot,"sentinel","NEW");CHECK(!renameat(slot,"sentinel",slot,"captured"));}
    if(operation==4){CHECK(!unlinkat(source,name,0));CHECK(!symlinkat("foreign",source,name));}
}
static void concurrent_writer(int source,int slot,int operation) {
    pid_t child=fork();CHECK(child>=0);
    if(!child){writer(source,slot,operation);_exit(0);}
    int status;CHECK(waitpid(child,&status,0)==child&&WIFEXITED(status)&&WEXITSTATUS(status)==0);
}
static void hook(int stage,int source,int slot) {
    if(stage==1&&stageMode==1)concurrent_writer(source,slot,1);
    if(stage==2&&stageMode==2)concurrent_writer(source,slot,2);
    if(stage==1&&stageMode==3)concurrent_writer(source,slot,3);
    if(stage==1&&stageMode==4)concurrent_writer(source,slot,4);
    if((stage==1&&stageMode==5)||(stage==2&&stageMode==6))canceled=1;
    if(stage==1&&stageMode==7)_exit(41);
    if(stage==2&&stageMode==8)_exit(42);
    if(stage==3&&stageMode==9)concurrent_writer(source,slot,2);
}
static bool cancel(void *context){(void)context;return canceled!=0;}
typedef struct {char root[4096],sourcePath[4096];int rootfd,source,vault;} Fixture;
static Fixture setup(void) {
    Fixture f={0};strcpy(f.root,"/tmp/swaptune-migration-XXXXXX");CHECK(mkdtemp(f.root)!=NULL);
    f.rootfd=open(f.root,O_RDONLY|O_DIRECTORY|O_CLOEXEC);CHECK(f.rootfd>=0);
    CHECK(!mkdirat(f.rootfd,"old",0700)&&!mkdirat(f.rootfd,"hidden-vault",0700));
    f.source=openat(f.rootfd,"old",O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
    f.vault=openat(f.rootfd,"hidden-vault",O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);CHECK(f.source>=0&&f.vault>=0);
    CHECK(snprintf(f.sourcePath,sizeof(f.sourcePath),"%s/old",f.root)>0);
    put(f.source,name,"OLD");put(f.source,"foreign","UNTOUCHED");stageMode=0;canceled=0;return f;
}
static void remove_tree(int dir) {
    DIR *d=fdopendir(dup(dir));CHECK(d!=NULL);struct dirent *entry;
    while((entry=readdir(d))) {
        if(!strcmp(entry->d_name,".")||!strcmp(entry->d_name,".."))continue;
        struct stat s;CHECK(!fstatat(dir,entry->d_name,&s,AT_SYMLINK_NOFOLLOW));
        if(S_ISDIR(s.st_mode)){int child=openat(dir,entry->d_name,O_RDONLY|O_DIRECTORY|O_NOFOLLOW);CHECK(child>=0);remove_tree(child);close(child);CHECK(!unlinkat(dir,entry->d_name,AT_REMOVEDIR));}
        else CHECK(!unlinkat(dir,entry->d_name,0));
    }
    closedir(d);
}
static void finish(Fixture *f){CHECK(equal(f->source,"foreign","UNTOUCHED"));close(f->source);close(f->vault);remove_tree(f->rootfd);close(f->rootfd);CHECK(!rmdir(f->root));}
static const char *slotName="capture-0123456789abcdef";
static STCaptureResult begin(Fixture *f) {
    void *bytes=NULL;size_t length=0;struct stat expected;
    CHECK(!STPathsCReadAt(f->source,name,getuid(),&bytes,&length,&expected));
    STCaptureResult result=STCaptureBegin(f->source,f->sourcePath,name,expected,bytes,length,f->vault,slotName,getuid(),getgid(),cancel,NULL);free(bytes);return result;
}
static int open_slot(Fixture *f){int fd=openat(f->vault,slotName,O_RDONLY|O_DIRECTORY|O_NOFOLLOW);CHECK(fd>=0);return fd;}
// Exercised only when the REAL host exclusive-rename API rejects its flag.
// Arrange fixture states with ordinary rename under sole-writer control; these
// are inspector/retention tests, NOT a substitute for successful capture proof.
static void unsupported_state_tests(Fixture *first,STCaptureResult unavailable) {
    CHECK(unavailable.state==STCaptureUnsupported&&!unavailable.moved);
    int slot=open_slot(first);CHECK(equal(first->source,name,"OLD")&&equal(slot,"snapshot","OLD"));
    CHECK(STCaptureInspect(slot,first->source,getuid()).state==STCaptureSourceIntact);
    CHECK(begin(first).state==STCaptureIOError&&equal(first->source,name,"OLD"));
    CHECK(!renameat(first->source,name,slot,"captured")); // TEST ARRANGEMENT ONLY
    CHECK(STCaptureInspect(slot,first->source,getuid()).state==STCaptureVerified);
    STCaptureResult r=STCaptureRestore(slot,first->source,getuid());
    CHECK(r.state==STCaptureHeld&&equal(slot,"captured","OLD"));
    concurrent_writer(first->source,slot,2);
    CHECK(STCaptureInspect(slot,first->source,getuid()).state==STCaptureConflict);
    CHECK(STCaptureRestore(slot,first->source,getuid()).state==STCaptureConflict);
    CHECK(equal(slot,"captured","OLD")&&equal(first->source,name,"NEW"));close(slot);finish(first);
    Fixture f=setup();int active=openat(f.source,name,O_WRONLY|O_CLOEXEC);CHECK(active>=0);
    CHECK(begin(&f).state==STCaptureUnsupported);slot=open_slot(&f);
    struct stat before;CHECK(!fstat(active,&before));CHECK(!renameat(f.source,name,slot,"captured"));
    pid_t child=fork();CHECK(child>=0);
    if(!child){CHECK(pwrite(active,"NEW",3,0)==3);struct timespec times[2]={STPathsCMtime(before),STPathsCMtime(before)};CHECK(!futimens(active,times)&&!fsync(active));_exit(0);}
    int status;CHECK(waitpid(child,&status,0)==child&&WIFEXITED(status)&&!WEXITSTATUS(status));close(active);
    CHECK(equal(slot,"captured","NEW")&&equal(slot,"snapshot","OLD"));
    CHECK(STCaptureInspect(slot,f.source,getuid()).state==STCaptureConflict); // bytes differ even when stamp restored
    CHECK(STCaptureRestore(slot,f.source,getuid()).state==STCaptureConflict);close(slot);finish(&f);
    f=setup();CHECK(begin(&f).state==STCaptureUnsupported);slot=open_slot(&f);
    CHECK(!renameat(f.source,name,slot,"captured"));
    int intent=openat(slot,"intent",O_WRONLY|O_CLOEXEC);CHECK(intent>=0&&pwrite(intent,"X",1,offsetof(STCaptureIntent,checksum))==1);close(intent);
    CHECK(STCaptureInspect(slot,f.source,getuid()).state==STCaptureInvalid);
    CHECK(STCaptureRestore(slot,f.source,getuid()).state==STCaptureInvalid&&equal(slot,"captured","OLD"));close(slot);finish(&f);
    f=setup();stageMode=5;r=begin(&f);CHECK(r.state==STCaptureCanceled&&!r.moved&&equal(f.source,name,"OLD"));finish(&f);
    f=setup();child=fork();CHECK(child>=0);
    if(!child){stageMode=7;(void)begin(&f);_exit(90);}
    CHECK(waitpid(child,&status,0)==child&&WIFEXITED(status)&&WEXITSTATUS(status)==41);
    slot=open_slot(&f);CHECK(STCaptureInspect(slot,f.source,getuid()).state==STCaptureSourceIntact);
    CHECK(equal(slot,"snapshot","OLD")&&equal(f.source,name,"OLD"));close(slot);finish(&f);
    f=setup();CHECK(begin(&f).state==STCaptureUnsupported);slot=open_slot(&f);
    int snapshot=openat(slot,"snapshot",O_WRONLY|O_CLOEXEC);CHECK(snapshot>=0&&!ftruncate(snapshot,1));close(snapshot);
    CHECK(STCaptureInspect(slot,f.source,getuid()).state==STCaptureInvalid);
    CHECK(STCaptureRestore(slot,f.source,getuid()).state==STCaptureInvalid&&equal(f.source,name,"OLD"));close(slot);finish(&f);
    f=setup();put(f.source,"one","ONE");put(f.source,"two","TWO");
    CHECK(STCaptureRenameExclusive(f.source,"one",f.source,"two")<0);
    CHECK(equal(f.source,"one","ONE")&&equal(f.source,"two","TWO"));finish(&f);
    printf("CAPTURE_HOST_UNSUPPORTED errno=%d; STAGED_INSPECTION_RETENTION_PASS checks=%d; FULL_EXCLUSIVE_CAPTURE_RUNS=0\n",unavailable.error,checks);
}

int main(int argc,char **argv) {
    bool requireExclusive=argc==2&&!strcmp(argv[1],"--require-exclusive");
    CHECK(STCaptureLeaf(name)&&STCaptureLeaf("dev.pear.swaptune.plist"));
    CHECK(!STCaptureLeaf("../dev.pear.swaptune.settings.json"));
    CHECK(!STCaptureDirectoryName("/old/../secret")&&!STCaptureSlotName("capture-evil"));
    Fixture f=setup();STCaptureResult result=begin(&f);
    if(result.state==STCaptureUnsupported){unsupported_state_tests(&f,result);return requireExclusive?77:0;}
    if(result.state!=STCaptureVerified)fprintf(stderr,"initial capture state=%d error=%d moved=%d root=%s\n",result.state,result.error,result.moved,f.root);
    CHECK(result.state==STCaptureVerified&&result.moved);
    int slot=open_slot(&f);CHECK(equal(slot,"captured","OLD")&&equal(slot,"snapshot","OLD"));
    CHECK(STCaptureInspect(slot,f.source,getuid()).state==STCaptureVerified);
    result=STCaptureRestore(slot,f.source,getuid());CHECK(result.state==STCaptureRestored&&equal(f.source,name,"OLD"));
    CHECK(STCaptureInspect(slot,f.source,getuid()).state==STCaptureSourceIntact);close(slot);finish(&f);
    for(int mode=1;mode<=4;mode++) {
        f=setup();stageMode=mode;result=begin(&f);slot=open_slot(&f);
        CHECK(result.state==STCaptureConflict);CHECK(equal(slot,"snapshot","OLD"));
        if(mode==1)CHECK(equal(slot,"captured","NEW"));
        if(mode==2)CHECK(equal(slot,"captured","OLD")&&equal(f.source,name,"NEW"));
        if(mode==3)CHECK(equal(slot,"captured","NEW")&&equal(f.source,name,"OLD"));
        if(mode==4){struct stat s;CHECK(!fstatat(slot,"captured",&s,AT_SYMLINK_NOFOLLOW)&&S_ISLNK(s.st_mode));}
        CHECK(STCaptureRestore(slot,f.source,getuid()).state!=STCaptureRestored);close(slot);finish(&f);
    }
    for(int mode=5;mode<=6;mode++) {
        f=setup();stageMode=mode;result=begin(&f);CHECK(result.state==STCaptureCanceled);
        slot=open_slot(&f);CHECK(equal(slot,"snapshot","OLD"));
        if(mode==5)CHECK(equal(f.source,name,"OLD"));
        else{CHECK(equal(slot,"captured","OLD"));canceled=0;stageMode=0;CHECK(STCaptureRestore(slot,f.source,getuid()).state==STCaptureRestored);}
        close(slot);finish(&f);
    }
    for(int mode=7;mode<=8;mode++) {
        f=setup();pid_t child=fork();CHECK(child>=0);
        if(!child){stageMode=mode;(void)begin(&f);_exit(90);}
        int status;CHECK(waitpid(child,&status,0)==child&&WIFEXITED(status)&&WEXITSTATUS(status)==(mode==7?41:42));
        slot=open_slot(&f);result=STCaptureInspect(slot,f.source,getuid());
        CHECK(result.state==(mode==7?STCaptureSourceIntact:STCaptureVerified));
        if(mode==8)CHECK(STCaptureRestore(slot,f.source,getuid()).state==STCaptureRestored);
        CHECK(equal(f.source,name,"OLD"));close(slot);finish(&f);
    }
    f=setup();CHECK(begin(&f).state==STCaptureVerified);slot=open_slot(&f);stageMode=9;
    result=STCaptureRestore(slot,f.source,getuid());CHECK(result.state==STCaptureHeld&&result.error==EEXIST);
    CHECK(equal(slot,"captured","OLD")&&equal(f.source,name,"NEW"));close(slot);finish(&f);
    // Existing old-writer descriptor remains attached to the moved inode; its
    // future data is retained, but MUST NOT be called a verified final migration.
    f=setup();int active=openat(f.source,name,O_WRONLY|O_CLOEXEC);CHECK(active>=0);
    CHECK(begin(&f).state==STCaptureVerified);slot=open_slot(&f);
    CHECK(write(active,"LIVE",4)==4&&!fsync(active));close(active);
    CHECK(equal(slot,"captured","LIVE"));CHECK(STCaptureInspect(slot,f.source,getuid()).state==STCaptureConflict);
    CHECK(STCaptureRestore(slot,f.source,getuid()).state==STCaptureConflict);close(slot);finish(&f);
    // Same inode, length and restored mtime: only the byte comparison can
    // detect this old writer. The supported path must cover it too, not only
    // unsupported_state_tests. Keep the actual capture and descriptor alive.
    f=setup();active=openat(f.source,name,O_WRONLY|O_CLOEXEC);CHECK(active>=0);
    struct stat before,after;CHECK(!fstat(active,&before));
    CHECK(begin(&f).state==STCaptureVerified);slot=open_slot(&f);
    pid_t writerChild=fork();CHECK(writerChild>=0);
    if(!writerChild){CHECK(pwrite(active,"NEW",3,0)==3);struct timespec times[2]={STPathsCMtime(before),STPathsCMtime(before)};CHECK(!futimens(active,times)&&!fsync(active));_exit(0);}
    int writerStatus;CHECK(waitpid(writerChild,&writerStatus,0)==writerChild&&WIFEXITED(writerStatus)&&!WEXITSTATUS(writerStatus));
    CHECK(!fstat(active,&after)&&STPathsCStamp(before,after));close(active);
    CHECK(equal(slot,"captured","NEW")&&equal(slot,"snapshot","OLD"));
    CHECK(STCaptureInspect(slot,f.source,getuid()).state==STCaptureConflict); // SAME_STAMP_BYTES_REQUIRED
    CHECK(STCaptureRestore(slot,f.source,getuid()).state==STCaptureConflict);
    CHECK(equal(slot,"captured","NEW")&&equal(slot,"snapshot","OLD"));close(slot);finish(&f);
    f=setup();CHECK(begin(&f).state==STCaptureVerified);slot=open_slot(&f);
    int intent=openat(slot,"intent",O_WRONLY|O_CLOEXEC);CHECK(intent>=0&&pwrite(intent,"X",1,offsetof(STCaptureIntent,checksum))==1);close(intent);
    CHECK(STCaptureInspect(slot,f.source,getuid()).state==STCaptureInvalid);
    CHECK(STCaptureRestore(slot,f.source,getuid()).state==STCaptureInvalid&&equal(slot,"captured","OLD"));close(slot);finish(&f);
    f=setup();CHECK(!linkat(f.source,name,f.source,"alias",0));
    void *bytes=NULL;size_t length=0;struct stat expected;CHECK(!fstatat(f.source,name,&expected,AT_SYMLINK_NOFOLLOW));
    result=STCaptureBegin(f.source,f.sourcePath,name,expected,"OLD",3,f.vault,slotName,getuid(),getgid(),NULL,NULL);
    CHECK(result.state==STCaptureInvalid&&equal(f.source,"foreign","UNTOUCHED"));finish(&f);
    // Exercise the no-replace primitive directly; if it is unsupported this
    // host is NOT capable of running the positive capture suite (no fallback).
    f=setup();put(f.source,"one","ONE");put(f.source,"two","TWO");
    CHECK(STCaptureRenameExclusive(f.source,"one",f.source,"two")<0&&errno==EEXIST);
    CHECK(equal(f.source,"one","ONE")&&equal(f.source,"two","TWO"));finish(&f);
    (void)bytes;(void)length;
    printf("MIGRATION_CAPTURE_PASS %d checks; actual rename-exclusive/fork/tempfiles; no iOS calls\n",checks);
    return 0;
}
