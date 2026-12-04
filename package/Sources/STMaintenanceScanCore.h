// SPDX-License-Identifier: MIT
// Read-only query algorithm. Does NOT freeze writers or authorize migration.
#pragma once
#include "STMaintenanceABI.h"
#include <stdlib.h>
#include <string.h>
#include <stdbool.h>
#include <errno.h>
typedef struct {uint32_t device;uint64_t inode;} STMSnapshotFile;
typedef enum {
    STMScanOK,STMScanInvalid,STMScanCacheUncoordinated,STMScanProcessList,
    STMScanProcessIdentity,STMScanKnownWriter,STMScanFDList,STMScanFDDetail,
    STMScanOpenConfiguration,STMScanProcessChanged,STMScanCohortChanged,STMScanCanceled
} STMScanState;
typedef struct {STMScanState state;int error;int32_t pid,descriptor;size_t inspected;} STMScanResult;
typedef struct {
    int (*list)(void *,int);
    int (*info)(int,int,uint64_t,void *,int);
    int (*path)(int,void *,uint32_t);
    int (*fd)(int,int,int,void *,int);
    bool (*canceled)(void *);
    void *cancelContext;
} STMSnapshotQueries;
static inline int STMComparePID(const void *a,const void *b) {
    int32_t x=*(const int32_t *)a,y=*(const int32_t *)b;return (x>y)-(x<y);
}
static inline bool STMProcessIdentity(STMProcBSDInfo a,STMProcBSDInfo b) {
    return a.pid==b.pid&&a.startSeconds==b.startSeconds&&a.startMicros==b.startMicros;
}
static inline bool STMKnownLegacyWriter(const char *path) {
    const char *leaf=strrchr(path,'/');leaf=leaf?leaf+1:path;
    return !strcmp(leaf,"swaptune")||!strcmp(leaf,"Preferences")||
        !strcmp(leaf,"swapfixd")||!strcmp(leaf,"swapfixd.native")||strstr(path,"/Preferences.app/")!=NULL;
}
static inline bool STMIsCanceled(const STMSnapshotQueries *q) {
    return q->canceled&&q->canceled(q->cancelContext);
}
static inline STMScanResult STMSnapshotScan(const STMSnapshotQueries *q,int32_t own,
    const STMSnapshotFile *files,size_t fileCount,bool legacyCacheRisk) {
    STMScanResult r={STMScanInvalid,EINVAL,0,-1,0};
    if(!q||!q->list||!q->info||!q->path||!q->fd||own<=0||fileCount>64||(fileCount&&!files))return r;
    // No caller Boolean or absent cfprefsd PID is a cache-eviction proof. This
    // branch stays closed until an independently verified domain protocol exists.
    if(legacyCacheRisk){r.state=STMScanCacheUncoordinated;r.error=ENOTSUP;return r;}
    int32_t *pids=NULL,*afterPids=NULL;STMProcBSDInfo *identities=NULL;STMProcFDInfo *fds=NULL;
    size_t capacity=0;int count=0;
#define STM_STOP(s,e) do{r.state=(s);r.error=(e);goto cleanup;}while(0)
#define STM_CANCEL() do{if(STMIsCanceled(q))STM_STOP(STMScanCanceled,ECANCELED);}while(0)
    STM_CANCEL();errno=0;int wanted=q->list(NULL,0);
    if(wanted<=0||wanted>65536)STM_STOP(STMScanProcessList,errno?errno:EOVERFLOW);
    capacity=(size_t)wanted+256;pids=calloc(capacity,sizeof(*pids));afterPids=calloc(capacity,sizeof(*afterPids));identities=calloc(capacity,sizeof(*identities));
    if(!pids||!afterPids||!identities)STM_STOP(STMScanProcessList,ENOMEM);
    errno=0;count=q->list(pids,(int)(capacity*sizeof(*pids)));
    if(count<=0||(size_t)count>=capacity)STM_STOP(STMScanProcessList,errno?errno:EOVERFLOW);
    qsort(pids,(size_t)count,sizeof(*pids),STMComparePID);
    for(int i=0;i<count;i++) {
        STM_CANCEL();r.pid=pids[i];r.descriptor=-1;
        if(pids[i]<0||(i&&pids[i]==pids[i-1]))STM_STOP(STMScanProcessList,EPROTO);
        if(pids[i]==0||pids[i]==own)continue;
        STMProcBSDInfo before={0},after={0};errno=0;
        if(q->info(pids[i],STM_PID_BSD_INFO,0,&before,sizeof(before))!=(int)sizeof(before)||
           before.pid!=(uint32_t)pids[i]||before.startSeconds==0)STM_STOP(STMScanProcessIdentity,errno?errno:EPROTO);
        identities[i]=before;char path[STM_MAX_PID_PATH]={0};errno=0;
        int length=q->path(pids[i],path,sizeof(path));
        if(length<=0||length>=(int)sizeof(path)||path[0]!='/'||path[length]!=0||strlen(path)!=(size_t)length)STM_STOP(STMScanProcessIdentity,errno?errno:EPROTO);
        if(STMKnownLegacyWriter(path))STM_STOP(STMScanKnownWriter,EBUSY);
        STM_CANCEL();errno=0;int need=q->info(pids[i],STM_PID_LIST_FDS,0,NULL,0);
        if(need<0||(need==0&&errno)||need>1048576||need%(int)sizeof(STMProcFDInfo))STM_STOP(STMScanFDList,errno?errno:EOVERFLOW);
        if(need>0) {
            size_t slots=(size_t)need/sizeof(*fds)+64;fds=calloc(slots,sizeof(*fds));if(!fds)STM_STOP(STMScanFDList,ENOMEM);
            errno=0;int bytes=q->info(pids[i],STM_PID_LIST_FDS,0,fds,(int)(slots*sizeof(*fds)));
            if(bytes<0||(bytes==0&&errno)||bytes%(int)sizeof(*fds)||(size_t)bytes>=slots*sizeof(*fds))STM_STOP(STMScanFDList,errno?errno:EOVERFLOW);
            for(int n=0;n<bytes/(int)sizeof(*fds);n++) {
                STM_CANCEL();r.descriptor=fds[n].descriptor;
                if(fds[n].descriptor<0)STM_STOP(STMScanFDList,EPROTO);
                if(fds[n].type!=STM_FD_TYPE_VNODE)continue;
                STMProcVnodeFD value={0};errno=0;
                if(q->fd(pids[i],fds[n].descriptor,STM_FD_VNODE_PATH,&value,sizeof(value))!=(int)sizeof(value))
                    STM_STOP(STMScanFDDetail,errno?errno:EPROTO);
                for(size_t j=0;j<fileCount;j++)if(files[j].device==value.vnode.stat.device&&files[j].inode==value.vnode.stat.inode)
                    STM_STOP(STMScanOpenConfiguration,EBUSY);
            }
            free(fds);fds=NULL;
        }
        // This recheck is REQUIRED even for need==0; absence of open fds does
        // not imply the observed PID still identifies the same process.
        STM_CANCEL();errno=0;
        if(q->info(pids[i],STM_PID_BSD_INFO,0,&after,sizeof(after))!=(int)sizeof(after)||!STMProcessIdentity(before,after))STM_STOP(STMScanProcessChanged,errno?errno:ESTALE);
        r.inspected++;
    }
    STM_CANCEL();errno=0;int afterCount=q->list(afterPids,(int)(capacity*sizeof(*afterPids)));
    if(afterCount!=count)STM_STOP(STMScanCohortChanged,errno?errno:EAGAIN);
    qsort(afterPids,(size_t)afterCount,sizeof(*afterPids),STMComparePID);
    if(memcmp(pids,afterPids,(size_t)count*sizeof(*pids)))STM_STOP(STMScanCohortChanged,EAGAIN);
    for(int i=0;i<count;i++) {
        if(pids[i]<=0||pids[i]==own)continue;
        STM_CANCEL();r.pid=pids[i];r.descriptor=-1;STMProcBSDInfo final={0};errno=0;
        if(q->info(pids[i],STM_PID_BSD_INFO,0,&final,sizeof(final))!=(int)sizeof(final)||!STMProcessIdentity(identities[i],final))STM_STOP(STMScanProcessChanged,errno?errno:ESTALE);
    }
    STM_CANCEL();r.state=STMScanOK;r.error=0;r.pid=0;r.descriptor=-1;
cleanup:
    free(fds);free(identities);free(afterPids);free(pids);
#undef STM_CANCEL
#undef STM_STOP
    return r;
}
