#import "SXBBackupController.h"
#import "SXBPaths.h"
#import "SXBStore.h"
#import <Preferences/PSSpecifier.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <CoreFoundation/CoreFoundation.h>

@interface SXBBackupController ()
@property(nonatomic,strong) SXBStore *sxbStore;
@property(nonatomic,strong) NSError *sxbInitError;
@property(nonatomic) BOOL sxbBusy;
@property(nonatomic) BOOL sxbNotVisible;
@property(nonatomic,strong) NSDictionary *sxbPendingArchive;
@property(nonatomic,strong) NSURL *sxbPresentedExport;
@property(nonatomic,strong) dispatch_queue_t sxbIO;
@end

@implementation SXBBackupController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"备份与恢复";
    self.sxbIO = dispatch_queue_create("com.wkk.systembox.backup.io", DISPATCH_QUEUE_SERIAL);
    NSError *error = nil;
    NSString *root = SXBResolveRoot(&error);
    if (root) self.sxbStore = [[SXBStore alloc] initWithMobileRoot:[root stringByAppendingPathComponent:@"var/mobile"]];
    self.sxbInitError = error;
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    self.sxbNotVisible = NO;
}
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    self.sxbNotVisible = (self.navigationController == nil || self.isMovingFromParentViewController);
}
- (NSArray *)specifiers {
    if (!_specifiers) {
        PSSpecifier *group = [PSSpecifier groupSpecifierWithName:@"SystemX 全部设置"];
        [group setProperty:@"包含普通设置、图标排序、自定义配置和必要素材。备份未加密，请妥善保存；不含插件程序或其他插件数据。恢复会覆盖当前配置，备份中不存在的项目也会恢复为不存在。" forKey:@"footerText"];
        NSMutableArray *items = [NSMutableArray arrayWithObject:group];
        NSArray *titles = @[@"导出全部设置", @"从文件恢复", @"导出恢复前的安全备份", @"恢复上次未完成的操作"];
        SEL actions[] = {@selector(sxbExport:), @selector(sxbImport:), @selector(sxbExportSafety:), @selector(sxbRecover:)};
        for (NSUInteger i = 0; i < titles.count; i++) {
            PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:titles[i] target:self set:NULL get:NULL detail:Nil cell:PSButtonCell edit:Nil];
            s.buttonAction = actions[i];
            s.identifier = [NSString stringWithFormat:@"sxb.action.%lu", (unsigned long)i];
            [items addObject:s];
        }
        PSSpecifier *note = [PSSpecifier emptyGroupSpecifier];
        [note setProperty:@"导入前检查文件并再次确认；修改前自动保存当前快照。成功后发送原插件刷新通知，部分设置可能仍需重新打开相关页面或 App。不会自动注销或重启。文件上限 64 MiB，单个素材 16 MiB，最多 2048 个文件。" forKey:@"footerText"];
        [items addObject:note];
        _specifiers = items;
    }
    return _specifiers;
}
- (void)sxbMessage:(NSString *)title text:(NSString *)text {
    if (self.sxbNotVisible) return;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:text preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}
