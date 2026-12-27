// Only the platform boundary is simulated. No SpringBoard or UIKit linkage.
#import "PXWindowVisibilityPolicy.h"
static BOOL PXCloneClassMethodMatches(Class cls, SEL sel, const char *ret, NSArray *args, NSUInteger *count) {
 (void)count; return PXCloneInstanceMethodMatches((id)cls,sel,ret,args);
}
static id PXCloneSendId1(id obj, SEL sel, id value) {
 return ((id (*)(id,SEL,id))objc_msgSend)(obj,sel,value);
}
static BOOL PXCloneSendBool1(id obj, SEL sel, id value) {
 return ((BOOL (*)(id,SEL,id))objc_msgSend)(obj,sel,value);
}
static void PXCloneSendVoid1(id obj, SEL sel, id value) {
 ((void (*)(id,SEL,id))objc_msgSend)(obj,sel,value);
}
@interface ADVisibleScene : NSObject
@property(nonatomic,getter=isForeground) BOOL foreground;
- (id)settings;
@end
@implementation ADVisibleScene
- (id)settings { return self; }
@end
@interface ADVisibleHandle : NSObject
@property(nonatomic,strong) ADVisibleScene *scene;
@end
@implementation ADVisibleHandle @end
@interface SBSceneManager : NSObject
@property(nonatomic,strong) ADVisibleHandle *handle;
@property(nonatomic,strong) id member;
@property(nonatomic) BOOL unreadable, discard;
@property(nonatomic) NSUInteger reads, adds, removes, deferRemove;
- (id)existingSceneHandleForScene:(id)scene;
- (id)externalForegroundApplicationSceneHandles;
- (BOOL)containsObject:(id)obj;
- (void)_addReportedForegroundExternalApplicationSceneHandle:(id)obj;
- (void)_removeReportedForegroundExternalApplicationSceneHandle:(id)obj;
@end
@implementation SBSceneManager
- (id)existingSceneHandleForScene:(id)scene { return scene ? self.handle : nil; }
- (id)externalForegroundApplicationSceneHandles { return self.unreadable ? nil : self; }
- (BOOL)containsObject:(id)obj { self.reads++; return self.member==obj; }
- (void)_addReportedForegroundExternalApplicationSceneHandle:(id)obj {
 self.adds++; if (!self.discard) self.member=obj;
}
- (void)_removeReportedForegroundExternalApplicationSceneHandle:(id)obj {
 self.removes++; if (self.deferRemove) { self.deferRemove--; return; }
 if (self.member==obj) self.member=nil;
}
@end
@interface SBMainDisplaySceneManager : SBSceneManager @end
@implementation SBMainDisplaySceneManager @end
@interface SBMainWorkspace : NSObject
@property(nonatomic,strong) id sceneManager;
+ (instancetype)sharedInstance;
+ (instancetype)sharedInstanceIfExists;
@end
static SBMainWorkspace *ADExistingWorkspace;
static SBMainWorkspace *ADCreatingWorkspace;
@implementation SBMainWorkspace
+ (instancetype)sharedInstance { if (!ADCreatingWorkspace) ADCreatingWorkspace=[SBMainWorkspace new];return ADCreatingWorkspace; }
+ (instancetype)sharedInstanceIfExists { return ADExistingWorkspace; }
@end
@interface ADPanelOwner : NSObject
@property(nonatomic,strong) UIWindow *handleWindow;
@end
@implementation ADPanelOwner @end
static __weak id PXUQPanelOwner;
