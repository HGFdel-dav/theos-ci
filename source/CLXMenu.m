// Settings only. No controller proxy, click handler, private data or preference reads.
#import <Foundation/Foundation.h>
#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import "CLXMenuPolicy.h"

// Export confirmed in Preferences.tbd (iOS 15.5), gate on actual availability.
extern NSString *const PSLazilyLoadedBundleKey __attribute__((weak_import));
static NSString *const CLXKey = @"com.wkk.copylogx.integratedui.backup2";
static NSString *const CLXGroupKey = @"com.wkk.copylogx.integratedui.backup2.group";
static NSString *const CLXRootName = @"CopylogXRootListController";

static BOOL CLXRegular(NSString *path) {
    NSDictionary *attrs = [NSFileManager.defaultManager attributesOfItemAtPath:path error:NULL];
    return [attrs.fileType isEqual:NSFileTypeRegular] && attrs.fileSize > 0;
}

// Pure resource lookup. Read sibling metadata but never load its code on the home page.
static NSString *CLXChildPath(NSBundle *owner) {
    NSString *parent = owner.bundlePath.stringByDeletingLastPathComponent;
    if (!parent.isAbsolutePath || ![parent.lastPathComponent isEqual:@"PreferenceBundles"]) return nil;
    NSString *dir = [parent stringByAppendingPathComponent:@"CLXISettings.bundle"];
    NSString *clean = [parent.stringByResolvingSymlinksInPath stringByAppendingPathComponent:@"CLXISettings.bundle"];
    if (![dir.stringByResolvingSymlinksInPath isEqual:clean]) return nil;
    for (NSString *name in @[@"Info.plist", @"Root.plist", @"CLXISettings"]) {
        if (!CLXRegular([dir stringByAppendingPathComponent:name])) return nil;
    }
    // Do not instantiate or register another bundle while the root is built.
    NSURL *url=[NSURL fileURLWithPath:[dir stringByAppendingPathComponent:@"Info.plist"]];
    NSDictionary *info=[NSDictionary dictionaryWithContentsOfURL:url error:NULL];
    if (![info[@"CFBundleIdentifier"] isEqual:@"com.wkk.copylogx.integratedui"] ||
        ![info[@"CFBundleExecutable"] isEqual:@"CLXISettings"] ||
        ![info[@"CFBundleVersion"] isEqual:@"1.2.43"] ||
        ![info[@"NSPrincipalClass"] isEqual:@"CLXIBackupController"]) return nil;
    return dir;
}

static NSArray *CLXExtend(PSListController *page, NSArray *original) {
    if (![original isKindOfClass:NSArray.class] || original.count>128 || original.count<4) return original;
    if (&PSLazilyLoadedBundleKey == NULL || !PSLazilyLoadedBundleKey.length) return original;
    SEL lazy = NSSelectorFromString(@"lazyLoadBundle:");
    if (![page respondsToSelector:lazy]) return original;
    CLXKind keys[128] = {0};
    for (NSUInteger i=0; i<original.count; i++) {
        PSSpecifier *s = original[i];
        if (![s isKindOfClass:PSSpecifier.class]) return original;
        if ([s.identifier isEqual:CLXKey] || [s.identifier isEqual:CLXGroupKey] ||
            [s.name isEqual:@"备份与恢复"]) return original;
        if (s.cellType==PSGroupCell) keys[i]=CLXGroup;
        else if ([[s propertyForKey:@"developerProfile"] boolValue]) keys[i]=CLXDeveloper;
        else if (s.cellType==PSLinkCell &&
            ([NSStringFromClass(s.detailControllerClass) isEqual:@"CopylogXActivationMethodsController"] ||
             [[s propertyForKey:@"detail"] isEqual:@"CopylogXActivationMethodsController"])) keys[i]=CLXActivation;
    }
    size_t at = CLXInsertion(keys,original.count);
    if (!at) return original;
    NSString *path = CLXChildPath([NSBundle bundleForClass:object_getClass(page)]);
    if (!path) return original;
    PSSpecifier *link = [PSSpecifier preferenceSpecifierNamed:@"备份与恢复" target:page set:NULL get:NULL
                                                   detail:Nil cell:PSLinkCell edit:Nil];
    if (!link) return original;
    link.identifier=CLXKey;
    [link setProperty:@"备份与恢复" forKey:@"label"];
    [link setProperty:@"CLXISettings" forKey:@"bundle"];
    [link setProperty:@"CLXIBackupController" forKey:@"detail"];
    [link setProperty:@YES forKey:@"isController"];
    [link setProperty:path forKey:PSLazilyLoadedBundleKey];
    link.controllerLoadAction=lazy;
    if (link.controllerLoadAction!=lazy || ![[link propertyForKey:PSLazilyLoadedBundleKey] isEqual:path]) return original;
    NSMutableArray *result=[original mutableCopy];
    if (!result || result==original) return original;
    [result insertObject:link atIndex:at];
    if (result.count!=original.count+1 || result[at]!=link) return original;
    for (NSUInteger i=0; i<original.count; i++) {
        if (result[i+(i>=at)]!=original[i]) return original;
    }
    return result;
}

