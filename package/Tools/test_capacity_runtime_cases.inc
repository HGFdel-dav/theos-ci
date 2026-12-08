// Compiled with the original ServiceRuntime fixture. Actual production is extracted.
static void capacitySetup(void) {
    reset();requireDaemon=NO;put(ST_PROTECT_LEAF,@[]);
    put(ST_SETTINGS_LEAF,@{@"tuning_enabled":@YES,@"core_tuning_selected":@YES,@"capacity_mb":@1024});
}
static NSDictionary *capacityRecord(NSString *state) {
    return @{@"policy":@"increase-only-19F77-v1",@"state":state,@"before":@5,@"after":@8,@"previousAfter":@0};
}
static void testCapacityGrow(void) {
    capacitySetup();(void)STRuntimeApply(NO,NO);
    T(capacityWrites==1&&capacityLive.configRaw==8,"capacity-applied-once");
    T([object(ST_BACKUP_LEAF)[@"capacity"][@"state"] isEqual:@"readback_verified"],"capacity-confirmed-record");
    T([object(ST_STATUS_LEAF)[@"features"][@"capacity"][@"state"] isEqual:@"applied"],"capacity-current-receipt");
    NSDictionary *status=object(ST_STATUS_LEAF);id remaining=status[@"recovery"][@"remainingCapacity"];
    T(STPathsStrictBoolean(remaining)&&[remaining boolValue],"capacity-recovery-cfboolean-true");
    T([STPrefsRecoveryText(status) containsString:@"容量 1 项记录"],"capacity-recovery-display-one");
    T(![STRuntimeStatus()[@"state"] isEqual:@"not_applied"],"capacity-bound-receipt");
    unsigned observed=capacityReads;(void)STRuntimeApply(NO,YES);
    T(capacityReads==observed&&capacityWrites==1,"capacity-protection-no-io");
    (void)STRuntimeApply(NO,NO);T(capacityWrites==1,"capacity-same-no-write");
    put(ST_SETTINGS_LEAF,@{@"tuning_enabled":@YES,@"core_tuning_selected":@YES,@"capacity_mb":@1536});(void)STRuntimeApply(NO,NO);
    T(capacityWrites==2&&capacityLive.configRaw==12,"capacity-retarget-increase");
    T([object(ST_BACKUP_LEAF)[@"capacity"][@"before"] intValue]==5&&[object(ST_BACKUP_LEAF)[@"capacity"][@"previousAfter"] intValue]==8,"capacity-retains-first-before");released();
}
static void testCapacityDecreaseRestore(void) {
    capacitySetup();(void)STRuntimeApply(NO,NO);
    put(ST_SETTINGS_LEAF,@{@"tuning_enabled":@YES,@"core_tuning_selected":@YES,@"capacity_mb":@512});
    T(STRuntimeApply(NO,NO)!=EX_OK&&capacityWrites==1,"capacity-decrease-deferred");
    T([object(ST_STATUS_LEAF)[@"features"][@"capacity"][@"state"] isEqual:@"deferred"],"capacity-decrease-receipt");
    requireDaemon=YES;T(STRuntimeRestore(NO)!=EX_OK&&capacityWrites==1,"capacity-restore-deferred");
    T(object(ST_BACKUP_LEAF)[@"capacity"]!=nil,"capacity-restore-record-retained");
    NSDictionary *restoreStatus=object(ST_STATUS_LEAF);id lifecycleCapacity=restoreStatus[@"lifecycle"][@"remainingCapacity"];
    T(STPathsStrictBoolean(lifecycleCapacity)&&[lifecycleCapacity boolValue],"capacity-restore-lifecycle-cfboolean");
    T([object(ST_STATUS_LEAF)[@"features"][@"capacity"][@"state"] isEqual:@"deferred"],"capacity-restore-not-fake-success");
    T(STRuntimeResume()==EX_TEMPFAIL,"capacity-resume-pending");released();
}
static void testCapacityUnknown(void) {
    for(NSString *state in @[@"pending",@"unknown"]) {
        capacitySetup();NSMutableDictionary *j=journal(NO,nil,NO,NO);j[@"capacity"]=capacityRecord(state);put(ST_BACKUP_LEAF,j);
        capacityLive.configRaw=8;(void)STRuntimeApply(NO,NO);
        T(!capacityWrites&&!capacityReads,"capacity-unknown-no-replay");
        T([object(ST_STATUS_LEAF)[@"features"][@"capacity"][@"state"] isEqual:@"deferred"],"capacity-unknown-not-success");released();
    }
    capacitySetup();capacityLateFailure=YES;(void)STRuntimeApply(NO,NO);
    T(capacityWrites==1&&[object(ST_BACKUP_LEAF)[@"capacity"][@"state"] isEqual:@"unknown"],"capacity-nonzero-unknown");
    capacityLateFailure=NO;(void)STRuntimeApply(NO,NO);T(capacityWrites==1,"capacity-failure-no-retry");released();
}
static void testCapacityCancel(void) {
    capacitySetup();capacityCancelPending=YES;(void)STRuntimeApply(NO,NO);
    T(!capacityWrites&&!object(ST_BACKUP_LEAF)[@"capacity"],"capacity-cancel-before-submit");released();
    capacitySetup();capacityChangePending=YES;(void)STRuntimeApply(NO,NO);
    T(!capacityWrites&&!object(ST_BACKUP_LEAF)[@"capacity"],"capacity-setting-changed-no-submit");released();
}
static void testCapacityPersistence(void) {
    capacitySetup();capacityFailSaveAt=1;(void)STRuntimeApply(NO,NO);
    T(!capacityWrites,"capacity-intent-failure-no-submit");released();
    capacitySetup();capacityFailSaveAt=2;(void)STRuntimeApply(NO,NO);
    T(capacityWrites==1&&[object(ST_BACKUP_LEAF)[@"capacity"][@"state"] isEqual:@"pending"],"capacity-completion-failure-keeps-intent");
    T([STRuntimeStatus()[@"state"] isEqual:@"not_applied"],"capacity-stale-record-refused");
    capacityFailSaveAt=0;(void)STRuntimeApply(NO,NO);T(capacityWrites==1,"capacity-persist-failure-no-retry");released();
}
static void testCapacityMalformed(void) {
    NSArray *bad=@[@{},@"bad",@{@"policy":@"increase-only-19F77-v1",@"state":@"readback_verified",@"before":@YES,@"after":@8,@"previousAfter":@0},
        @{@"policy":@"wrong",@"state":@"readback_verified",@"before":@5,@"after":@8,@"previousAfter":@0}];
    for(id value in bad){capacitySetup();NSMutableDictionary *j=journal(NO,nil,NO,NO);j[@"capacity"]=value;put(ST_BACKUP_LEAF,j);
        T(STRuntimeApply(NO,NO)==EX_DATAERR&&!capacityWrites&&!ordinaryWrites,"capacity-malformed-stops");released();}
    for(id value in @[@YES,@1024.5,@"1024",@0,@4097,@513]) {
        capacitySetup();put(ST_SETTINGS_LEAF,@{@"tuning_enabled":@YES,@"core_tuning_selected":@YES,@"capacity_mb":value});(void)STRuntimeApply(NO,NO);
        T(!capacityWrites&&!capacityReads,"capacity-bad-setting-no-read-write");released();
    }
    capacitySetup();capacityFailReadAt=1;(void)STRuntimeApply(NO,NO);
    NSDictionary *receipt=object(ST_STATUS_LEAF)[@"features"][@"capacity"];
    T(!capacityWrites&&capacityReads==1&&[receipt[@"writeAttempts"] unsignedIntValue]==0&&!receipt[@"primitiveResult"]&&![receipt[@"writePrimitiveInvoked"] boolValue],"capacity-read-failure-no-write");
    T([receipt[@"diagnosticStage"] unsignedIntValue]==STLocalCapStageKernelRead&&[receipt[@"diagnosticKind"] unsignedIntValue]==STLocalCapKindPrimitiveReadResult&&[receipt[@"diagnosticCode"] intValue]==17,"capacity-read-failure-stage-code");
    T([[receipt[@"reason"] description] containsString:@"底层读取原语失败"],"capacity-read-failure-human-reason");released();
}
static void testCapacityFreshReceipt(void) {
    capacitySetup();(void)STRuntimeApply(NO,NO);unsigned reads=capacityReads;
    NSDictionary *priorInputs=STRunInputs();inputGeneration++;inputMtime=NSDate.date.timeIntervalSince1970+2;
    T(![priorInputs isEqual:STRunInputs()],"capacity-same-bytes-new-generation");
    T([STRuntimeStatus()[@"state"] isEqual:@"not_applied"],"capacity-old-time-rejected");
    (void)STRuntimeApply(NO,YES);
    T(capacityReads==reads&&capacityWrites==1,"capacity-protection-does-not-reapply");
    T([object(ST_STATUS_LEAF)[@"features"][@"capacity"][@"state"] isEqual:@"deferred"],"capacity-old-success-not-refreshed");released();
}
static void testCapacityPermission(void) {
    capacitySetup();NSDictionary *settings=STCurrentSettings();
    T(STPolicyBeginRuntimeMutation(NO,NO,settings,NULL)&&STPolicyCapacityIncreaseAllowed(8),"capacity-permission-normal");
    T(!STPolicyCapacityIncreaseAllowed(12),"capacity-permission-bound-target");STPolicyEndMutation();
    T(STPolicyBeginRuntimeRestore(NO,settings,NULL)&&!STPolicyCapacityIncreaseAllowed(8),"capacity-no-restore-permission");STPolicyEndMutation();
    T(STPolicyBeginRuntimeMutation(YES,NO,settings,NULL)&&!STPolicyCapacityIncreaseAllowed(8),"capacity-no-dry-permission");STPolicyEndMutation();released();
}
