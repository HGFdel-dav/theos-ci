// SPDX-License-Identifier: MIT
#pragma once
#import <Foundation/Foundation.h>
BOOL STPolicyTargetSupported(NSString **reason);
BOOL STPolicyTuningEnabled(void);
/// Real sysctl mutation remains closed: native/atomicity proof is incomplete.
BOOL STPolicyRuntimeMutationAvailable(void);
BOOL STPolicyBeginMutation(BOOL dryRun, BOOL restoring, NSString **reason);
void STPolicyEndMutation(void);
void STPolicySetRollback(BOOL rollback);
void STPolicyInstallCancelHandlers(void);
BOOL STPolicyCanceled(void);
BOOL STPolicyWriteAllowed(NSString **reason);
