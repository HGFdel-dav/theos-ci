#import "CLXIService.h"
#import <CommonCrypto/CommonCrypto.h>
#import <CommonCrypto/CommonDigest.h>
#import <Security/Security.h>
#import <CoreFoundation/CoreFoundation.h>
#import "CLXIStore.h"

static NSString * const CLXBackupErrorDomain = @"com.wkk.copylogx.backup";
static NSString * const CLXPayloadFormat = @"com.wkk.copylogx.settings-backup";
static NSString * const CLXPreferenceDomain = @"com.wkk.copylogx.preferences";
static const uint32_t CLXBackupVersion = 1;
static const uint32_t CLXPBKDF2Rounds = 240000;
static const NSUInteger CLXMaximumBackupBytes = 8 * 1024 * 1024;
static const NSUInteger CLXMaximumPreferencesBytes = 1024 * 1024;
static const NSUInteger CLXMaximumPayloadBytes = 1024 * 1024;

static NSError *clx_backup_error(NSInteger code, NSString *message) {
    return [NSError errorWithDomain:CLXBackupErrorDomain code:code
                           userInfo:@{NSLocalizedDescriptionKey: message}];
}

static BOOL clx_backup_numberEquals(id value, uint32_t expected) {
    return [value isKindOfClass:NSNumber.class] &&
        CFGetTypeID((__bridge CFTypeRef)value)==CFNumberGetTypeID() &&
        !CFNumberIsFloatType((__bridge CFNumberRef)value) && [value isEqualToNumber:@(expected)];
}

static NSData *clx_backup_keyForPassword(NSString *password, NSData *salt, NSError **error) {
    NSData *passwordData = [password dataUsingEncoding:NSUTF8StringEncoding];
    if (!passwordData.length || passwordData.length > 1024 || salt.length != 16) {
        if (error) *error = clx_backup_error(30, @"备份密码无效。");
        return nil;
    }
    NSMutableData *key = [NSMutableData dataWithLength:64];
    int status = CCKeyDerivationPBKDF(kCCPBKDF2, passwordData.bytes, passwordData.length,
        salt.bytes, salt.length, kCCPRFHmacAlgSHA256, CLXPBKDF2Rounds, key.mutableBytes, key.length);
    if (status != kCCSuccess) {
        if (error) *error = clx_backup_error(31, @"无法生成备份加密密钥。");
        return nil;
    }
    return key;
}

static NSData *clx_backup_authenticatedBytes(uint32_t version, uint32_t rounds,
                                     NSData *salt, NSData *iv, NSData *ciphertext) {
    NSMutableData *data = [NSMutableData dataWithBytes:"CLXSETTINGS-BACKUP" length:18];
    uint32_t values[2] = { CFSwapInt32HostToBig(version), CFSwapInt32HostToBig(rounds) };
    [data appendBytes:values length:sizeof(values)];
    [data appendData:salt]; [data appendData:iv]; [data appendData:ciphertext];
    return data;
}

static NSData *clx_backup_encrypt(NSData *plain, NSData *key, NSData *iv, NSError **error) {
    if (key.length != 64 || iv.length != kCCBlockSizeAES128 || !plain.length ||
        plain.length > CLXMaximumPayloadBytes) return nil;
    size_t capacity = plain.length + kCCBlockSizeAES128;
    NSMutableData *output = [NSMutableData dataWithLength:capacity];
    size_t moved = 0;
    CCCryptorStatus status = CCCrypt(kCCEncrypt, kCCAlgorithmAES, kCCOptionPKCS7Padding,
        (const uint8_t *)key.bytes, kCCKeySizeAES256, iv.bytes,
        plain.bytes, plain.length, output.mutableBytes, output.length, &moved);
    if (status != kCCSuccess || moved == 0) {
        if (error) *error = clx_backup_error(32, @"设置加密失败。");
        return nil;
    }
    output.length = moved;
    return output;
}

static NSData *clx_backup_decrypt(NSData *ciphertext, NSData *key, NSData *iv, NSError **error) {
    if (key.length != 64 || iv.length != kCCBlockSizeAES128 || !ciphertext.length ||
        ciphertext.length > CLXMaximumPayloadBytes + kCCBlockSizeAES128) return nil;
    NSMutableData *output = [NSMutableData dataWithLength:ciphertext.length];
    size_t moved = 0;
    CCCryptorStatus status = CCCrypt(kCCDecrypt, kCCAlgorithmAES, kCCOptionPKCS7Padding,
        (const uint8_t *)key.bytes, kCCKeySizeAES256, iv.bytes,
        ciphertext.bytes, ciphertext.length, output.mutableBytes, output.length, &moved);
    if (status != kCCSuccess || moved == 0 || moved > CLXMaximumPayloadBytes) {
        if (error) *error = clx_backup_error(33, @"密码错误或备份文件损坏。");
        return nil;
    }
    output.length = moved;
    return output;
}

