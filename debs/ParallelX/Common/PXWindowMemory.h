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
/* First check only; zero = no result. Numeric codes only. */
enum { PXWMDNotRun = 0, PXWMDOK, PXWMDInvalid, PXWMDUnavailable,
       PXWMDException, PXWMDEmpty, PXWMDDifferent };
typedef struct {
    unsigned input, identifier, process, reverse;
} PXWMIdentityReport;
FOUNDATION_EXPORT BOOL PXWindowMemoryHasVisibleApplication(id application, unsigned *reason);
/* Separate name keeps the two-argument ABI. The already-read string lives
 * only in the synchronous caller; classification follows the final decision. */
FOUNDATION_EXPORT BOOL PXWindowMemoryHasVisibleApplicationObserved(id application, unsigned *reason,
    PXWMIdentityReport *initial, NSString *__strong *checkedIdentifier);
