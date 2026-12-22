#import "CLXBackupRootListController.h"
#import "CLXBackupSettingsBackupService.h"
#import <Preferences/PSSpecifier.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <UIKit/UIKit.h>

@interface CLXBackupRootListController () <UIDocumentPickerDelegate>
@property(nonatomic, strong) NSURL *clx_backup_pendingExportURL;
@property(nonatomic, copy) NSDictionary *clx_backup_pendingRestorePayload;
@property(nonatomic, assign) BOOL clx_backup_exporting;
@end

@implementation CLXBackupRootListController

- (NSMutableArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [[self loadSpecifiersFromPlistName:@"CLXBackupRoot" target:self] mutableCopy];
    }
    return _specifiers;
}

- (void)clx_backup_showMessage:(NSString *)message title:(NSString *)title {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
        message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)clx_backup_exportSettings {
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
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"加密并导出" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        NSString *password = alert.textFields.firstObject.text ?: @"";
        NSString *confirmation = alert.textFields.lastObject.text ?: @"";
        if (password.length < 8 || password.length > 128 ||
            ![password isEqualToString:[password stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]] ||
            ![password isEqualToString:confirmation]) {
            [weakSelf clx_backup_showMessage:@"密码至少 8 个字符、最多 128 个字符，不能含首尾空白，并且两次输入必须相同。" title:@"密码无效"];
            return;
        }
        NSError *error = nil;
        NSData *backup = [CLXBackupSettingsBackupService clx_backup_encryptedBackupWithPassword:password error:&error];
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
        weakSelf.clx_backup_pendingExportURL = temporaryURL;
        weakSelf.clx_backup_exporting = YES;
        UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
            initForExportingURLs:@[temporaryURL] asCopy:YES];
        picker.delegate = weakSelf;
        picker.modalPresentationStyle = UIModalPresentationFormSheet;
        [weakSelf presentViewController:picker animated:YES completion:nil];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)clx_backup_importSettings {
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
    if (self.clx_backup_exporting) {
        if (self.clx_backup_pendingExportURL) [[NSFileManager defaultManager] removeItemAtURL:self.clx_backup_pendingExportURL error:nil];
        self.clx_backup_pendingExportURL = nil;
        self.clx_backup_exporting = NO;
        return;
    }
    if (!url) return;
    BOOL scoped = [url startAccessingSecurityScopedResource];
    NSError *readError = nil;
    NSDictionary *attributes = [[NSFileManager defaultManager] attributesOfItemAtPath:url.path error:&readError];
    unsigned long long size = [attributes fileSize];
    NSData *data = (size > 0 && size <= 8 * 1024 * 1024)
        ? [NSData dataWithContentsOfURL:url options:NSDataReadingMappedIfSafe error:&readError] : nil;
    if (scoped) [url stopAccessingSecurityScopedResource];
    if (!data || data.length == 0 || data.length > 8 * 1024 * 1024) {
        [self clx_backup_showMessage:readError.localizedDescription ?: @"文件为空、无法读取或超过 8 MiB 限制。" title:@"无法打开备份"];
        return;
    }
    [self clx_backup_promptRestorePasswordForData:data];
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    if (self.clx_backup_exporting) {
        if (self.clx_backup_pendingExportURL) [[NSFileManager defaultManager] removeItemAtURL:self.clx_backup_pendingExportURL error:nil];
        self.clx_backup_pendingExportURL = nil;
        self.clx_backup_exporting = NO;
    }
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
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"验证备份" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        NSString *password = alert.textFields.firstObject.text ?: @"";
        NSError *error = nil;
        NSDictionary *payload = [CLXBackupSettingsBackupService clx_backup_payloadFromBackupData:data password:password error:&error];
        if (!payload) {
            [weakSelf clx_backup_showMessage:error.localizedDescription ?: @"备份无法验证。" title:@"验证失败"];
            return;
        }
        weakSelf.clx_backup_pendingRestorePayload = payload;
        NSDictionary *preferences = payload[@"preferences"];
        NSString *summary = [NSString stringWithFormat:
            @"已验证 CopylogX 设置备份。\n设置项：%lu 项\n\n确认后将恢复备份里的偏好设置；当前版本新增、但备份中没有的键会保留。已有粘贴内容和收藏内容完全不改动。",
            (unsigned long)preferences.count];
        UIAlertController *confirm = [UIAlertController alertControllerWithTitle:@"确认恢复设置"
            message:summary preferredStyle:UIAlertControllerStyleAlert];
        [confirm addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:^(__unused UIAlertAction *a) {
            weakSelf.clx_backup_pendingRestorePayload = nil;
        }]];
        [confirm addAction:[UIAlertAction actionWithTitle:@"恢复设置" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *a) {
            NSError *restoreError = nil;
            BOOL ok = [CLXBackupSettingsBackupService clx_backup_restorePayload:weakSelf.clx_backup_pendingRestorePayload error:&restoreError];
            weakSelf.clx_backup_pendingRestorePayload = nil;
            [weakSelf clx_backup_showMessage:ok ? @"设置已写入并完成读回校验。CopylogX 已收到刷新通知；仍在运行的界面是否即时更新需以设备实测确认。" : (restoreError.localizedDescription ?: @"恢复失败，未确认设置已更改。")
                title:ok ? @"恢复完成" : @"恢复失败"];
        }]];
        [weakSelf presentViewController:confirm animated:YES completion:nil];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
@end
