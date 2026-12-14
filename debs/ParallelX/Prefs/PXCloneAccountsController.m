#import "PXCloneAccountsController.h"
#import "../Common/PXCloneCrane.h"
#import "../Common/PXClonePrefs.h"
#import "../Common/PXCloneTrace.h"
#import <notify.h>
#import <Preferences/PSSpecifier.h>



@interface PXCloneAccountsController () {
    NSUInteger _generation;        // appearance / disappearance only
    NSUInteger _catalogRequest;    // independent of switch completions
    BOOL _visible;
    NSString *_storageErrorText;
    PSSpecifier *_errorSpecifier;
    int _traceNotifyToken;
    NSMutableDictionary<NSString *, NSNumber *> *_switchWrites;
}
@end

@implementation PXCloneAccountsController

- (instancetype)init {
    self = [super init];
    if (self) {
        _generation = 0;
        _visible = NO;
        _traceNotifyToken = -1;
        _switchWrites = [NSMutableDictionary dictionary];
    }
    return self;
}

- (void)dealloc {
    if (_switchWrites && _traceNotifyToken >= 0) notify_cancel(_traceNotifyToken);
}

#pragma mark - Specifiers (main thread, memory only)

- (PSSpecifier *)groupNamed:(NSString *)name footer:(NSString *)footer {
    PSSpecifier *group = [PSSpecifier groupSpecifierWithName:name];
    if (footer.length) [group setProperty:footer forKey:@"footerText"];
    return group;
}

- (PSSpecifier *)switchForBundle:(NSString *)bundle
                       container:(NSString *)container
                            name:(NSString *)name {
    // The getter/setter selectors must match the implementations below
    // (readShown: / writeShown:specifier:). Pointing them at names that do not
    // exist leaves the cell with no getter at all - the switch then renders
    // "off" and never stores anything, which is exactly the dead-toggle
    // symptom this build had.
    PSSpecifier *specifier = [PSSpecifier preferenceSpecifierNamed:name
                                                            target:self
                                                               set:@selector(writeShown:specifier:)
                                                               get:@selector(readShown:)
                                                            detail:nil
                                                              cell:PSSwitchCell
                                                              edit:nil];
    [specifier setProperty:bundle forKey:@"cxBundleID"];
    [specifier setProperty:container forKey:@"cxContainerID"];
    // Do not accept a speculative first tap before the first snapshot.
    // After a failed write the last confirmed snapshot remains editable.
    [specifier setProperty:@(PXClonePrefs.shared.isLoaded) forKey:@"enabled"];
    [specifier setProperty:@(PXClonePrefs.shared != nil &&
                             [PXClonePrefs.shared isVisibleBundle:bundle container:container])
                    forKey:@"default"];
    return specifier;
}

