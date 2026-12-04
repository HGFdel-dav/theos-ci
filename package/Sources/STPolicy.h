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
/// Consume the manual budget attempt only; never enables ordinary mutations.
/// Returns errno (including EALREADY). No persistent or cross-process lease.
int STPolicyClaimBudgetRenewal(BOOL confirmed, NSString **reason);