static BOOL clx_backup_constantTimeEqual(const uint8_t *a, const uint8_t *b, size_t length) {
    uint8_t difference = 0;
    for (size_t i = 0; i < length; i++) difference |= (uint8_t)(a[i] ^ b[i]);
    return difference == 0;
}

static id clx_backup_readPropertyList(NSData *data, NSError **error) {
    if (!data || data.length == 0 || data.length > CLXMaximumPayloadBytes) return nil;
    return [NSPropertyListSerialization propertyListWithData:data
        options:NSPropertyListImmutable format:NULL error:error];
}

@implementation CLXIService

+ (nullable NSData *)clx_backup_encryptedBackupWithPassword:(NSString *)password error:(NSError **)error {
    NSDictionary *preferences = CLXIReadSettings(error);
    if (!preferences) return nil;
    NSData *plain = [NSPropertyListSerialization dataWithPropertyList:@{
        @"format": CLXPayloadFormat,
        @"version": @(CLXBackupVersion),
        @"domain": CLXPreferenceDomain,
        @"created": [NSDate date],
        @"preferences": preferences
    } format:NSPropertyListBinaryFormat_v1_0 options:0 error:error];
    if (!plain || plain.length > CLXMaximumPreferencesBytes) {
        if (error && !*error) *error = clx_backup_error(52, @"CopylogX 设置格式无效或过大，未导出。");
        return nil;
    }
    NSMutableData *salt = [NSMutableData dataWithLength:16];
    NSMutableData *iv = [NSMutableData dataWithLength:16];
    if (SecRandomCopyBytes(kSecRandomDefault, salt.length, salt.mutableBytes) != errSecSuccess ||
        SecRandomCopyBytes(kSecRandomDefault, iv.length, iv.mutableBytes) != errSecSuccess) {
        if (error) *error = clx_backup_error(56, @"无法生成安全随机数，未导出。");
        return nil;
    }
    NSData *key = clx_backup_keyForPassword(password, salt, error);
    if (!key) return nil;
    NSData *ciphertext = clx_backup_encrypt(plain, key, iv, error);
    if (!ciphertext) return nil;
    NSData *authenticated = clx_backup_authenticatedBytes(CLXBackupVersion, CLXPBKDF2Rounds, salt, iv, ciphertext);
    uint8_t macBytes[CC_SHA256_DIGEST_LENGTH] = {0};
    CCHmac(kCCHmacAlgSHA256, (const uint8_t *)key.bytes + 32, 32,
           authenticated.bytes, authenticated.length, macBytes);
    NSDictionary *envelope = @{
        @"magic": @"CLXSETTINGS-BACKUP",
        @"version": @(CLXBackupVersion),
        @"rounds": @(CLXPBKDF2Rounds),
        @"salt": salt,
        @"iv": iv,
        @"ciphertext": ciphertext,
        @"hmac": [NSData dataWithBytes:macBytes length:sizeof(macBytes)]
    };
    NSData *result = [NSPropertyListSerialization dataWithPropertyList:envelope
        format:NSPropertyListBinaryFormat_v1_0 options:0 error:error];
    if (!result || result.length > CLXMaximumBackupBytes) {
        if (error && !*error) *error = clx_backup_error(57, @"加密备份文件过大或无法生成。");
        return nil;
    }
    return result;
}