// The author implements -specifiers and inherits the parser. Only supply a
// subclass override when vacant; the author's own array cache is untouched.
static id CLXReadMenu(id page, SEL cmd, NSString *name, id target) {
    struct objc_super parent = { .receiver=page, .super_class=PSListController.class };
    typedef id (*ReadSuper)(struct objc_super *, SEL, NSString *, id);
    id original=((ReadSuper)objc_msgSendSuper)(&parent,cmd,name,target);
    @try {
        if (target!=page || ![NSThread isMainThread] || ![name isEqual:@"Root"] ||
            object_getClass(page)!=objc_lookUpClass("CopylogXRootListController")) return original;
        return CLXExtend(page,original) ?: original;
    } @catch (__unused NSException *failure) {
        return original;
    }
}

static BOOL CLXObjectParser(Method method) {
    if (!method || method_getNumberOfArguments(method)!=4) return NO;
    char type[64]={0};
    method_getReturnType(method,type,sizeof(type));
    if (type[0]!='@') return NO;
    for (unsigned i=0; i<4; i++) {
        type[0]=0;
        method_getArgumentType(method,i,type,sizeof(type));
        if (type[0]!=(i==1 ? ':' : '@')) return NO;
    }
    return method_getTypeEncoding(method)!=NULL;
}

static id CLXObserver;
static void CLXConnect(void) {
    static BOOL done, busy;
    if (![NSThread isMainThread] || done || busy) return;
    Class root = objc_lookUpClass("CopylogXRootListController");
    if (!root) return;
    busy=YES;
    @try {
        if (class_getSuperclass(root)!=PSListController.class) return;
        NSBundle *owner=[NSBundle bundleForClass:root];
        if (![owner.bundlePath.lastPathComponent isEqual:@"CopylogXPreferences.bundle"] ||
            ![owner.bundleIdentifier isEqual:@"com.wkk.copylogx.preferences"] ||
            ![[owner objectForInfoDictionaryKey:@"CFBundleVersion"] isEqual:@"1.2-3"] ||
            ![[owner objectForInfoDictionaryKey:@"NSPrincipalClass"] isEqual:CLXRootName]) return;
        SEL parser=@selector(loadSpecifiersFromPlistName:target:);
        Method inherited=class_getInstanceMethod(PSListController.class,parser);
        if (!CLXObjectParser(inherited) || class_getInstanceMethod(root,parser)!=inherited) return;
        done=class_addMethod(root,parser,(IMP)CLXReadMenu,method_getTypeEncoding(inherited));
        if (done && CLXObserver) {
            [NSNotificationCenter.defaultCenter removeObserver:CLXObserver];
            CLXObserver=nil;
        }
    } @catch (__unused NSException *failure) { /* no replacement or fallback */ }
    @finally { busy=NO; }
}

static void CLXObserve(void) {
    @try {
        CLXObserver=[NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification
            object:nil queue:nil usingBlock:^(NSNotification *note) {
                @try {
                    if (![[note.userInfo objectForKey:NSLoadedClasses] containsObject:CLXRootName] &&
                        ![[[note object] bundleIdentifier] isEqual:@"com.wkk.copylogx.preferences"]) return;
                    if (NSThread.isMainThread) CLXConnect();
                    else dispatch_async(dispatch_get_main_queue(), ^{ CLXConnect(); });
                } @catch (__unused NSException *failure) { /* ignore foreign notifications */ }
            }];
        CLXConnect();
    } @catch (__unused NSException *failure) { /* keep the original panel */ }
}
__attribute__((constructor)) static void CLXStart(void) {
    @autoreleasepool {
        if (![NSBundle.mainBundle.bundleIdentifier isEqual:@"com.apple.Preferences"] ||
            ![NSProcessInfo.processInfo.processName isEqual:@"Preferences"]) return;
        if (NSThread.isMainThread) CLXObserve();
        else dispatch_async(dispatch_get_main_queue(), ^{ CLXObserve(); });
    }
}
