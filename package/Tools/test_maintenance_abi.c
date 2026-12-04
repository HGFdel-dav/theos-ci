#define _GNU_SOURCE 1
#include <sys/types.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <unistd.h>
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include "STMaintenanceABI.h"
int main(void) {
#ifdef __APPLE__
    assert(ST_PROC_SDK_LAYOUT_VERIFIED==1);
    STMProcBSDInfo value={0};assert(proc_pidinfo(getpid(),STM_PID_BSD_INFO,0,&value,sizeof(value))==(int)sizeof(value));
    assert(value.pid==(uint32_t)getpid()&&value.startSeconds>0);
    char temp[]="/tmp/st-maintenance-abi-XXXXXX";int fd=mkstemp(temp);assert(fd>=0);
    STMProcVnodeFD vnode={0};struct stat actual;
    assert(proc_pidfdinfo(getpid(),fd,STM_FD_VNODE_PATH,&vnode,sizeof(vnode))==(int)sizeof(vnode));
    assert(!fstat(fd,&actual)&&vnode.vnode.stat.inode==(uint64_t)actual.st_ino&&vnode.vnode.stat.device==(uint32_t)actual.st_dev);
    assert(!unlink(temp));close(fd);
    puts("NATIVE_MAINTENANCE_ABI_PASS SDK_size_offsets_and_real_self_queries; NOT_DEVICE_VALIDATED");
#else
    assert(ST_PROC_SDK_LAYOUT_VERIFIED==0);
    assert(sizeof(STMProcBSDInfo)==136&&sizeof(STMProcVnodeFD)==1200);
    puts("MAINTENANCE_ABI_LAYOUT_ONLY no_Darwin_or_iOS_calls");
#endif
    return 0;
}
