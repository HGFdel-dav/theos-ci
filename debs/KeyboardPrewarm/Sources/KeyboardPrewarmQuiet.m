#import <dlfcn.h>
#import <stdlib.h>
#import <string.h>
#import <sys/types.h>
#import <sys/sysctl.h>
#import <sys/stat.h>
#import <fcntl.h>
#import <unistd.h>
#import <mach-o/loader.h>
#import "KeyboardPrewarmRuntime.h"

// >0: verified executable, 0: absent, -1: insufficient evidence. Worker queue only.
pid_t kpw_two_pid(NSString *path) {
    if (!path.length) return -1;
    int mib[]={CTL_KERN,KERN_PROC,KERN_PROC_ALL,0};
    size_t size=0;
    if (sysctl(mib,4,NULL,&size,NULL,0) || !size || size>16*1024*1024) return -1;
    size += 32*sizeof(struct kinfo_proc);
    struct kinfo_proc *rows=malloc(size);
    if (!rows) return -1;
    if (sysctl(mib,4,rows,&size,NULL,0) || size<sizeof(*rows)) { free(rows);return -1; }
    typedef int (*PathFn)(int,void *,uint32_t);
    PathFn readpath=(PathFn)dlsym(RTLD_DEFAULT,"proc_pidpath");
    NSString *base=path.lastPathComponent;
    const char *name=base.UTF8String;
    pid_t found=0;
    for (size_t i=0;i<size/sizeof(*rows);i++) {
        const char *p=rows[i].kp_proc.p_comm;
        size_t n=strnlen(p,sizeof(rows[i].kp_proc.p_comm));
        if (!n || (n < 15 && n!=strlen(name)) || strncmp(name,p,n)!=0) continue;
        pid_t pid=rows[i].kp_proc.p_pid;
        if (pid<1) continue;
        char buf[4096]={0};
        if (!readpath || readpath(pid,buf,sizeof(buf)-1)<=0) { found=-1; continue; }
        NSString *candidate=[NSString stringWithUTF8String:buf];
        if ([candidate.stringByResolvingSymlinksInPath isEqual:path]) { found=pid; break; }
    }
    free(rows);return found;
}

// Read regular file pages into the kernel cache. No process launch, executable mappings,
// framework loading, input methods, responder, network, dictionary or user files.
static NSInteger kpw_two_pages(int fd,off_t size,BOOL (^cancelled)(void)) {
    if (size < 4096 || size > INT32_MAX) return -1;
    NSMutableData *scratch=[NSMutableData dataWithLength:65536];
    uint8_t *bytes=scratch.mutableBytes;
    int first=(int)MIN(65536,size);
    if (cancelled()) return 0;
    if (pread(fd,bytes,first,0)!=first) return -1;
    // Keep the Mach-O header, then touch a bounded slice of executable text and
    // its startup metadata. File-cache reads do not map or launch the extension.
    off_t offsets[5]={0}; int ranges=1; BOOL textAdded=NO;
    struct mach_header_64 h;
    memcpy(&h,bytes,sizeof(h));
    if (h.magic == MH_MAGIC_64 && h.sizeofcmds <= (size_t)first-sizeof(h) && h.ncmds <= 1024) {
        size_t off=sizeof(h), end=sizeof(h)+h.sizeofcmds;
        for (unsigned i=0; i<h.ncmds && off+sizeof(struct load_command)<=end && ranges<5; i++) {
            struct load_command c;memcpy(&c,bytes+off,sizeof(c));
            if (c.cmdsize<sizeof(c) || c.cmdsize>end-off) break;
            if (c.cmd==LC_SEGMENT_64 && c.cmdsize>=sizeof(struct segment_command_64)) {
                struct segment_command_64 s;memcpy(&s,bytes+off,sizeof(s));
                BOOL text=!strncmp(s.segname,"__TEXT",6);
                BOOL data=(!strncmp(s.segname,"__DATA_CONST",16) || !strncmp(s.segname,"__DATA",16) || !strncmp(s.segname,"__LINKEDIT",16));
                BOOL valid=s.fileoff<(uint64_t)size && s.filesize>0 && s.filesize<=(uint64_t)size-s.fileoff;
                if (valid && text && s.fileoff==0 && s.filesize>(uint64_t)first && !textAdded) {
                    offsets[ranges++]=(off_t)first;textAdded=YES;
                } else if (valid && data && s.fileoff>=256*1024 && ranges<5) {
                    offsets[ranges++]=(off_t)s.fileoff;
                }
            }
            off+=c.cmdsize;
        }
    }
    // Four 192 KiB segments plus the initial 64 KiB header stay below 1 MiB.
    NSInteger total=first;
    off_t last=first;
    for (int i=0;i<ranges;i++) {
        off_t at=MAX(last,offsets[i]), end=MIN(size,offsets[i]+192*1024);
        while (at<end) {
            if (cancelled()) return 0;
            int count=(int)MIN(65536,end-at);
            if (!kpw_two_chunk(at,size,count) || total+count>1048576 || pread(fd,bytes,count,at)!=count) return -1;
            total+=count;at+=count;last=at;
        }
    }
    return cancelled() ? 0 : total;
}
NSInteger kpw_two_readAhead(NSString *path,BOOL (^cancelled)(void)) {
    if (![path.stringByDeletingLastPathComponent.pathExtension isEqual:@"appex"] || cancelled()) return 0;
    int fd=open(path.fileSystemRepresentation,O_RDONLY|O_CLOEXEC|O_NOFOLLOW|O_NONBLOCK);
    if (fd<0) return -1;
    struct stat st;
    NSInteger result=-1;
    @try {
        if (!fstat(fd,&st) && S_ISREG(st.st_mode) && (st.st_mode & 0111)) result=kpw_two_pages(fd,st.st_size,cancelled);
    } @finally { close(fd); }
    return result;
}
