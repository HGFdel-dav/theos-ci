// SPDX-License-Identifier: MIT
#pragma once
#import <Foundation/Foundation.h>
/// Detect known legacy writers and open file references. This does not freeze
/// processes or prove that no same-UID/root writer can start after the scan.
BOOL STMaintenanceCheck(BOOL legacyDomainExpected,NSString * _Nullable * _Nullable reason);
