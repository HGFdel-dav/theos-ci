#import "CLXIBackupController.h"
#import "CLXIStore.h"
#import <Preferences/PSSpecifier.h>
#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <fcntl.h>
#import <unistd.h>
#import <errno.h>
#import <sys/stat.h>

static dispatch_queue_t CLXIQueue(void) {
    static dispatch_queue_t q;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ q=dispatch_queue_create("com.wkk.copylogx.settings.io", DISPATCH_QUEUE_SERIAL); });
    return q;
}
static NSString *const CLXIPrefix=@"CopylogX-设置备份-";
static NSData *CLXISelectedFile(NSURL *url) {
    if (!url.isFileURL || ![url.pathExtension.lowercaseString isEqual:@"plist"] ||
        (![url.lastPathComponent hasPrefix:CLXIPrefix] &&
         ![url.lastPathComponent isEqual:@"com.wkk.copylogx.preferences.plist"])) return nil;
    int fd=open(url.fileSystemRepresentation,O_RDONLY|O_NONBLOCK|O_CLOEXEC|O_NOFOLLOW);
    if (fd<0) return nil;
    @try {
        struct stat a,b;
        if (fstat(fd,&a) || !S_ISREG(a.st_mode) || a.st_size<1 || a.st_size>1048576) return nil;
        NSMutableData *data=[NSMutableData dataWithLength:(NSUInteger)a.st_size];
        NSUInteger pos=0;
        while (pos<data.length) {
            ssize_t n=read(fd,(char *)data.mutableBytes+pos,data.length-pos);
            if (n<0 && errno==EINTR) continue;
            if (n<=0) return nil;
            pos+=(NSUInteger)n;
        }
        if (fstat(fd,&b) || b.st_size!=a.st_size || b.st_mtimespec.tv_sec!=a.st_mtimespec.tv_sec ||
            b.st_mtimespec.tv_nsec!=a.st_mtimespec.tv_nsec) return nil;
        return data.copy;
    } @finally { close(fd); }
}

