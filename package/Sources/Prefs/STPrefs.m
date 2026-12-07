// SwapTune preferences pane: shared hidden-root plist storage.
#import <Preferences/PSListController.h>

#include <errno.h>
#include <limits.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <sys/time.h>

// Shared physical hidden-root storage: reads are side-effect-free; an explicit
// user save migrates, merges, commits, reads back, then posts notification.
#define ST_PATHS_IMPLEMENTATION 1
#import "STPaths.h"
#import "STKeyboard.h"
#import "STDiagnostics.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <notify.h>
extern int proc_listallpids(void *buffer,int bytes);
extern int proc_pidpath(int pid,void *buffer,uint32_t bytes);
struct st_prefs_swap_usage {uint64_t su_total,su_avail,su_used;uint32_t su_pagesize;int32_t su_encrypted;};
static NSDictionary *STPrefsReadSettings(void) {
    id object=STPathsReadObject(ST_SETTINGS_LEAF,NULL);
    return [object isKindOfClass:NSDictionary.class]?object:@{};
}
static NSMutableArray *STPrefsReadProtected(void) {
    id object=STPathsReadObject(ST_PROTECT_LEAF,NULL);
    return [object isKindOfClass:NSArray.class]?[object mutableCopy]:[NSMutableArray array];
}
static dispatch_queue_t STPrefsIOQueue(void) {
    static dispatch_queue_t queue;static dispatch_once_t once;
    dispatch_once(&once,^{queue=dispatch_queue_create("dev.pear.swaptune.prefs-io",DISPATCH_QUEUE_SERIAL);});
    return queue;
}
// Accessed only on STPrefsIOQueue. A save invalidates any earlier service receipt.
static NSTimeInterval STPrefsReceiptFloor;
static NSDictionary *STPrefsLoadSnapshot(void);
@interface STPrefsBaseController : PSListController {
    int _stToken, _stRuntimeToken; BOOL _stWatching, _stRuntimeWatching, _stVisible, _stRefreshing, _stRefreshAgain, _stScheduled;
    BOOL _stSaving, _stSaveFailed; NSUInteger _stGeneration;
    NSDictionary *_stSnapshot;
}
- (void)settingsDidChange;
- (NSDictionary *)loadSnapshot;
- (void)prepareRows:(NSArray *)rows;
- (BOOL)canSave;
- (void)saveLeaf:(NSString *)leaf transform:(id (^)(id))transform;
- (void)saveSetting:(NSString *)key value:(NSNumber *)value;
- (void)showSaveError;
@end
@implementation STPrefsBaseController
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];_stVisible=YES;_stGeneration++;
    _stSnapshot=nil;_specifiers=nil;[self reloadSpecifiers];
    if(!_stWatching) {
        __weak STPrefsBaseController *weakSelf=self;
        _stWatching=notify_register_dispatch(STPathsSettingsChangedNotification.UTF8String,&_stToken,dispatch_get_main_queue(),^(int token){
            (void)token;[weakSelf settingsDidChange];
        })==NOTIFY_STATUS_OK;
    }
    if(!_stRuntimeWatching) {
        __weak STPrefsBaseController *weakSelf=self;
        _stRuntimeWatching=notify_register_dispatch(STPathsRuntimeChangedNotification.UTF8String,&_stRuntimeToken,dispatch_get_main_queue(),^(int token){
            (void)token;[weakSelf settingsDidChange];
        })==NOTIFY_STATUS_OK;
    }
    [self settingsDidChange];
}
- (void)viewWillDisappear:(BOOL)animated {
    _stVisible=NO;_stGeneration++;_stScheduled=NO;
    if(_stWatching){notify_cancel(_stToken);_stWatching=NO;}
    if(_stRuntimeWatching){notify_cancel(_stRuntimeToken);_stRuntimeWatching=NO;}
    [super viewWillDisappear:animated];
}
- (void)dealloc {if(_stWatching)notify_cancel(_stToken);if(_stRuntimeWatching)notify_cancel(_stRuntimeToken);}
- (NSDictionary *)loadSnapshot {return STPrefsLoadSnapshot();}
- (void)prepareRows:(NSArray *)rows {
    for(PSSpecifier *row in rows) {
        if(row.cellType==PSSwitchCell) {
            if(![row propertyForKey:@"stOriginalEnabled"])
                [row setProperty:[row propertyForKey:@"enabled"]?:@YES forKey:@"stOriginalEnabled"];
            [row setProperty:@(_stSnapshot!=nil&&!_stSaving&&[[row propertyForKey:@"stOriginalEnabled"] boolValue]) forKey:@"enabled"];
        }
    }
}
- (void)settingsDidChange {
    if(!_stVisible)return;
    if(_stRefreshing){_stRefreshAgain=YES;return;}
    if(_stScheduled)return;_stScheduled=YES;
    NSUInteger generation=_stGeneration;__weak STPrefsBaseController *weakSelf=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,100*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        STPrefsBaseController *owner=weakSelf;
        if(!owner||!owner->_stVisible||generation!=owner->_stGeneration)return;
        owner->_stScheduled=NO;owner->_stRefreshing=YES;
        dispatch_async(STPrefsIOQueue(),^{
            // No UIKit work on this queue. The controller is retained only for this read.
            NSDictionary *snapshot=[owner loadSnapshot];
            dispatch_async(dispatch_get_main_queue(),^{
                STPrefsBaseController *live=weakSelf;if(!live)return;
                live->_stRefreshing=NO;
                if(!live->_stVisible||generation!=live->_stGeneration){
                    if(live->_stVisible)[live settingsDidChange];return;
                }
                BOOL changed=![snapshot isEqual:live->_stSnapshot];live->_stSnapshot=snapshot;
                if(changed){live->_specifiers=nil;[live reloadSpecifiers];}
                if(live->_stSaveFailed&&!live->_stSaving){live->_stSaveFailed=NO;[live showSaveError];}
                if(live->_stRefreshAgain){live->_stRefreshAgain=NO;[live settingsDidChange];}
            });
        });
    });
}
- (BOOL)canSave {return _stVisible&&_stSnapshot&&!_stSaving;}
- (void)saveLeaf:(NSString *)leaf transform:(id (^)(id))transform {
    if(![self canSave]){[self reloadSpecifiers];return;}
    _stSaving=YES;_specifiers=nil;[self reloadSpecifiers];
    __weak STPrefsBaseController *weakSelf=self;
    dispatch_async(STPrefsIOQueue(),^{
        // Accepted by the original save queue; diagnostic failure never controls ok.
        STDiagnosticsUIEvent(@"settings_begin",0);
        BOOL changed=NO;NSError *error=nil;
        NSTimeInterval started=NSDate.date.timeIntervalSince1970;
        BOOL ok=STPathsUpdateObject(leaf,transform,&changed,&error);
        if(changed)STPrefsReceiptFloor=started;
        // STPathsUpdateObject returns after its readback and changed notification.
        // A no-op has no notification, so it must not claim saved_notified.
        if(ok&&changed)STDiagnosticsUIEvent(@"settings_saved_notified",0);
        else if(ok)STDiagnosticsUIEvent(@"settings_unchanged",0);
        else if(!ok)STDiagnosticsUIEvent(@"settings_failed",
            error&&error.code>=INT_MIN&&error.code<=INT_MAX?(int)error.code:EIO);
        dispatch_async(dispatch_get_main_queue(),^{
            STPrefsBaseController *live=weakSelf;if(!live)return;
            live->_stSaving=NO;live->_stSaveFailed=!ok;
            // Discard the old snapshot until readback is displayed, including on return.
            live->_stSnapshot=nil;live->_specifiers=nil;
            if(live->_stVisible){[live reloadSpecifiers];[live settingsDidChange];}
        });
    });
}
- (void)saveSetting:(NSString *)key value:(NSNumber *)value {
    [self saveLeaf:ST_SETTINGS_LEAF transform:^id(id old){
        NSMutableDictionary *settings=[old isKindOfClass:NSDictionary.class]?[old mutableCopy]:[NSMutableDictionary dictionary];
        settings[key]=value;
        return settings;
    }];
}
- (void)showSaveError {
    if(!_stVisible){_stSaveFailed=YES;return;}
    if(self.presentedViewController){_stSaveFailed=YES;return;}
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"没有保存" message:@"隐根路径、旧配置迁移或保存读回未通过；旧文件已保留，不会写真实 var。请查看配置路径状态后重试。" preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}
@end

