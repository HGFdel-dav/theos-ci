#import "SXBEntryController.h"
#import <Preferences/PSSpecifier.h>

static NSError *SXBEntryError(NSInteger code, NSString *text) {
    return [NSError errorWithDomain:@"com.wkk.systembox.entry" code:code
                          userInfo:@{NSLocalizedDescriptionKey:text}];
}

// Locate the unmodified author bundle beside this loaded executable bundle.
// No hard-coded jailbreak UUID, directory scan, plist rewrite or global hook.
static NSBundle *SXBOriginalBundle(NSError **error) {
    NSBundle *own = [NSBundle bundleForClass:[SXBEntryController class]];
    NSString *ownPath = own.bundlePath.stringByStandardizingPath;
    if (!ownPath.isAbsolutePath || ![ownPath.lastPathComponent isEqualToString:@"SystemBoxBackupPrefs.bundle"]) {
        if (error) *error = SXBEntryError(1, @"无法确认备份扩展的位置，未打开其他面板。");
        return nil;
    }
    NSString *path = [[ownPath stringByDeletingLastPathComponent]
                        stringByAppendingPathComponent:@"SystemBoxPrefs.bundle"];
    NSBundle *original = [NSBundle bundleWithPath:path];
    NSString *expected = [[ownPath.stringByDeletingLastPathComponent stringByResolvingSymlinksInPath]
                          stringByAppendingPathComponent:@"SystemBoxPrefs.bundle"];
    if (!original || ![[original.bundlePath stringByResolvingSymlinksInPath] isEqualToString:expected] ||
        ![original.bundleIdentifier isEqualToString:@"com.wkk.systembox.preferences"] ||
        ![[original objectForInfoDictionaryKey:@"CFBundleExecutable"] isEqualToString:@"SystemBoxPrefs"] ||
        ![[original objectForInfoDictionaryKey:@"NSPrincipalClass"] isEqualToString:@"SystemBoxRootListController"]) {
        if (error) *error = SXBEntryError(2, @"未找到匹配的原 SystemX 设置面板，未改动原文件。");
        return nil;
    }
    if (!original.loaded && ![original loadAndReturnError:error]) return nil;
    Class originalClass = original.principalClass;
    if (!originalClass || ![originalClass isSubclassOfClass:[PSListController class]] ||
        ![NSStringFromClass(originalClass) isEqualToString:@"SystemBoxRootListController"] ||
        ![[[NSBundle bundleForClass:originalClass].bundlePath stringByResolvingSymlinksInPath]
            isEqualToString:[original.bundlePath stringByResolvingSymlinksInPath]]) {
        if (error) *error = SXBEntryError(3, @"原设置控制器与文件不匹配，已停止交接。");
        return nil;
    }
    return original;
}

@interface SXBEntryController ()
@property(nonatomic,copy) NSString *sxbEntryFailure;
@end

@implementation SXBEntryController
- (id)init {
    self = [super init];
    if (!self) return nil;
    NSError *error = nil;
    NSBundle *original = SXBOriginalBundle(&error);
    if (original) {
        Class originalClass = original.principalClass;
        // iOS15.5's initForContentSize: delegates to init. The original root
        // has neither override: use its normal inherited init exactly once.
        PSListController *controller = [[originalClass alloc] init];
        // The original root reads its plist via -bundle. Check the real
        // receiving object at handoff, not just the metadata on its class.
        if ([controller isMemberOfClass:originalClass]) {
            NSBundle *page = [controller bundle];
            if ([[page.bundlePath stringByResolvingSymlinksInPath]
                  isEqualToString:[original.bundlePath stringByResolvingSymlinksInPath]] &&
                [page pathForResource:@"Root" ofType:@"plist"].length) {
                self = nil; // Release the temporary initialized factory under ARC.
                return (id)controller;
            }
            error = SXBEntryError(5, @"原设置页面资源不匹配，已停止打开。");
        } else {
            error = SXBEntryError(4, @"原 SystemX 页面暂时无法创建，未修改设置。");
        }
    }
    self.sxbEntryFailure = error.localizedDescription ?: @"加载失败，原设置未修改。";
    return self;
}
- (NSMutableArray *)specifiers {
    if (!_specifiers) {
        PSSpecifier *group = [PSSpecifier groupSpecifierWithName:@"SystemX 暂时无法打开"];
        [group setProperty:self.sxbEntryFailure ?: @"请保留原版本并检查安装完整性。"
                    forKey:@"footerText"];
        _specifiers = [NSMutableArray arrayWithObject:group];
    }
    return _specifiers;
}
@end
