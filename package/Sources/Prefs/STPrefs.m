// SwapTune preferences pane: shared hidden-root plist storage.
#import <Preferences/PSListController.h>

#include <limits.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <sys/time.h>

// Shared physical hidden-root storage: reads are side-effect-free; an explicit
// user save migrates, merges, commits, reads back, then posts notification.
#define ST_PATHS_IMPLEMENTATION 1
#import "STPaths.h"
#import <objc/message.h>
#import <notify.h>
extern int proc_listallpids(void *buffer,int bytes);
extern int proc_pidpath(int pid,void *buffer,uint32_t bytes);
struct st_prefs_swap_usage {uint64_t su_total,su_avail,su_used;uint32_t su_pagesize;int32_t su_encrypted;};
static NSDictionary *STPrefsReadSettings(void) {
    id object=STPathsReadObject(ST_SETTINGS_LEAF,NULL);
    return [object isKindOfClass:NSDictionary.class]?object:@{};
}
static int STPrefsSettingInt(NSString *key,int fallback) {
    id value=STPrefsReadSettings()[key];return [value isKindOfClass:NSNumber.class]?[value intValue]:fallback;
}
static NSMutableArray *STPrefsReadProtected(void) {
    id object=STPathsReadObject(ST_PROTECT_LEAF,NULL);
    return [object isKindOfClass:NSArray.class]?[object mutableCopy]:[NSMutableArray array];
}
static BOOL STPrefsWriteSetting(NSString *key,int value) {
    BOOL changed=NO;NSError *error=nil;
    return STPathsUpdateObject(ST_SETTINGS_LEAF,^id(id old){
        NSMutableDictionary *settings=[old isKindOfClass:NSDictionary.class]?[old mutableCopy]:[NSMutableDictionary dictionary];
        settings[key]=[key isEqual:@"tuning_enabled"]?(value?@YES:@NO):@(value);return settings;
    },&changed,&error);
}
@interface STPrefsBaseController : PSListController { int _stToken; BOOL _stWatching; }
- (void)settingsDidChange;
- (void)showSaveError;
@end
@implementation STPrefsBaseController
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if(!_stWatching) {
        __weak STPrefsBaseController *weakSelf=self;
        _stWatching=notify_register_dispatch(STPathsSettingsChangedNotification.UTF8String,&_stToken,dispatch_get_main_queue(),^(int token){
            (void)token;[weakSelf settingsDidChange];
        })==NOTIFY_STATUS_OK;
    }
    [self settingsDidChange];
}
- (void)viewDidDisappear:(BOOL)animated {
    if(_stWatching){notify_cancel(_stToken);_stWatching=NO;}
    [super viewDidDisappear:animated];
}
- (void)dealloc {if(_stWatching)notify_cancel(_stToken);}
- (void)settingsDidChange {_specifiers=nil;[self reloadSpecifiers];}
- (void)showSaveError {
    [self settingsDidChange];
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"没有保存" message:@"隐根路径、旧配置迁移或保存读回未通过；旧文件已保留，不会写真实 var。" preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}
@end

#pragma mark - the apps the picker lists

@interface STPrefsApp : NSObject
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, copy) NSString *name;
@end

@implementation STPrefsApp
@end

