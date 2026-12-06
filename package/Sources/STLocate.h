// SPDX-License-Identifier: MIT
// Copyright (c) 2026 OwnGoal Studio
//
// Original locator interfaces retained. Raw writes remain disabled. The new
// capacity read path binds the scoped target, kernel UUID/layout and code spans
// before reading exact variables. The old value/shape scanner stays diagnostic;
// neither path authorizes writes, deletion or atomic restoration.

#import <Foundation/Foundation.h>
#include "STSwapIdentityCore.h"
#include "STLocalRepairCore.h"

/// Same exact-image read path as swapfind; never grants a write permission.
STSIState STLocateSwapObserveDetailed(STSIObservation *observation,STLocalCapIssue *issue);
STSIState STLocateSwapObserve(STSIObservation *observation);

/// One line per target, plus a verified offset table. 0 on success.
int STLocateRun(void);

/// Read-only exact-image observation first; mismatched image may use the old
/// explicitly unverified heuristic diagnostic. Read/cancel/change failures stop.
int STLocateSwapRun(void);

/// Original no-reclaim policy preview only. Non-dry calls are refused.
int STLocateSwapNoReclaim(BOOL dryRun);

/// File-count preview only, not allocation. Reads exact config/active variables;
/// decreases and requests below active count return STLocateSwapSkipped because
/// in-flight creation is not synchronized. Non-dry calls are refused.
#define STLocateSwapSkipped 3
int STLocateSwapSetConfig(uint32_t files, BOOL dryRun);

/// Compare original ratio preview with target initialization; not saved-value
/// restoration. Non-dry calls are refused.
int STLocateSwapRestoreReclaim(BOOL dryRun);

/// Resolves one knob's kernel variable and verifies it against the live sysctl
/// value. 0 on success, 1 when the kernel layer is unavailable, 2 when the
/// sysctl cannot be read, 3 when no variable could be verified.
int STLocateFindVariable(const char *leaf, uint64_t *address, uint32_t *value);

/// Reads through the same whitelist the locator uses.
BOOL STLocateRead32(uint64_t address, uint32_t *value);

/// Always refuses in this candidate; no raw-write escape hatch.
BOOL STLocateWrite32(uint64_t address, uint32_t value);