- (BOOL)sxbReady {
    if (self.sxbBusy) return NO;
    if (!self.sxbStore) {
        [self sxbMessage:@"暂时无法操作" text:self.sxbInitError.localizedDescription ?: @"未能确认当前越狱隐根，未读写任何设置。"];
        return NO;
    }
    return YES;
}
- (void)sxbSetBusy:(BOOL)busy {
    self.sxbBusy = busy;
    self.view.userInteractionEnabled = !busy;
    self.navigationItem.hidesBackButton = busy;
    if (busy) {
        UIActivityIndicatorView *indicator = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        [indicator startAnimating];
        self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithCustomView:indicator];
    } else self.navigationItem.rightBarButtonItem = nil;
}
- (void)sxbShare:(NSURL *)url {
    if (self.sxbNotVisible) return;
    self.sxbPresentedExport = url;
    UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
    UIPopoverPresentationController *popover = share.popoverPresentationController;
    popover.sourceView = self.view;
    popover.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds), 60, 1, 1);
    share.completionWithItemsHandler = ^(UIActivityType type, BOOL completed, NSArray *returned, NSError *error) {
        // Cancellation never alters settings. A private bounded archive stays available.
        (void)type; (void)completed; (void)returned; (void)error;
    };
    [self presentViewController:share animated:YES completion:nil];
}
- (void)sxbExport:(PSSpecifier *)specifier {
    (void)specifier;
    if (![self sxbReady]) return;
    [self sxbSetBusy:YES];
    dispatch_async(self.sxbIO, ^{
        NSError *error = nil;
        NSURL *url = [self.sxbStore exportArchiveWithError:&error];
        dispatch_async(dispatch_get_main_queue(), ^{
            [self sxbSetBusy:NO];
            if (url) [self sxbShare:url];
            else [self sxbMessage:@"备份失败" text:error.localizedDescription ?: @"未生成完整备份文件，原设置没有更改。"];
        });
    });
}
- (void)sxbImport:(PSSpecifier *)specifier {
    (void)specifier;
    if (![self sxbReady]) return;
    if ([self.sxbStore hasInterruptedRestore]) {
        [self sxbMessage:@"有未完成的恢复" text:@"请先使用“恢复上次未完成的操作”，回退并核对原设置，再导入新文件。"];
        return;
    }
    self.sxbPendingArchive = nil;
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeData] asCopy:YES];
    picker.allowsMultipleSelection = NO;
    picker.shouldShowFileExtensions = YES;
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}
- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    self.sxbPendingArchive = nil;
    [controller dismissViewControllerAnimated:YES completion:nil];
}
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (urls.count != 1 || ![self sxbReady]) {
        [controller dismissViewControllerAnimated:YES completion:nil];
        return;
    }
    NSURL *url = urls.firstObject;
    [controller dismissViewControllerAnimated:YES completion:^{ [self sxbLoadArchiveURL:url]; }];
}
- (void)sxbLoadArchiveURL:(NSURL *)url {
    if (![self sxbReady] || self.sxbNotVisible) return;
    [self sxbSetBusy:YES];
    dispatch_async(self.sxbIO, ^{
        BOOL scoped = [url startAccessingSecurityScopedResource];
        __block NSError *error = nil;
        __block NSDictionary *archive = nil;
        NSFileCoordinator *coordinator = [[NSFileCoordinator alloc] initWithFilePresenter:nil];
        [coordinator coordinateReadingItemAtURL:url options:0 error:&error byAccessor:^(NSURL *readURL) {
            archive = [self.sxbStore readArchiveAtURL:readURL error:&error];
        }];
        if (scoped) [url stopAccessingSecurityScopedResource];
        dispatch_async(dispatch_get_main_queue(), ^{
            [self sxbSetBusy:NO];
            if (!archive) {
                [self sxbMessage:@"不能导入此文件" text:error.localizedDescription ?: @"文件格式或内容不受支持，原设置没有更改。"];
                return;
            }
            if (self.sxbNotVisible) return;
            self.sxbPendingArchive = archive;
            NSString *message = [NSString stringWithFormat:@"%@\n\n将覆盖 SystemX 当前全部配置和必要素材。先自动保存当前安全备份；失败时尝试回退并核对。不会自动注销或重启。", [SXBStore summaryForArchive:archive]];
            UIAlertController *a = [UIAlertController alertControllerWithTitle:@"确认恢复？" message:message preferredStyle:UIAlertControllerStyleAlert];
            [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:^(UIAlertAction *action) {
                (void)action; self.sxbPendingArchive = nil;
            }]];
            [a addAction:[UIAlertAction actionWithTitle:@"恢复设置" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
                (void)action;
                NSDictionary *validated = self.sxbPendingArchive;
                self.sxbPendingArchive = nil;
                if (validated) [self sxbApply:validated];
            }]];
            [self presentViewController:a animated:YES completion:nil];
        });
    });
}
- (void)sxbNotify {
    // Publish only after target readback. This does not prove each running feature refreshed.
    CFNotificationCenterRef center = CFNotificationCenterGetDarwinNotifyCenter();
    for (NSString *name in @[@"com.wkk.systembox.prefschanged", @"com.wkk.systembox.changeDesktopBadge", @"com.wkk.systembox.changeDesktopIcons"]) {
        CFNotificationCenterPostNotification(center, (__bridge CFStringRef)name, NULL, NULL, YES);
    }
    [self reloadSpecifiers];
}
- (void)sxbApply:(NSDictionary *)archive {
    if (![self sxbReady]) return;
    [self sxbSetBusy:YES];
    dispatch_async(self.sxbIO, ^{
        NSError *error = nil;
        BOOL ok = [self.sxbStore restoreArchive:archive error:&error];
        dispatch_async(dispatch_get_main_queue(), ^{
            [self sxbSetBusy:NO];
            if (ok) {
                [self sxbNotify];
                [self sxbMessage:@"设置文件已恢复" text:@"已保存并读回核对，已发送刷新通知；恢复前的快照可单独导出。请返回原页面查看，部分功能可能需要重新打开相关 App。此提示不代表全部运行效果已验证，不会自动注销或重启。"];
            } else [self sxbMessage:@"恢复未完成" text:error.localizedDescription ?: @"请勿连续导入；请保留安全备份并先核对是否有未完成的操作。"];
        });
    });
}
- (void)sxbExportSafety:(PSSpecifier *)specifier {
    (void)specifier;
    if (![self sxbReady]) return;
    [self sxbSetBusy:YES];
    dispatch_async(self.sxbIO, ^{
        NSURL *url = [self.sxbStore latestSafetyArchiveURL];
        NSError *error = nil;
        NSDictionary *archive = url ? [self.sxbStore readArchiveAtURL:url error:&error] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            [self sxbSetBusy:NO];
            if (archive) [self sxbShare:url];
            else [self sxbMessage:@"没有可导出的安全备份" text:error.localizedDescription ?: @"完成首次恢复前，不会生成这份快照。"];
        });
    });
}
- (void)sxbRecover:(PSSpecifier *)specifier {
    (void)specifier;
    if (![self sxbReady]) return;
    if (![self.sxbStore hasInterruptedRestore]) {
        [self sxbMessage:@"没有未完成的操作" text:@"当前没有等待回退的恢复记录，未更改任何设置。"];
        return;
    }
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"回退未完成的恢复？" message:@"将使用该次操作前保存的安全快照，还原并读回核对 SystemX 设置。若你后来又修改过设置，这些修改也会被覆盖。" preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"确认回退" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        (void)action;
        [self sxbSetBusy:YES];
        dispatch_async(self.sxbIO, ^{
            NSError *error = nil;
            BOOL ok = [self.sxbStore recoverInterruptedRestoreWithError:&error];
            dispatch_async(dispatch_get_main_queue(), ^{
                [self sxbSetBusy:NO];
                if (ok) {
                    [self sxbNotify];
                    [self sxbMessage:@"已回退并核对" text:@"已恢复到该次操作前的设置文件，并发送刷新通知。请返回原页面查看效果。"];
                } else [self sxbMessage:@"回退未完成" text:error.localizedDescription ?: @"恢复记录和安全快照已保留，请停止继续导入。"];
            });
        });
    }]];
    [self presentViewController:a animated:YES completion:nil];
}
@end