static NSArray<STPrefsApp *> *STPrefsScanInstalledApps(void) {
    NSMutableDictionary<NSString *, STPrefsApp *> *byIdentifier = [NSMutableDictionary dictionary];

    Class workspace=NSClassFromString(@"LSApplicationWorkspace");
    SEL defaultSel=NSSelectorFromString(@"defaultWorkspace"),allSel=NSSelectorFromString(@"allInstalledApplications");
    id space=[workspace respondsToSelector:defaultSel]?((id(*)(id,SEL))objc_msgSend)(workspace,defaultSel):nil;
    NSArray *proxies=[space respondsToSelector:allSel]?((id(*)(id,SEL))objc_msgSend)(space,allSel):nil;
    for(id proxy in proxies) {
        SEL idSel=NSSelectorFromString(@"applicationIdentifier"),nameSel=NSSelectorFromString(@"localizedName");
        id identifier=[proxy respondsToSelector:idSel]?((id(*)(id,SEL))objc_msgSend)(proxy,idSel):nil;
        id name=[proxy respondsToSelector:nameSel]?((id(*)(id,SEL))objc_msgSend)(proxy,nameSel):nil;
        if(![identifier isKindOfClass:NSString.class]||![identifier length])continue;
        STPrefsApp *app=[STPrefsApp new];app.identifier=identifier;
        app.name=[name isKindOfClass:NSString.class]&&[name length]?name:identifier;byIdentifier[identifier]=app;
    }
    if(byIdentifier.count)return [byIdentifier.allValues sortedArrayUsingComparator:^NSComparisonResult(STPrefsApp *x,STPrefsApp *y){return [x.name localizedCaseInsensitiveCompare:y.name];}];
    NSMutableArray<NSString *> *appPaths = [NSMutableArray array];
    for (NSString *entry in [[NSFileManager defaultManager]
                                contentsOfDirectoryAtPath:@"/Applications" error:NULL]) {
        if ([entry hasSuffix:@".app"]) {
            [appPaths addObject:[@"/Applications" stringByAppendingPathComponent:entry]];
        }
    }
    for (NSString *container in [[NSFileManager defaultManager]
                                    contentsOfDirectoryAtPath:@"/var/containers/Bundle/Application"
                                                        error:NULL]) {
        NSString *containerPath =
            [@"/var/containers/Bundle/Application" stringByAppendingPathComponent:container];
        for (NSString *entry in [[NSFileManager defaultManager]
                                    contentsOfDirectoryAtPath:containerPath error:NULL]) {
            if ([entry hasSuffix:@".app"]) {
                [appPaths addObject:[containerPath stringByAppendingPathComponent:entry]];
            }
        }
    }

    for (NSString *path in appPaths) {
        NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:
                              [path stringByAppendingPathComponent:@"Info.plist"]];
        NSString *identifier = info[@"CFBundleIdentifier"];
        if (![identifier isKindOfClass:NSString.class] || identifier.length == 0) {
            continue;
        }
        NSString *name = info[@"CFBundleDisplayName"];
        if (![name isKindOfClass:NSString.class] || name.length == 0) {
            name = info[@"CFBundleName"];
        }
        if (![name isKindOfClass:NSString.class] || name.length == 0) {
            name = identifier;
        }
        STPrefsApp *app = [STPrefsApp new];
        app.identifier = identifier;
        app.name = name;
        byIdentifier[identifier] = app;
    }

    return [byIdentifier.allValues sortedArrayUsingComparator:^NSComparisonResult(
                STPrefsApp *a, STPrefsApp *b) {
        return [a.name localizedCaseInsensitiveCompare:b.name];
    }];
}

// The picker rebuilds its rows on every appearance, and scanning ~200 bundles
// plus their Info.plists is the expensive part of that. A list a few seconds
// old is good enough: an app installed in the meantime shows up on the next
// look or after Settings is opened again.
static NSArray<STPrefsApp *> *STPrefsInstalledApps(void) {
    static NSArray<STPrefsApp *> *cached;
    static double cachedAt = -1;
    double now = CFAbsoluteTimeGetCurrent();
    if (cached && now - cachedAt >= 0 && now - cachedAt < 3.0) {
        return cached;
    }
    cached = STPrefsScanInstalledApps();
    cachedAt = now;
    return cached;
}

#pragma mark - the picker

@interface STProtectListController : STPrefsBaseController
@end

@implementation STProtectListController

// Rescan on every appearance: an app installed since the last look belongs in
// the list too, and the rows are cheap to build.
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    _specifiers = nil;
    [self reloadSpecifiers];
}

- (NSArray *)specifiers {
    if (_specifiers == nil) {
        NSArray<STPrefsApp *> *apps = STPrefsInstalledApps();
        NSMutableArray *list = [NSMutableArray array];
        PSSpecifier *group = [PSSpecifier groupSpecifierWithName:
            [NSString stringWithFormat:@"受保护应用（%lu 个可选）", (unsigned long)apps.count]];
        [group setProperty:[NSString stringWithFormat:
            @"已保存 %lu 个选择。当前仅保存名单；15.5 的优先级恢复未核实，尚未启用进程保护。",
            (unsigned long)STPrefsReadProtected().count]
                 forKey:@"footerText"];
        [list addObject:group];

        for (STPrefsApp *app in apps) {
            PSSpecifier *row = [PSSpecifier preferenceSpecifierNamed:app.name
                                                              target:self
                                                                 set:@selector(setAppEnabled:specifier:)
                                                                 get:@selector(appEnabled:)
                                                              detail:nil
                                                                cell:PSSwitchCell
                                                                edit:nil];
            [row setProperty:app.identifier forKey:@"identifier"];
            [list addObject:row];
        }
        _specifiers = list;
    }
    return _specifiers;
}

