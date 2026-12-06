// SPDX-License-Identifier: MIT
#pragma once
#import <Foundation/Foundation.h>
#include "STCapacityCore.h"
#include "STLocalRepairCore.h"

/// Nil means no current-boot capacity record. Malformed/unknown records are not erased.
BOOL STCapacityDecodeRecord(id object,STCapRecord *record);
/// Caller owns the existing mutation lease and bound runtime scope. Persistence
/// uses the same journal and must read back successfully before kernel submission.
NSDictionary *STCapacityReconcile(id requestedMB,BOOL enabled,BOOL dry,id record,
                                  BOOL (^persist)(NSDictionary *));
