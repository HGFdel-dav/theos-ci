#import "CLXIPackageGate.h"
#import <Preferences/PSListController.h>
#import <UIKit/UIKit.h>
#import <dispatch/dispatch.h>
#import <objc/runtime.h>

@interface CopylogXRootListController : PSListController @end

%group CLXLocalRoot
%hook CopylogXRootListController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    if (!CLXILocalReleaseInstalled()) return;
    UITableView *table=self.table;
    if (table) table.userInteractionEnabled=YES;
    UIBarButtonItem *logout=self.navigationItem.rightBarButtonItem;
    if (logout) logout.enabled=YES;
}
%end
%end

static BOOL CLXLocalRootInstalled=NO;
static NSUInteger CLXLocalRootAttempts=0;
static void CLXLocalTryInstall(void) {
    if (CLXLocalRootInstalled) return;
    Class cls=NSClassFromString(@"CopylogXRootListController");
    if (cls && class_getInstanceMethod(cls,@selector(viewDidAppear:))) {
        CLXLocalRootInstalled=YES;
        %init(CLXLocalRoot);
        return;
    }
    if (++CLXLocalRootAttempts<60) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,250*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
            CLXLocalTryInstall();
        });
    }
}
%ctor {
    @autoreleasepool {
        dispatch_async(dispatch_get_main_queue(),^{ CLXLocalTryInstall(); });
    }
}
