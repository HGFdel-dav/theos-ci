#import <objc/message.h>
#import <objc/runtime.h>
#import "KeyboardPrewarmConfig.h"
#import "KeyboardPrewarmPaths.h"

BOOL kpw_two_supports(id object, SEL sel, char result, const char *args) {
    if (!object || ![object respondsToSelector:sel]) return NO;
    Method m = class_getInstanceMethod(object_getClass(object), sel);
    if (!m || method_getNumberOfArguments(m) != 2 + strlen(args)) return NO;
    char t[64] = {0}; method_getReturnType(m,t,sizeof(t));
    if (t[0] != result) return NO;
    for (unsigned i = 0; args[i]; i++) {
        method_getArgumentType(m, i+2, t, sizeof(t));
        if (t[0] != args[i]) return NO;
    }
    return YES;
}
id kpw_two_get(id object, NSString *name) {
    SEL s = NSSelectorFromString(name);
    if (!kpw_two_supports(object,s,'@',"")) return nil;
    return ((id (*)(id,SEL))objc_msgSend)(object,s);
}

static NSString *kpw_two_string(id v) {
    return [v isKindOfClass:NSString.class] && [v length] <= 256 ? v : @"";
}
static NSDictionary *kpw_two_values(NSDictionary *v) {
    return @{@"Enabled":@([v[@"Enabled"] isKindOfClass:NSNumber.class] && [v[@"Enabled"] boolValue]),
             @"Diagnostics":@(!v[@"Diagnostics"] || ([v[@"Diagnostics"] isKindOfClass:NSNumber.class] && [v[@"Diagnostics"] boolValue])),
             @"Silent":@(!v[@"Silent"] || ([v[@"Silent"] isKindOfClass:NSNumber.class] && [v[@"Silent"] boolValue])),
             @"HostPreload":@([v[@"HostPreload"] isKindOfClass:NSNumber.class] && [v[@"HostPreload"] boolValue]),
             @"KeyboardTrace":@([v[@"KeyboardTrace"] isKindOfClass:NSNumber.class] && [v[@"KeyboardTrace"] boolValue]),
             @"KeyboardBundleID":kpw_two_string(v[@"KeyboardBundleID"]),
             @"Revision":kpw_two_string(v[@"Revision"])};
}
NSDictionary *kpw_two_config(void) {
    NSString *path = kpw_two_preferencesPath();
    NSDictionary *v = kpw_two_readPlist(path);
    if (!v && path.length && ![NSFileManager.defaultManager fileExistsAtPath:path]) {
        // 1.x used CFPreferences. Read only until the panel performs migration.
        NSMutableDictionary *prev = [NSMutableDictionary dictionary];
        for (NSString *key in @[@"Enabled",@"KeyboardBundleID"]) {
            id value = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key,(__bridge CFStringRef)KPW_DOMAIN));
            if (value) prev[key]=value;
        }
        v = prev;
    }
    return kpw_two_values(v);
}
static BOOL kpw_two_prepare(void) {
    NSString *path = kpw_two_preferencesPath();
    if (!kpw_two_writablePreferencePath(path)) return NO;
    return [NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL] && kpw_two_writablePreferencePath(path);
}
BOOL kpw_two_save(NSDictionary *d) {
    NSString *path = kpw_two_preferencesPath();
    if (!kpw_two_prepare()) return NO;
    NSMutableDictionary *v = [kpw_two_readPlist(path) mutableCopy];
    if (!v && [NSFileManager.defaultManager fileExistsAtPath:path]) return NO;
    if (!v) v = [NSMutableDictionary dictionary];
    [v addEntriesFromDictionary:kpw_two_values(d)];
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:v format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
    if (!data.length || data.length>65536 || ![data writeToFile:path options:NSDataWritingAtomic error:NULL] || ![kpw_two_readPlist(path) isEqual:v]) return NO;
    notify_post(KPW_CHANGE);
    return YES;
}
static NSString *kpw_two_receiptPath(void) {
    return [kpw_two_preferencesPath().stringByDeletingLastPathComponent stringByAppendingPathComponent:@"com.stobhk.keyboardprewarm.receipt.plist"];
}
NSDictionary *kpw_two_status(void) { return kpw_two_readPlist(kpw_two_receiptPath()) ?: @{}; }
BOOL kpw_two_report(NSDictionary *d) {
    if (!kpw_two_prepare()) return NO;
    NSString *f = kpw_two_receiptPath();
    struct stat st;
    if (lstat(f.fileSystemRepresentation,&st)==0) {
        if (!S_ISREG(st.st_mode) || st.st_nlink!=1) return NO;
    } else if (errno!=ENOENT) return NO;
    if (![d writeToFile:f atomically:YES] || ![kpw_two_status() isEqual:d]) return NO;
    notify_post(KPW_ACK); return YES;
}
NSString *kpw_two_summary(NSDictionary *d) {
    if (!d.count) return @"还没有收到桌面的运行记录。";
    return [NSString stringWithFormat:@"桌面最近回报：%@\n注销后主动弹出：%@\n日常文件预读（不启动键盘进程）：%@\n本次桌面启动后：弹出尝试 %@ 次，预读完成 %@ 次。",
            d[@"Time"] ?: @"—", d[@"Visible"] ?: @"未尝试", d[@"Daily"] ?: @"未尝试", d[@"Attempts"] ?: @0, d[@"Reads"] ?: @0];
}

