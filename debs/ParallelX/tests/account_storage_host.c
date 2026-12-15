// Portable storage test executable. No UI, preferences service or iOS runtime.
// Only the directory spelling differs here. The real open/fstat/rename/read
// still run in a synthetic tree. The other view must never be written to.
#include <stdlib.h>
#include <string.h>
static const char *parentView;
static unsigned differingViews;
static char *fixtureResolve(const char *path, char *resolved) {
    const char *alias = getenv("PX_ACCOUNT_FIXTURE_VIEW");
    if (alias && parentView && !strcmp(path,parentView)) {
        ++differingViews;
        return realpath(alias,resolved);
    }
    return realpath(path,resolved);
}
#define realpath fixtureResolve
#include "Common/PXAccountStorageIO.h"
#undef realpath
#define CHECK(t) do { if (!(t)) { fprintf(stderr,"failed line %d: %s (errno %d)\n",__LINE__,#t,errno); return 1; } } while(0)
int main(int argc,char **argv) {
    CHECK(argc == 4);
    const char *root=argv[1], *dir=argv[2], *op=argv[3];
    bool writer=strcmp(op,"read")!=0;
    PXAccountFiles f;
    parentView = dir;
    int rc = PXAccountOpen(&f,root,dir,writer);
    if (getenv("PX_ACCOUNT_FIXTURE_VIEW")) CHECK(differingViews > 0);
    if (!strcmp(op,"deny")) { CHECK(rc && f.directory<0 && f.lock<0); return 0; }
    CHECK(!rc);
    bool after=false;
    if (!writer) {
        void *p=NULL; size_t length=0; int error=0;
        CHECK(PXAccountCommit(&f,root,dir,"x",1,&after)==EPERM);
        PXCloneTraceReadResult r=PXCloneReadTraceAt(f.directory,PX_ACCOUNT_FILE,&p,&length,&error);
        if (r==PXCloneTraceReadMissing) puts("missing");
        else if (r==PXCloneTraceReadFailed) { CHECK(error); puts("denied"); }
        else { CHECK(PXAccountCheck(&f,root,dir)==0); CHECK(fwrite(p,1,length,stdout)==length); free(p); }
    } else if (!strcmp(op,"swap")) {
        char saved[PATH_MAX];
        CHECK(snprintf(saved,sizeof(saved),"%s.old",dir)>0);
        CHECK(!rename(dir,saved)); CHECK(!mkdir(dir,0700));
        CHECK(PXAccountCommit(&f,root,dir,"x",1,&after)!=0);
    } else if (!strcmp(op,"lock")) {
        CHECK(!unlinkat(f.directory,PX_ACCOUNT_LOCK,0));
        CHECK(PXAccountCommit(&f,root,dir,"x",1,&after)!=0);
    } else if (!strcmp(op,"bad")) {
        CHECK(PXAccountCommit(&f,root,dir,"x",1,&after)!=0);
    } else {
        unsigned char bytes[8192];
        size_t n=fread(bytes,1,sizeof(bytes),stdin); CHECK(n>0);
        CHECK(PXAccountCommit(&f,root,dir,bytes,0,&after)==EFBIG);
        CHECK(PXAccountCommit(&f,root,dir,bytes,PXCloneTraceReadLimit+1,&after)==EFBIG);
        CHECK(PXAccountCommit(&f,root,dir,bytes,n,&after)==0 && !after);
    }
    PXAccountClose(&f); CHECK(f.directory<0 && f.lock<0); return 0;
}
