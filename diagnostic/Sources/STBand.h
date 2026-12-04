// SPDX-License-Identifier: MIT
// Copyright (c) 2026 OwnGoal Studio
//
// Protected selection storage and read-only effective-priority query.
// Mutation is unavailable until requested-priority restoration is verified.

#import <Foundation/Foundation.h>
#import "STSafetyCore.h"

/// NO until original requested priority and its restoration are independently
/// verified on 19F77. This is not bypassable by an environment variable.
BOOL STBandSupported(void);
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