// Only signed app bundle locations, never user dictionaries or keyboard data.
static void kpw_two_add(NSMutableDictionary *out, NSString *dir, NSString *only) {
    if (![dir isKindOfClass:NSString.class] || ![dir.pathExtension isEqual:@"appex"]) return;
    NSString *base = dir.stringByResolvingSymlinksInPath;
    if (![base hasPrefix:@"/private/var/containers/Bundle/Application/"] &&
        ![base hasPrefix:@"/var/containers/Bundle/Application/"] && ![base hasPrefix:@"/Applications/"]) return;
    NSString *parent = base.stringByDeletingLastPathComponent;
    if (![parent.lastPathComponent isEqual:@"PlugIns"] || ![parent.stringByDeletingLastPathComponent.pathExtension isEqual:@"app"]) return;
    NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:[base stringByAppendingPathComponent:@"Info.plist"]];
    NSDictionary *e = d[@"NSExtension"];
    if (![e isKindOfClass:NSDictionary.class] || ![e[@"NSExtensionPointIdentifier"] isEqual:@"com.apple.keyboard-service"]) return;
    NSString *bid=kpw_two_string(d[@"CFBundleIdentifier"]), *exe=kpw_two_string(d[@"CFBundleExecutable"]);
    if (!bid.length || [bid hasPrefix:@"com.apple."] || (only.length && ![only isEqual:bid]) || out[bid]) return;
    if (!exe.length || [exe hasPrefix:@"."] || ![exe.lastPathComponent isEqual:exe]) return;
    NSString *path=[base stringByAppendingPathComponent:exe];
    struct stat st;
    if (lstat(path.fileSystemRepresentation,&st) || !S_ISREG(st.st_mode) || !(st.st_mode&0111)) return;
    NSString *name=kpw_two_string(d[@"CFBundleDisplayName"]);
    if (!name.length) name=kpw_two_string(d[@"CFBundleName"]);
    out[bid]=@{@"ID":bid,@"Name":name.length ? name : bid,@"Path":path};
}
NSArray<NSDictionary *> *kpw_two_list(NSString *only) {
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    @try {
        id ws=kpw_two_get(NSClassFromString(@"LSApplicationWorkspace"),@"defaultWorkspace");
        SEL s=NSSelectorFromString(@"pluginsWithIdentifiers:protocols:version:");
        if (kpw_two_supports(ws,s,'@',"@@@")) {
            NSArray *items=((id(*)(id,SEL,id,id,id))objc_msgSend)(ws,s,only.length ? @[only]:@[],only.length ? @[] : @[@"com.apple.keyboard-service"],nil);
            if ([items isKindOfClass:NSArray.class]) for (id proxy in items) {
                NSURL *u=kpw_two_get(proxy,@"bundleURL");
                if ([u isKindOfClass:NSURL.class] && u.fileURL) kpw_two_add(out,u.path,only);
            }
        }
    } @catch (NSException *exception) { (void)exception; }
    if (!out.count) {
        NSFileManager *fm=NSFileManager.defaultManager;
        NSArray *roots=@[@"/var/containers/Bundle/Application",@"/Applications"];
        for (NSString *root in roots) {
            for (NSString *folder in [root hasSuffix:@"/Applications"] ? @[@""] : [fm contentsOfDirectoryAtPath:root error:NULL]) {
                NSString *c=[root stringByAppendingPathComponent:folder];
                for (NSString *app in [fm contentsOfDirectoryAtPath:c error:NULL]) {
                    if (![app.pathExtension isEqual:@"app"]) continue;
                    NSString *plugins=[[c stringByAppendingPathComponent:app] stringByAppendingPathComponent:@"PlugIns"];
                    for (NSString *name in [fm contentsOfDirectoryAtPath:plugins error:NULL]) {
                        kpw_two_add(out,[plugins stringByAppendingPathComponent:name],only);
                        if (only.length && out.count) return out.allValues;
                    }
                }
            }
        }
    }
    return [out.allValues sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b){
        return [a[@"Name"] localizedStandardCompare:b[@"Name"]];
    }];
}