+ (nullable NSDictionary *)clx_backup_payloadFromBackupData:(NSData *)data password:(NSString *)password error:(NSError **)error {
    if (!data.length || data.length > CLXMaximumBackupBytes) {
        if (error) *error = clx_backup_error(60, @"备份文件为空或超出大小限制。");
        return nil;
    }
    id envelope = [NSPropertyListSerialization propertyListWithData:data
        options:NSPropertyListImmutable format:NULL error:error];
    if (![envelope isKindOfClass:NSDictionary.class] ||
        ![envelope[@"magic"] isKindOfClass:NSString.class] ||
        ![envelope[@"magic"] isEqual:@"CLXSETTINGS-BACKUP"] ||
        !clx_backup_numberEquals(envelope[@"version"], CLXBackupVersion) ||
        !clx_backup_numberEquals(envelope[@"rounds"], CLXPBKDF2Rounds) ||
        ![envelope[@"salt"] isKindOfClass:NSData.class] || [envelope[@"salt"] length] != 16 ||
        ![envelope[@"iv"] isKindOfClass:NSData.class] || [envelope[@"iv"] length] != 16 ||
        ![envelope[@"ciphertext"] isKindOfClass:NSData.class] ||
        ![envelope[@"ciphertext"] length] || [envelope[@"ciphertext"] length] % kCCBlockSizeAES128 ||
        [envelope[@"ciphertext"] length] > CLXMaximumPayloadBytes + kCCBlockSizeAES128 ||
        ![envelope[@"hmac"] isKindOfClass:NSData.class] || [envelope[@"hmac"] length] != CC_SHA256_DIGEST_LENGTH) {
        if (error && !*error) *error = clx_backup_error(61, @"这不是受支持的 CopylogX 加密备份文件。");
        return nil;
    }
    NSData *salt = envelope[@"salt"], *iv = envelope[@"iv"], *ciphertext = envelope[@"ciphertext"];
    NSData *key = clx_backup_keyForPassword(password, salt, error);
    if (!key) return nil;
    NSData *authenticated = clx_backup_authenticatedBytes(CLXBackupVersion, CLXPBKDF2Rounds, salt, iv, ciphertext);
    uint8_t expected[CC_SHA256_DIGEST_LENGTH] = {0};
    CCHmac(kCCHmacAlgSHA256, (const uint8_t *)key.bytes + 32, 32,
           authenticated.bytes, authenticated.length, expected);
    NSData *provided = envelope[@"hmac"];
    if (!clx_backup_constantTimeEqual(expected, provided.bytes, sizeof(expected))) {
        if (error) *error = clx_backup_error(62, @"密码错误或备份内容已损坏。");
        return nil;
    }
    NSData *plain = clx_backup_decrypt(ciphertext, key, iv, error);
    if (!plain) return nil;
    id payload = clx_backup_readPropertyList(plain, error);
    if (![payload isKindOfClass:NSDictionary.class] ||
        ![payload[@"format"] isKindOfClass:NSString.class] || ![payload[@"format"] isEqual:CLXPayloadFormat] ||
        !clx_backup_numberEquals(payload[@"version"], CLXBackupVersion) ||
        ![payload[@"domain"] isKindOfClass:NSString.class] || ![payload[@"domain"] isEqual:CLXPreferenceDomain] ||
        ![payload[@"preferences"] isKindOfClass:NSDictionary.class] ||
        ![payload[@"preferences"] count] || ![payload[@"created"] isKindOfClass:NSDate.class]) {
        if (error && !*error) *error = clx_backup_error(63, @"备份内容不完整或不属于 CopylogX。");
        return nil;
    }
    NSData *encodedPreferences = [NSPropertyListSerialization dataWithPropertyList:payload[@"preferences"]
        format:NSPropertyListBinaryFormat_v1_0 options:0 error:error];
    if (!encodedPreferences || encodedPreferences.length > CLXMaximumPreferencesBytes) {
        if (error && !*error) *error = clx_backup_error(64, @"备份设置内容无效或过大。");
        return nil;
    }
    if (!CLXIValidateBackup(payload[@"preferences"])) {
        if (error) *error=clx_backup_error(65,@"备份中的设置与此版本不兼容，未写入。");
        return nil;
    }
    return payload;
}

+ (NSDictionary *)clx_backup_restorePayload:(NSDictionary *)payload restart:(BOOL *)restart error:(NSError **)error {
    if (![payload isKindOfClass:NSDictionary.class] ||
        ![payload[@"format"] isKindOfClass:NSString.class] || ![payload[@"format"] isEqual:CLXPayloadFormat] ||
        !clx_backup_numberEquals(payload[@"version"], CLXBackupVersion) ||
        ![payload[@"domain"] isKindOfClass:NSString.class] || ![payload[@"domain"] isEqual:CLXPreferenceDomain] ||
        ![payload[@"preferences"] isKindOfClass:NSDictionary.class] ||
        ![payload[@"preferences"] count] || ![payload[@"created"] isKindOfClass:NSDate.class]) {
        if (error) *error = clx_backup_error(70, @"备份结构不符合要求，未恢复。");
        return nil;
    }
    NSDictionary *backupPreferences = payload[@"preferences"];
    NSData *newPreferenceData = [NSPropertyListSerialization dataWithPropertyList:backupPreferences
        format:NSPropertyListBinaryFormat_v1_0 options:0 error:error];
    if (!newPreferenceData || newPreferenceData.length > CLXMaximumPreferencesBytes) {
        if (error && !*error) *error = clx_backup_error(71, @"恢复设置内容过大或格式无效。");
        return nil;
    }
    NSDictionary *saved = CLXICommitSettings(backupPreferences, restart, error);
    if (!saved) return nil;
    NSArray<NSString *> *notifications = @[
        @"com.wkk.copylogx.preferences.reload",
        @"com.wkk.copylogx.preferences.clipboard.reload",
        @"com.wkk.copylogx.preferences.panel.reload",
        @"com.wkk.copylogx.preferences.activation.reload",
        @"com.wkk.copylogx.preferences.paste-tips.reload"
    ];
    for (NSString *name in notifications) {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
            (__bridge CFStringRef)name, NULL, NULL, true);
    }
    return saved;
}
@end
