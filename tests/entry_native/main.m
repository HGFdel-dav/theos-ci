#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
static NSInteger mode,originalInitCount,factoryDeallocCount,loadCalls;
static NSString *ownPath,*requestedPath;
static id pageResource,wrongResource;
@implementation PSListController
- (NSMutableArray *)specifiers { return [NSMutableArray array]; }
- (id)initForContentSize:(NSSize)size { (void)size; return [self init]; }
- (id)bundle { return mode==11 ? wrongResource : pageResource; }
- (void)dealloc {
    if (object_getClass(self)==NSClassFromString(@"SXBEntryController")) factoryDeallocCount++;
}
@end
@implementation PSSpecifier
+ (instancetype)groupSpecifierWithName:(NSString *)name {
    PSSpecifier *s=[self new];s.name=name;s.values=[NSMutableDictionary dictionary];return s;
}
- (void)setProperty:(id)value forKey:(NSString *)key { self.values[key]=value; }
@end
@interface SystemBoxRootListController : PSListController
@end
@implementation SystemBoxRootListController
- (id)init { originalInitCount++;if(mode==9)return nil;return [super init]; }
@end
@interface SXBWrongListController : PSListController
@end
@implementation SXBWrongListController
@end
@interface SXBNativeBundle : NSObject
@property(nonatomic,copy) NSString *bundlePath;
@property(nonatomic,copy) NSString *bundleIdentifier;
@property(nonatomic) BOOL loaded;
@property(nonatomic) Class principalClass;
@property(nonatomic,strong) NSDictionary *info;
+ (instancetype)bundleForClass:(Class)cls;
+ (instancetype)bundleWithPath:(NSString *)path;
- (id)objectForInfoDictionaryKey:(NSString *)key;
- (NSString *)pathForResource:(NSString *)name ofType:(NSString *)type;
- (BOOL)loadAndReturnError:(NSError **)error;
@end
static SXBNativeBundle *ownBundle,*authorBundle,*externalBundle;
@implementation SXBNativeBundle
+ (instancetype)bundleForClass:(Class)cls {
    if(cls==NSClassFromString(@"SXBEntryController"))return ownBundle;
    return mode==8 ? externalBundle : authorBundle;
}
+ (instancetype)bundleWithPath:(NSString *)path { requestedPath=path;return mode==2 ? nil : authorBundle; }
- (NSString *)pathForResource:(NSString *)name ofType:(NSString *)type {
    if (mode==12 || ![name isEqualToString:@"Root"] || ![type isEqualToString:@"plist"]) return nil;
    return [self.bundlePath stringByAppendingPathComponent:@"Root.plist"];
}
- (id)objectForInfoDictionaryKey:(NSString *)key { return self.info[key]; }
- (BOOL)loadAndReturnError:(NSError **)error {
    loadCalls++;
    if(mode==6){if(error)*error=[NSError errorWithDomain:@"fixture" code:1 userInfo:@{NSLocalizedDescriptionKey:@"fixture-load-failed"}];return NO;}
    self.loaded=YES;return YES;
}
@end
// Compile the exact factory against a simulated bundle, Preferences classes,
// and author controller. This exercises ARC, not a real UIKit navigation.
#define NSBundle SXBNativeBundle
#import "../../source/SXBEntryController.m"
#undef NSBundle
#define CHECK(c) do { if(!(c)){fprintf(stderr,"entry check failed line %d: %s\n",__LINE__,#c);return 1;} } while(0)
static void reset(NSInteger m) {
    mode=m;originalInitCount=0;factoryDeallocCount=0;loadCalls=0;requestedPath=nil;
    ownPath=@"/tmp/sxb-fixture/.jbroot-dynamic/Library/PreferenceBundles/SystemBoxBackupPrefs.bundle";
    ownBundle=[SXBNativeBundle new];ownBundle.bundlePath=m==1 ? @"/tmp/wrong.bundle" : ownPath;
    authorBundle=[SXBNativeBundle new];authorBundle.bundlePath=[[ownPath stringByDeletingLastPathComponent] stringByAppendingPathComponent:@"SystemBoxPrefs.bundle"];
    authorBundle.bundleIdentifier=m==3 ? @"wrong" : @"com.wkk.systembox.preferences";
    authorBundle.info=@{@"CFBundleExecutable":m==4 ? @"wrong" : @"SystemBoxPrefs",@"NSPrincipalClass":m==5 ? @"wrong" : @"SystemBoxRootListController"};
    authorBundle.principalClass=m==7 ? [SXBWrongListController class] : [SystemBoxRootListController class];
    authorBundle.loaded=(m==10);
    if (m==13) authorBundle.bundlePath=@"/tmp/other/SystemBoxPrefs.bundle";
    if (m==14) ownBundle.bundlePath=@"relative/SystemBoxBackupPrefs.bundle";
    pageResource=authorBundle;wrongResource=ownBundle;
    externalBundle=[SXBNativeBundle new];externalBundle.bundlePath=@"/tmp/outside/SystemBoxPrefs.bundle";
}
int main(void) {
    @autoreleasepool {
        reset(0);
        @autoreleasepool {
            id controller=[[SXBEntryController alloc] init];
            CHECK(object_getClass(controller)==[SystemBoxRootListController class]);
            CHECK(originalInitCount==1 && loadCalls==1 && factoryDeallocCount==1);
            CHECK([requestedPath isEqualToString:authorBundle.bundlePath]);
        }
        for(NSInteger m=1;m<=14;m++) {
            if(m==10)continue; // already-loaded success below
            reset(m);
            @autoreleasepool {
                id controller=[[SXBEntryController alloc] initForContentSize:NSMakeSize(100,100)];
                CHECK(object_getClass(controller)==[SXBEntryController class]);
                NSArray *items=[(SXBEntryController *)controller specifiers];
                CHECK(items.count==1 && items==[(SXBEntryController *)controller specifiers]);
                NSString *text=[(PSSpecifier *)items[0] values][@"footerText"];
                CHECK(text.length>0);
                if(m==11 || m==12)CHECK([text containsString:@"资源不匹配"]);
                CHECK(originalInitCount==((m==9 || m==11 || m==12) ? 1 : 0));
                CHECK(loadCalls==((m<=5 || m>=13) ? 0 : 1));
            }
            CHECK(factoryDeallocCount==1);
        }
        reset(10);
        id first=[[SXBEntryController alloc] initForContentSize:NSMakeSize(100,100)];
        id second=[[SXBEntryController alloc] init];
        CHECK(object_getClass(first)==[SystemBoxRootListController class] && object_getClass(second)==[SystemBoxRootListController class]);
        CHECK(first!=second && originalInitCount==2 && loadCalls==0 && factoryDeallocCount==2);
        puts("SXB_ENTRY_NATIVE_PASS scenarios=15 simulated=NSBundle,Preferences,author UIKit=NOT_TESTED");
    }
    return 0;
}
