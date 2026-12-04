// SPDX-License-Identifier: MIT
#pragma once
#import <Foundation/Foundation.h>
NSDictionary *STCurrentSettings(void);
BOOL STSaveSetting(NSString *key,id value,NSString **error);
int STMutationApply(NSDictionary<NSString *,NSNumber *> *targets,BOOL dryRun,BOOL restoring);
int STMutationApplySaved(NSDictionary *settings,BOOL dryRun);
int STMutationRestore(BOOL dryRun);
int STMutationBackupSave(void);
int STMutationBackupShow(BOOL asJSON);
NSDictionary *STMutationStatus(void);
