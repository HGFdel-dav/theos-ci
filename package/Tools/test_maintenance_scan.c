#include "STMaintenanceScanCore.h"
#include <stdio.h>
#include <stdlib.h>
static unsigned checks,scenarios;
#define CHECK(x) do{if(!(x)){fprintf(stderr,"MAINTENANCE_SCAN_FAIL %d %s\n",__LINE__,#x);exit(1);}checks++;}while(0)
typedef struct {
    int mode,listCalls,infoCalls,bsdCalls,fdCalls,pathCalls,cancelCalls,cancelAt;
    bool withFD,nonVnode;const char *path;
} Fixture;
static Fixture fixture;
static int list(void *raw,int bytes) {
    fixture.listCalls++;
    if(!raw){if(fixture.mode==21){errno=EACCES;return -1;}return 2;}
    if(fixture.mode==16)return bytes/(int)sizeof(int32_t);
    if(fixture.mode==17)return 0;
    int32_t *p=raw;p[0]=100;p[1]=200;
    if(fixture.mode==18)p[0]=200;
    if(fixture.listCalls==3) {
        if(fixture.mode==10)p[1]=300;
        if(fixture.mode==11){p[0]=200;p[1]=100;}
        if(fixture.mode==24)return 1;
    }
    return 2;
}
static int info(int pid,int flavor,uint64_t arg,void *raw,int bytes) {
    (void)arg;fixture.infoCalls++;CHECK(pid==200);
    if(flavor==STM_PID_BSD_INFO) {
        fixture.bsdCalls++;
        if(fixture.mode==19)return bytes-1;
        STMProcBSDInfo *p=raw;memset(p,0,sizeof(*p));p->pid=fixture.mode==2?201:200;p->startSeconds=123;p->startMicros=456;
        if((fixture.mode==1&&fixture.bsdCalls==2)||(fixture.mode==12&&fixture.bsdCalls==3))p->startSeconds++;
        return sizeof(*p);
    }
    CHECK(flavor==STM_PID_LIST_FDS);
    if(!raw){if(fixture.mode==3){errno=EACCES;return 0;}if(fixture.mode==4)return 1;return fixture.withFD?sizeof(STMProcFDInfo):0;}
    if(fixture.mode==5){errno=EACCES;return -1;}
    if(fixture.mode==6)return bytes;
    if(fixture.mode==25)return 3;
    STMProcFDInfo *p=raw;p->descriptor=fixture.mode==15?-1:8;p->type=fixture.nonVnode?2:STM_FD_TYPE_VNODE;return sizeof(*p);
}
static int path(int pid,void *raw,uint32_t bytes) {
    CHECK(pid==200);fixture.pathCalls++;
    if(fixture.mode==13){errno=ESRCH;return 0;}
    if(fixture.mode==28){memset(raw,'a',bytes);return (int)bytes;}
    if(fixture.mode==29){memcpy(raw,"/x\0z",4);return 4;}
    const char *s=fixture.path?fixture.path:"/Applications/Worker.app/Worker";size_t n=strlen(s);CHECK(n<bytes);memcpy(raw,s,n+1);return (int)n;
}
static int vnode(int pid,int descriptor,int flavor,void *raw,int bytes) {
    CHECK(pid==200&&descriptor==8&&flavor==STM_FD_VNODE_PATH);fixture.fdCalls++;
    if(fixture.mode==7){errno=EBADF;return 0;}
    if(fixture.mode==26){errno=0;return bytes-1;}
    STMProcVnodeFD *p=raw;memset(p,0,sizeof(*p));p->vnode.stat.device=fixture.mode==9?10:9;p->vnode.stat.inode=fixture.mode==8||fixture.mode==9?99:98;return sizeof(*p);
}
static bool canceled(void *raw){(void)raw;return ++fixture.cancelCalls==fixture.cancelAt;}
static STMSnapshotQueries queries={list,info,path,vnode,canceled,NULL};
static void reset(int mode,bool fd){memset(&fixture,0,sizeof(fixture));fixture.mode=mode;fixture.withFD=fd;}
static STMScanResult execute(STMScanState expected,bool cache) {
    STMSnapshotFile file={9,99};STMScanResult r=STMSnapshotScan(&queries,100,&file,1,cache);
    CHECK(r.state==expected);scenarios++;return r;
}
int main(void) {
    reset(0,false);execute(STMScanOK,false);CHECK(fixture.bsdCalls==3&&fixture.listCalls==3&&fixture.fdCalls==0);
    int zeroCheckpoints=fixture.cancelCalls;
    reset(0,true);execute(STMScanOK,false);CHECK(fixture.bsdCalls==3&&fixture.fdCalls==1);int checkpoints=fixture.cancelCalls;
    reset(0,true);fixture.nonVnode=true;execute(STMScanOK,false);CHECK(fixture.fdCalls==0);
    reset(1,false);STMScanResult changed=execute(STMScanProcessChanged,false);CHECK(changed.pid==200&&changed.error==ESTALE&&fixture.bsdCalls==2);
    reset(2,false);execute(STMScanProcessIdentity,false);
    reset(3,false);execute(STMScanFDList,false);
    reset(4,true);execute(STMScanFDList,false);
    reset(5,true);execute(STMScanFDList,false);
    reset(6,true);execute(STMScanFDList,false);
    reset(7,true);execute(STMScanFDDetail,false);
    reset(8,true);STMScanResult open=execute(STMScanOpenConfiguration,false);CHECK(open.pid==200&&open.descriptor==8);
    reset(9,true);execute(STMScanOK,false); // same inode on another device is NOT the same file
    reset(10,false);execute(STMScanCohortChanged,false);
    reset(11,false);execute(STMScanOK,false); // PID order is not process identity
    reset(12,false);execute(STMScanProcessChanged,false);
    reset(13,false);execute(STMScanProcessIdentity,false);
    reset(15,true);execute(STMScanFDList,false);
    reset(16,false);execute(STMScanProcessList,false);
    reset(17,false);execute(STMScanProcessList,false);
    reset(18,false);execute(STMScanProcessList,false);
    reset(19,false);execute(STMScanProcessIdentity,false);
    reset(21,false);execute(STMScanProcessList,false);
    reset(24,false);execute(STMScanCohortChanged,false);
    reset(25,true);execute(STMScanFDList,false);
    reset(26,true);execute(STMScanFDDetail,false);
    reset(28,false);execute(STMScanProcessIdentity,false);
    reset(29,false);execute(STMScanProcessIdentity,false);
    const char *writers[]={"/usr/bin/swaptune","/Applications/Preferences.app/Preferences","/usr/local/bin/swapfixd.native","/usr/local/bin/swapfixd","/Applications/Preferences.app/other"};
    for(size_t i=0;i<sizeof(writers)/sizeof(*writers);i++){reset(0,false);fixture.path=writers[i];execute(STMScanKnownWriter,false);CHECK(fixture.fdCalls==0);}
    reset(0,false);fixture.path="/usr/sbin/cfprefsd";execute(STMScanOK,false);
    for(int mode=0;mode<3;mode++) {
        reset(mode,false);execute(STMScanCacheUncoordinated,true);CHECK(fixture.listCalls==0&&fixture.infoCalls==0&&fixture.fdCalls==0);
    }
    reset(0,false);errno=ESRCH;execute(STMScanOK,false); // stale errno never authorizes skipping
    for(int i=1;i<=checkpoints;i++){reset(0,true);fixture.cancelAt=i;execute(STMScanCanceled,false);}
    for(int i=1;i<=zeroCheckpoints;i++){reset(0,false);fixture.cancelAt=i;execute(STMScanCanceled,false);}
    STMSnapshotQueries invalid=queries;invalid.info=NULL;reset(0,false);CHECK(STMSnapshotScan(&invalid,100,NULL,0,false).state==STMScanInvalid&&fixture.listCalls==0);
    CHECK(STMSnapshotScan(&queries,0,NULL,0,false).state==STMScanInvalid);
    CHECK(STMSnapshotScan(&queries,100,NULL,1,false).state==STMScanInvalid);
    STMSnapshotFile tooMany[65]={0};CHECK(STMSnapshotScan(&queries,100,tooMany,65,false).state==STMScanInvalid);
    reset(0,false);CHECK(STMSnapshotScan(&queries,100,NULL,0,false).state==STMScanOK);
    printf("MAINTENANCE_SCAN_PASS %u assertions %u scenarios; SAME_CORE_AS_PRODUCT; CALLBACKS_ONLY_NOT_DARWIN\n",checks,scenarios);
    return 0;
}