- (NSMutableArray<PSSpecifier *> *)buildSpecifiers {
    NSMutableArray<PSSpecifier *> *specifiers = [NSMutableArray array];
    _errorSpecifier = nil;

    NSError *storageError = PXClonePrefs.shared.storageError;
    if (storageError) {
        _storageErrorText = storageError.localizedDescription;
        _errorSpecifier = [self groupNamed:@"存储状态" footer:_storageErrorText];
        [specifiers addObject:_errorSpecifier];
    }

    PXCloneTraceState traceState = [PXCloneTrace state];
    if (traceState != PXCloneTraceStateUnknown) {
        [specifiers addObject:[self groupNamed:@"切换记录"
                          footer:[PXCloneTrace descriptionForState:traceState]]];
    }

    if (![PXCloneCrane prepareManager]) {
        [specifiers addObject:[self groupNamed:@"分身账号"
                                        footer:@"未检测到 Crane。显示开关仍会保存，安装 Crane 后生效。"]];
        return specifiers;
    }

    if (!PXClonePrefs.shared.isLoaded) {
        [specifiers addObject:[self groupNamed:@"分身账号" footer:storageError ?
            @"设置还未读到，请返回后重新进入此页重试。" : @"正在读取设置…"]];
        return specifiers;
    }
    NSArray<NSDictionary *> *catalog = [PXCloneCrane cachedCatalog];
    if (!catalog.count) {
        [specifiers addObject:[self groupNamed:@"分身账号"
                                        footer:@"暂未发现带分身的应用，下拉刷新或稍后重试。"]];
        return specifiers;
    }

    for (NSDictionary *app in catalog) {
        NSString *bundle = app[@"bundle"];
        NSArray<NSDictionary *> *containers = app[@"containers"];
        if (![bundle isKindOfClass:NSString.class] || !bundle.length) continue;
        if (![containers isKindOfClass:NSArray.class] || containers.count < 2) continue;

        NSString *appName = app[@"name"];
        [specifiers addObject:[self groupNamed:appName footer:nil]];
        for (NSDictionary *container in containers) {
            NSString *identifier = container[@"container"];
            if (![identifier isKindOfClass:NSString.class] || !identifier.length) continue;
            BOOL isDefault = [container[@"isDefault"] boolValue];
            NSString *title = isDefault ? @"默认账号"
                                        : (container[@"name"] ?: identifier);
            if (isDefault) title = @"默认账号";
            [specifiers addObject:[self switchForBundle:bundle container:identifier name:title]];
        }
    }
    return specifiers;
}

- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [self buildSpecifiers];
    }
    return _specifiers;
}

- (void)refreshCatalog {
    NSUInteger generation = _generation, request = ++_catalogRequest;
    __weak typeof(self) weakSelf = self;
    [PXCloneCrane refreshCatalogWithCompletion:^(NSArray<NSDictionary *> *catalog, NSError *error) {
        PXCloneAccountsController *strongSelf = weakSelf;
        if (!strongSelf || generation != strongSelf->_generation || request != strongSelf->_catalogRequest) return;
        if (error) strongSelf->_storageErrorText = error.localizedDescription;
        if (!strongSelf->_visible || !strongSelf.isViewLoaded) return;
        [strongSelf rebuildAndReload];
    }];
}

- (void)rebuildAndReload {
    // PSListController's reloadSpecifiers clears _specifiers and re-invokes
    // -specifiers. Keeping -specifiers pure (no refreshCatalog call) prevents
    // an infinite reload loop that would starve switch taps.
    if (!_visible || !self.isViewLoaded) return;
    _specifiers = nil;
    [self reloadSpecifiers];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    // Preferences may create a detail controller via initForContentSize:.
    if (!_switchWrites) { _switchWrites = [NSMutableDictionary dictionary]; _traceNotifyToken = -1; }
    _visible = YES;
    if (_traceNotifyToken < 0) {
        __weak typeof(self) observer = self;
        if (notify_register_dispatch(PXCloneTraceNotification.UTF8String, &_traceNotifyToken,
                                     dispatch_get_main_queue(), ^(int token) {
            (void)token;
            PXCloneAccountsController *controller = observer;
            if (controller && controller->_visible && controller.isViewLoaded)
                [controller rebuildAndReload];
        }) != NOTIFY_STATUS_OK) _traceNotifyToken = -1;
    }
    NSUInteger generation = ++_generation;
    __weak typeof(self) weakSelf = self;
    // Load the store before the catalog: until the store is loaded every switch
    // reads fail-closed ("off"), so a page built first would show every account
    // as hidden no matter what is actually stored.
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *storeError = nil;
        BOOL loaded = [PXClonePrefs.shared reloadSnapshot:&storeError];
        dispatch_async(dispatch_get_main_queue(), ^{
            PXCloneAccountsController *strongSelf = weakSelf;
            if (!strongSelf || !strongSelf->_visible || generation != strongSelf->_generation) return;
            if (!loaded) strongSelf->_storageErrorText = storeError.localizedDescription ?: @"存储无法读取";
            // A cached catalog is shown immediately; refresh completes off-main.
            NSUInteger request = ++strongSelf->_catalogRequest;
            [PXCloneCrane refreshCatalogWithCompletion:^(NSArray<NSDictionary *> *catalog, NSError *error) {
                PXCloneAccountsController *self2 = weakSelf;
                if (!self2 || !self2->_visible || generation != self2->_generation ||
                    request != self2->_catalogRequest) return;
                if (error) self2->_storageErrorText = error.localizedDescription;
                [self2 rebuildAndReload];
            }];
        });
    });
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    _visible = NO;
    _generation++;
}

