#import "LocalSystemKeyboardUnifierDiagnostics.h"
#import "LocalSystemKeyboardUnifierConfig.h"
#import "LocalSystemKeyboardUnifierPreferences.h"

#if LocalSystemKeyboardUnifier_STRIP_LOGS
#define NSLog(...) ((void)0)
#define syslog(...) ((void)0)
#endif

@interface LocalSystemKeyboardUnifierConfig ()
@property (nonatomic) uint64_t readGeneration;
- (void)lku_readStep:(unsigned)step generation:(uint64_t)generation;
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
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
            (__bridge const void *)self, local_systemkeyboardunifier_preferencesDidChange,
            (__bridge CFStringRef)LocalSystemKeyboardUnifierPreferencesChanged, NULL,
            CFNotificationSuspensionBehaviorDeliverImmediately);
        // Register before reading. No synchronous filesystem lookup on the UI thread.
        [self local_systemkeyboardunifier_refreshAsync];
    }
    return self;
}

- (void)local_systemkeyboardunifier_refreshAsync {
    dispatch_async(self.reloadQueue, ^{ [self local_systemkeyboardunifier_reload]; });
}

- (void)local_systemkeyboardunifier_reload {
    uint64_t generation=++_readGeneration;
    [self lku_readStep:0 generation:generation];
}

- (void)lku_readStep:(unsigned)step generation:(uint64_t)generation {
    if(!LKUCurrentReload(_readGeneration,generation))return;
    NSString *path=local_systemkeyboardunifier_preferencesPath();
    BOOL safe=local_systemkeyboardunifier_writablePreferencePath(path);
    uint64_t revision=0;
    struct stat probe;
    BOOL absent=safe && lstat(path.fileSystemRepresentation,&probe)!=0 && errno==ENOENT;
    NSDictionary *values=safe?LKUStableRead(path,&revision):nil;
    if(!safe || !values)LKUResolveRoot(YES);
    BOOL valid=values && local_systemkeyboardunifier_validPreferences(values);
    LKUReadState state=LKUClassify(safe,values!=nil,valid,[values[@"enabled"] isEqual:@YES]);
    unsigned delay=LKUDelayMS(state,step);
    if(delay){
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)delay*NSEC_PER_MSEC), self.reloadQueue, ^{
            [self lku_readStep:step+1 generation:generation];
        });
    }
    LKUReport(state==LKUNoPath?LKUPathError:state==LKUNoRead?(absent?LKUFileAbsent:LKUReadError):state==LKUBadData?LKUSchemaError:LKUConfigOK);
    NSDictionary *next=valid?values:@{};
    BOOL changed=![self.snapshot isEqual:next];
    if(changed)self.snapshot=next;
    if(valid)LKUAcknowledge(revision);
    if(valid){
        LKUReport(state==LKUOn?LKUEnabled:LKUDisabled);
        LKUReport([values[@"symbolSwipeEnabled"] isEqual:@YES]?LKUSymbolsOn:LKUSymbolsOff);
    }
    if(!changed)return;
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
