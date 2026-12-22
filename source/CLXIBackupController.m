#import "CLXIBackupController.h"
#import "CLXIService.h"
#import "CLXIStore.h"
#import <Preferences/PSSpecifier.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <UIKit/UIKit.h>

#import <objc/runtime.h>

// Bind cleanup to this exact export picker, even if the modal is never shown.
static char CLXExportKey;
@interface CLXExportLease : NSObject
@property(nonatomic,strong) NSURL *temporaryURL;
@end
@implementation CLXExportLease
- (void)dealloc {
    if (_temporaryURL) [NSFileManager.defaultManager removeItemAtURL:_temporaryURL error:NULL];
}
@end

@interface CLXIBackupController () <UIDocumentPickerDelegate>
@property(nonatomic, copy) NSDictionary *clx_backup_pendingRestorePayload;
@property(nonatomic, assign) BOOL clx_busy;
@end

@implementation CLXIBackupController

- (void)clxi_present:(UIViewController *)next {
    __weak typeof(self) ws = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        typeof(self) page = ws;
        if (!page || !page.isViewLoaded || !page.view.window) return;
        UIViewController *leaving = page.presentedViewController;
        if (leaving.isBeingDismissed && leaving.transitionCoordinator) {
            BOOL scheduled = [leaving.transitionCoordinator animateAlongsideTransition:nil
                completion:^(id<UIViewControllerTransitionCoordinatorContext> ctx) {
                    if (!ctx.isCancelled) [ws clxi_present:next];
                }];
            if (scheduled) return;
        }
        if (!page.presentedViewController) [page presentViewController:next animated:YES completion:nil];
    });
}

- (NSMutableArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [[self loadSpecifiersFromPlistName:@"Root" target:self
                    bundle:[NSBundle bundleForClass:CLXIBackupController.class]] mutableCopy];
        if (!_specifiers.count) _specifiers = [NSMutableArray arrayWithObject:
            [PSSpecifier groupSpecifierWithName:@"备份页面资源缺失，请检查安装。"]];
    }
    return _specifiers;
}

- (void)clx_backup_showMessage:(NSString *)message title:(NSString *)title {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
        message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
    [self clxi_present:alert];
}

- (void)clx_backup_exportSettings {
    if (self.clx_busy || self.presentedViewController) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"加密导出设置"
        message:@"设置备份只包含 CopylogX 的偏好设置，不会触碰已有粘贴内容和收藏内容，也不会复制图片或文件。请设置一个备份密码；忘记密码后无法恢复。"
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"备份密码（至少 8 个字符）";
        field.secureTextEntry = YES;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.returnKeyType = UIReturnKeyNext;
    }];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"再次输入备份密码";
        field.secureTextEntry = YES;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.returnKeyType = UIReturnKeyDone;
    }];
    __weak UIAlertController *input = alert;
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"加密并导出" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        NSString *password = input.textFields.firstObject.text ?: @"";
        NSString *confirmation = input.textFields.lastObject.text ?: @"";
        if (password.length < 8 || password.length > 128 ||
            ![password isEqualToString:[password stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]] ||
            ![password isEqualToString:confirmation]) {
            [weakSelf clx_backup_showMessage:@"密码至少 8 个字符、最多 128 个字符，不能含首尾空白，并且两次输入必须相同。" title:@"密码无效"];
            return;
        }
        NSError *error = nil;
        NSData *backup = [CLXIService clx_backup_encryptedBackupWithPassword:password error:&error];
        if (!backup) {
            [weakSelf clx_backup_showMessage:error.localizedDescription ?: @"无法创建加密备份。" title:@"导出失败"];
            return;
        }
        NSURL *temporaryURL = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat:@"CopylogX-Settings-%@.clxbackup", NSUUID.UUID.UUIDString]]];
        NSError *writeError = nil;
        if (![backup writeToURL:temporaryURL options:NSDataWritingAtomic | NSDataWritingFileProtectionComplete error:&writeError]) {
            [weakSelf clx_backup_showMessage:writeError.localizedDescription ?: @"加密文件写入失败。" title:@"导出失败"];
            return;
        }
        CLXExportLease *lease = [CLXExportLease new];
        lease.temporaryURL = temporaryURL;
        UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
            initForExportingURLs:@[temporaryURL] asCopy:YES];
        if (!picker) return;
        objc_setAssociatedObject(picker, &CLXExportKey, lease, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        picker.delegate = weakSelf;
        picker.modalPresentationStyle = UIModalPresentationFormSheet;
        [weakSelf clxi_present:picker];
    }]];
    [self clxi_present:alert];
}