- (id)appEnabled:(PSSpecifier *)specifier {
    NSString *identifier = [specifier propertyForKey:@"identifier"];
    return @([STPrefsReadProtected() containsObject:identifier]);
}

- (void)setAppEnabled:(id)value specifier:(PSSpecifier *)specifier {
    NSString *identifier = [specifier propertyForKey:@"identifier"];
    BOOL changed=NO;NSError *error=nil;
    BOOL ok=STPathsUpdateObject(ST_PROTECT_LEAF,^id(id old){
        NSMutableArray *ids=[old isKindOfClass:NSArray.class]?[old mutableCopy]:[NSMutableArray array];
        if([value boolValue]){if(![ids containsObject:identifier])[ids addObject:identifier];}
        else[ids removeObject:identifier];
        return [ids sortedArrayUsingSelector:@selector(compare:)];
    },&changed,&error);
    if(!ok)[self showSaveError];

}

@end

#pragma mark - the capacity picker

// PSListItemsController crashes on this iOS when it prepares its metadata for a
// LinkList row, so the capacities are a list of our own: one switch per size,
// only one on at a time, stored in the physical hidden-root plist.
@interface STCapacityListController : STPrefsBaseController
@end

static NSArray<NSNumber *> *STCapacityValues(void) {
    // One swap file is 128 MiB on this line of iOS and the original tool allows
    // up to 4 GB, so the sizes go up to 32 files.
    return @[ @128, @256, @384, @512, @640, @768, @896, @1024,
              @1280, @1536, @2048, @3072, @4096 ];
}

// swapfile17 → 17. Anything else in the folder is not a swap file, and must
// not be counted as one.
static BOOL STPrefsSwapFileIndex(NSString *name, unsigned *index) {
    static NSString *const prefix = @"swapfile";
    if (![name hasPrefix:prefix]) {
        return NO;
    }
    NSString *digits = [name substringFromIndex:prefix.length];
    if (digits.length == 0 || digits.length > 6) {
        return NO;
    }
    unsigned value = 0;
    for (NSUInteger position = 0; position < digits.length; position++) {
        unichar character = [digits characterAtIndex:position];
        if (character < '0' || character > '9') {
            return NO;
        }
        value = value * 10 + (unsigned)(character - '0');
    }
    if (index) {
        *index = value;
    }
    return YES;
}

typedef struct {
    unsigned index;
    unsigned long long size;
    time_t modified;
} STPrefsSwapEntry;

typedef struct {
    BOOL folderReadable;
    BOOL usageReadable;
    unsigned count;
    unsigned stale;
    unsigned filesInUse;
    unsigned long long bytes;
    unsigned long long staleBytes;
    unsigned long long perFileBytes;
    unsigned long long totalBytes;
    unsigned long long usedBytes;
} STPrefsSwapState;

// Usage counters are authoritative for totals, not for filename/vnode ownership.
static STPrefsSwapState STPrefsScanSwapFiles(void) {
    STPrefsSwapState state={0};struct st_prefs_swap_usage usage={0};size_t size=sizeof(usage);
    if(!sysctlbyname("vm.swapusage",&usage,&size,NULL,0)&&size==sizeof(usage)) {
        state.usageReadable=YES;state.totalBytes=usage.su_total;state.usedBytes=usage.su_used;
    }
    for(NSString *folder in @[@"/rootfs/private/var/vm",@"/private/var/vm"]) {
        NSArray *names=[NSFileManager.defaultManager contentsOfDirectoryAtPath:folder error:NULL];
        if(!names)continue;state.folderReadable=YES;unsigned count=0;unsigned long long bytes=0,perFile=0;
        for(NSString *name in names) {
            unsigned index=0;if(!STPrefsSwapFileIndex(name,&index))continue;
            struct stat st;NSString *path=[folder stringByAppendingPathComponent:name];
            if(lstat(path.fileSystemRepresentation,&st)||!S_ISREG(st.st_mode)||st.st_nlink!=1||st.st_size<0)continue;
            count++;bytes+=(unsigned long long)st.st_size;
            if(!perFile&&st.st_size>0)perFile=(unsigned long long)st.st_size;
        }
        if(count){state.count=count;state.bytes=bytes;state.perFileBytes=perFile;break;}
    }
    return state;
}

