// SPDX-License-Identifier: MIT
#pragma once
#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
FOUNDATION_EXPORT NSDictionary *STDiagnosticsReadSummary(void);
FOUNDATION_EXPORT BOOL STDiagnosticsSetDetailed(BOOL enabled,NSError * _Nullable * _Nullable error);
FOUNDATION_EXPORT void STDiagnosticsUIEvent(NSString *stage,int code);
// persist=NO preserves all dry-run semantics. Quiet steady polling never writes
// per-stage records; only a changed nonzero exit is retained in that mode.
FOUNDATION_EXPORT NSMutableDictionary *STDiagnosticsBegin(NSString *operation,BOOL persist,BOOL quiet);
FOUNDATION_EXPORT void STDiagnosticsStep(NSMutableDictionary *session,NSString *stage);
FOUNDATION_EXPORT void STDiagnosticsEnd(NSMutableDictionary *session,int code);
FOUNDATION_EXPORT void STDiagnosticsRuntimeEvent(NSString *stage,int code);
NS_ASSUME_NONNULL_END