// Only the temporary copy owned by this export is eligible for deletion.
@interface CLXIExportCopy : NSObject
@property(nonatomic,strong) NSURL *url;
@end
@implementation CLXIExportCopy
- (void)dealloc { if (_url) unlink(_url.fileSystemRepresentation); }
@end
static CLXIExportCopy *CLXIStage(NSData *data) {
    if (!data.length) return nil;
    NSDateFormatter *fmt=[NSDateFormatter new];
    fmt.locale=[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    fmt.timeZone=NSTimeZone.localTimeZone;
    fmt.dateFormat=@"yyyy-MM-dd_HH-mm-ss";
    NSString *stamp=[fmt stringFromDate:NSDate.date];
    for (int i=1;i<=100;i++) {
        NSString *suffix=i==1 ? @"" : [NSString stringWithFormat:@"-%d",i];
        NSString *file=[NSString stringWithFormat:@"%@%@%@.plist",CLXIPrefix,stamp,suffix];
        NSURL *url=[NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:file];
        int fd=open(url.fileSystemRepresentation,O_CREAT|O_WRONLY|O_EXCL|O_NOFOLLOW|O_CLOEXEC,0600);
        if (fd<0) { if (errno==EEXIST) continue; return nil; }
        CLXIExportCopy *copy=[CLXIExportCopy new]; copy.url=url;
        NSUInteger pos=0;
        while (pos<data.length) {
            ssize_t n=write(fd,(const char *)data.bytes+pos,data.length-pos);
            if (n<0 && errno==EINTR) continue;
            if (n<=0) break;
            pos+=(NSUInteger)n;
        }
        BOOL ok=pos==data.length && fsync(fd)==0;
        if (close(fd)!=0 || !ok || ![data isEqualToData:CLXISelectedFile(url)]) return nil;
        return copy;
    }
    return nil;
}

@interface CLXIBackupController () <UIDocumentPickerDelegate>
@property(nonatomic,weak) UIDocumentPickerViewController *clxiPicker;
@property(nonatomic,strong) CLXIExportCopy *clxiStaged;
@property(nonatomic) BOOL clxiBusy;
@property(nonatomic) BOOL clxiExporting;
@end
@implementation CLXIBackupController
- (NSArray *)specifiers {
    if (!_specifiers) {
        PSSpecifier *group=[PSSpecifier emptyGroupSpecifier];
        [group setProperty:@"只备份 CopylogX 设置。请保管好 .plist 文件，不要更改文件名前缀。" forKey:@"footerText"];
        NSMutableArray *rows=[NSMutableArray arrayWithObject:group];
        NSArray *labels=@[@"导出设置",@"恢复设置"];
        SEL actions[]={@selector(clxiExport:),@selector(clxiImport:)};
        for (NSUInteger i=0;i<labels.count;i++) {
            PSSpecifier *s=[PSSpecifier preferenceSpecifierNamed:labels[i] target:self set:NULL get:NULL detail:Nil cell:PSButtonCell edit:Nil];
            s.buttonAction=actions[i];
            [rows addObject:s];
        }
        _specifiers=rows;
    }
    return _specifiers;
}
- (BOOL)clxiReady {
    return !self.clxiBusy && !self.clxiPicker && !self.presentedViewController && self.viewIfLoaded.window;
}
- (void)clxiShow:(UIViewController *)vc attempts:(NSUInteger)remaining {
    if (!self.viewIfLoaded.window || self.isMovingFromParentViewController) return;
    if (!self.presentedViewController) { [self presentViewController:vc animated:YES completion:nil]; return; }
    if (!remaining) return;
    __weak typeof(self) weak=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,50*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        [weak clxiShow:vc attempts:remaining-1];
    });
}
- (void)clxiMessage:(NSString *)title text:(NSString *)text {
    UIAlertController *a=[UIAlertController alertControllerWithTitle:title message:text preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self clxiShow:a attempts:30];
}
- (void)clxiPick:(CLXIExportCopy *)staged {
    if (![self clxiReady]) return;
    UIDocumentPickerViewController *picker=staged ?
        [[UIDocumentPickerViewController alloc] initForExportingURLs:@[staged.url] asCopy:YES] :
        [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeData] asCopy:YES];
    if (!picker) { [self clxiMessage:@"无法打开文件选择器" text:@"原设置未更改。"] ; return; }
    self.clxiStaged=staged; self.clxiExporting=staged!=nil;
    self.clxiPicker=picker; picker.delegate=self;
    [self presentViewController:picker animated:YES completion:nil];
}
- (void)clxiExport:(__unused PSSpecifier *)sender {
    if (![self clxiReady]) return;
    self.clxiBusy=YES;
    dispatch_async(CLXIQueue(),^{
        NSError *error=nil;
        CLXIExportCopy *copy=CLXIStage(CLXIExportPlist(&error));
        dispatch_async(dispatch_get_main_queue(),^{
            self.clxiBusy=NO;
            if (!copy) [self clxiMessage:@"导出失败" text:error.localizedDescription ?: @"无法暂存设置文件。"];
            else [self clxiPick:copy];
        });
    });
}
- (void)clxiImport:(__unused PSSpecifier *)sender { [self clxiPick:nil]; }
- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)picker {
    if (self.clxiPicker!=picker) return;
    self.clxiPicker=nil; self.clxiStaged=nil; self.clxiExporting=NO;
}
- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (self.clxiPicker!=picker) return;
    BOOL exporting=self.clxiExporting;
    [self documentPickerWasCancelled:picker];
    if (exporting || urls.count!=1 || self.clxiBusy) return;
    self.clxiBusy=YES;
    NSURL *url=urls.firstObject;
    dispatch_async(CLXIQueue(),^{
        BOOL scoped=[url startAccessingSecurityScopedResource];
        NSData *data=CLXISelectedFile(url);
        if (scoped) [url stopAccessingSecurityScopedResource];
        NSDictionary *values=CLXIParsePlist(data);
        dispatch_async(dispatch_get_main_queue(),^{
            self.clxiBusy=NO;
            if (!values) [self clxiMessage:@"没有更改设置" text:@"请选择 CopylogX 导出的有效 .plist 文件。"];
            else [self clxiConfirm:values];
        });
    });
}
- (void)clxiConfirm:(NSDictionary *)values {
    NSString *msg=[NSString stringWithFormat:@"将恢复 %lu 项设置，保留文件中没有的选项，不调低已有记录上限。",(unsigned long)values.count];
    UIAlertController *a=[UIAlertController alertControllerWithTitle:@"恢复 CopylogX 设置？" message:msg preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weak=self;
    [a addAction:[UIAlertAction actionWithTitle:@"恢复" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action){
        [weak clxiApplyConfirmed:values];
    }]];
    [self clxiShow:a attempts:30];
}
- (void)clxiApplyConfirmed:(NSDictionary *)values {
    if (self.clxiBusy || !self.viewIfLoaded.window) return;
    self.clxiBusy=YES;
    dispatch_async(CLXIQueue(),^{
        BOOL restart=NO;
        NSError *error=nil;
        NSDictionary *saved=CLXICommitSettings(values,&restart,&error);
        BOOL verified=saved && CLXIReadbackMatches(saved);
        if (verified) {
            for (NSString *name in @[@"com.wkk.copylogx.preferences.reload", @"com.wkk.copylogx.preferences.clipboard.reload",
                    @"com.wkk.copylogx.preferences.panel.reload", @"com.wkk.copylogx.preferences.activation.reload",
                    @"com.wkk.copylogx.preferences.paste-tips.reload"]) {
                CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),(__bridge CFStringRef)name,NULL,NULL,true);
            }
        }
        dispatch_async(dispatch_get_main_queue(),^{
            self.clxiBusy=NO;
            if (!verified) {
                [self clxiMessage:@"未能确认恢复结果" text:error.localizedDescription ?: @"请返回核对设置，暂勿重复导入。"];
                return;
            }
            PSViewController *parent=self.parentController;
            if ([parent isKindOfClass:PSListController.class] && [NSStringFromClass(parent.class) isEqual:@"CopylogXRootListController"])
                [(PSListController *)parent reloadSpecifiers];
            NSMutableString *message=[@"设置已保存并读回核对，已发送刷新通知。" mutableCopy];
            if (values[@"MaximumHistoryCount"] && ![saved[@"MaximumHistoryCount"] isEqual:values[@"MaximumHistoryCount"]])
                [message appendString:@"\n已保留较高的记录上限。"];
            if (restart) [message appendString:@"\n精细化剪贴板开关已变更，需要稍后手动注销才能完全生效。"];
            [self clxiMessage:@"设置已保存" text:message];
        });
    });
}
@end