#pragma mark - the apps the picker lists

@interface STPrefsApp : NSObject
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *bundlePath;
@end

@implementation STPrefsApp
- (BOOL)isEqual:(id)object {
    return [object isKindOfClass:STPrefsApp.class]&&[self.identifier isEqual:[object identifier]]&&[self.name isEqual:[object name]]&&
        (self.bundlePath==[object bundlePath]||[self.bundlePath isEqual:[object bundlePath]]);
}
- (NSUInteger)hash {return self.identifier.hash^self.name.hash;}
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
        SEL urlSel=NSSelectorFromString(@"bundleURL");
        id url=[proxy respondsToSelector:urlSel]?((id(*)(id,SEL))objc_msgSend)(proxy,urlSel):nil;
        if([url isKindOfClass:NSURL.class]&&[url isFileURL])app.bundlePath=[url path];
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
        app.bundlePath = path;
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

#pragma mark - keyboard bundle inventory (shared serial I/O queue only)

static BOOL STPrefsBundleEntry(NSString *path,BOOL directory) {
    struct stat entry;
    if(!path.length||lstat(path.fileSystemRepresentation,&entry))return NO;
    return directory?S_ISDIR(entry.st_mode):S_ISREG(entry.st_mode);
}
static NSDictionary *STPrefsBundleInfo(NSString *directory) {
    NSString *path=[directory stringByAppendingPathComponent:@"Info.plist"];
    if(!STPrefsBundleEntry(path,NO))return nil;
    return [NSDictionary dictionaryWithContentsOfFile:path];
}
static NSArray<NSDictionary *> *STPrefsKeyboardBundles(void) {
    NSMutableArray *rows=[NSMutableArray array];NSMutableSet *seen=[NSMutableSet set];
    // Reuse exactly the existing app inventory; never enumerate extension processes.
    for(STPrefsApp *app in STPrefsInstalledApps()) {
        NSString *parent=app.bundlePath;
        if(!STKIdentifierValid(app.identifier)||![parent hasSuffix:@".app"]||!STPrefsBundleEntry(parent,YES))continue;
        NSDictionary *parentInfo=STPrefsBundleInfo(parent);
        if(![parentInfo[@"CFBundleIdentifier"] isEqual:app.identifier])continue;
        NSString *plugins=[parent stringByAppendingPathComponent:@"PlugIns"];
        if(!STPrefsBundleEntry(plugins,YES))continue;
        for(NSString *entry in [NSFileManager.defaultManager contentsOfDirectoryAtPath:plugins error:NULL]) {
            if(![entry hasSuffix:@".appex"])continue;
            NSString *extension=[plugins stringByAppendingPathComponent:entry];
            if(!STPrefsBundleEntry(extension,YES))continue;
            NSDictionary *info=STPrefsBundleInfo(extension);id point=info[@"NSExtension"];
            if(![point isKindOfClass:NSDictionary.class]||![point[@"NSExtensionPointIdentifier"] isEqual:@"com.apple.keyboard-service"])continue;
            NSString *exe=info[@"CFBundleExecutable"];
            if(!STKText(exe,255,YES))continue;
            NSString *path=[extension stringByAppendingPathComponent:exe];
            NSDictionary *parts=STKPathParts(path),*identity=STKIdentity(path,parentInfo,info);
            if(!identity||![parts[@"parentDirectory"] isEqual:parent]||![parts[@"extensionDirectory"] isEqual:extension]||
               !STPrefsBundleEntry(path,NO)||!STPrefsBundleEntry([parent stringByAppendingPathComponent:identity[@"parentExecutable"]],NO))continue;
            NSDictionary *pair=@{@"parent":identity[@"parentIdentifier"],@"extension":identity[@"extensionIdentifier"]};
            if(!STKSettingsValid(@{@"keyboard_targets":@[pair]})||[seen containsObject:pair])continue;
            [seen addObject:pair];
            NSString *name=info[@"CFBundleDisplayName"];
            if(![name isKindOfClass:NSString.class]||!name.length)name=info[@"CFBundleName"];
            if(![name isKindOfClass:NSString.class]||!name.length)name=pair[@"extension"];
            [rows addObject:@{@"target":pair,@"name":name,@"parentName":app.name,@"identity":identity}];
        }
    }
    return [rows sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b){
        NSComparisonResult order=[a[@"parentName"] localizedCaseInsensitiveCompare:b[@"parentName"]];
        if(order==NSOrderedSame)order=[a[@"name"] localizedCaseInsensitiveCompare:b[@"name"]];
        if(order==NSOrderedSame)order=[a[@"target"][@"parent"] compare:b[@"target"][@"parent"]];
        return order==NSOrderedSame?[a[@"target"][@"extension"] compare:b[@"target"][@"extension"]]:order;
    }];
}

#pragma mark - the picker

@interface STProtectListController : STPrefsBaseController
@end

@implementation STProtectListController

// Runs only on the shared serial I/O queue, never while constructing rows.
- (NSDictionary *)loadSnapshot {
    NSDictionary *snapshot=[super loadSnapshot];
    return @{@"settings":snapshot[@"settings"],@"protected":snapshot[@"protected"],
        @"protectionText":snapshot[@"protectionText"],@"apps":STPrefsInstalledApps()};
}

