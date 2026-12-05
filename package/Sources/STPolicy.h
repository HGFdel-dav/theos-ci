// SPDX-License-Identifier: MIT
#pragma once
#import <Foundation/Foundation.h>
BOOL STPolicyTargetSupported(NSString **reason);
BOOL STPolicyTuningEnabled(void);
/// Target-scoped syscall implementation; permission/readback still checked per operation.
/// Availability is NOT proof of device acceptance or improved performance.
BOOL STPolicyRuntimeMutationAvailable(void);
/// Legacy transaction entry remains dry-run only; not a blanket write grant.
BOOL STPolicyBeginMutation(BOOL dryRun, BOOL restoring, NSString **reason);
/// Bind the exact planned settings to the live scope, including restoration.
/// A later settings change withdraws both new writes and pending clears.
BOOL STPolicyBeginRuntimeMutation(BOOL dryRun, BOOL restoring, NSDictionary *settings, NSString **reason);
/// Explicit stopped-service restoration: same settings binding, never new enables.
BOOL STPolicyBeginRuntimeRestore(BOOL dryRun, NSDictionary *settings, NSString **reason);
BOOL STPolicyRuntimeRestoreOnly(void);
void STPolicyEndMutation(void);
void STPolicySetRollback(BOOL rollback);
void STPolicyInstallCancelHandlers(void);
BOOL STPolicyCanceled(void);
BOOL STPolicyWriteAllowed(NSString **reason);
/// Only the bound, enabled, non-restoring runtime scope and exact saved file count.
BOOL STPolicyCapacityIncreaseAllowed(uint32_t files);
/// Consume the manual budget attempt only; never enables ordinary mutations.
/// Returns errno (including EALREADY). No persistent or cross-process lease.
int STPolicyClaimBudgetRenewal(BOOL confirmed, NSString **reason);
