// SPDX-License-Identifier: MIT
#pragma once
#import <Foundation/Foundation.h>
// Each apply runs on the daemon serial worker, never in Preferences.
int STRuntimeApply(BOOL dryRun, BOOL protectionOnly);
// Requires the watch lease to be free; preserves settings and unresolved journals.
int STRuntimeRestore(BOOL dryRun);
// Reopens only a quiesced journal with no current-boot outstanding records.
int STRuntimeResume(void);
int STRuntimeWatch(unsigned interval, BOOL dryRun);
NSDictionary *STRuntimeStatus(void);