- (NSArray *)specifiers {
    if (_specifiers == nil) {
        NSArray<STPrefsApp *> *apps = _stSnapshot[@"apps"]?:@[];
        NSMutableArray *list = [NSMutableArray array];
        PSSpecifier *group = [PSSpecifier groupSpecifierWithName:
            [NSString stringWithFormat:@"受保护应用（%lu 个可选）", (unsigned long)apps.count]];
        [group setProperty:!_stSnapshot?@"正在后台读取应用列表…":[NSString stringWithFormat:
            @"已保存 %lu 个选择。后台自动应用；选项已保存≠当前已生效。%@%@",
            (unsigned long)[_stSnapshot[@"protected"] count], _stSnapshot[@"protectionText"]?:@"未收到保护回执",
            apps.count?@"":@"。未读到可选应用，请返回后重试；原名单未清空"]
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
    [self prepareRows:_specifiers];
    return _specifiers;
}

- (id)appEnabled:(PSSpecifier *)specifier {
    NSString *identifier = [specifier propertyForKey:@"identifier"];
    return @([_stSnapshot[@"protected"] containsObject:identifier]);
}

- (void)setAppEnabled:(id)value specifier:(PSSpecifier *)specifier {
    NSString *identifier = [specifier propertyForKey:@"identifier"];
    if(![identifier isKindOfClass:NSString.class]||!identifier.length)return;
    BOOL enabled=[value boolValue];
    [self saveLeaf:ST_PROTECT_LEAF transform:^id(id old){
        NSMutableArray *ids=[old isKindOfClass:NSArray.class]?[old mutableCopy]:[NSMutableArray array];
        if(enabled){if(![ids containsObject:identifier])[ids addObject:identifier];}
        else[ids removeObject:identifier];
        return [ids sortedArrayUsingSelector:@selector(compare:)];
    }];
}

@end

#pragma mark - independent keyboard protection

@interface STKeyboardListController : STPrefsBaseController
@end
@implementation STKeyboardListController
- (NSDictionary *)loadSnapshot {
    NSMutableDictionary *snapshot=[[super loadSnapshot] mutableCopy];
    snapshot[@"keyboardBundles"]=STPrefsKeyboardBundles();
    return [snapshot copy];
}
- (PSSpecifier *)keyboardRow:(NSString *)name target:(NSDictionary *)pair available:(BOOL)available {
    PSSpecifier *row=[PSSpecifier preferenceSpecifierNamed:name target:self
        set:@selector(setKeyboardSelected:specifier:) get:@selector(keyboardSelected:) detail:nil cell:PSSwitchCell edit:nil];
    [row setProperty:pair forKey:@"keyboardTarget"];
    BOOL selected=STKSelected(_stSnapshot[@"settings"],pair[@"parent"],pair[@"extension"]);
    [row setProperty:@(selected||(available&&[STKTargets(_stSnapshot[@"settings"]) count]<128)) forKey:@"stOriginalEnabled"];
    return row;
}
- (NSArray *)specifiers {
    if(!_specifiers) {
        NSMutableArray *list=[NSMutableArray array];NSDictionary *settings=_stSnapshot[@"settings"];
        NSArray *bundles=_stSnapshot[@"keyboardBundles"]?:@[],*targets=STKTargets(settings)?:@[];
        PSSpecifier *intro=[PSSpecifier groupSpecifierWithName:@"独立键盘保护"];
        [intro setProperty:@"默认关闭，仍受后台总开关控制，独立选择、不借用主App保护名单。只匹配所选第三方键盘的父App与扩展完整标识，不读取输入内容。关闭或取消选择仅请求撤销；不表示已全部恢复。" forKey:@"footerText"];
        [list addObject:intro];
        [list addObject:[PSSpecifier preferenceSpecifierNamed:@"启用键盘保护（独立）" target:self
            set:@selector(setKeyboardEnabled:specifier:) get:@selector(keyboardEnabled:) detail:nil cell:PSSwitchCell edit:nil]];
        PSSpecifier *summary=[PSSpecifier groupSpecifierWithName:[NSString stringWithFormat:@"第三方键盘（%lu 个可选）",(unsigned long)bundles.count]];
        [summary setProperty:!_stSnapshot?@"正在后台读取键盘扩展…":[NSString stringWithFormat:
            @"已保存 %lu 个选择（最多 128 个）；保存不等于已生效。%@",(unsigned long)targets.count,
            bundles.count?@"仅列出父App的 PlugIns 内、身份校验通过的键盘扩展。":@"本次未识别到符合条件的键盘，请返回后重试；原选择不自动清空。"] forKey:@"footerText"];
        [list addObject:summary];NSMutableSet *available=[NSMutableSet set];
        for(NSDictionary *bundle in bundles) {
            NSDictionary *pair=bundle[@"target"];[available addObject:pair];
            PSSpecifier *group=[PSSpecifier groupSpecifierWithName:bundle[@"parentName"]];
            [group setProperty:[NSString stringWithFormat:@"父App：%@\n键盘扩展：%@",pair[@"parent"],pair[@"extension"]] forKey:@"footerText"];
            [list addObject:group];[list addObject:[self keyboardRow:bundle[@"name"] target:pair available:YES]];
        }
        for(NSDictionary *pair in targets) {
            if([available containsObject:pair])continue;
            PSSpecifier *group=[PSSpecifier groupSpecifierWithName:@"未识别的已保存选择"];
            [group setProperty:[NSString stringWithFormat:@"父App：%@\n扩展：%@\n当前未通过键盘枚举，只允许取消，不把它作为可新增的键盘。",pair[@"parent"],pair[@"extension"]] forKey:@"footerText"];
            [list addObject:group];[list addObject:[self keyboardRow:@"保留此已保存选择" target:pair available:NO]];
        }
        PSSpecifier *recovery=[PSSpecifier groupSpecifierWithName:@"撤销与剩余记录"];
        [recovery setProperty:_stSnapshot[@"recoveryText"]?:@"正在读取；剩余数未知。" forKey:@"footerText"];
        [list addObject:recovery];_specifiers=list;
    }
    [self prepareRows:_specifiers];return _specifiers;
}
- (id)keyboardEnabled:(PSSpecifier *)specifier {
    (void)specifier;return @(STKEnabled(_stSnapshot[@"settings"]));
}
- (void)setKeyboardEnabled:(id)value specifier:(PSSpecifier *)specifier {
    (void)specifier;NSNumber *enabled=[value boolValue]?@YES:@NO;
    [self saveLeaf:ST_SETTINGS_LEAF transform:^id(id old){
        if(!STKSettingsValid(old?:@{}))return nil;
        NSMutableDictionary *settings=old?[old mutableCopy]:[NSMutableDictionary dictionary];
        settings[@"keyboard_protection_enabled"]=enabled;
        return STKSettingsValid(settings)?settings:nil;
    }];
}
- (id)keyboardSelected:(PSSpecifier *)specifier {
    NSDictionary *pair=[specifier propertyForKey:@"keyboardTarget"];
    return @(STKSelected(_stSnapshot[@"settings"],pair[@"parent"],pair[@"extension"]));
}
- (void)setKeyboardSelected:(id)value specifier:(PSSpecifier *)specifier {
    NSDictionary *pair=[specifier propertyForKey:@"keyboardTarget"];
    if(!pair||!STKSettingsValid(@{@"keyboard_targets":@[pair]}))return;
    BOOL enabled=[value boolValue],available=NO;
    for(NSDictionary *bundle in _stSnapshot[@"keyboardBundles"])
        if([bundle[@"target"] isEqual:pair]){available=YES;break;}
    if(enabled&&!available){[self reloadSpecifier:specifier];return;}
    [self saveLeaf:ST_SETTINGS_LEAF transform:^id(id old){
        if(!STKSettingsValid(old?:@{}))return nil;
        NSMutableDictionary *settings=old?[old mutableCopy]:[NSMutableDictionary dictionary];
        NSMutableArray *targets=[STKTargets(settings) mutableCopy];
        if(enabled) {
            if(!STKSelected(settings,pair[@"parent"],pair[@"extension"])) {
                if(targets.count>=128)return nil;
                [targets addObject:pair];
            }
        } else [targets removeObject:pair];
        settings[@"keyboard_targets"]=[targets sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b){
            NSComparisonResult order=[a[@"parent"] compare:b[@"parent"]];
            return order==NSOrderedSame?[a[@"extension"] compare:b[@"extension"]]:order;
        }];
        return STKSettingsValid(settings)?settings:nil;
    }];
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

@implementation STCapacityListController

- (NSArray *)specifiers {
    if (_specifiers == nil) {
        NSMutableArray *list = [NSMutableArray array];
        PSSpecifier *group = [PSSpecifier groupSpecifierWithName:@"容量档位"];
        [group setProperty:!_stSnapshot?@"正在后台读取容量…":[NSString stringWithFormat:
                                @"%@。开启调优后仅提高配置上限；缩小和撤销待办。保存≠生效，上限≠已分配容量。%@。不会删除文件。",
                                _stSnapshot[@"capacityText"], _stSnapshot[@"capacityResultText"]]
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
    [self prepareRows:_specifiers];
    return _specifiers;
}

- (id)capacity:(PSSpecifier *)specifier {
    NSNumber *size = [specifier propertyForKey:@"capacity"];
    return @([size isEqual:_stSnapshot[@"settings"][@"capacity_mb"]]);
}

- (void)setCapacity:(id)value specifier:(PSSpecifier *)specifier {
    if (![value boolValue]) {
        // Turning the current one off would leave no choice; put it back.
        [self reloadSpecifier:specifier];
        return;
    }
    NSNumber *size = [specifier propertyForKey:@"capacity"];
    if([STCapacityValues() containsObject:size])[self saveSetting:@"capacity_mb" value:size];
}

@end

#pragma mark - read-only freezer item results
@interface STFreezerResultsController : STPrefsBaseController
@end
@implementation STFreezerResultsController
- (NSArray *)specifiers {
    if(!_specifiers) {
        NSMutableArray *list=[NSMutableArray array];NSDictionary *rows=_stSnapshot[@"freezerDetails"];
        NSDictionary *labels=@{@"kern.memorystatus_freeze_private_shared_pages_ratio":@"私有/共享页比例",@"kern.memorystatus_freeze_pages_max":@"单次冻结页数上限",
            @"kern.memorystatus_freeze_pages_min":@"单次冻结页数下限",@"kern.memorystatus_freeze_processes_max":@"冻结进程上限",
            @"kern.memorystatus_max_freeze_demotions_daily":@"每日降档上限",@"kern.memorystatus_freeze_max_candidate_band":@"候选优先级范围",
            @"kern.memorystatus_freeze_min_processes":@"冻结进程下限",@"kern.memorystatus_apps_idle_delay_time":@"应用空闲等待",
            @"kern.memorystatus_sysprocs_idle_delay_time":@"系统进程空闲等待",@"kern.memorystatus_swap_all_apps":@"整应用换出",
            @"vm.vm_page_free_target":@"空闲页自选目标",@"vm.vm_ripe_target_age_in_secs":@"页龄自选目标"};
        NSDictionary *states=@{@"applied":@"已应用并读回",@"unchanged":@"原值一致",@"planned":@"仅预览",@"unsupported":@"不适用",
            @"failed":@"失败",@"deferred":@"暂缓",@"conflict":@"冲突"};
        PSSpecifier *intro=[PSSpecifier groupSpecifierWithName:@"冻结参数明细"];
        [intro setProperty:!_stSnapshot?@"正在读取当前配置回执…":!rows.count?@"当前没有逐项执行回执；未选择冻结调优时不会为验证而读取或改动系统值。":@"仅展示本设备、本次开机、当前配置的逐项回执；不是性能或永久保活证明。" forKey:@"footerText"];
        [list addObject:intro];NSUInteger count=0;
        for(NSString *key in [[rows allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
            if(count++>=48)break;NSDictionary *row=rows[key];if(![row isKindOfClass:NSDictionary.class])continue;
            PSSpecifier *group=[PSSpecifier groupSpecifierWithName:labels[key]?:@"自选参数"];
            NSString *state=states[row[@"state"]]?:@"未确认",*reason=[row[@"reason"] isKindOfClass:NSString.class]?row[@"reason"]:@"无原因回执";
            [group setProperty:[NSString stringWithFormat:@"%@：%@",state,reason] forKey:@"footerText"];
            [list addObject:group];
        }
        _specifiers=list;
    }
    return _specifiers;
}
@end

#pragma mark - the root pane

@interface STPrefsRootListController : STPrefsBaseController {
    int _stDiagnosticsToken;
    BOOL _stDiagnosticsWatching, _stDiagnosticsReading, _stDiagnosticsReadAgain;
    BOOL _stDiagnosticsSaving, _stDiagnosticsSaveFailed, _stDiagnosticsActionPending;
    NSDictionary *_stDiagnosticsSnapshot;
}
- (void)refreshDiagnostics;
- (void)showDiagnosticsSaveErrorIfNeeded;
- (BOOL)showDiagnosticsMessage:(NSString *)title message:(NSString *)message;
- (void)readDiagnosticsForCopy:(BOOL)copyRequested;
- (id)detailedDiagnostics:(PSSpecifier *)specifier;
- (void)setDetailedDiagnostics:(id)value specifier:(PSSpecifier *)specifier;
- (void)viewDiagnostics;
- (void)copyDiagnostics;
- (id)freezerSelectionText:(PSSpecifier *)specifier;
- (id)coreTuningSelected:(PSSpecifier *)specifier;
- (void)setCoreTuningSelected:(id)value specifier:(PSSpecifier *)specifier;
@end
static NSString *STPrefsDeviceValue(const char *key) {
    char value[256]={0};size_t size=sizeof(value);
    if(sysctlbyname(key,value,&size,NULL,0)||!size||size>sizeof(value))return nil;
    value[sizeof(value)-1]=0;return [NSString stringWithUTF8String:value];
}
static NSDictionary *STPrefsStatusNow(NSDictionary *settings,NSArray *protected) {
    id status=STPathsReadObject(ST_STATUS_LEAF,NULL);
    if(![status isKindOfClass:NSDictionary.class]||![status[@"schema"] isEqual:@5]||
       ![status[@"parameterPolicy"] isEqual:@"explicit-core-v2"])return nil;
    NSError *journalError=nil;id journal=STPathsReadObject(ST_BACKUP_LEAF,&journalError);
    if((journalError&&journalError.code!=ENOENT)||(journal&&![journal isKindOfClass:NSDictionary.class])||
       ![status[@"capacityPolicy"] isEqual:@"increase-only-19F77-v1"]||
       ![status[@"capacityRecord"] isEqual:journal[@"capacity"]?:@{}])return nil;
    id recovery=status[@"recovery"];
    if(recovery&&(![recovery isKindOfClass:NSDictionary.class]||
       (recovery[@"journalSnapshot"]&&![recovery[@"journalSnapshot"] isEqual:journal?:@{}])))return nil;
    if([journal isKindOfClass:NSDictionary.class]&&[journal[@"quiesced"] boolValue]&&
       !([status[@"lifecycle"] isKindOfClass:NSDictionary.class]&&[status[@"lifecycle"][@"operation"] isEqual:@"restore-only"]&&
         [status[@"lifecycle"][@"journalSnapshot"] isEqual:journal]))return nil;
    if(![status[@"settingsSnapshot"] isEqual:settings]||![status[@"protectionSnapshot"] isEqual:protected])return nil;
    struct timeval boot={0};size_t size=sizeof(boot);
    if(sysctlbyname("kern.boottime",&boot,&size,NULL,0)||size!=sizeof(boot))return nil;
    id stamp=status[@"boot"],device=status[@"device"],taken=status[@"takenAt"];
    if(![stamp isKindOfClass:NSDictionary.class]||
       ![stamp[@"seconds"] isKindOfClass:NSNumber.class]||![stamp[@"microseconds"] isKindOfClass:NSNumber.class]||
       [stamp[@"seconds"] longLongValue]!=boot.tv_sec||[stamp[@"microseconds"] longLongValue]!=boot.tv_usec)return nil;
    if(![device isKindOfClass:NSDictionary.class]||
       ![device[@"hw.machine"] isEqual:STPrefsDeviceValue("hw.machine")]||
       ![device[@"kern.osversion"] isEqual:STPrefsDeviceValue("kern.osversion")])return nil;
    NSTimeInterval time=[taken isKindOfClass:NSDate.class]?[taken timeIntervalSince1970]:
        ([taken isKindOfClass:NSNumber.class]?[taken doubleValue]:0);
    if(!isfinite(time)||time<boot.tv_sec||time>NSDate.date.timeIntervalSince1970+5||time<STPrefsReceiptFloor)return nil;
    // Also reject a receipt older than disk configuration after Settings restarts.
    NSString *directory=STPathsPreferencesDirectory();if(!directory.length)return nil;
    for(NSString *leaf in @[ST_SETTINGS_LEAF,ST_PROTECT_LEAF]) {
        struct stat info;NSString *path=[directory stringByAppendingPathComponent:leaf];
        if(lstat(path.fileSystemRepresentation,&info)==0) {
            if(!S_ISREG(info.st_mode)||time<(double)info.st_mtimespec.tv_sec+(double)info.st_mtimespec.tv_nsec/1e9)return nil;
        } else if(errno!=ENOENT)return nil;
    }
    BOOL enabled=STPathsStrictBoolean(settings[@"tuning_enabled"])&&[settings[@"tuning_enabled"] boolValue];
    if(!STPathsStrictBoolean(status[@"tuningEnabled"])||[status[@"tuningEnabled"] boolValue]!=enabled)return nil;
    if(![@[@"applied",@"partial",@"disabled",@"quiesced",@"failed",@"conflict"] containsObject:status[@"state"]?:@""]||
       ![status[@"features"] isKindOfClass:NSDictionary.class])return nil;
    return status;
}
static NSString *STPrefsFeatureText(NSDictionary *status,NSString *key) {
    id feature=status[@"features"][key];
    if(![feature isKindOfClass:NSDictionary.class])return @"未收到当前功能回执";
    NSDictionary *names=@{@"applied":@"已应用（服务回执）",@"unchanged":@"未改动（服务回执）",@"partial":@"部分完成 · 查看逐项结果",@"unsupported":@"当前不支持",
        @"deferred":@"已暂缓",@"failed":@"执行失败",@"disabled":@"已关闭"};
    id state=feature[@"state"],reason=feature[@"reason"],details=feature[@"detailsText"];
    NSString *name=[state isKindOfClass:NSString.class]?names[state]:nil;
    if(!name)return @"回执状态未知 · 未确认生效";
    NSMutableArray *parts=[NSMutableArray array];
    if([reason isKindOfClass:NSString.class]&&[reason length])[parts addObject:reason];
    if([details isKindOfClass:NSString.class]&&[details length])[parts addObject:details];
    id observed=feature[@"observedAt"];double checked=[observed isKindOfClass:NSNumber.class]?[observed doubleValue]:NAN;
    id taken=status[@"takenAt"];double receipt=[taken isKindOfClass:NSNumber.class]?[taken doubleValue]:NAN;
    double boot=[status[@"boot"][@"seconds"] doubleValue];
    if(STPathsStrictBoolean(observed)||!isfinite(checked)||!isfinite(receipt)||checked<boot||checked>receipt+5)
        [parts addObject:@"本项检查时间未记录；不能用总回执时间代替"];
    else [parts addObject:[NSString stringWithFormat:@"本项最近记录检查 %@（不代表实时在线）",[NSDate dateWithTimeIntervalSince1970:checked]]];
    return parts.count?[NSString stringWithFormat:@"%@ · %@",name,[parts componentsJoinedByString:@"；"]]:name;
}
static NSString *STPrefsRecoveryText(NSDictionary *status) {
    id recovery=status[@"recovery"];
    if(![recovery isKindOfClass:NSDictionary.class])return @"尚无可信恢复回执；剩余事项未知，关闭不等于全部恢复。";
    id journal=recovery[@"journalSnapshot"];
    if(![journal isKindOfClass:NSDictionary.class])
        return @"尚无当前执行记录的可信读回；剩余事项未知，关闭不等于全部恢复。";
    for(NSString *key in @[@"remainingKnobs",@"remainingMainProtection",@"remainingKeyboardProtection"]) {
        id number=recovery[key];
        if(![number isKindOfClass:NSNumber.class]||STPathsStrictBoolean(number)||!strchr("cCsSiIlLqQ",[number objCType][0])||[number longLongValue]<0)
            return @"恢复计数无效；剩余事项未知，不能称已恢复。";
    }
    if(!STPathsStrictBoolean(recovery[@"remainingCapacity"]))return @"容量恢复记录未知，不能称已恢复。";
    if([journal count]) {
        if(![journal[@"knobs"] isKindOfClass:NSDictionary.class]||![journal[@"protectionRecords"] isKindOfClass:NSArray.class])return @"恢复记录结构无效；剩余事项未知。";
        NSUInteger main=0,keyboard=0;
        for(id record in journal[@"protectionRecords"]) {
            if(![record isKindOfClass:NSDictionary.class])return @"保护记录无效；剩余事项未知。";
            if([record[@"origin"] isEqual:@"stband-v1"])main++;
            else if([record[@"origin"] isEqual:@"stkeyboard-v1"])keyboard++;
            else return @"存在未知保护记录；不能称已恢复。";
        }
        if([recovery[@"remainingKnobs"] unsignedIntegerValue]!=[journal[@"knobs"] count]||
           [recovery[@"remainingMainProtection"] unsignedIntegerValue]!=main||[recovery[@"remainingKeyboardProtection"] unsignedIntegerValue]!=keyboard||
           [recovery[@"remainingCapacity"] boolValue]!=(journal[@"capacity"]!=nil))return @"恢复计数与执行记录不符；剩余事项未知。";
    } else if([recovery[@"remainingKnobs"] unsignedIntegerValue]||[recovery[@"remainingMainProtection"] unsignedIntegerValue]||
              [recovery[@"remainingKeyboardProtection"] unsignedIntegerValue]||[recovery[@"remainingCapacity"] boolValue])return @"空记录与恢复计数不符；剩余事项未知。";
    return [NSString stringWithFormat:@"仍有参数 %@ 项、主App %@ 项、键盘 %@ 项、容量 %@ 项记录。记录不等于仍在生效；未知不重放。容量即时缩回尚未实现，关闭不等于全部恢复。",
        recovery[@"remainingKnobs"],recovery[@"remainingMainProtection"],recovery[@"remainingKeyboardProtection"],
        [recovery[@"remainingCapacity"] boolValue]?@1:@0];
}
// This entire snapshot (including filesystem observations) is built off-main.
static NSDictionary *STPrefsLoadSnapshot(void) {
    NSDictionary *settings=STPrefsReadSettings();NSArray *protected=STPrefsReadProtected();
    NSDictionary *status=STPrefsStatusNow(settings,protected);
    NSString *storage=STPathsResolutionError()?@"隐根不可验证 · 不允许保存":
        STPathsMaintenancePending()?@"迁移事务未完成 · 保存暂停，原件保留":
        STPathsMigrationWarning()?@"旧配置需安全迁移 · 当前保存被阻断":
        STPathsPreferencesDirectory()?@"已解析当前隐根 · 保存时读回":@"未解析 · 不写真实 var";
    STPrefsSwapState swap=STPrefsSwapStateNow();
    NSString *usage=swap.usageReadable?[NSString stringWithFormat:@"%.0f / %.0f MB（仅观察）",
        (double)swap.usedBytes/1048576.0,(double)swap.totalBytes/1048576.0]:@"无法读取 vm.swapusage";
    NSString *files=!swap.folderReadable?@"真实系统与引导视图均无法读取":!swap.count?@"尚无 swap 文件":
        [NSString stringWithFormat:@"%u 个 · %llu MB（未判定可删除）",swap.count,swap.bytes>>20];
    int32_t value=0;size_t size=sizeof(value);
    NSString *kernel=sysctlbyname("kern.memorystatus_swap_all_apps",&value,&size,NULL,0)||size!=sizeof(value)?
        @"本系统无可读接口 · 未启用":[NSString stringWithFormat:@"内核当前 %d · 不代表本工具已应用",value];
    NSDictionary *names=@{@"applied":@"已应用（服务回执）",@"partial":@"部分完成 · 查看各项原因",
        @"disabled":@"已关闭（服务回执）",@"quiesced":@"已停用 · 本工具记录已处理，设置保留",@"failed":@"执行失败",@"conflict":@"存在冲突 · 未完成"};
    NSString *overall=status?names[status[@"state"]]:@"未收到当前配置回执 · 未确认生效";
    id taken=status[@"takenAt"];
    NSDate *date=[taken isKindOfClass:NSDate.class]?taken:
        ([taken isKindOfClass:NSNumber.class]?[NSDate dateWithTimeIntervalSince1970:[taken doubleValue]]:nil);
    NSString *receipt=date?[NSString stringWithFormat:@"最近回执 %@ · 不代表服务实时在线",date]:@"未收到本设备本次开机有效回执";
    return @{@"settings":settings,@"protected":[protected copy],@"storageText":storage,
        @"capacityText":settings[@"capacity_mb"]?[NSString stringWithFormat:@"%@ MB · 已保存",settings[@"capacity_mb"]]:@"未设置 · 保持系统现状",
        @"swapUsageText":usage,@"swapFilesText":files,@"kernelSwapAllText":kernel,
        @"daemonText":receipt,@"applyStatusText":overall,
        @"freezerText":STPrefsFeatureText(status,@"freezer"),@"capacityResultText":STPrefsFeatureText(status,@"capacity"),
        @"freezerDetails":[status[@"features"][@"freezer"][@"details"] isKindOfClass:NSDictionary.class]?status[@"features"][@"freezer"][@"details"]:@{},
        @"protectionText":STPrefsFeatureText(status,@"protection"),
        @"customTargetsText":STPrefsFeatureText(status,@"customTargets"),@"recoveryText":STPrefsRecoveryText(status)};
}

// Only the shared snapshot queue calls this; no ordinary settings/runtime scan.
static NSDictionary *STPrefsDiagnosticsSnapshot(void) {
    id summary=STDiagnosticsReadSummary();
    if(![summary isKindOfClass:NSDictionary.class]||[summary count]!=3)return nil;
    id text=summary[@"text"],detailed=summary[@"detailed"],valid=summary[@"controlValid"];
    if(![text isKindOfClass:NSString.class]||![text length]||[text length]>20*1024||
       [text lengthOfBytesUsingEncoding:NSUTF8StringEncoding]>20*1024||
       !STPathsStrictBoolean(detailed)||!STPathsStrictBoolean(valid))return nil;
    return @{@"text":[text copy],@"detailed":detailed,@"controlValid":valid};
}

@implementation STPrefsRootListController

- (void)viewWillAppear:(BOOL)animated {
    _stDiagnosticsSnapshot=nil;
    [super viewWillAppear:animated];
    if(!_stDiagnosticsWatching) {
        NSUInteger generation=_stGeneration;__weak STPrefsRootListController *weakSelf=self;
        _stDiagnosticsWatching=notify_register_dispatch(STPathsDiagnosticsChangedNotification.UTF8String,
            &_stDiagnosticsToken,dispatch_get_main_queue(),^(int token){
                (void)token;STPrefsRootListController *live=weakSelf;
                if(!live||!live->_stVisible||generation!=live->_stGeneration)return;
                [live refreshDiagnostics];
            })==NOTIFY_STATUS_OK;
    }
    [self refreshDiagnostics];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];[self showDiagnosticsSaveErrorIfNeeded];
}
- (void)viewWillDisappear:(BOOL)animated {
    _stDiagnosticsReadAgain=NO;_stDiagnosticsSaveFailed=NO;
    if(_stDiagnosticsWatching){notify_cancel(_stDiagnosticsToken);_stDiagnosticsWatching=NO;}
    [super viewWillDisappear:animated];
}
- (void)dealloc {if(_stDiagnosticsWatching)notify_cancel(_stDiagnosticsToken);}

- (void)prepareRows:(NSArray *)rows {
    [super prepareRows:rows];
    for(PSSpecifier *row in rows) {
        NSString *role=[row propertyForKey:@"stDiagnosticsRole"];
        if([role isEqual:@"group"]) {
            NSString *state=_stDiagnosticsSaveFailed?@"详细记录没有确认保存；未请求调优，请重试。":
                _stDiagnosticsSaving?@"正在保存并读回独立开关；尚未确认。":
                !_stDiagnosticsSnapshot?@"摘要尚未读到；详细开关暂不可用。":
                ![_stDiagnosticsSnapshot[@"controlValid"] boolValue]?@"诊断控制无效；开关暂不可用，不代表已关闭。":
                [_stDiagnosticsSnapshot[@"detailed"] boolValue]?@"详细记录已读回：开启。":@"详细记录已读回：关闭（默认）。";
            [row setProperty:[state stringByAppendingString:@" 仅查看或复制本地脱敏摘要，不执行旧报告扫描、不自动上传。独立开关不会更改后台总开关或触发调优。"] forKey:@"footerText"];
        } else if([@[@"detailed",@"view",@"copy"] containsObject:role?:@""]) {
            BOOL enabled=_stVisible&&!_stDiagnosticsSaving&&!_stDiagnosticsActionPending;
            if([role isEqual:@"detailed"])enabled=enabled&&[_stDiagnosticsSnapshot[@"controlValid"] boolValue];
            [row setProperty:@(enabled) forKey:@"enabled"];
        }
    }
}

- (void)refreshDiagnostics {
    if(!_stVisible)return;
    if(_stDiagnosticsReading){_stDiagnosticsReadAgain=YES;return;}
    _stDiagnosticsReading=YES;
    NSUInteger generation=_stGeneration;__weak STPrefsRootListController *weakSelf=self;
    dispatch_async(STPrefsIOQueue(),^{
        NSDictionary *summary=STPrefsDiagnosticsSnapshot();
        dispatch_async(dispatch_get_main_queue(),^{
            STPrefsRootListController *live=weakSelf;if(!live)return;
            live->_stDiagnosticsReading=NO;
            if(!live->_stVisible||generation!=live->_stGeneration){
                live->_stDiagnosticsReadAgain=NO;
                if(live->_stVisible)[live refreshDiagnostics];return;
            }
            BOOL changed=![summary isEqual:live->_stDiagnosticsSnapshot];
            live->_stDiagnosticsSnapshot=summary;
            if(changed)[live reloadSpecifiers];
            [live showDiagnosticsSaveErrorIfNeeded];
            if(live->_stDiagnosticsReadAgain){live->_stDiagnosticsReadAgain=NO;[live refreshDiagnostics];}
            // Intentionally no panel_received/unavailable event on automatic reads:
            // writing one here could notify this observer again indefinitely.
        });
    });
}

- (NSArray *)specifiers {
    if (_specifiers == nil) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    }
    [self prepareRows:_specifiers];
    return _specifiers;
}

// All diagnostic actions below are entered on main; only their I/O blocks touch files.
- (id)detailedDiagnostics:(PSSpecifier *)specifier {
    // Missing/invalid control is unknown, not a confirmed default-off value.
    (void)specifier;
    return [_stDiagnosticsSnapshot[@"controlValid"] boolValue]?_stDiagnosticsSnapshot[@"detailed"]:nil;
}
- (void)setDetailedDiagnostics:(id)value specifier:(PSSpecifier *)specifier {
    (void)specifier;
    if(!_stVisible||_stDiagnosticsSaving||_stDiagnosticsActionPending){[self reloadSpecifiers];return;}
    if(!STPathsStrictBoolean(value)||![_stDiagnosticsSnapshot[@"controlValid"] boolValue]) {
        _stDiagnosticsSaveFailed=YES;[self reloadSpecifiers];[self showDiagnosticsSaveErrorIfNeeded];return;
    }
    BOOL enabled=[value boolValue];
    _stDiagnosticsSaving=YES;_stDiagnosticsSaveFailed=NO;[self reloadSpecifiers];
    NSUInteger generation=_stGeneration;__weak STPrefsRootListController *weakSelf=self;
    dispatch_async(STPrefsIOQueue(),^{
        NSError *error=nil;
        BOOL saved=STDiagnosticsSetDetailed(enabled,&error);
        NSDictionary *summary=STPrefsDiagnosticsSnapshot();
        BOOL confirmed=saved&&[summary[@"controlValid"] boolValue]&&[summary[@"detailed"] boolValue]==enabled;
        dispatch_async(dispatch_get_main_queue(),^{
            STPrefsRootListController *live=weakSelf;if(!live)return;
            live->_stDiagnosticsSaving=NO;
            if(!live->_stVisible||generation!=live->_stGeneration){
                live->_stDiagnosticsSnapshot=nil;
                if(live->_stVisible)[live refreshDiagnostics];return;
            }
            // A departed generation cannot defer an old error into a later visit.
            live->_stDiagnosticsSaveFailed=!confirmed;
            // Never display the requested value optimistically, even on failure.
            live->_stDiagnosticsSnapshot=summary;[live reloadSpecifiers];
            [live showDiagnosticsSaveErrorIfNeeded];
        });
    });
}
- (BOOL)showDiagnosticsMessage:(NSString *)title message:(NSString *)message {
    if(!_stVisible||self.presentedViewController)return NO;
    // Plain text only; no HTML/WebView, attachments or private alert view injection.
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    NSUInteger generation=_stGeneration;__weak STPrefsRootListController *weakSelf=self;
    [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleCancel handler:^(UIAlertAction *action){
        (void)action;
        dispatch_async(dispatch_get_main_queue(),^{
            STPrefsRootListController *live=weakSelf;
            if(!live||!live->_stVisible||generation!=live->_stGeneration)return;
            [live showDiagnosticsSaveErrorIfNeeded];
        });
    }]];
    [self presentViewController:alert animated:YES completion:nil];return YES;
}
- (void)showDiagnosticsSaveErrorIfNeeded {
    if(!_stDiagnosticsSaveFailed||_stDiagnosticsSaving)return;
    if([self showDiagnosticsMessage:@"详细记录未确认保存" message:@"独立诊断控制未通过安全保存或读回；开关以实际读回为准，未请求调优。请稍后重试。"])
        _stDiagnosticsSaveFailed=NO;
}
- (void)viewDiagnostics {[self readDiagnosticsForCopy:NO];}
- (void)copyDiagnostics {[self readDiagnosticsForCopy:YES];}
- (void)readDiagnosticsForCopy:(BOOL)copyRequested {
    if(!_stVisible||_stDiagnosticsSaving||_stDiagnosticsActionPending||self.presentedViewController)return;
    _stDiagnosticsActionPending=YES;[self reloadSpecifiers];
    NSUInteger generation=_stGeneration;__weak STPrefsRootListController *weakSelf=self;
    dispatch_async(STPrefsIOQueue(),^{
        NSDictionary *summary=STPrefsDiagnosticsSnapshot();
        dispatch_async(dispatch_get_main_queue(),^{
            STPrefsRootListController *live=weakSelf;if(!live)return;
            live->_stDiagnosticsActionPending=NO;
            if(!live->_stVisible||generation!=live->_stGeneration){
                if(live->_stVisible)[live reloadSpecifiers];return;
            }
            live->_stDiagnosticsSnapshot=summary;[live reloadSpecifiers];
            if(live.presentedViewController)return;
            if(!summary) {
                if([live showDiagnosticsMessage:@"诊断暂不可用" message:@"未读到符合约定的脱敏摘要；没有执行旧报告扫描或改动设置。请稍后重试。"])
                    dispatch_async(STPrefsIOQueue(),^{STDiagnosticsUIEvent(@"panel_unavailable",EIO);});
                return;
            }
            BOOL shown=NO;
            if(copyRequested) {
                // The only clipboard write; only copyDiagnostics requests YES.
                [UIPasteboard generalPasteboard].string=summary[@"text"];
                shown=[live showDiagnosticsMessage:@"已复制诊断摘要" message:@"已复制当前本地脱敏摘要，没有自动上传。"];
            } else shown=[live showDiagnosticsMessage:@"本地诊断摘要" message:summary[@"text"]];
            // Explicit click + live presentation only; automatic refresh never logs.
            if(shown)dispatch_async(STPrefsIOQueue(),^{STDiagnosticsUIEvent(@"panel_received",0);});
        });
    });
}

// Getters use the main-thread immutable snapshot; no disk/scan/migration here.
- (id)storageText:(PSSpecifier *)specifier {(void)specifier;return _stSnapshot[@"storageText"]?:@"正在后台读取…";}
- (id)capacityText:(PSSpecifier *)specifier {(void)specifier;return _stSnapshot[@"capacityText"]?:@"正在后台读取…";}
- (id)freezerSelectionText:(PSSpecifier *)specifier {
    (void)specifier;BOOL selected=STPathsStrictBoolean(_stSnapshot[@"settings"][@"core_tuning_selected"])&&[_stSnapshot[@"settings"][@"core_tuning_selected"] boolValue];
    return selected?@"已明确选择；仅此后允许按原核心参数申请，结果以逐项回执为准":@"未选择；不覆盖当前系统冻结参数";
}
- (id)coreTuningSelected:(PSSpecifier *)specifier {
    (void)specifier;id value=_stSnapshot[@"settings"][@"core_tuning_selected"];
    return @(STPathsStrictBoolean(value)&&[value boolValue]);
}
- (void)setCoreTuningSelected:(id)value specifier:(PSSpecifier *)specifier {
    (void)specifier;[self saveSetting:@"core_tuning_selected" value:[value boolValue]?@YES:@NO];
}
- (id)tuningEnabled:(PSSpecifier *)specifier {
    (void)specifier;id flag=_stSnapshot[@"settings"][@"tuning_enabled"];
    return @(STPathsStrictBoolean(flag)&&[flag boolValue]);
}
- (void)setTuningEnabled:(id)value specifier:(PSSpecifier *)specifier {
    (void)specifier;[self saveSetting:@"tuning_enabled" value:[value boolValue]?@YES:@NO];
}
- (id)swapUsageText:(PSSpecifier *)specifier {(void)specifier;return _stSnapshot[@"swapUsageText"]?:@"正在后台读取…";}
- (id)kernelSwapAllText:(PSSpecifier *)specifier {(void)specifier;return _stSnapshot[@"kernelSwapAllText"]?:@"正在后台读取…";}
- (id)daemonText:(PSSpecifier *)specifier {(void)specifier;return _stSnapshot[@"daemonText"]?:@"未收到服务回执";}
// Unsupported switch remains disabled; no version-gate bypass.
- (id)swapAllApps:(PSSpecifier *)specifier {
    (void)specifier;return @([_stSnapshot[@"settings"][@"swap_all_apps"] intValue]!=0);
}
- (void)setSwapAllApps:(id)value specifier:(PSSpecifier *)specifier {
    (void)specifier;[self saveSetting:@"swap_all_apps" value:@([value boolValue]?1:0)];
}
- (id)protectedRunningText:(PSSpecifier *)specifier {
    (void)specifier;return _stSnapshot?[NSString stringWithFormat:@"%lu 个选择 · %@",
        (unsigned long)[_stSnapshot[@"protected"] count],_stSnapshot[@"protectionText"]]:@"正在后台读取…";
}
- (id)applyStatusText:(PSSpecifier *)specifier {(void)specifier;return _stSaving?@"正在保存 · 尚未确认生效":(_stSnapshot[@"applyStatusText"]?:@"未收到当前配置回执");}
- (id)freezerText:(PSSpecifier *)specifier {(void)specifier;return _stSnapshot[@"freezerText"]?:@"未收到当前功能回执";}
- (id)capacityResultText:(PSSpecifier *)specifier {(void)specifier;return _stSnapshot[@"capacityResultText"]?:@"未收到当前功能回执";}
- (id)customTargetsText:(PSSpecifier *)specifier {(void)specifier;return _stSnapshot[@"customTargetsText"]?:@"未收到当前功能回执";}
- (id)recoveryText:(PSSpecifier *)specifier {(void)specifier;return _stSnapshot[@"recoveryText"]?:@"剩余恢复事项未知";}
- (id)keyboardSummaryText:(PSSpecifier *)specifier {
    (void)specifier;NSDictionary *settings=_stSnapshot[@"settings"];
    return !_stSnapshot?@"正在后台读取…":[NSString stringWithFormat:@"%@ · %lu 个独立选择；实际结果见保护回执",STKEnabled(settings)?@"已选择启用":@"未启用（默认关闭）",(unsigned long)STKTargets(settings).count];
}
- (id)versionText:(PSSpecifier *)specifier {(void)specifier;return @"0.6.24 · 键盘保护与诊断候选 · 真机未验收";}
- (id)swapFilesText:(PSSpecifier *)specifier {(void)specifier;return _stSnapshot[@"swapFilesText"]?:@"正在后台读取…";}

@end
