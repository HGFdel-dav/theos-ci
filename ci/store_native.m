// Apple Foundation host fixture only. No test flags in the iOS bundle.
// Use actual production path resolution and store. Substitute only device parent
// locations, loaded image address lookup and two selected failing rename calls.
#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <stdio.h>
#import <errno.h>
#import <stdlib.h>
#import <unistd.h>
#import <string.h>
#import <sys/stat.h>
static NSString *image, *appParent, *groupParent;
static BOOL failIncoming, failRollback;
static char *hostPath(const char *p, char *out) {
    if (!strcmp(p,"/var/containers/Bundle/Application")) p = appParent.fileSystemRepresentation;
    if (!strcmp(p,"/var/mobile/Containers/Shared/AppGroup")) p = groupParent.fileSystemRepresentation;
    return realpath(p,out);
}
static int hostImage(const void *p, Dl_info *info) {
    (void)p; info->dli_fname = image.fileSystemRepresentation; return 1;
}
static int hostRename(int from,const char *a,int to,const char *b) {
    if (failIncoming && !strcmp(a,"incoming-3")) { failIncoming = NO; errno = EIO; return -1; }
    if (failRollback && !strcmp(a,"rollback-0")) { failRollback = NO; errno = EIO; return -1; }
    return renameat(from,a,to,b);
}
#define dladdr hostImage
#define realpath hostPath
#import "SXBPaths.m"
#undef realpath
#undef dladdr
#define renameat hostRename
#import "SXBStore.m"
#undef renameat
static unsigned checks;
static void test(BOOL ok, int line) {
    if (!ok) { fprintf(stderr,"store fixture failed at line %d errno=%d\n",line,errno); exit(1); }
    checks++;
}
#define CHECK(...) test((__VA_ARGS__), __LINE__)
static NSString *join(NSString *base, NSString *rel) { return [base stringByAppendingPathComponent:rel]; }
static void dir(NSString *p) {
    CHECK([NSFileManager.defaultManager createDirectoryAtPath:p withIntermediateDirectories:YES
        attributes:@{NSFilePosixPermissions:@0700} error:NULL]);
}
static void put(NSString *p,NSData *data) {
    dir(p.stringByDeletingLastPathComponent);
    CHECK([data writeToFile:p atomically:YES]);
}
static void removePath(NSString *p) { CHECK([NSFileManager.defaultManager removeItemAtPath:p error:NULL]); }
static NSData *bytesAt(NSString *p) { return [NSData dataWithContentsOfFile:p]; }
static void linkPath(NSString *from,NSString *to) { CHECK(symlink(to.fileSystemRepresentation,from.fileSystemRepresentation) == 0); }
static NSData *pref(NSString *value) { return SXBEncode(@{@"test":value,@"flag":@YES},NULL); }
static NSDictionary *roundTrip(SXBStore *store, NSString *home) {
    NSError *e = nil;
    NSURL *url = [store exportArchiveWithError:&e];
    if (!url) NSLog(@"fixture export: %@",e.localizedDescription);
    CHECK(url && !e && [url.path hasPrefix:[home stringByAppendingString:@"/"]]);
    NSDictionary *a = [store readArchiveAtURL:url error:&e];
    CHECK(a && !e && [a[@"targets"] count] == 9);
    NSString *pattern = @"^SystemX-设置备份-[0-9]{4}-[0-9]{2}-[0-9]{2}_[0-9]{2}-[0-9]{2}-[0-9]{2}(-[0-9]+)?[.]systemxbackup$";
    CHECK([url.lastPathComponent rangeOfString:pattern options:NSRegularExpressionSearch].location == 0);
    return a;
}
static void checkExportNames(NSString *tmp, SXBStore *store, NSDictionary *sample) {
    NSString *path = join(tmp,@"namechecks"); dir(path);
    int fd = open(path.fileSystemRepresentation,O_RDONLY|O_DIRECTORY|O_NOFOLLOW);
    CHECK(fd >= 0);
    NSError *error = nil;
    NSDate *date = [NSDate dateWithTimeIntervalSince1970:1609459199];
    NSTimeZone *east = [NSTimeZone timeZoneForSecondsFromGMT:8*3600];
    CHECK([SXBExportName(fd,date,[NSTimeZone timeZoneForSecondsFromGMT:0],&error) isEqual:@"SystemX-设置备份-2020-12-31_23-59-59.systemxbackup"]);
    NSString *first = SXBExportName(fd,date,east,&error);
    CHECK([first isEqual:@"SystemX-设置备份-2021-01-01_07-59-59.systemxbackup"] && !error);
    NSData *payload = SXBEncode(sample,&error); CHECK(payload && !error);
    put(join(path,first),payload);
    NSString *second = SXBExportName(fd,date,east,&error);
    CHECK([second isEqual:@"SystemX-设置备份-2021-01-01_07-59-59-2.systemxbackup"] && !error);
    linkPath(join(path,second),join(path,@"missing"));
    CHECK([SXBExportName(fd,date,east,&error) isEqual:@"SystemX-设置备份-2021-01-01_07-59-59-3.systemxbackup"]);
    CHECK([bytesAt(join(path,first)) isEqual:payload]);
    NSString *legacy = [NSUUID.UUID.UUIDString stringByAppendingString:@".systemxbackup"];
    put(join(path,legacy),payload);
    for (NSString *item in @[legacy,first]) {
        NSURL *url = [NSURL fileURLWithPath:join(path,item)];
        NSDictionary *loaded = [store readArchiveAtURL:url error:&error];
        CHECK(!error && [loaded[@"targets"] isEqual:sample[@"targets"]]);
    }
    CHECK(close(fd)==0);
    CHECK(!SXBExportName(-1,date,east,&error) && error);
}
int main(void) {
 @autoreleasepool {
    NSString *tmp = join(NSTemporaryDirectory(),NSUUID.UUID.UUIDString);
    dir(tmp); tmp = SXBRealPath(tmp); CHECK(tmp.length > 0);
    appParent = join(tmp,@"apps"); groupParent = join(tmp,@"groups");
    NSString *name = [@".jbroot-" stringByAppendingString:NSUUID.UUID.UUIDString];
    NSString *root = join(appParent,name), *peer = join(groupParent,name);
    NSString *home = join(peer,@"var/mobile"), *state = join(home,SXBStateRelativePath());
    image = join(root,@"Library/PreferenceBundles/SystemBoxBackupPrefs.bundle/SystemBoxBackupPrefs");
    put(image,pref(@"image"));
    put(join(root,@"Library/MobileSubstrate/DynamicLibraries/SystemBox.dylib"),pref(@"marker"));
    dir(home); dir(join(root,@"private"));
    linkPath(join(root,@"var"),@"private/var/"); linkPath(join(root,@"private/var"),join(peer,@"var"));
    CHECK(open(join(root,@"var").fileSystemRepresentation,O_RDONLY|O_DIRECTORY|O_NOFOLLOW) < 0);
    SXBStore *store = [SXBStore new]; NSError *e = nil;
    NSArray *paths = SXBRelativeTargets();
    NSString *mainFile = join(home,paths[0]), *order = join(home,paths[3]);
    put(mainFile,pref(@"before")); put(order,pref(@"order"));
    dir(join(home,@"Library/Application Support"));
    CHECK([store restoreStatusWithError:&e] == SXBStatusClear && !e);
    CHECK(![NSFileManager.defaultManager fileExistsAtPath:state]);
    NSString *invalid = join(tmp,@"invalid.systemxbackup"); put(invalid,pref(@"invalid"));
    CHECK(![store readArchiveAtURL:[NSURL fileURLWithPath:invalid] error:&e] && e);
    CHECK(![NSFileManager.defaultManager fileExistsAtPath:state]);
    linkPath(state,tmp);
    CHECK([store restoreStatusWithError:&e] == SXBStatusUnavailable && e);
    CHECK(![store exportArchiveWithError:&e] && e);
    removePath(state);
    NSDictionary *sparse = roundTrip(store,home);
    checkExportNames(tmp,store,sparse);
    for (NSUInteger i=0; i<9; i++) {
        CHECK([sparse[@"targets"][i][@"kind"] isEqual:(i==0 || i==3 ? @"file" : @"absent")]);
        NSString *p = join(home,paths[i]);
        if ([p hasSuffix:@".plist"]) put(p,pref(@"new"));
        else { dir(join(p,@"icons/empty")); put(join(p,@"icons/test.bin"),pref(@"icon")); }
    }
    NSDictionary *full = roundTrip(store,home);
    CHECK([store restoreArchive:sparse error:&e] && !e);
    CHECK([roundTrip(store,home)[@"targets"] isEqual:sparse[@"targets"]]);
    NSDictionary *pointer = SXBDecode(bytesAt(join(state,@"latest.plist")),NULL);
    NSString *snapshot = join(join(state,@"Safety"),pointer[@"file"]);
    CHECK([SXBDecode(bytesAt(snapshot),NULL)[@"targets"] isEqual:full[@"targets"]]);
    CHECK([store restoreArchive:full error:&e] && !e);
    CHECK([roundTrip(store,home)[@"targets"] isEqual:full[@"targets"]]);
    CHECK([NSFileManager.defaultManager fileExistsAtPath:join(join(home,paths[7]),@"icons/empty")]);
    failIncoming = YES;
    CHECK(![store restoreArchive:sparse error:&e] && !failIncoming && e.code == SXBStoreErrorRestoreRolledBack);
    CHECK([store restoreStatusWithError:&e] == SXBStatusClear && !e);
    CHECK([roundTrip(store,home)[@"targets"] isEqual:full[@"targets"]]);
    failIncoming = failRollback = YES;
    CHECK(![store restoreArchive:sparse error:&e] && !failIncoming && !failRollback && e.code == SXBStoreErrorRollbackIncomplete);
    SXBStore *next = [SXBStore new];
    CHECK([next restoreStatusWithError:&e] == SXBStatusInterrupted && !e);
    CHECK(![next exportArchiveWithError:&e] && e.code == SXBStoreErrorInterrupted);
    CHECK(![next restoreArchive:sparse error:&e] && e.code == SXBStoreErrorInterrupted);
    CHECK([next recoverInterruptedRestoreWithError:&e] && !e);
    CHECK([roundTrip(next,home)[@"targets"] isEqual:full[@"targets"]]);
    NSString *journal = join(state,@"pending.plist"); put(journal,pref(@"malformed"));
    CHECK(!chmod(journal.fileSystemRepresentation,0600));
    CHECK([next restoreStatusWithError:&e] == SXBStatusUnavailable && e);
    CHECK(![next recoverInterruptedRestoreWithError:&e]); removePath(journal);
    NSString *alias = join(join(home,paths[5]),@"alias"); linkPath(alias,invalid);
    CHECK(![next exportArchiveWithError:&e] && e); removePath(alias);
    CHECK([roundTrip(next,home)[@"targets"] isEqual:full[@"targets"]]);
    // Changing the peer after discovery must not redirect any operation.
    NSString *save = join(peer,@"previous");
    CHECK(!rename(home.fileSystemRepresentation,save.fileSystemRepresentation)); dir(home);
    CHECK([next restoreStatusWithError:&e] == SXBStatusUnavailable && e);
    CHECK(![next restoreArchive:full error:&e] && e);
    CHECK(![NSFileManager.defaultManager fileExistsAtPath:state]);
    removePath(tmp);
    printf("SYSTEMX_STORE_NATIVE_PASS checks=%u dual-root sparse full safety rollback interrupted denied\n",checks);
 }
 return 0;
}
