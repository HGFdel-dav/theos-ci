// Executes the production include on macOS Foundation with explicit fake UI/vendor
// objects. It is not a SpringBoard or vendor-runtime acceptance test.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dispatch/dispatch.h>
#include <assert.h>
#include <stdint.h>
static BOOL TestMain=YES, LogThrows, SourceThrows, ConfirmThrows, ForeignSource, OmitConfirm, ReopenDuringSource, DetachDuringSource, NativeDeclines, NativeThrows;
static unsigned SourceCalls, ConfirmCalls, HostCalls, DockCalls;
static NSMutableArray *Later, *Events, *Keep;
@interface UIView : NSObject
@property(nonatomic,strong) NSMutableArray *subviews;
@property(nonatomic,weak) UIView *superview;
@property(nonatomic,weak) id window;
@property(nonatomic) BOOL hidden, userInteractionEnabled;
@end
@implementation UIView
- (instancetype)init { if ((self=[super init])) { _subviews=[NSMutableArray array]; _userInteractionEnabled=YES; } return self; }
@end
@interface UIWindow : UIView
@property(nonatomic,strong) id rootViewController;
@end
@implementation UIWindow
- (id)window { return self; }
@end
typedef NS_OPTIONS(NSUInteger, UIControlEvents) { UIControlEventTouchUpInside=1u<<6 };
@interface UIControl : UIView
@property(nonatomic,weak) id target;
@property(nonatomic,copy) NSString *action;
@property(nonatomic,readonly) NSSet *allTargets;
- (NSArray *)actionsForTarget:(id)target forControlEvent:(UIControlEvents)event;
@end
@implementation UIControl
- (NSSet *)allTargets { return self.target ? [NSSet setWithObject:self.target] : [NSSet set]; }
- (NSArray *)actionsForTarget:(id)target forControlEvent:(UIControlEvents)event {
    return target && target==self.target && event==UIControlEventTouchUpInside && self.action ? @[self.action] : nil;
}
@end
@interface UQThread : NSObject
+ (BOOL)isMainThread;
@end
@implementation UQThread
+ (BOOL)isMainThread { return TestMain; }
@end
#define NSThread UQThread
@interface TestBridge : NSObject
@property(nonatomic,strong) UIView *canvas;
@property(nonatomic,strong) id scene;
@property(nonatomic,copy) NSString *bundleID;
@end
@implementation TestBridge @end
typedef struct { uint64_t serial; } TestNative;
@interface PXWMContext : NSObject { @public TestNative native; BOOL userQuitConsumed; }
@property(nonatomic,strong) TestBridge *bridge;
@property(nonatomic,strong) UIView *canvas, *card;
@property(nonatomic,copy) NSString *bundle;
@property(nonatomic) NSUInteger generation;
@end
@implementation PXWMContext @end
static const void *PXWMContextKey=&PXWMContextKey, *PXWMOpenTicketKey=&PXWMOpenTicketKey;
static NSHashTable *PXWMContexts;
static uint64_t PXWMNextSerial;
static PXWMContext *Current;
@interface PXWindowMemoryStore : NSObject
@property(nonatomic,strong) NSDictionary *snapshot;
+ (instancetype)shared;
@end
@implementation PXWindowMemoryStore
+ (instancetype)shared { static id x; if (!x) x=[self new]; return x; }
@end
static void PXWMLog(PXWMContext *c,NSString *event,NSDictionary *details) {
    (void)c; if (LogThrows) @throw [NSException exceptionWithName:@"test-log" reason:nil userInfo:nil];
    if ([PXWindowMemoryStore.shared.snapshot[@"diagnostics"] boolValue])
        [Events addObject:@{ @"event":event,@"details":details }];
}
static BOOL TestSignature(NSMethodSignature *m,const char *result,NSArray *args) {
    if (!m || m.numberOfArguments!=args.count+2 || m.methodReturnType[0]!=result[0]) return NO;
    for(NSUInteger i=0;i<args.count;i++) if ([m getArgumentTypeAtIndex:i+2][0]!=[args[i] UTF8String][0]) return NO;
    return YES;
}
static BOOL PXCloneInstanceMethodMatches(id object,SEL sel,const char *result,NSArray *args) {
    return TestSignature([object methodSignatureForSelector:sel],result,args);
}
static BOOL TestMethod(Method m,const char *result,NSArray *args) {
    return m && TestSignature([NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(m)],result,args);
}
static BOOL PXCloneClassInstanceMethodMatches(Class cls,SEL sel,const char *result,NSArray *args) {
    return TestMethod(class_getInstanceMethod(cls,sel),result,args);
}
static BOOL PXCloneClassMethodMatches(Class cls,SEL sel,const char *result,NSArray *args,NSUInteger *count) {
    if (!TestMethod(class_getClassMethod(cls,sel),result,args) || (count && *count!=args.count)) return NO;
    if (count) *count=args.count;
    return YES;
}
static BOOL PXCloneHookMessage(Class cls,SEL sel,IMP replacement,IMP *slot) {
    (void)replacement; *slot=method_getImplementation(class_getInstanceMethod(cls,sel)); return *slot!=NULL;
}
static id PXWMObject(id x,NSString *key) {
    SEL sel=NSSelectorFromString(key); return PXCloneInstanceMethodMatches(x,sel,@encode(id),@[]) ? ((id(*)(id,SEL))objc_msgSend)(x,sel) : nil;
}
static BOOL PXWMBindingIsActive(PXWMContext *c) {
    return c && objc_getAssociatedObject(c.bridge,PXWMContextKey)==c && !objc_getAssociatedObject(c.bridge,PXWMOpenTicketKey);
}
static BOOL PXWMExitBindingMatches(PXWMContext *c) {
    return PXWMBindingIsActive(c) && c.canvas && c.bridge.canvas==c.canvas && [c.bridge.bundleID isEqual:c.bundle];
}
static UIView *PXWMFindCard(UIView *canvas) { return canvas.superview; }
static void TestAfter(dispatch_time_t t,dispatch_queue_t q,dispatch_block_t b) { (void)t;(void)q;[Later addObject:[b copy]]; }
#define dispatch_after TestAfter
#include "../Common/PXUserQuitObserve.inc"
#undef dispatch_after
#undef NSThread

