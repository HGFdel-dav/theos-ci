// Actual Darwin query callbacks in the product scan core. The PID list is
// intentionally limited to one controlled child, NOT the entire runner/device.
#define _GNU_SOURCE 1
#include <sys/types.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>
#include <fcntl.h>
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include "STMaintenanceScanCore.h"
#ifdef __APPLE__
static pid_t childPID;
static int controlled_cohort(void *buffer,int bytes) {
    if(!buffer)return 1;
    if(bytes<(int)sizeof(int32_t)){errno=ENOMEM;return -1;}
    ((int32_t *)buffer)[0]=(int32_t)childPID;return 1;
}
static void native_case(const char *path,STMSnapshotFile file,bool hold) {
    int ready[2],finish[2];assert(!pipe(ready)&&!pipe(finish));
    childPID=fork();assert(childPID>=0);
    if(!childPID) {
        close(ready[0]);close(finish[1]);
        int fd=hold?open(path,O_RDWR|O_NOFOLLOW|O_CLOEXEC):-1;
        if(hold&&fd<0)_exit(91);
        char state='R';if(write(ready[1],&state,1)!=1)_exit(92);
        if(read(finish[0],&state,1)!=1)_exit(93);
        if(fd>=0)close(fd);close(ready[1]);close(finish[0]);_exit(0);
    }
    close(ready[1]);close(finish[0]);char state=0;assert(read(ready[0],&state,1)==1&&state=='R');
    STMSnapshotQueries queries={controlled_cohort,proc_pidinfo,proc_pidpath,proc_pidfdinfo,NULL,NULL};
    STMScanResult observed=STMSnapshotScan(&queries,(int32_t)getpid(),&file,1,false);
    assert(observed.state==(hold?STMScanOpenConfiguration:STMScanOK));
    if(hold)assert(observed.pid==childPID&&observed.descriptor>=0);
    assert(write(finish[1],"F",1)==1);close(finish[1]);close(ready[0]);int status;
    assert(waitpid(childPID,&status,0)==childPID&&WIFEXITED(status)&&WEXITSTATUS(status)==0);
}
#endif
int main(void) {
#ifdef __APPLE__
    assert(ST_PROC_SDK_LAYOUT_VERIFIED==1);
    char path[]="/tmp/swaptune-scan-native-XXXXXX";int fd=mkstemp(path);assert(fd>=0);struct stat identity;assert(!fstat(fd,&identity));close(fd);
    STMSnapshotFile file={(uint32_t)identity.st_dev,(uint64_t)identity.st_ino};
    native_case(path,file,false);native_case(path,file,true);assert(!unlink(path));
    puts("NATIVE_MAINTENANCE_SCAN_PASS controlled_child_clean_and_open_fd; REAL_QUERY_CALLBACKS_NOT_DEVICE_OR_GLOBAL_QUIESCENCE");
    return 0;
#else
    puts("NATIVE_MAINTENANCE_SCAN_NOT_RUN Linux_is_not_Darwin");return 77;
#endif
}
