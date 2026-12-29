#pragma once
#import <Foundation/Foundation.h>
/* Optional UI-only extension; failure to hook never blocks native opens. */
@class UIWindow;
/* Explicit pre-open repair, separate from passive exit/user-quit observers.
 * 0: no action; 1/2: exact native expanded/dock action; 3: native exception.
 * Invocation never proves disappearance: caller must read back the old window. */
FOUNDATION_EXPORT unsigned PXWindowMemoryCloseOldSplit(NSString *bundle, id bridge,
                                                       BOOL (^stillRequested)(void),
                                                       UIWindow **observedWindow);
FOUNDATION_EXPORT BOOL PXWindowMemoryInstall(Class panel, Class bridge, Class hostController);
/* Reconcile only the exact scene already attached to a current mini-window. */
FOUNDATION_EXPORT void PXWindowMemorySceneDidUpdate(id scene);
/* Read-only native source-visibility correction. Requires a current unique
 * mini-window, canonical SBApplication and freshly matching scene/process PID.
 * No foregrounding, scene creation, result callback or preference writes. */
FOUNDATION_EXPORT BOOL PXWindowMemoryHasVisibleApplication(id application, unsigned *reason);
