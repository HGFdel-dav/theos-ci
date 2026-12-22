#import "SXBBackupController.h"
#import "SXBStore.h"
#import <Preferences/PSSpecifier.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <CoreFoundation/CoreFoundation.h>

@interface SXBBackupController ()
@property(nonatomic,strong) SXBStore *sxbStore;
@property(nonatomic) BOOL sxbBusy;
@property(nonatomic) BOOL sxbNotVisible;
@property(nonatomic,strong) NSDictionary *sxbPendingArchive;
@property(nonatomic,weak) UIDocumentPickerViewController *sxbPicker;
@property(nonatomic) BOOL sxbIsExport;
@property(nonatomic,strong) dispatch_queue_t sxbIO;
@end

@implementation SXBBackupController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"备份与恢复";
    self.sxbIO = dispatch_queue_create("com.wkk.systembox.backup.io", DISPATCH_QUEUE_SERIAL);
    self.sxbStore = [SXBStore new];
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
        PSSpecifier *group = [PSSpecifier emptyGroupSpecifier];
        [group setProperty:@"备份文件未加密，请妥善保管。" forKey:@"footerText"];
        NSMutableArray *items = [NSMutableArray arrayWithObject:group];
        NSArray *titles = @[@"导出全部设置", @"从文件恢复"];
        SEL actions[] = {@selector(sxbExport:), @selector(sxbImport:)};
        for (NSUInteger i = 0; i < titles.count; i++) {
            PSSpecifier *s = [PSSpecifier preferenceSpecifierNamed:titles[i] target:self set:NULL get:NULL detail:Nil cell:PSButtonCell edit:Nil];
            s.buttonAction = actions[i];
            s.identifier = [NSString stringWithFormat:@"sxb.action.%lu", (unsigned long)i];
            [items addObject:s];
        }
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
    return !self.sxbBusy && !self.sxbNotVisible && !self.sxbPicker;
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
- (void)sxbChoose:(NSURL *)exportURL {
    if (![self sxbReady]) return;
    UIDocumentPickerViewController *picker = exportURL ?
        [[UIDocumentPickerViewController alloc] initForExportingURLs:@[exportURL] asCopy:YES] :
        [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeData] asCopy:YES];
    picker.allowsMultipleSelection = NO;
    picker.shouldShowFileExtensions = YES;
    self.sxbIsExport = exportURL != nil;
    self.sxbPicker = picker;
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}
- (void)sxbStartExport:(BOOL)exporting {
    if (![self sxbReady]) return;
    self.sxbPendingArchive = nil;
    [self sxbSetBusy:YES];
    dispatch_async(self.sxbIO, ^{
        NSError *error = nil;
        SXBRestoreStatus status = [self.sxbStore restoreStatusWithError:&error];
        NSURL *url = nil;
        if (status == SXBStatusClear && exporting) url = [self.sxbStore exportArchiveWithError:&error];
        dispatch_async(dispatch_get_main_queue(), ^{
            [self sxbSetBusy:NO];
            if (self.sxbNotVisible) return;
            if (status == SXBStatusInterrupted) [self sxbAskRecovery];
            else if (status != SXBStatusClear || (exporting && !url))
                [self sxbMessage:exporting ? @"导出失败" : @"无法读取恢复状态"
                            text:error.localizedDescription ?: @"请检查储存空间和目录权限。"];
            else [self sxbChoose:url];
        });
    });
}
- (void)sxbExport:(PSSpecifier *)specifier { (void)specifier; [self sxbStartExport:YES]; }
- (void)sxbImport:(PSSpecifier *)specifier { (void)specifier; [self sxbStartExport:NO]; }
- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    if (controller != self.sxbPicker) return;
    self.sxbPicker = nil;
    self.sxbPendingArchive = nil;
    self.sxbIsExport = NO;
}
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (controller != self.sxbPicker) return;
    BOOL exported = self.sxbIsExport;
    self.sxbPicker = nil;
    self.sxbIsExport = NO;
    if (urls.count != 1 || self.sxbNotVisible) return;
    void (^done)(void) = ^{
        if (![self sxbReady]) return;
        if (exported) [self sxbMessage:@"已导出" text:@"备份已存到所选位置。"];
        else [self sxbLoadArchiveURL:urls.firstObject];
    };
    if (controller.isBeingDismissed && controller.transitionCoordinator) {
        BOOL queued = [controller.transitionCoordinator animateAlongsideTransition:nil
            completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
                if (!context.isCancelled) done();
            }];
        if (queued) return;
    }
    if (controller.presentingViewController) [controller dismissViewControllerAnimated:YES completion:done];
    else dispatch_async(dispatch_get_main_queue(),done);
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
            NSString *message = [NSString stringWithFormat:@"%@\n\n将先保存当前设置，再用备份覆盖。备份中缺少的项目也会被移除。", [SXBStore summaryForArchive:archive]];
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
            if (!ok && error.code == SXBStoreErrorRestoreRolledBack && [error.domain isEqual:SXBStoreErrorDomain]) [self sxbNotify];
            if (ok) {
                [self sxbNotify];
                [self sxbMessage:@"设置文件已恢复" text:@"已核对恢复的文件。部分设置需重新打开页面或 App 才能看到变化。"];
            } else [self sxbMessage:@"恢复未完成" text:error.localizedDescription ?: @"请勿连续导入；请保留安全备份并先核对是否有未完成的操作。"];
        });
    });
}
- (void)sxbAskRecovery {
    if (![self sxbReady]) return;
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