// Three rows of this pane ask about the same folder, one after another: a
// second of cache turns three walks into one per appearance.
static STPrefsSwapState STPrefsSwapStateNow(void) {
    static STPrefsSwapState cached;
    static double cachedAt = -1;
    static BOOL valid;
    double now = CFAbsoluteTimeGetCurrent();
    if (valid && now - cachedAt >= 0 && now - cachedAt < 1.0) {
        return cached;
    }
    cached = STPrefsScanSwapFiles();
    cachedAt = now;
    valid = YES;
    return cached;
}

// One swap file's size on this device, measured from the lowest-numbered
// swapfileN the kernel has open. 128 MiB is this line's size and the fallback
// for a boot that has no swap file yet, where no capacity is booked either.
static unsigned long long STPrefsSwapFileMB(void) {
    unsigned long long perFile = STPrefsSwapStateNow().perFileBytes;
    return perFile ? perFile >> 20 : 128;
}

static int STCapacityCurrent(void) {
    return STPrefsSettingInt(@"capacity_mb", 128);
}

@implementation STCapacityListController

- (NSArray *)specifiers {
    if (_specifiers == nil) {
        NSMutableArray *list = [NSMutableArray array];
        PSSpecifier *group = [PSSpecifier groupSpecifierWithName:@"容量档位"];
        [group setProperty:[NSString stringWithFormat:
                                @"选择值 %d MB，观察到单文件 %llu MiB。当前仅保存；容量写入和在用文件身份尚未验证，不会自动扩容、缩容或删除文件。",
                                STCapacityCurrent(), STPrefsSwapFileMB()]
                   forKey:@"footerText"];
        [list addObject:group];

        for (NSNumber *size in STCapacityValues()) {
            PSSpecifier *row = [PSSpecifier
                preferenceSpecifierNamed:[NSString stringWithFormat:@"%@ MB", size]
                                  target:self
                                     set:@selector(setCapacity:specifier:)
                                     get:@selector(capacity:)
                                  detail:nil
                                    cell:PSSwitchCell
                                    edit:nil];
            [row setProperty:size forKey:@"capacity"];
            [list addObject:row];
        }
        _specifiers = list;
    }
    return _specifiers;
}

- (id)capacity:(PSSpecifier *)specifier {
    NSNumber *size = [specifier propertyForKey:@"capacity"];
    return @(size.intValue == STCapacityCurrent());
}

- (void)setCapacity:(id)value specifier:(PSSpecifier *)specifier {
    if (![value boolValue]) {
        // Turning the current one off would leave no choice; put it back.
        [self reloadSpecifier:specifier];
        return;
    }
    NSNumber *size = [specifier propertyForKey:@"capacity"];
    if (!STPrefsWriteSetting(@"capacity_mb", size.intValue)) {
        // The switch must not claim a change that never reached the file.
        [self showSaveError];
        return;
    }
    // The footer quotes the chosen size, so the rows are built again from
    // scratch; reloadSpecifiers alone would keep the old text.
    _specifiers = nil;
    [self reloadSpecifiers];
}

@end

#pragma mark - the root pane

@interface STPrefsRootListController : STPrefsBaseController
@end
static NSDictionary *STPrefsStatusNow(void) {
    id status=STPathsReadObject(ST_STATUS_LEAF,NULL);
    if(![status isKindOfClass:NSDictionary.class])return nil;
    struct timeval boot={0};size_t size=sizeof(boot);
    if(sysctlbyname("kern.boottime",&boot,&size,NULL,0)||size!=sizeof(boot))return nil;
    id stamp=status[@"boot"];
    if(![stamp isKindOfClass:NSDictionary.class]||[stamp[@"seconds"] longLongValue]!=boot.tv_sec||[stamp[@"microseconds"] longLongValue]!=boot.tv_usec)return nil;
    return status;
}

@implementation STPrefsRootListController

- (NSArray *)specifiers {
    if (_specifiers == nil) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    }
    return _specifiers;
}