// Engine state is independent of PXWMContexts: the panel can have untracked docks.
// The ObjC inventory double describes only its contract. Swift reflection has its own fixture.
@interface TestTuple : NSObject
@property(nonatomic,copy) NSString *bundle;
@property(nonatomic,strong) UIWindow *window;
@property(nonatomic,strong) UIView *card, *canvas;
@property(nonatomic,strong) TestBridge *bridge;
@end
@implementation TestTuple @end
@interface PXPanelEntry : NSObject
@property(nonatomic,strong) TestTuple *expanded;
@property(nonatomic,strong) NSMutableArray<TestTuple *> *docks;
+ (void)completeURLReturnFromSource:(NSString *)bundle window:(UIWindow *)w;
+ (void)switcherRemovedApplication:(NSString *)bundle;
@end
static PXPanelEntry *Panel;
static unsigned InventoryCalls;
static BOOL ReadingBack;
static BOOL CloseTuple(TestTuple *t) {
    if(NativeThrows) @throw [NSException exceptionWithName:@"test-native" reason:nil userInfo:nil];
    if(NativeDeclines) return NO;
    t.window.userInteractionEnabled=NO; t.window.hidden=YES; t.window.rootViewController=nil;
    t.card.window=nil; t.canvas.window=nil;
    return YES;
}
@implementation PXPanelEntry
+ (void)completeURLReturnFromSource:(NSString *)bundle window:(UIWindow *)w {
    assert(!ReadingBack); HostCalls++; // Includes declined attempts on dock rows.
    TestTuple *t=Panel.expanded;
    if ([t.bundle isEqual:bundle] && t.window==w && CloseTuple(t)) Panel.expanded=nil;
}
+ (void)switcherRemovedApplication:(NSString *)bundle {
    assert(!ReadingBack); DockCalls++; // Bundle-only API: the caller must prove uniqueness first.
    for (TestTuple *t in Panel.docks.copy)
        if ([t.bundle isEqual:bundle] && CloseTuple(t)) [Panel.docks removeObject:t];
}
@end
@implementation PXCloneQuitInventory
+ (BOOL)dockOwns:(id)panel bundle:(NSString *)bundle window:(id)w card:(id)card canvas:(id)canvas bridge:(id)bridge {
    assert(!ReadingBack); InventoryCalls++;
    if (panel!=Panel || [Panel.expanded.bundle isEqual:bundle]) return NO;
    TestTuple *only=nil;
    for (TestTuple *t in Panel.docks) if ([t.bundle isEqual:bundle]) {
        if (only) return NO;
        only=t;
    }
    return only && only.window==w && only.card==card && only.canvas==canvas && only.bridge==bridge;
}
@end
static id Identity;
static BOOL Nested, ChangeScene, ChangeRoot, PendingOpen;
@interface SBRecentDisplayItemsController : NSObject
- (void)eventSource:(id)source userQuitApplicationInSwitcher:(id)application;
@end
@implementation SBRecentDisplayItemsController
- (void)eventSource:(id)source userQuitApplicationInSwitcher:(id)application {
    assert(source && application==Identity); ConfirmCalls++;
    if(ConfirmThrows) @throw [NSException exceptionWithName:@"test-confirm" reason:nil userInfo:nil];
}
@end
@interface SBMainDisplayWorkspaceAppInteractionEventSource : NSObject
- (void)_userQuitApplication:(NSNotification *)n;
@end
static SBRecentDisplayItemsController *Receiver;
@implementation SBMainDisplayWorkspaceAppInteractionEventSource
- (void)_userQuitApplication:(NSNotification *)n {
    assert([n.name isEqual:@"fixture-positive-event"]); SourceCalls++;
    if(Nested) { Nested=NO;PXUQSource(self,_cmd,n); }
    if(!OmitConfirm) PXUQConfirm(Receiver,@selector(eventSource:userQuitApplicationInSwitcher:),ForeignSource ? [NSObject new] : self,Identity);
    if(ReopenDuringSource) {
        ++PXWMNextSerial; PXWMContext *next=[PXWMContext new];[Keep addObject:next];
        objc_setAssociatedObject(Current.bridge,PXWMContextKey,next,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if(PendingOpen) objc_setAssociatedObject(Current.bridge,PXWMOpenTicketKey,[NSObject new],OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if(ChangeScene) Current.bridge.scene=[NSObject new];
    if(ChangeRoot) [(UIWindow *)Current.card.window setRootViewController:[NSObject new]];
    if(DetachDuringSource) {
        objc_setAssociatedObject(Current.bridge,PXWMContextKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        Current.bridge.scene=nil; Current.bridge.canvas=nil; Current.generation++;
    }
    if(SourceThrows) @throw [NSException exceptionWithName:@"test-source" reason:nil userInfo:nil];
}
@end
@interface TestApp : NSObject
@property(nonatomic,copy) NSString *bundleIdentifier;
@end
@implementation TestApp @end
static TestTuple *MakeShell(BOOL dock,NSString *bundle) {
    TestTuple *t=[TestTuple new]; t.bundle=bundle;
    UIWindow *w=[UIWindow new]; t.window=w; w.rootViewController=[NSObject new];
    t.card=[UIView new]; t.canvas=[UIView new]; t.card.window=w; t.canvas.window=w;
    t.card.superview=w; t.canvas.superview=t.card;
    [w.subviews addObject:t.card]; [t.card.subviews addObject:t.canvas];
    t.bridge=[TestBridge new]; t.bridge.bundleID=bundle; t.bridge.scene=[NSObject new]; t.bridge.canvas=t.canvas;
    if (dock) {
        UIControl *button=[UIControl new]; button.window=w; button.superview=t.card;
        button.target=Panel; button.action=@"dockTapped:"; [t.card.subviews addObject:button];
        [Panel.docks addObject:t];
    } else Panel.expanded=t;
    return t;
}
static PXWMContext *Make(BOOL dock,NSString *bundle) {
    TestTuple *t=MakeShell(dock,bundle);
    PXWMContext *c=[PXWMContext new]; c.bundle=bundle; c.bridge=t.bridge; c.card=t.card; c.canvas=t.canvas;
    c->native.serial=++PXWMNextSerial;
    objc_setAssociatedObject(c.bridge,PXWMContextKey,c,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [PXWMContexts addObject:c]; [Keep addObjectsFromArray:@[c,t.window]]; return c;
}
static void Fire(id source) {
    PXUQSource(source,@selector(_userQuitApplication:),[NSNotification notificationWithName:@"fixture-positive-event" object:nil]);
    assert(PXUQCurrent==NULL);
}
static void DrainReadbacks(void) {
    NSArray *jobs=Later.copy; [Later removeAllObjects]; ReadingBack=YES;
    for (dispatch_block_t b in jobs) b();
    ReadingBack=NO; assert(!Later.count && !PXUQCurrent); // No reschedule or native action.
}
static void AssertOpen(PXWMContext *c,UIWindow *w) {
    assert(c.card.window==w && w.rootViewController && !w.hidden && w.userInteractionEnabled && !c->userQuitConsumed);
}
int main(int argc,const char **argv) { @autoreleasepool {
    assert(argc==2);NSString *test=[NSString stringWithUTF8String:argv[1]];
    Later=[NSMutableArray array];Events=[NSMutableArray array];Keep=[NSMutableArray array];PXWMContexts=[NSHashTable weakObjectsHashTable];
    BOOL dock=[test hasPrefix:@"dock"], diagOff=[test isEqual:@"diagnosticsOff"] || [test isEqual:@"dockDiagnosticsOff"];
    PXWindowMemoryStore.shared.snapshot=@{@"diagnostics":@(!diagOff)};Receiver=[SBRecentDisplayItemsController new];
    assert(PXUQInstall()); assert(PXUQSourceOriginal && PXUQConfirmOriginal);
    Panel=[PXPanelEntry new]; Panel.docks=[NSMutableArray array];
    id source=[SBMainDisplayWorkspaceAppInteractionEventSource new];Current=Make(dock,@"fixture.a");Identity=Current.bundle;
    UIWindow *w=Current.card.window;
    if([test isEqual:@"host"] || [test isEqual:@"dock"] || diagOff) {
        Fire(source);
        assert(HostCalls==1 && DockCalls==(unsigned)dock && InventoryCalls==(unsigned)dock);
        assert(Current->userQuitConsumed && w.hidden && !w.rootViewController && SourceCalls==1 && ConfirmCalls==1);
    } else if([test isEqual:@"bundleObject"]) {
        TestApp *app=[TestApp new];app.bundleIdentifier=Current.bundle;Identity=app;Fire(source);assert(HostCalls==1);
    } else if([test isEqual:@"batchIsolation"]) {
        PXWMContext *other=Make(YES,@"fixture.b"); UIWindow *otherWindow=other.card.window;
        Fire(source); assert(HostCalls==1 && !DockCalls && Current->userQuitConsumed && w.hidden); AssertOpen(other,otherWindow);
    } else if([test isEqual:@"sameAppOldWindows"]) {
        PXWMContext *other=Make(YES,Current.bundle); UIWindow *oldDock=other.card.window;
        Fire(source); assert(HostCalls==2 && DockCalls==1 && InventoryCalls==1 && Later.count==2);
        assert(w.hidden && oldDock.hidden && Current->userQuitConsumed && other->userQuitConsumed);
    } else if([test isEqual:@"dockUntrackedDuplicate"]) {
        TestTuple *extra=MakeShell(YES,Current.bundle); assert(PXWMContexts.count==1 && Panel.docks.count==2);
        Fire(source); assert(HostCalls==1 && InventoryCalls==1 && !DockCalls && !Later.count);
        AssertOpen(Current,w); assert(!extra.window.hidden && extra.card.window==extra.window);
        [Panel.docks removeObject:extra]; Fire(source);
        assert(HostCalls==2 && InventoryCalls==2 && DockCalls==1 && Current->userQuitConsumed && w.hidden && !extra.window.hidden);
    } else if([test isEqual:@"dockReplacedTuple"] || [test isEqual:@"dockExpandedConflict"] || [test isEqual:@"replacedHost"]) {
        // One tracked old row, but the engine now owns a different same-app object.
        if ([test isEqual:@"dockReplacedTuple"]) [Panel.docks removeAllObjects];
        TestTuple *fresh=MakeShell([test isEqual:@"dockReplacedTuple"],Current.bundle);
        Fire(source); assert(HostCalls==1 && InventoryCalls==(unsigned)dock && !DockCalls && !Later.count);
        AssertOpen(Current,w); assert(fresh.window.rootViewController && !fresh.window.hidden && fresh.card.window==fresh.window);
    } else if([test isEqual:@"dockWrongAction"] || [test isEqual:@"dockRemoteControl"]) {
        UIControl *button=Current.card.subviews.lastObject;
        if ([test isEqual:@"dockWrongAction"]) button.action=@"unrelated:";
        else { [Current.card.subviews removeObject:button]; button.superview=Current.canvas; [Current.canvas.subviews addObject:button]; }
        Fire(source); assert(HostCalls==1 && !InventoryCalls && !DockCalls && !Later.count); AssertOpen(Current,w);
    } else if([test isEqual:@"replayAfterReopen"]) {
        NSNotification *old=[NSNotification notificationWithName:@"fixture-positive-event" object:nil];
        PXUQSource(source,@selector(_userQuitApplication:),old);
        assert(w.hidden && HostCalls==1 && !PXUQCurrent);
        PXWMContext *fresh=Make(NO,Current.bundle); UIWindow *freshWindow=fresh.card.window;
        PXUQSource(source,@selector(_userQuitApplication:),old);
        AssertOpen(fresh,freshWindow); assert(HostCalls==1 && !DockCalls && !PXUQCurrent);
    } else if([test isEqual:@"duplicate"] || [test isEqual:@"nested"]) {
        Nested=[test isEqual:@"nested"];Fire(source);Fire(source);assert(HostCalls==1 && Later.count==1);
    } else if([test isEqual:@"reopen"] || [test isEqual:@"pending"] || [test isEqual:@"scene"] || [test isEqual:@"root"]) {
        ReopenDuringSource=[test isEqual:@"reopen"];PendingOpen=[test isEqual:@"pending"];ChangeScene=[test isEqual:@"scene"];ChangeRoot=[test isEqual:@"root"];
        Fire(source);assert(!HostCalls && !DockCalls && !w.hidden && !Current->userQuitConsumed);
    } else if([test isEqual:@"missingConfirm"] || [test isEqual:@"foreignSource"] || [test isEqual:@"unknownIdentity"] || [test isEqual:@"offMain"]) {
        OmitConfirm=[test isEqual:@"missingConfirm"];ForeignSource=[test isEqual:@"foreignSource"];TestMain=![test isEqual:@"offMain"];
        if([test isEqual:@"unknownIdentity"]) Identity=[NSObject new];Fire(source);assert(!HostCalls && !DockCalls && SourceCalls==1);
    } else if([test isEqual:@"detachedShell"]) { DetachDuringSource=YES;Fire(source);assert(HostCalls==1 && w.hidden); }
    else if([test isEqual:@"loggerThrows"]) { LogThrows=YES;Fire(source);assert(HostCalls==1 && SourceCalls==1 && ConfirmCalls==1); }
    else if([test isEqual:@"sourceThrows"] || [test isEqual:@"confirmThrows"]) {
        SourceThrows=[test isEqual:@"sourceThrows"];ConfirmThrows=!SourceThrows;BOOL caught=NO;
        @try { Fire(source); } @catch(NSException *e) { caught=[e.name isEqual:SourceThrows ? @"test-source" : @"test-confirm"]; }
        assert(caught && !PXUQCurrent && !HostCalls && SourceCalls==1 && ConfirmCalls==1);
    } else if([test isEqual:@"nativeDeclines"] || [test hasSuffix:@"HiddenDecline"] || [test hasSuffix:@"DisabledDecline"]) {
        // A pre-existing hidden/disabled bit is not evidence this attempt started a close.
        BOOL hidden=[test hasSuffix:@"HiddenDecline"], enabled=![test hasSuffix:@"DisabledDecline"];
        id root=w.rootViewController; w.hidden=hidden; w.userInteractionEnabled=enabled; NativeDeclines=YES;
        Fire(source);
        assert(HostCalls==1 && DockCalls==(unsigned)dock && !Current->userQuitConsumed && !Later.count);
        assert(w.hidden==hidden && w.userInteractionEnabled==enabled && w.rootViewController==root && Current.card.window==w);
        NativeDeclines=NO; w.hidden=NO; w.userInteractionEnabled=YES; Fire(source);
        assert(HostCalls==2 && DockCalls==2*(unsigned)dock && Current->userQuitConsumed && w.hidden && Later.count==1);
    } else if([test isEqual:@"nativeThrows"]) { NativeThrows=YES;Fire(source);Fire(source);assert(HostCalls==1 && Current->userQuitConsumed && !Later.count); }
    else if([test isEqual:@"outOfScope"]) {
        PXUQConfirm(Receiver,@selector(eventSource:userQuitApplicationInSwitcher:),source,Identity);
        OmitConfirm=YES;Fire(source);assert(ConfirmCalls==1 && !HostCalls && !DockCalls && !Later.count);AssertOpen(Current,w);
    } else if([test isEqual:@"readbackCannotCloseNew"] || [test isEqual:@"dockReadbackCannotCloseNew"]) {
        Fire(source);assert(HostCalls==1 && DockCalls==(unsigned)dock && Current->userQuitConsumed && w.hidden && Later.count==1);
        PXWMContext *fresh=Make(dock,Current.bundle); UIWindow *freshWindow=fresh.card.window; id root=freshWindow.rootViewController;
        DrainReadbacks(); AssertOpen(fresh,freshWindow); assert(freshWindow.rootViewController==root);
        NSDictionary *last=Events.lastObject, *details=last[@"details"];
        assert([last[@"event"] isEqual:@"switcher_close_readback"] && [details[@"superseded"] boolValue]);
        assert([details[@"hostShellGone"] boolValue] && ![details[@"oldCardAttached"] boolValue] && ![details[@"oldWindowInputEnabled"] boolValue]);
        assert(HostCalls==1 && DockCalls==(unsigned)dock);
    } else { fprintf(stderr,"unknown case\n");return 2; }
    DrainReadbacks(); if(diagOff) assert(!Events.count);
    printf("PASS %s\n",argv[1]);return 0;
} }
