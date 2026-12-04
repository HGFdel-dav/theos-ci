// SPDX-License-Identifier: MIT
#import "STMaintenance.h"
#import "STPaths.h"
#import "STPolicy.h"
#include "STMaintenanceABI.h"
#include <dlfcn.h>
#include <sys/fcntl.h>
#include <errno.h>
#include <unistd.h>
static BOOL STMaintenanceRefuse(NSString **reason,NSString *message){if(reason)*reason=message;return NO;}
BOOL STMaintenanceCheck(BOOL legacyDomainExpected,NSString **reason) {
    if(reason)*reason=nil;
    if(!STPolicyTargetSupported(reason)||geteuid()!=0)return STMaintenanceRefuse(reason,@"迁移维护限当前目标机root主动执行，不会自动提权");
    NSDictionary *inventory=STPathsMigrationInventory(NULL);
    if(![inventory[@"complete"] boolValue])return STMaintenanceRefuse(reason,@"无法完整核对旧配置目录，不能确认维护条件");
    NSMutableSet *identities=[NSMutableSet set];BOOL hasDomain=legacyDomainExpected;
    for(NSDictionary *receipt in inventory[@"captures"])if([receipt[@"state"] isEqual:@"unsealed_archive_preserved"])hasDomain=YES; // Plan is not yet trusted, so do not dismiss CFPreferences cache risk.
    for(NSDictionary *row in inventory[@"sources"]) {
        NSString *leaf=row[@"leaf"],*directory=row[@"directory"];
        if(!leaf||!directory)continue;
        if([leaf isEqual:@"dev.pear.swaptune.plist"])hasDomain=YES;
        if([row[@"state"] isEqual:@"open_journal_preserved"]||[row[@"state"] hasPrefix:@"invalid"]||[row[@"state"] hasPrefix:@"unsafe"])
            return STMaintenanceRefuse(reason,@"已有损坏/不安全配置或未关闭参数记录，维护不开始");
        struct stat st;NSString *path=[directory stringByAppendingPathComponent:leaf];
        if(lstat(path.fileSystemRepresentation,&st)||!S_ISREG(st.st_mode)||st.st_nlink!=1)
            return STMaintenanceRefuse(reason,@"配置在维护检查中变化或不安全");
        [identities addObject:[NSString stringWithFormat:@"%llu:%llu",(unsigned long long)(uint32_t)st.st_dev,(unsigned long long)st.st_ino]];
    }
    for(NSDictionary *capture in inventory[@"captures"]) {
        NSString *state=capture[@"state"];
        if([capture[@"legacyDomainRecorded"] boolValue])hasDomain=YES;
        if([state hasPrefix:@"invalid"]||[state containsString:@"unreadable"]||[state containsString:@"unsafe"]||[state containsString:@"unverifiable"])
            return STMaintenanceRefuse(reason,@"存在无法验证的捕获证据，不能假定旧域或写入引用已消失");
        NSString *slot=capture[@"slot"];if(![slot isKindOfClass:NSString.class]||!STCaptureSlotName(slot.UTF8String))continue;
        if([capture[@"sourceLeaf"] isEqual:@"dev.pear.swaptune.plist"])hasDomain=YES;
        NSString *vault=[STPathsPreferencesDirectory() stringByAppendingPathComponent:@".dev.pear.swaptune.migration"];
        NSString *path=[[vault stringByAppendingPathComponent:slot] stringByAppendingPathComponent:@"captured"];
        struct stat st;if(!lstat(path.fileSystemRepresentation,&st)&&S_ISREG(st.st_mode))
            [identities addObject:[NSString stringWithFormat:@"%llu:%llu",(unsigned long long)(uint32_t)st.st_dev,(unsigned long long)st.st_ino]];
    }
    int (*listpids)(void *,int)=dlsym(RTLD_DEFAULT,"proc_listallpids");
    int (*pidinfo)(int,int,uint64_t,void *,int)=dlsym(RTLD_DEFAULT,"proc_pidinfo");
    int (*pidpath)(int,void *,uint32_t)=dlsym(RTLD_DEFAULT,"proc_pidpath");
    int (*fdinfo)(int,int,int,void *,int)=dlsym(RTLD_DEFAULT,"proc_pidfdinfo");
    if(!listpids||!pidinfo||!pidpath||!fdinfo)return STMaintenanceRefuse(reason,@"只读libproc接口缺失，不猜测私有ABI或没有旧写入方");
    int wanted=listpids(NULL,0);if(wanted<=0||wanted>65536)return STMaintenanceRefuse(reason,@"无法完整枚举进程，不猜测没有旧写入方");
    size_t capacity=(size_t)wanted+256;pid_t *pids=calloc(capacity,sizeof(pid_t));
    if(!pids)return STMaintenanceRefuse(reason,@"维护检查内存不足");
    int count=listpids(pids,(int)(capacity*sizeof(pid_t)));BOOL ok=count>0&&(size_t)count<capacity;
    NSString *failure=ok?nil:@"进程清单截断或不可读取";
    for(int n=0;ok&&n<count;n++) {
        pid_t pid=pids[n];if(pid<=0||pid==getpid())continue;
        STMProcBSDInfo info={0};errno=0;int got=pidinfo(pid,STM_PID_BSD_INFO,0,&info,sizeof(info));
        if(got!=(int)sizeof(info)){if(errno==ESRCH)continue;ok=NO;failure=@"某个进程身份无法读取，不能保证检查完整";break;}
        char executable[STM_MAX_PID_PATH]={0};errno=0;
        if(pidpath(pid,executable,sizeof(executable))<=0){if(errno==ESRCH)continue;ok=NO;failure=@"某个进程路径无法核实";break;}
        NSString *path=@(executable),*name=path.lastPathComponent;
        if([name isEqual:@"swaptune"]||[name isEqual:@"Preferences"]||[path containsString:@"/Preferences.app/"]||
           [name isEqual:@"swapfixd"]||[name isEqual:@"swapfixd.native"]||([name isEqual:@"cfprefsd"]&&hasDomain)) {
            ok=NO;failure=[NSString stringWithFormat:@"旧写入方或旧偏好缓存仍可能活动：%@（pid %d）；未自动停止",name,pid];break;
        }
        // proc_listpidspath and vnode fd observations cannot detect future
        // opens or cached CFPreferences writes. Scan current open vnode refs
        // conservatively; unreadable file reference info blocks maintenance.
        errno=0;int need=pidinfo(pid,STM_PID_LIST_FDS,0,NULL,0);
        if(need==0&&errno==ESRCH)continue;
        if((need==0&&errno)||need<0||need>1048576){ok=NO;failure=@"无法完整读取文件描述符清单";break;}
        if(need==0)continue;
        size_t slots=(size_t)need/sizeof(STMProcFDInfo)+64;
        STMProcFDInfo *fds=calloc(slots,sizeof(*fds));if(!fds){ok=NO;failure=@"文件描述符检查内存不足";break;}
        errno=0;int bytes=pidinfo(pid,STM_PID_LIST_FDS,0,fds,(int)(slots*sizeof(*fds)));
        if((bytes==0&&errno)||bytes<0||bytes%(int)sizeof(*fds)||(size_t)bytes>=slots*sizeof(*fds)){free(fds);ok=NO;failure=@"文件描述符清单变化或被截断";break;}
        for(int j=0;ok&&j<bytes/(int)sizeof(*fds);j++) {
            if(fds[j].type!=STM_FD_TYPE_VNODE)continue;
            STMProcVnodeFD vnode={0};
            errno=0;
            if(fdinfo(pid,fds[j].descriptor,STM_FD_VNODE_PATH,&vnode,sizeof(vnode))!=(int)sizeof(vnode)) {
                if(errno==ESRCH||errno==EBADF)continue;ok=NO;failure=@"有文件引用无法核对，不假定它不是配置文件";break;
            }
            STMProcVnode *v=&vnode.vnode;
            NSString *identity=[NSString stringWithFormat:@"%llu:%llu",(unsigned long long)v->stat.device,(unsigned long long)v->stat.inode];
            if([identities containsObject:identity]){ok=NO;failure=[NSString stringWithFormat:@"配置仍被进程 %d 打开；不能冻结其既有写入描述符",pid];break;}
        }
        free(fds);
        STMProcBSDInfo after={0};
        if(ok&&(pidinfo(pid,STM_PID_BSD_INFO,0,&after,sizeof(after))!=(int)sizeof(after)||after.startSeconds!=info.startSeconds||after.startMicros!=info.startMicros)) {
            ok=NO;failure=@"进程在维护检查期间退出或身份变化，请保持维护窗口再试";
        }
    }
    free(pids);return ok||STMaintenanceRefuse(reason,failure?:@"维护检查未通过");
}