- (void)clx_backup_importSettings {
    if (self.clx_busy || self.presentedViewController) return;
    self.clx_backup_pendingRestorePayload = nil;
    if (@available(iOS 14.0, *)) {
        UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
            initForOpeningContentTypes:@[UTTypeData] asCopy:YES];
        picker.delegate = self;
        picker.modalPresentationStyle = UIModalPresentationFormSheet;
        [self presentViewController:picker animated:YES completion:nil];
    } else {
        [self clx_backup_showMessage:@"当前系统版本不支持从文件恢复。" title:@"无法恢复"];
    }
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject;
    if (objc_getAssociatedObject(controller, &CLXExportKey)) {
        objc_setAssociatedObject(controller, &CLXExportKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if (!url) return;
    if (!url.isFileURL || ![url.pathExtension.lowercaseString isEqual:@"clxbackup"]) {
        [self clx_backup_showMessage:@"请选择导出的 .clxbackup 文件。" title:@"不是设置备份"]; return;
    }
    BOOL scoped = [url startAccessingSecurityScopedResource];
    NSError *readError = nil;
    NSDictionary *attributes = [[NSFileManager defaultManager] attributesOfItemAtPath:url.path error:&readError];
    unsigned long long size = [[attributes fileType] isEqual:NSFileTypeRegular] ? [attributes fileSize] : 0;
    NSData *data = (size > 0 && size <= 8 * 1024 * 1024)
        ? [NSData dataWithContentsOfURL:url options:NSDataReadingUncached error:&readError] : nil;
    if (scoped) [url stopAccessingSecurityScopedResource];
    if (!data || data.length == 0 || data.length > 8 * 1024 * 1024) {
        [self clx_backup_showMessage:readError.localizedDescription ?: @"文件为空、无法读取或超过 8 MiB 限制。" title:@"无法打开备份"];
        return;
    }
    [self clx_backup_promptRestorePasswordForData:data];
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    objc_setAssociatedObject(controller, &CLXExportKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (void)clx_backup_promptRestorePasswordForData:(NSData *)data {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"解密设置备份"
        message:@"输入创建备份时使用的密码。密码只在本次恢复中使用，不会保存。"
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"备份密码";
        field.secureTextEntry = YES;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    __weak UIAlertController *input = alert;
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"验证备份" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        NSString *password = input.textFields.firstObject.text ?: @"";
        NSError *error = nil;
        NSDictionary *payload = [CLXIService clx_backup_payloadFromBackupData:data password:password error:&error];
        if (!payload) {
            [weakSelf clx_backup_showMessage:error.localizedDescription ?: @"备份无法验证。" title:@"验证失败"];
            return;
        }
        weakSelf.clx_backup_pendingRestorePayload = payload;
        NSDictionary *preferences = payload[@"preferences"];
        NSString *summary = [NSString stringWithFormat:
            @"已验证 %lu 项 CopylogX 设置。\n\n将恢复备份中的设置，保留备份中没有的新选项。不会读取或写入粘贴记录和收藏。为避免原插件清理旧记录，不会调低当前已保存的记录上限。",
            (unsigned long)preferences.count];
        UIAlertController *confirm = [UIAlertController alertControllerWithTitle:@"确认恢复设置"
            message:summary preferredStyle:UIAlertControllerStyleAlert];
        [confirm addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:^(__unused UIAlertAction *a) {
            weakSelf.clx_backup_pendingRestorePayload = nil;
        }]];
        [confirm addAction:[UIAlertAction actionWithTitle:@"恢复设置" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *a) {
            CLXIBackupController *page = weakSelf;
            NSDictionary *verified = page.clx_backup_pendingRestorePayload;
            weakSelf.clx_backup_pendingRestorePayload = nil;
            if (!page || page.clx_busy || ![verified isEqualToDictionary:payload]) return;
            page.clx_busy = YES;
            NSString *previousPrompt = page.navigationItem.prompt;
            page.navigationItem.prompt = @"正在恢复并核对设置…";
            static dispatch_queue_t worker;
            static dispatch_once_t once;
            dispatch_once(&once, ^{ worker = dispatch_queue_create("com.wkk.copylogx.restore", DISPATCH_QUEUE_SERIAL); });
            dispatch_async(worker, ^{
                NSError *restoreError = nil;
                BOOL restart = NO;
                NSDictionary *result = [CLXIService clx_backup_restorePayload:verified restart:&restart error:&restoreError];
                BOOL ok = result != nil;
                BOOL live = ok && CLXIReadbackMatches(result);
                BOOL kept = preferences[@"MaximumHistoryCount"] && ![result[@"MaximumHistoryCount"] isEqual:preferences[@"MaximumHistoryCount"]];
                dispatch_async(dispatch_get_main_queue(), ^{
                    CLXIBackupController *current = weakSelf;
                    if (!current) return;
                    current.clx_busy = NO;
                    current.navigationItem.prompt = previousPrompt;
                    if (!ok) {
                        [current clx_backup_showMessage:restoreError.localizedDescription ?: @"未能确认设置是否已写入。" title:@"恢复未完成"];
                        return;
                    }
                    PSViewController *parent = current.parentController;
                    if (live && [parent isKindOfClass:PSListController.class] &&
                        [NSStringFromClass(parent.class) isEqualToString:@"CopylogXRootListController"]) {
                        [(PSListController *)parent reloadSpecifiers];
                    }
                    NSString *message = @"设置读回结果发生了变化。请返回 CopylogX 核对，不要重复导入。";
                    if (live) {
                        message = @"已核对保存的设置，并发送刷新通知。";
                        if (kept) message = [message stringByAppendingString:@"\n为保护已有记录，保留了当前较高的记录条数上限。"];
                        if (restart) message = [message stringByAppendingString:@"\n精细化剪贴板的开关已改变。按原插件要求，需稍后手动注销才能完全生效。不会自动注销。"];
                    }
                    [current clx_backup_showMessage:message title:live ? (kept ? @"已恢复其余设置" : @"设置已恢复") : @"设置生效待确认"];
                });
            });
        }]];
        [weakSelf clxi_present:confirm];
    }]];
    [self clxi_present:alert];
}
@end
