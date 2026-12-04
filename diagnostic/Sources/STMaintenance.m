// SPDX-License-Identifier: MIT
#import "STMaintenance.h"
#import "STPaths.h"
#import "STPolicy.h"
#include "STMaintenanceScanCore.h"
#include <dlfcn.h>
#include <sys/fcntl.h>
#include <errno.h>
#include <unistd.h>
static bool STMaintenanceCanceled(void *context){(void)context;return STPolicyCanceled();}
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
    STMSnapshotFile keys[64]={0};size_t number=0;
    if(identities.count>64)return STMaintenanceRefuse(reason,@"待核配置引用超过保守上限，不能完成维护检查");
    for(NSString *identity in identities) {
        NSArray<NSString *> *parts=[identity componentsSeparatedByString:@":"];
        if(parts.count!=2)return STMaintenanceRefuse(reason,@"配置身份记录无效");
        keys[number++]=(STMSnapshotFile){(uint32_t)strtoull(parts[0].UTF8String,NULL,10),strtoull(parts[1].UTF8String,NULL,10)};
    }
    // Cache risk is independent of whether cfprefsd happens to appear in one
    // snapshot. This implementation has no verified domain-eviction protocol.
    if(hasDomain)return STMaintenanceRefuse(reason,@"旧偏好域缓存尚未协调；不能靠cfprefsd暂时不在进程表就迁移，也不会强制刷新真实var");
    STMSnapshotQueries queries={0};
    queries.list=dlsym(RTLD_DEFAULT,"proc_listallpids");
    queries.info=dlsym(RTLD_DEFAULT,"proc_pidinfo");
    queries.path=dlsym(RTLD_DEFAULT,"proc_pidpath");
    queries.fd=dlsym(RTLD_DEFAULT,"proc_pidfdinfo");
    queries.canceled=STMaintenanceCanceled;
    STMScanResult result=STMSnapshotScan(&queries,(int32_t)getpid(),keys,number,hasDomain);
    if(result.state==STMScanOK)return YES;
    NSString *message=nil;
    switch(result.state) {
        case STMScanCacheUncoordinated:message=@"旧偏好域缓存尚无安全协调证明";break;
        case STMScanProcessList:message=@"进程清单不可完整读取，不能假定旧写方已停";break;
        case STMScanProcessIdentity:message=@"进程身份或可执行路径无法核实";break;
        case STMScanKnownWriter:message=@"已知旧写入方仍活动；未自动停止";break;
        case STMScanFDList:message=@"文件描述符清单不可读、截断或格式无效";break;
        case STMScanFDDetail:message=@"文件引用无法核对；不把未知引用当作无关";break;
        case STMScanOpenConfiguration:message=@"配置仍有打开引用；无法冻结其既有写入描述符";break;
        case STMScanProcessChanged:message=@"进程退出或启动身份变化，维护快照不稳定";break;
        case STMScanCohortChanged:message=@"检查期间进程集合变化，不能沿用之前观察";break;
        case STMScanCanceled:message=@"维护检查已取消";break;
        default:message=@"维护只读接口缺失或参数无效，未开始迁移";break;
    }
    return STMaintenanceRefuse(reason,[NSString stringWithFormat:@"%@（pid %d，fd %d，错误 %d）",message,result.pid,result.descriptor,result.error]);
}