#pragma mark - Switch accessors

- (id)readShown:(PSSpecifier *)specifier {
    NSString *bundle = [specifier propertyForKey:@"cxBundleID"];
    NSString *container = [specifier propertyForKey:@"cxContainerID"];
    if (!bundle.length || !container.length) return @NO;
    return @([PXClonePrefs.shared isVisibleBundle:bundle container:container]);
}

- (void)writeShown:(id)value specifier:(PSSpecifier *)specifier {
    NSString *bundle = [specifier propertyForKey:@"cxBundleID"];
    NSString *container = [specifier propertyForKey:@"cxContainerID"];
    if (!bundle.length || !container.length) return;

    BOOL visible = [value boolValue];
    NSUInteger generation = _generation;
    NSString *writeKey = [NSString stringWithFormat:@"%@#%@", bundle, container];
    NSUInteger writeSequence = [_switchWrites[writeKey] unsignedIntegerValue] + 1;
    _switchWrites[writeKey] = @(writeSequence);
    __weak typeof(self) weakSelf = self;
    __weak PSSpecifier *weakSpecifier = specifier;
    [PXClonePrefs.shared setVisible:visible bundle:bundle container:container
                         completion:^(BOOL ok, NSError *error) {
        PXCloneAccountsController *strongSelf = weakSelf;
        PSSpecifier *strongSpecifier = weakSpecifier;
        if (!strongSelf || !strongSelf->_visible || !strongSelf.isViewLoaded ||
            generation != strongSelf->_generation ||
            [strongSelf->_switchWrites[writeKey] unsignedIntegerValue] != writeSequence) return;
        // A trace update can replace rows while persistence is in flight.
        if (!strongSpecifier || ![strongSelf->_specifiers containsObject:strongSpecifier]) {
            strongSpecifier = nil;
            for (PSSpecifier *current in strongSelf->_specifiers) {
                if ([[current propertyForKey:@"cxBundleID"] isEqual:bundle] &&
                    [[current propertyForKey:@"cxContainerID"] isEqual:container]) {
                    strongSpecifier = current;
                    break;
                }
            }
            if (!strongSpecifier) return;
        }

        if (ok) {
            if (strongSelf->_errorSpecifier) {
                [strongSelf removeSpecifier:strongSelf->_errorSpecifier animated:YES];
                strongSelf->_errorSpecifier = nil;
                strongSelf->_storageErrorText = nil;
            }
            [strongSelf reloadSpecifier:strongSpecifier animated:NO];
            return;
        }
        strongSelf->_storageErrorText = error.localizedDescription ?: @"写入失败";
        if (!strongSelf->_errorSpecifier) {
            PSSpecifier *group = [strongSelf groupNamed:@"存储状态" footer:strongSelf->_storageErrorText];
            strongSelf->_errorSpecifier = group;
            [strongSelf insertSpecifier:group atIndex:0 animated:YES];
        } else {
            [strongSelf->_errorSpecifier setProperty:strongSelf->_storageErrorText forKey:@"footerText"];
            [strongSelf reloadSpecifier:strongSelf->_errorSpecifier animated:NO];
        }
        [strongSelf reloadSpecifier:strongSpecifier animated:YES];
    }];
}

@end
