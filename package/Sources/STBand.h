// SPDX-License-Identifier: MIT
// Copyright (c) 2026 OwnGoal Studio
//
// Protected selection storage, read-only query and bounded journaled
// elevated-inactive reconciliation. Native permission remains unverified.

#import <Foundation/Foundation.h>
#import "STSafetyCore.h"

/// Target scope only (iPhone13,2 / 19F77 / RootHide arm64e), NOT a grant
/// of kernel entitlement/sandbox permission. No environment override.
BOOL STBandSupported(void);

/// The caller owns a single-process exclusive lease and calls at low frequency
/// (at most once per 15 seconds). persist must synchronously, durably, atomically
/// replace/read back the journal's records without reentering this function.
/// Return YES only after durability; NO MUST mean the old journal is intact.
/// Each kernel mutation is preceded by a persisted pending intent. A lost final
/// receipt leaves that intent uncertain; it is never blindly replayed.
/// The parent opens STPolicy's controlled scope: restoring=YES for this call,
/// since apply additionally checks master itself but clearing must survive OFF.
/// dryRun never invokes persist or mutates. nil persist forbids real reconcile.
/// Returned records contain no NSNull. The callback is the authoritative store;
/// do NOT blindly overwrite it with records from invalid/error/dry-run results.
/// ownershipNotExclusive is always YES; changed counts accepted native calls,
/// not exclusive acquisitions or exact restoration of priority/memory limits.
/// Pure validation only, no process/syscall/storage access. Used BEFORE boot rollover.
BOOL STBandValidateRecords(id records);
typedef BOOL (^STBandPersist)(NSArray<NSDictionary *> *pending);
NSDictionary *STBandReconcile(NSArray<NSString *> *selected,
    NSArray<NSDictionary *> *previousRecords, BOOL enabled, BOOL dryRun,
    STBandPersist persist);
/// Unavailable mutation, returns ENOTSUP. Never clamp or substitute band95.
int STBandSet(pid_t pid,uint32_t band);
/// Read-only XNU command1, size/pid/range checked; returns effective priority.
int STBandQuery(pid_t pid,STPriorityEntry *entry);

/// The bundle identifier a process belongs to, or nil when it has none.
NSString *STBandBundleIdentifierForPid(pid_t pid);

/// The same for an executable path, without touching the process list.
NSString *STBandBundleIdentifierForExecutable(NSString *executable);

/// Bundle identifiers the user marked as protected, in the order stored.
NSArray<NSString *> *STBandProtectedIdentifiers(void);
BOOL STBandAddProtected(NSString *bundleIdentifier, NSString **error);
BOOL STBandRemoveProtected(NSString *bundleIdentifier, NSString **error);

/// No mutation in this candidate. Reports the number of saved choices as
/// unavailable through *failed; never counts a protected pass as success.
int STBandEnforceProtected(uint32_t band,int *failed);
