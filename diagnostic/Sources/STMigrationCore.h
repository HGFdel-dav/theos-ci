// SPDX-License-Identifier: MIT
// Included AFTER the portable file helpers in STPaths.h. This is a capture /
// recovery primitive, NOT a complete migration or runtime-release permission.
#pragma once
#include <stddef.h>
#ifdef __APPLE__
#include <stdio.h> // renameatx_np / RENAME_EXCL (SDK15.5), no unsafe fallback
#include <sys/attr.h>
#elif defined(__linux__)
#include <sys/syscall.h>
long syscall(long,...);
#endif
#ifndef ST_MIGRATION_HOOK
#define ST_MIGRATION_HOOK(stage,source,slot) ((void)0)
#endif
#ifndef ST_CAPTURE_RENAME_FLAGS_UNSUPPORTED
#define ST_CAPTURE_RENAME_FLAGS_UNSUPPORTED(error) ((error)==EXDEV||(error)==ENOTSUP||(error)==ENOSYS||(error)==EINVAL)
#endif

typedef enum {
    STCaptureInvalid,STCaptureSourceIntact,STCaptureVerified,
    STCaptureConflict,STCaptureHeld,STCaptureRestored,
    STCaptureUnsupported,STCaptureCanceled,STCaptureIOError
} STCaptureState;
typedef struct { STCaptureState state; int error; bool moved; } STCaptureResult;
// Fixed-width, zero-filled record. Record-size/version/checksum reject damaged
// metadata; it is a recovery description, never authorization for kernel writes.
typedef struct {
    uint64_t magic,version,recordSize;
    uint64_t parentDevice,parentInode,device,inode,size;
    int64_t mtimeSeconds,mtimeNanos;
    char directory[4096],leaf[96];
    uint64_t checksum;
} STCaptureIntent;
_Static_assert(offsetof(STCaptureIntent,checksum)==4272,"capture record layout");
static inline uint64_t STCaptureChecksum(const STCaptureIntent *record) {
    const unsigned char *p=(const unsigned char *)record;uint64_t h=UINT64_C(14695981039346656037);
    for(size_t i=0;i<offsetof(STCaptureIntent,checksum);i++){h^=p[i];h*=UINT64_C(1099511628211);}return h;
}
static inline bool STCaptureLeaf(const char *leaf) {
    if(!leaf)return false;
    if(STPathsCLeaf(leaf)||!strcmp(leaf,"dev.pear.swaptune.plist"))return true;
    const char *legacy[]={"dev.pear.swaptune.settings.json","dev.pear.swaptune.protect.json",
        "dev.pear.swaptune.status.json","dev.pear.swaptune.backup.json"};
    for(size_t i=0;i<4;i++){if(!strcmp(leaf,legacy[i]))return true;}
    return false;
}
static inline bool STCaptureDirectoryName(const char *path) {
    if(!path||path[0]!='/'||strlen(path)>=4096)return false;
    for(const char *p=path;*p;p++) {
        if((unsigned char)*p<32)return false;
        if(*p=='/'&&(!strcmp(p,"/.")||!strcmp(p,"/..")||!strncmp(p,"/./",3)||!strncmp(p,"/../",4)))return false;
    }
    return true;
}
static inline bool STCaptureSlotName(const char *name) {
    if(!name||strncmp(name,"capture-",8))return false;
    size_t n=strlen(name);
    if(n!=24)return false;
    for(size_t i=8;i<n;i++)if(!((name[i]>='0'&&name[i]<='9')||(name[i]>='a'&&name[i]<='f')))return false;
    return true;
}
static inline int STCaptureRenameExclusive(int from,const char *source,int to,const char *dest) {
    struct stat a,b;
    if(fstat(from,&a)||fstat(to,&b)||!S_ISDIR(a.st_mode)||!S_ISDIR(b.st_mode)){errno=ENOTDIR;return -1;}
    if(a.st_dev!=b.st_dev){errno=EXDEV;return -1;}
#ifdef __APPLE__
    struct attrlist request={0};request.bitmapcount=ATTR_BIT_MAP_COUNT;
    request.volattr=ATTR_VOL_INFO|ATTR_VOL_CAPABILITIES;
    struct {uint32_t size;vol_capabilities_attr_t value;} result={0};
    if(fgetattrlist(from,&request,&result,sizeof(result),0)||result.size!=sizeof(result)) {errno=ENOTSUP;return -1;}
    unsigned bit=VOL_CAP_INT_RENAME_EXCL,index=VOL_CAPABILITIES_INTERFACES;
    if(!(result.value.valid[index]&bit)||!(result.value.capabilities[index]&bit)){errno=ENOTSUP;return -1;}
    return renameatx_np(from,source,to,dest,RENAME_EXCL);
#elif defined(__linux__) && defined(SYS_renameat2)
    // Actual Linux kernel syscall in host tests, NOT an emulation using stat.
    return (int)syscall(SYS_renameat2,from,source,to,dest,1u);
#else
    (void)from;(void)source;(void)to;(void)dest;errno=ENOTSUP;return -1;
#endif
}
static inline int STCaptureSyncDirectory(int dir) {
    struct stat info;
    if(fstat(dir,&info)||!S_ISDIR(info.st_mode)){errno=ENOTDIR;return -1;}
    return fsync(dir); // EINVAL/ENOTSUP is NOT silently converted to success.
}
static inline bool STCapturePrivateDirectory(int fd,uid_t user,struct stat *out) {
    struct stat s;
    if(fstat(fd,&s)||!S_ISDIR(s.st_mode)||s.st_uid!=user||(s.st_mode&0777)!=0700){errno=EPERM;return false;}
    if(out)*out=s;
    return true;
}
static inline bool STCaptureIntentValid(const STCaptureIntent *record,int source) {
    struct stat parent;
    if(record->magic!=UINT64_C(0x315041434d5453)||record->version!=1||record->recordSize!=sizeof(*record)||
       !memchr(record->directory,0,sizeof(record->directory))||!memchr(record->leaf,0,sizeof(record->leaf))||
       !STCaptureDirectoryName(record->directory)||!STCaptureLeaf(record->leaf)||
       record->size>ST_PATHS_MAX_BYTES||record->mtimeNanos<0||record->mtimeNanos>=1000000000||
       record->checksum!=STCaptureChecksum(record)||fstat(source,&parent)||!S_ISDIR(parent.st_mode)||
       record->parentDevice!=(uint64_t)parent.st_dev||record->parentInode!=(uint64_t)parent.st_ino) {errno=EINVAL;return false;}
    return true;
}
static inline int STCaptureReadIntent(int slot,int source,uid_t user,STCaptureIntent *record) {
    if(!STCapturePrivateDirectory(slot,user,NULL))return -1;
    void *bytes=NULL;size_t count=0;int result=STPathsCReadAt(slot,"intent",user,&bytes,&count,NULL);
    if(result)return -1;
    if(count!=sizeof(*record)){free(bytes);errno=EINVAL;return -1;}
    memcpy(record,bytes,sizeof(*record));free(bytes);
    return STCaptureIntentValid(record,source)?0:-1;
}
static inline int STCaptureWriteIntent(int slot,const STCaptureIntent *record,uid_t user,gid_t group) {
    int fd=openat(slot,"intent",O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW|O_CLOEXEC,0600);
    if(fd<0)return -1;
    int saved=0;
    if((geteuid()==0&&fchown(fd,user,group))||fchmod(fd,0600)){saved=errno;goto done;}
    size_t offset=0;
    while(offset<sizeof(*record)) {
        ssize_t n=write(fd,(const char *)record+offset,sizeof(*record)-offset);
        if(n<0&&errno==EINTR)continue;
        if(n<=0){saved=n<0?errno:EIO;goto done;}offset+=(size_t)n;
    }
    if(fsync(fd)||STCaptureSyncDirectory(slot))saved=errno;
done:
    close(fd);if(saved){errno=saved;return -1;}
    void *bytes=NULL;size_t count=0;
    if(STPathsCReadAt(slot,"intent",user,&bytes,&count,NULL))return -1;
    bool equal=count==sizeof(*record)&&!memcmp(bytes,record,count);free(bytes);
    if(!equal){errno=EIO;return -1;}return 0;
}
typedef bool (*STCaptureCancel)(void *);
static inline bool STCaptureIsCanceled(STCaptureCancel cancel,void *context){return cancel&&cancel(context);}
static inline STCaptureResult STCaptureAnswer(STCaptureState state,int error,bool moved) {
    STCaptureResult result={state,error,moved};return result;
}
static inline int STCaptureWriteSnapshot(int slot,const void *bytes,size_t length,uid_t user,gid_t group) {
    int fd=openat(slot,"snapshot",O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW|O_CLOEXEC,0600);
    if(fd<0)return -1;
    int saved=0;
    if((geteuid()==0&&fchown(fd,user,group))||fchmod(fd,0600)){saved=errno;goto done;}
    size_t offset=0;
    while(offset<length) {
        ssize_t count=write(fd,(const char *)bytes+offset,length-offset);
        if(count<0&&errno==EINTR)continue;
        if(count<=0){saved=count<0?errno:EIO;goto done;}offset+=(size_t)count;
    }
    if(fsync(fd)||STCaptureSyncDirectory(slot))saved=errno;
done:
    close(fd);if(saved){errno=saved;return -1;}
    void *actual=NULL;size_t count=0;
    if(STPathsCReadAt(slot,"snapshot",user,&actual,&count,NULL))return -1;
    bool equal=count==length&&!memcmp(bytes,actual,length);free(actual);
    if(!equal){errno=EIO;return -1;}return 0;
}
// Inspector performs NO writes. A retained exact snapshot makes recovery
// equality byte-for-byte. It is not a protection boundary against root/same UID.
static inline STCaptureResult STCaptureInspect(int slot,int source,uid_t user) {
    STCaptureIntent record;
    if(STCaptureReadIntent(slot,source,user,&record))return STCaptureAnswer(STCaptureInvalid,errno,false);
    void *snapshot=NULL,*actual=NULL;size_t snapshotSize=0,actualSize=0;struct stat stamp;
    if(STPathsCReadAt(slot,"snapshot",user,&snapshot,&snapshotSize,NULL)||snapshotSize!=record.size) {
        free(snapshot);return STCaptureAnswer(STCaptureInvalid,errno?:EINVAL,false);
    }
    bool moved=true;int result=STPathsCReadAt(slot,"captured",user,&actual,&actualSize,&stamp);
    if(result&&errno==ENOENT){moved=false;result=STPathsCReadAt(source,record.leaf,user,&actual,&actualSize,&stamp);}
    if(result){int error=errno;free(snapshot);free(actual);return STCaptureAnswer(STCaptureConflict,error,moved);}
    struct timespec mtime=STPathsCMtime(stamp);
    bool equal=(uint64_t)stamp.st_dev==record.device&&(uint64_t)stamp.st_ino==record.inode&&
        (uint64_t)stamp.st_size==record.size&&mtime.tv_sec==record.mtimeSeconds&&mtime.tv_nsec==record.mtimeNanos&&
        snapshotSize==actualSize&&!memcmp(snapshot,actual,actualSize);
    free(snapshot);free(actual);
    if(!equal)return STCaptureAnswer(STCaptureConflict,EAGAIN,moved);
    if(moved) {
        struct stat recreated;
        if(!fstatat(source,record.leaf,&recreated,AT_SYMLINK_NOFOLLOW)||errno!=ENOENT)
            return STCaptureAnswer(STCaptureConflict,EEXIST,true);
    }
    return STCaptureAnswer(moved?STCaptureVerified:STCaptureSourceIntact,0,moved);
}
// The caller supplies validated current-hidden-root vault and source directory
// FDs. Same-volume capture only. No copy+unlink/replace/external-writer fallback.
// Slots and evidence are retained on every outcome, including cancellation.
static inline STCaptureResult STCaptureBegin(int source,const char *sourcePath,const char *leaf,
    struct stat expected,const void *bytes,size_t length,int vault,const char *slotName,
    uid_t user,gid_t group,STCaptureCancel cancel,void *context) {
    struct stat parent,storage,opened,named;int slot=-1;
    if(!STCaptureLeaf(leaf)||!STCaptureDirectoryName(sourcePath)||!STCaptureSlotName(slotName)||!bytes||
       length>ST_PATHS_MAX_BYTES||!STPathsCRegular(expected,user)||expected.st_size<0||
       (uint64_t)expected.st_size!=length||fstat(source,&parent)||!S_ISDIR(parent.st_mode)||
       (parent.st_uid!=0&&parent.st_uid!=user)||!STCapturePrivateDirectory(vault,user,&storage)||
       STPathsCIdentity(parent,storage))return STCaptureAnswer(STCaptureInvalid,errno?:EINVAL,false);
    if(parent.st_dev!=storage.st_dev)return STCaptureAnswer(STCaptureUnsupported,EXDEV,false);
    if(STCaptureIsCanceled(cancel,context))return STCaptureAnswer(STCaptureCanceled,ECANCELED,false);
    void *prior=NULL;size_t priorSize=0;struct stat priorStamp;
    if(STPathsCReadAt(source,leaf,user,&prior,&priorSize,&priorStamp))return STCaptureAnswer(STCaptureConflict,errno,false);
    bool equal=STPathsCStamp(priorStamp,expected)&&priorSize==length&&!memcmp(prior,bytes,length);free(prior);
    if(!equal)return STCaptureAnswer(STCaptureConflict,EAGAIN,false);
    if(mkdirat(vault,slotName,0700))return STCaptureAnswer(STCaptureIOError,errno,false);
    slot=openat(vault,slotName,O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
    if(slot<0)return STCaptureAnswer(STCaptureIOError,errno,false);
    if(fstat(slot,&opened)||fstatat(vault,slotName,&named,AT_SYMLINK_NOFOLLOW)||!STPathsCIdentity(opened,named)||
       (geteuid()==0&&fchown(slot,user,group))||fchmod(slot,0700)||!STCapturePrivateDirectory(slot,user,NULL)||STCaptureSyncDirectory(vault)) {
        int error=errno;close(slot);return STCaptureAnswer(STCaptureIOError,error,false);
    }
    STCaptureIntent record={0};struct timespec time=STPathsCMtime(expected);
    record.magic=UINT64_C(0x315041434d5453);record.version=1;record.recordSize=sizeof(record);
    record.parentDevice=parent.st_dev;record.parentInode=parent.st_ino;record.device=expected.st_dev;
    record.inode=expected.st_ino;record.size=length;record.mtimeSeconds=time.tv_sec;record.mtimeNanos=time.tv_nsec;
    memcpy(record.directory,sourcePath,strlen(sourcePath)+1);memcpy(record.leaf,leaf,strlen(leaf)+1);record.checksum=STCaptureChecksum(&record);
    if(STCaptureWriteSnapshot(slot,bytes,length,user,group)||STCaptureWriteIntent(slot,&record,user,group)) {
        int error=errno;close(slot);return STCaptureAnswer(STCaptureIOError,error,false);
    }
    ST_MIGRATION_HOOK(1,source,slot); // snapshot+intent durable, source not yet moved
    if(STCaptureIsCanceled(cancel,context)){close(slot);return STCaptureAnswer(STCaptureCanceled,ECANCELED,false);}
    if(STCaptureRenameExclusive(source,leaf,slot,"captured")) {
        int error=errno;close(slot);
        return STCaptureAnswer(ST_CAPTURE_RENAME_FLAGS_UNSUPPORTED(error)?STCaptureUnsupported:STCaptureConflict,error,false);
    }
    ST_MIGRATION_HOOK(2,source,slot); // actual entry retained; a mismatch never gets unlinked
    if(STCaptureSyncDirectory(source)||STCaptureSyncDirectory(slot)) {
        int error=errno;close(slot);return STCaptureAnswer(STCaptureHeld,error,true);
    }
    STCaptureResult result=STCaptureInspect(slot,source,user);
    if(STCaptureIsCanceled(cancel,context))result=STCaptureAnswer(STCaptureCanceled,ECANCELED,true);
    close(slot);return result;
}
// Roll back a VERIFIED capture only. If old source name was recreated, the
// exclusive rename fails without overwriting either file. For mismatching
// captured data, require review and keep it in the hidden-root vault.
static inline STCaptureResult STCaptureRestore(int slot,int source,uid_t user) {
    STCaptureResult inspected=STCaptureInspect(slot,source,user);
    if(inspected.state!=STCaptureVerified)return inspected;
    STCaptureIntent record;if(STCaptureReadIntent(slot,source,user,&record))return STCaptureAnswer(STCaptureInvalid,errno,true);
    ST_MIGRATION_HOOK(3,source,slot);
    if(STCaptureRenameExclusive(slot,"captured",source,record.leaf))return STCaptureAnswer(STCaptureHeld,errno,true);
    if(STCaptureSyncDirectory(source)||STCaptureSyncDirectory(slot))return STCaptureAnswer(STCaptureIOError,errno,false);
    STCaptureResult after=STCaptureInspect(slot,source,user);
    if(after.state==STCaptureSourceIntact)after.state=STCaptureRestored;
    return after;
}
// No function here deletes a captured file, discards a snapshot, or marks the
// complete migration successful. Kernel writes remain independently CLOSED.
