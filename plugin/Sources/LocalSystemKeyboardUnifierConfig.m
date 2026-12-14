#import "LocalSystemKeyboardUnifierDiagnostics.h"
#import "LocalSystemKeyboardUnifierConfig.h"
#import "LocalSystemKeyboardUnifierPreferences.h"

#if LocalSystemKeyboardUnifier_STRIP_LOGS
#define NSLog(...) ((void)0)
#define syslog(...) ((void)0)
#endif

@interface LocalSystemKeyboardUnifierConfig ()
@property (atomic, copy) NSDictionary *snapshot;
@property (nonatomic, strong) dispatch_queue_t reloadQueue;
@end

static void local_systemkeyboardunifier_preferencesDidChange(CFNotificationCenterRef center, void *observer,
                                          CFStringRef name, const void *object, CFDictionaryRef info) {
    LocalSystemKeyboardUnifierConfig *config = (__bridge LocalSystemKeyboardUnifierConfig *)observer;
    LKUReport(LKUNotice);
    dispatch_async(config.reloadQueue, ^{
        [config local_systemkeyboardunifier_reload];
    });
}

@implementation LocalSystemKeyboardUnifierConfig

+ (instancetype)local_systemkeyboardunifier_shared {
    static LocalSystemKeyboardUnifierConfig *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[self alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _reloadQueue = dispatch_queue_create("com.local.systemkeyboardunifier.preferences", DISPATCH_QUEUE_SERIAL);
        [self local_systemkeyboardunifier_reload];
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
            (__bridge const void *)self, local_systemkeyboardunifier_preferencesDidChange,
            (__bridge CFStringRef)LocalSystemKeyboardUnifierPreferencesChanged, NULL,
            CFNotificationSuspensionBehaviorDeliverImmediately);
        // Close the window between the first read and observer registration.
        dispatch_async(_reloadQueue, ^{ [self local_systemkeyboardunifier_reload]; });
    }
    return self;
}

- (void)local_systemkeyboardunifier_refreshAsync {
    dispatch_async(self.reloadQueue, ^{ [self local_systemkeyboardunifier_reload]; });
}

- (void)local_systemkeyboardunifier_reload {
    NSString *path=local_systemkeyboardunifier_preferencesPath();
    BOOL safe=local_systemkeyboardunifier_writablePreferencePath(path);
    NSDictionary *values=safe?local_systemkeyboardunifier_readPlist(path):nil;
    BOOL valid=values && local_systemkeyboardunifier_validPreferences(values);
    LKUReport(!safe?LKUPathError:!values?LKUReadError:!valid?LKUSchemaError:LKUConfigOK);
    NSDictionary *next=valid?values:@{};
    if(valid){
        LKUReport([values[@"enabled"] isEqual:@YES]?LKUEnabled:LKUDisabled);
        LKUReport([values[@"symbolSwipeEnabled"] isEqual:@YES]?LKUSymbolsOn:LKUSymbolsOff);
    }
    if([self.snapshot isEqual:next])return;
    self.snapshot=next;
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:LocalSystemKeyboardUnifierPreferencesChanged object:self];
    });
}

- (NSDictionary *)local_systemkeyboardunifier_snapshot {
    return self.snapshot ?: @{};
}

- (id)local_systemkeyboardunifier_valueForKey:(NSString *)key defaultValue:(id)defaultValue {
    return self.snapshot[key] ?: defaultValue;
}

- (BOOL)local_systemkeyboardunifier_boolForKey:(NSString *)key defaultValue:(BOOL)defaultValue {
    id value=[self local_systemkeyboardunifier_valueForKey:key defaultValue:@(defaultValue)];
    return [value isKindOfClass:NSNumber.class] ? [value boolValue] : defaultValue;
}

- (BOOL)local_systemkeyboardunifier_isEnabled {
    return [self local_systemkeyboardunifier_boolForKey:@"enabled" defaultValue:NO];
}

- (void)dealloc {
    CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                            (__bridge const void *)self);
}

@end
