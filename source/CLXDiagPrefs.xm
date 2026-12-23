#import "CLXDiagCommon.h"
#import <Preferences/PSListController.h>
#import <objc/runtime.h>

@interface CopylogXRootListController : PSListController @end
static __weak UITableView *CLXDiagObservedRootTable=nil;
static __weak UIBarButtonItem *CLXDiagObservedRootLogout=nil;
%group CLXDiagRoot
%hook UITableView
- (void)setUserInteractionEnabled:(BOOL)enabled {
    BOOL observed=(CLXDiagObservedRootTable==self);
    %orig;
    if (observed) CLXDiagEvent(enabled ? "root_table_set_interaction_enabled" : "root_table_set_interaction_disabled");
}
%end
%hook UIBarButtonItem
- (void)setEnabled:(BOOL)enabled {
    BOOL observed=(CLXDiagObservedRootLogout==self);
    %orig;
    if (observed) CLXDiagEvent(enabled ? "root_logout_set_enabled" : "root_logout_set_disabled");
}
%end
%hook CopylogXRootListController
- (void)viewDidAppear:(BOOL)animated {
    CLXDiagObservedRootTable=self.tableView;
    CLXDiagObservedRootLogout=self.navigationItem.rightBarButtonItem;
    %orig;
    CLXDiagObservedRootTable=self.tableView;
    CLXDiagObservedRootLogout=self.navigationItem.rightBarButtonItem;
    CLXDiagRootState(self);
}
%end
%end
static BOOL CLXDiagRootHookInstalled=NO;
static BOOL CLXDiagPrefsLoggerStarted=NO;
static NSUInteger CLXDiagRootAttempts=0;
static void CLXDiagTryRootHook(void) {
    if (CLXDiagRootHookInstalled) return;
    Class cls=NSClassFromString(@"CopylogXRootListController");
    if (cls && class_getInstanceMethod(cls,@selector(viewDidAppear:))) {
        CLXDiagRootHookInstalled=YES;
        %init(CLXDiagRoot);
        if (!CLXDiagPrefsLoggerStarted) { CLXDiagPrefsLoggerStarted=YES; CLXDiagLoaded(); }
        return;
    }
    if (++CLXDiagRootAttempts<60) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,250*NSEC_PER_MSEC),dispatch_get_main_queue(),^{ CLXDiagTryRootHook(); });
    } else {
        CLXDiagEvent("root_class_missing_after_timeout");
    }
}
%ctor { @autoreleasepool { dispatch_async(dispatch_get_main_queue(),^{ CLXDiagTryRootHook(); }); } }
