#import "CLXIPackageGate.h"
#import "CLXIPaths.h"
#import <fcntl.h>
#import <sys/stat.h>
#import <unistd.h>
#import <errno.h>

static NSString *const CLXILocalVersion = @"1.2-6+local.1";
static NSString *const CLXILocalPackage = @"com.wkk.copylogx";
static NSString *const CLXILocalStatus = @"install ok installed";
static NSString *const CLXILocalMarker = @"CopylogX-local-backup";

static BOOL CLXIField(NSDictionary *record, NSString *key, NSString *expected) {
    id value=record[key];
    return [value isKindOfClass:NSString.class] && [value isEqualToString:expected];
}
static NSDictionary *CLXILocalRecord(NSData *data) {
    if (!data.length || data.length>16*1024*1024) return nil;
    NSString *text=[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!text.length) return nil;
    text=[text stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"];
    for (NSString *paragraph in [text componentsSeparatedByString:@"\n\n"]) {
        NSMutableDictionary *fields=[NSMutableDictionary dictionary];
        for (NSString *line in [paragraph componentsSeparatedByString:@"\n"]) {
            NSRange colon=[line rangeOfString:@":"];
            if (colon.location==NSNotFound) continue;
            NSString *key=[[line substringToIndex:colon.location] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            NSString *value=[[line substringFromIndex:colon.location+1] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            if (key.length && value.length) fields[key]=value;
        }
        if (CLXIField(fields,@"Package",CLXILocalPackage)) return [fields copy];
    }
    return nil;
}
BOOL CLXIPackageStatusIsExactLocalRelease(NSData *data) {
    NSDictionary *record=CLXILocalRecord(data);
    return CLXIField(record,@"Package",CLXILocalPackage) &&
           CLXIField(record,@"Status",CLXILocalStatus) &&
           CLXIField(record,@"Version",CLXILocalVersion) &&
           CLXIField(record,@"X-CopylogX-Local",CLXILocalMarker);
}

BOOL CLXILocalReleaseInstalled(void) {
    NSString *root=CLXIResolveRoot(NULL);
    if (!root.length) return NO;
    NSString *status=[root stringByAppendingPathComponent:@"var/lib/dpkg/status"];
    int fd=open(status.fileSystemRepresentation,O_RDONLY|O_CLOEXEC|O_NOFOLLOW|O_NONBLOCK);
    if (fd<0) return NO;
    @try {
        struct stat st;
        if (fstat(fd,&st) || !S_ISREG(st.st_mode) || st.st_size<=0 || st.st_size>16*1024*1024) return NO;
        NSMutableData *data=[NSMutableData dataWithLength:(NSUInteger)st.st_size];
        NSUInteger pos=0;
        while (pos<data.length) {
            ssize_t n=read(fd,(char *)data.mutableBytes+pos,data.length-pos);
            if (n<0 && errno==EINTR) continue;
            if (n<=0) return NO;
            pos+=(NSUInteger)n;
        }
        char extra;
        if (read(fd,&extra,1)!=0) return NO;
        return CLXIPackageStatusIsExactLocalRelease(data);
    } @finally { close(fd); }
}