// The status rows say what the tool will find, so refresh them whenever the
// pane comes back into view (after the picker saved a change, say).
- (id)storageText:(PSSpecifier *)specifier {
    (void)specifier;
    if(STPathsResolutionError())return @"隐根不可验证 · 不允许保存";
    if(STPathsMaintenancePending())return @"迁移事务未完成 · 保存暂停，原件保留";
    if(STPathsMigrationWarning())return @"旧配置需安全迁移 · 当前保存被阻断";
    return STPathsPreferencesDirectory()?@"已解析当前隐根 · 保存时读回":@"未解析 · 不写真实 var";
}
- (id)capacityText:(PSSpecifier *)specifier {
    (void)specifier;id stored=STPrefsReadSettings()[@"capacity_mb"];
    return stored?[NSString stringWithFormat:@"%@ MB · 仅保存",stored]:@"未设置 · 保持系统现状";
}
- (id)tuningEnabled:(PSSpecifier *)specifier {
    (void)specifier;id flag=STPrefsReadSettings()[@"tuning_enabled"];
    return @(STPathsStrictBoolean(flag)&&[flag boolValue]);
}
- (void)setTuningEnabled:(id)value specifier:(PSSpecifier *)specifier {
    if(!STPrefsWriteSetting(@"tuning_enabled",[value boolValue]))[self showSaveError];
}
// Current kernel counters, independent of stored capacity choices.
- (id)swapUsageText:(PSSpecifier *)specifier {
    STPrefsSwapState state = STPrefsSwapStateNow();
    if (!state.usageReadable) {
        return @"无法读取 vm.swapusage";
    }
    double used = (double)state.usedBytes / 1048576.0;
    double total = (double)state.totalBytes / 1048576.0;
    int percent = state.totalBytes ? (int)(used * 100.0 / total + 0.5) : 0;
    return [NSString stringWithFormat:@"%.0f / %.0f MB（%d%%）", used, total, percent];
}

// Read actual kernel value; do not infer tool application from equality.
- (id)kernelSwapAllText:(PSSpecifier *)specifier {
    (void)specifier;int32_t value=0;size_t size=sizeof(value);
    if(sysctlbyname("kern.memorystatus_swap_all_apps",&value,&size,NULL,0)||size!=4)return @"本系统无可读接口 · 未启用";
    return [NSString stringWithFormat:@"内核当前 %d · 不代表本工具已应用",value];
}
- (id)daemonText:(PSSpecifier *)specifier {(void)specifier;return @"安装不自启 · watch 仅检测";}
// Disabled unsupported choice, retained only for migration/display compatibility.
- (id)swapAllApps:(PSSpecifier *)specifier {
    return @(STPrefsSettingInt(@"swap_all_apps", 0) != 0);
}

- (void)setSwapAllApps:(id)value specifier:(PSSpecifier *)specifier {
    if (!STPrefsWriteSetting(@"swap_all_apps", [value boolValue] ? 1 : 0)) {
        // The switch must not claim a change that never reached the file.
        [self showSaveError];
        return;
    }
    // Saving an unsupported choice is not reported as an applied kernel value.
    [self reloadSpecifiers];
}

- (id)protectedRunningText:(PSSpecifier *)specifier {
    (void)specifier;return [NSString stringWithFormat:@"%lu 个选择 · 保护尚未生效",(unsigned long)STPrefsReadProtected().count];
}
- (id)applyStatusText:(PSSpecifier *)specifier {
    (void)specifier;NSDictionary *status=STPrefsStatusNow();
    NSDictionary *names=@{@"in_progress":@"执行中或上轮被中断 · 未确认",@"applied":@"显式 sysctl 参数事务已读回",@"rolled_back":@"失败，已回退",@"rollback_unconfirmed":@"回退未核实，请保留日志",@"canceled":@"已取消",@"preflight_failed":@"写前检查未通过"};
    NSString *state=[status[@"state"] isKindOfClass:NSString.class]?status[@"state"]:nil;
    return names[state?:@""]?:@"未应用 · 容量/保护不计为成功";
}
- (id)versionText:(PSSpecifier *)specifier {(void)specifier;return @"0.6.14 · 手动预算测试 · 真机未验收";}

// Files observed on disk, not identified as stale or safe to remove.
- (id)swapFilesText:(PSSpecifier *)specifier {
    STPrefsSwapState state = STPrefsSwapStateNow();
    if (!state.folderReadable) {
        return @"真实系统与引导视图均无法读取";
    }
    if (state.count == 0) {
        return @"尚无 swap 文件";
    }
    return [NSString stringWithFormat:@"%u 个 · %llu MB（仅观察，未判定可删除）",state.count,state.bytes>>20];
}

@end
