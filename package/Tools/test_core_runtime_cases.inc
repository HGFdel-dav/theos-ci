// Added cases compile the same extracted production functions, not a simulator
// of runtime policy. Only the existing harness's external IO is substituted.
static NSString *const coreBand=@"kern.memorystatus_freeze_max_candidate_band";
static NSString *const corePaging=@"vm.vm_page_free_target";
static void coreTargets(NSDictionary *targets) {
    NSMutableDictionary *s=[object(ST_SETTINGS_LEAF) mutableCopy];s[@"targets"]=targets;put(ST_SETTINGS_LEAF,s);
}
static NSDictionary *coreRows(void) { return object(ST_STATUS_LEAF)[@"features"][@"freezer"][@"details"]; }
static void testCoreOriginal(void) {
    ordinaryInputs();put(ST_SETTINGS_LEAF,@{@"tuning_enabled":@YES});
    knobs[knob]=@6;knobs[coreBand]=@7;
    T(STRuntimeApply(NO,NO)==EX_OK,"core-unselected-no-op-exit");
    T(ordinaryWrites==0&&knobWrites==0&&[knobs[knob] intValue]==6&&[knobs[coreBand] intValue]==7,"core-unselected-preserves-system");
    T([object(ST_STATUS_LEAF)[@"features"][@"freezer"][@"state"] isEqual:@"unchanged"],"core-unselected-receipt");released();
    ordinaryInputs();coreTargets(@{});
    T(STRuntimeApply(NO,NO)==EX_OK,"core-original-handled-skip");
    T([coreRows() count]==10,"core-original-ten-items");
    T([coreRows()[coreBand][@"state"] isEqual:@"unsupported"]&&[knobs[coreBand] intValue]==2,"core-band-not-silently-changed");
    T([knobs[knob] intValue]==0&&ordinaryWrites==1,"core-original-other-items-run");released();
    ordinaryInputs();T(STRuntimeApply(NO,NO)==EX_OK,"core-explicit-setup");
    put(ST_SETTINGS_LEAF,@{@"tuning_enabled":@YES,@"core_tuning_selected":@NO,@"capacity_mb":@1024});
    T(STRuntimeApply(NO,NO)==EX_OK&&knobWrites==1&&[knobs[knob] intValue]==6,"core-choice-off-restores-recorded");
    T(capacityWrites==1&&capacityLive.configRaw==8&&STPolicyTuningEnabled(),"core-choice-off-keeps-capacity-master");released();
}
static void testCoreDefaultSkip(void) {
    for(unsigned empty=0;empty<2;empty++) {
        ordinaryInputs();NSMutableDictionary *settings=[object(ST_SETTINGS_LEAF) mutableCopy];
        if(empty)settings[@"targets"]=@{};else [settings removeObjectForKey:@"targets"];
        put(ST_SETTINGS_LEAF,settings);knobs[coreBand]=@7;
        T(STRuntimeApply(NO,NO)==EX_OK,"default-skip-handled-exit");
        NSDictionary *s=object(ST_STATUS_LEAF),*f=s[@"features"][@"freezer"];
        T([s[@"state"] isEqual:@"partial"]&&[f[@"state"] isEqual:@"applied_with_skips"],"default-skip-visible-partial");
        T([coreRows()[coreBand][@"state"] isEqual:@"unsupported"]&&[knobs[coreBand] intValue]==7,"default-skip-no-band-write");
        T(!object(ST_BACKUP_LEAF)[@"knobs"][coreBand]&&ordinaryWrites==1,"default-skip-no-band-ownership");
        T([STRuntimeStatus()[@"features"][@"freezer"] isEqual:f],"default-skip-readback-bound");released();
    }
}
static void testCoreSkipFailures(void) {
    ordinaryInputs();coreTargets(@{coreBand:@40});knobs[coreBand]=@7;
    T(STRuntimeApply(NO,NO)==EX_UNAVAILABLE&&[knobs[coreBand] intValue]==7,"default-skip-explicit-40-refused");
    T([coreRows()[coreBand][@"state"] isEqual:@"failed"],"default-skip-explicit-error-visible");released();
    ordinaryInputs();coreTargets(@{});[knobs removeObjectForKey:@"kern.memorystatus_swap_all_apps"];
    T(STRuntimeApply(NO,NO)==EX_UNAVAILABLE,"default-skip-missing-interface-still-fails");released();
    ordinaryInputs();coreTargets(@{});knobs[coreBand]=@7;
    NSMutableDictionary *old=journal(NO,nil,NO,NO);
    old[@"knobs"]=@{coreBand:@{@"before":@2,@"after":@7,@"state":@"readback_verified"}};put(ST_BACKUP_LEAF,old);
    T(STRuntimeApply(NO,NO)==EX_UNAVAILABLE,"default-skip-existing-band-record-unresolved");
    T([object(ST_BACKUP_LEAF)[@"knobs"][coreBand] isEqual:old[@"knobs"][coreBand]]&&[knobs[coreBand] intValue]==7,"default-skip-existing-band-preserved");released();
    ordinaryInputs();coreTargets(@{});failNative=YES;
    T(STRuntimeApply(NO,NO)==EX_UNAVAILABLE&&ordinaryWrites==1,"default-skip-write-error-still-fails");
    failNative=NO;T(STRuntimeApply(NO,NO)==EX_UNAVAILABLE&&ordinaryWrites==1,"default-skip-write-unknown-never-replay");released();
    ordinaryInputs();coreTargets(@{});cancelAfterPending=YES;
    T(STRuntimeApply(NO,NO)!=EX_OK&&!ordinaryWrites,"default-skip-cancel-no-submit");released();
    ordinaryInputs();coreTargets(@{});diagFailStatusSave=YES;
    T(STRuntimeApply(NO,NO)==EX_IOERR&&!object(ST_STATUS_LEAF),"default-skip-status-save-failure");released();
}
static void testCoreSkipTick(void) {
    ordinaryInputs();coreTargets(@{});
    T(STRuntimeApply(NO,NO)==EX_OK,"default-skip-tick-setup");
    NSDictionary *first=object(ST_STATUS_LEAF)[@"features"][@"freezer"];
    NSData *backup=disk[ST_BACKUP_LEAF],*status=disk[ST_STATUS_LEAF];unsigned submits=ordinaryWrites,saves=writes,reads=capacityReads;
    T(STRuntimeApply(NO,YES)==EX_OK,"default-skip-bound-tick-handled");
    T([object(ST_STATUS_LEAF)[@"features"][@"freezer"] isEqual:first]&&[object(ST_STATUS_LEAF)[@"state"] isEqual:@"partial"],"default-skip-tick-keeps-limits");
    T(ordinaryWrites==submits&&capacityReads==reads&&writes==saves&&[backup isEqual:disk[ST_BACKUP_LEAF]]&&[status isEqual:disk[ST_STATUS_LEAF]],"default-skip-stable-tick-no-write");
    NSMutableDictionary *s=[object(ST_STATUS_LEAF) mutableCopy],*features=[s[@"features"] mutableCopy],*old=[first mutableCopy];
    old[@"state"]=@"partial";features[@"freezer"]=old;s[@"features"]=features;put(ST_STATUS_LEAF,s);
    T(STRuntimeApply(NO,YES)==EX_UNAVAILABLE&&ordinaryWrites==submits,"default-skip-old-partial-still-fails");released();
    ordinaryInputs();coreTargets(@{});T(STRuntimeApply(NO,NO)==EX_OK,"default-skip-unbound-setup");
    put(ST_STATUS_LEAF,nil);submits=ordinaryWrites;
    T(STRuntimeApply(NO,YES)==EX_UNAVAILABLE&&ordinaryWrites==submits,"default-skip-missing-receipt-still-fails");released();
}
static void testCoreOverride(void) {
    ordinaryInputs();knobs[corePaging]=@2000;coreTargets(@{coreBand:@2,knob:@3,corePaging:@5000});
    T(STRuntimeApply(NO,NO)==EX_OK,"core-override-applied");
    T([knobs[knob] intValue]==3&&[knobs[corePaging] intValue]==5000&&ordinaryWrites==2,"core-override-values");
    T([object(ST_STATUS_LEAF)[@"features"][@"customTargets"][@"state"] isEqual:@"applied"],"core-custom-actual-receipt");
    coreTargets(@{coreBand:@2,knob:@1,corePaging:@5000});
    T(STRuntimeApply(NO,NO)==EX_OK&&ordinaryWrites==3&&[knobs[knob] intValue]==1,"core-retarget-verified");
    T([object(ST_BACKUP_LEAF)[@"knobs"][knob][@"before"] intValue]==6,"core-original-before-retained");
    coreTargets(@{coreBand:@2});
    T(STRuntimeApply(NO,NO)==EX_OK&&[knobs[knob] intValue]==0&&[knobs[corePaging] intValue]==2000,"core-cleared-targets");
    T(!object(ST_BACKUP_LEAF)[@"knobs"][corePaging],"core-cleared-record-drained");released();
}
static void testCoreUnknown(void) {
    ordinaryInputs();put(ST_BACKUP_LEAF,journal(YES,nil,NO,NO));knobs[knob]=@2;
    NSMutableDictionary *j=[object(ST_BACKUP_LEAF) mutableCopy];
    j[@"knobs"]=@{knob:@{@"before":@6,@"after":@2,@"state":@"pending"}};put(ST_BACKUP_LEAF,j);
    T(STRuntimeApply(NO,NO)==EX_UNAVAILABLE&&!ordinaryWrites,"core-unknown-not-replayed");
    T([coreRows()[knob][@"state"] isEqual:@"deferred"],"core-unknown-deferred");released();
}
static void testCoreExternal(void) {
    ordinaryInputs();put(ST_BACKUP_LEAF,journal(YES,nil,NO,NO));knobs[knob]=@6;
    T(STRuntimeApply(NO,NO)==EX_UNAVAILABLE&&!ordinaryWrites,"core-external-before-not-retargeted");released();
}
static void testCoreInvalid(void) {
    ordinaryInputs();NSMutableDictionary *badJournal=[journal(NO,nil,NO,NO) mutableCopy];NSMutableDictionary *badRecords=[NSMutableDictionary dictionary];
    NSDictionary *badBand=STRunKnob(coreBand,40,NO,NO,badJournal,badRecords);
    T([badBand[@"state"] isEqual:@"failed"]&&ordinaryWrites==0,"core-band-range-rejected");released();
    ordinaryInputs();NSMutableDictionary *errors=[NSMutableDictionary dictionary];NSMutableSet *custom=[NSMutableSet set];
    NSDictionary *plan=STRunTargets(@{@"core_tuning_selected":@YES,@"targets":@{knob:@YES}},errors,custom);
    T(errors[knob]&&!plan[knob],"core-invalid-boolean-plan");
    coreTargets(@{coreBand:@2,knob:@65,@"kern.memorystatus_freeze_budget_pages_remaining":@0});
    T(STRuntimeApply(NO,NO)==EX_UNAVAILABLE,"core-invalid-partial");
    T([knobs[knob] intValue]==6&&!ordinaryWrites,"core-invalid-no-default-fallback");
    T([object(ST_STATUS_LEAF)[@"features"][@"customTargets"][@"state"] isEqual:@"failed"],"core-invalid-custom-failed");
    ordinaryInputs();NSMutableDictionary *s=[object(ST_SETTINGS_LEAF) mutableCopy];s[@"targets"]=@[@1];put(ST_SETTINGS_LEAF,s);
    T(STRuntimeApply(NO,NO)==EX_DATAERR&&!ordinaryWrites,"core-invalid-dictionary-no-write");released();
    ordinaryInputs();knobs[knob]=@(-1);
    T(STRuntimeApply(NO,NO)==EX_UNAVAILABLE&&!ordinaryWrites,"core-unrestorable-current-no-write");released();
}
static void testCoreMissing(void) {
    ordinaryInputs();[knobs removeObjectForKey:@"kern.memorystatus_swap_all_apps"];
    T(STRuntimeApply(NO,NO)==EX_UNAVAILABLE,"core-missing-partial");
    T([coreRows()[@"kern.memorystatus_swap_all_apps"][@"state"] isEqual:@"unsupported"],"core-missing-classified");
    T([knobs[knob] intValue]==0&&ordinaryWrites==1,"core-missing-keeps-other-items");released();
}
static void testCoreCancel(void) {
    ordinaryInputs();changeAfterPending=YES;
    T(STRuntimeApply(NO,NO)!=EX_OK&&!ordinaryWrites,"core-change-before-write-zero");
    ordinaryInputs();canceled=YES;
    T(STRuntimeApply(NO,NO)!=EX_OK&&!ordinaryWrites,"core-cancel-zero");released();
}
static void testCoreRefusal(void) {
    ordinaryInputs();failNative=YES;
    T(STRuntimeApply(NO,NO)==EX_UNAVAILABLE&&ordinaryWrites==1,"core-write-rejected");
    failNative=NO;T(STRuntimeApply(NO,NO)==EX_UNAVAILABLE&&ordinaryWrites==1,"core-refusal-no-replay");released();
}
static void testCoreSwap(void) {
    ordinaryInputs();NSMutableDictionary *s=[object(ST_SETTINGS_LEAF) mutableCopy];s[@"swap_all_apps"]=@NO;put(ST_SETTINGS_LEAF,s);
    T(STRuntimeApply(NO,NO)==EX_OK&&[knobs[@"kern.memorystatus_swap_all_apps"] intValue]==0,"core-swap-off-zero");
    requireDaemon=YES;T(STRuntimeRestore(NO)==EX_OK&&[knobs[@"kern.memorystatus_swap_all_apps"] intValue]==1,"core-swap-restore-original");
    T(!badIntent&&!badQuiesce&&![object(ST_BACKUP_LEAF)[@"knobs"] count],"core-swap-restore-evidence");released();
}
static void testCoreTick(void) {
    ordinaryInputs();T(STRuntimeApply(NO,NO)==EX_OK,"core-tick-setup");unsigned count=ordinaryWrites;
    T(STRuntimeApply(NO,YES)==EX_OK&&ordinaryWrites==count,"core-tick-no-repeat");
    T([object(ST_STATUS_LEAF)[@"features"][@"customTargets"][@"state"] isEqual:@"applied"],"core-tick-receipt-retained");
    coreTargets(@{coreBand:@2,knob:@3});
    T(STRuntimeApply(NO,YES)==EX_UNAVAILABLE&&ordinaryWrites==count,"core-tick-new-input-not-success");released();
}
static void testCorePolicyReceipt(void) {
    ordinaryInputs();T(STRuntimeApply(NO,NO)==EX_OK,"core-policy-setup");
    NSMutableDictionary *status=[object(ST_STATUS_LEAF) mutableCopy];[status removeObjectForKey:@"parameterPolicy"];put(ST_STATUS_LEAF,status);
    T([STRuntimeStatus()[@"state"] isEqual:@"not_applied"],"core-old-policy-receipt-rejected");released();
}

static void testCoreRetargetCancel(void) {
    for(unsigned mode=0;mode<5;mode++) {
        ordinaryInputs();coreTargets(@{coreBand:@2,knob:@3});
        T(STRuntimeApply(NO,NO)==EX_OK&&ordinaryWrites==1,"retarget-cancel-setup");
        id prior=object(ST_BACKUP_LEAF)[@"knobs"][knob];
        coreTargets(@{coreBand:@2,knob:@1});
        if(mode==0)changeAfterPending=YES;
        if(mode==1)cancelAfterPending=YES;
        if(mode==2)denyAfterPending=YES;
        if(mode==3)wideAfterPending=YES;
        if(mode==4)readAfterPending=YES;
        T(STRuntimeApply(NO,NO)!=EX_OK&&ordinaryWrites==1&&[knobs[knob] intValue]==3,"retarget-cancel-no-submit");
        T([object(ST_BACKUP_LEAF)[@"knobs"][knob] isEqual:prior],"retarget-cancel-prior-record");
        canceled=probeDenied=probeWide=failRead=NO;requireDaemon=YES;
        T(STRuntimeRestore(NO)==EX_OK&&knobWrites==1&&[knobs[knob] intValue]==6,"retarget-cancel-restores-original");
        T(![object(ST_BACKUP_LEAF)[@"knobs"] count],"retarget-cancel-record-drained");released();
    }
}
static void testCoreRetargetUnknown(void) {
    ordinaryInputs();knobs[knob]=@3;
    NSMutableDictionary *j=journal(NO,nil,NO,NO);
    j[@"knobs"]=@{knob:@{@"before":@6,@"after":@1,@"previousAfter":@3,@"state":@"pending"}};put(ST_BACKUP_LEAF,j);
    T(STRuntimeApply(NO,NO)==EX_UNAVAILABLE&&!ordinaryWrites,"retarget-unknown-no-replay");
    T([coreRows()[knob][@"state"] isEqual:@"deferred"],"retarget-unknown-recognizes-prior");
    requireDaemon=YES;T(STRuntimeRestore(NO)!=EX_OK&&!knobWrites,"retarget-unknown-no-restore-replay");released();
    ordinaryInputs();j=journal(NO,nil,NO,NO);
    j[@"knobs"]=@{knob:@{@"before":@6,@"after":@1,@"previousAfter":@YES,@"state":@"pending"}};put(ST_BACKUP_LEAF,j);
    T(STRuntimeApply(NO,NO)==EX_DATAERR&&!ordinaryWrites,"retarget-invalid-prior-refused");released();
}
static void testCoreTargetNameCollision(void) {
    ordinaryInputs();coreTargets(@{coreBand:@2,knob:@3,@"targets":@1});
    T(STRuntimeApply(NO,NO)==EX_UNAVAILABLE,"target-name-partial");
    T(ordinaryWrites==1&&[knobs[knob] intValue]==3,"target-name-keeps-valid-items");
    T([coreRows()[@"targets"][@"state"] isEqual:@"failed"],"target-name-is-item-error");released();
}
static void testCoreTypedInput(void) {
    for(id bad in @[@YES,@"3"]) {
        ordinaryInputs();coreTargets(@{coreBand:@2,knob:bad,corePaging:@5000});
        T(STRuntimeApply(NO,NO)==EX_DATAERR&&!ordinaryWrites&&!knobWrites&&!enableCalls,"typed-input-whole-file-refused");
        T(!object(ST_BACKUP_LEAF)&&!object(ST_STATUS_LEAF),"typed-input-no-false-receipt");released();
    }
    for(id bad in @[@1,@"true",@[]]) {
        ordinaryInputs();NSMutableDictionary *settings=[object(ST_SETTINGS_LEAF) mutableCopy];settings[@"core_tuning_selected"]=bad;put(ST_SETTINGS_LEAF,settings);
        T(STRuntimeApply(NO,NO)==EX_DATAERR&&!ordinaryWrites&&!knobWrites&&!enableCalls,"typed-core-choice-refused");
        T(!object(ST_BACKUP_LEAF)&&!object(ST_STATUS_LEAF),"typed-core-choice-no-false-receipt");released();
    }
}
static void testCoreProbeFailures(void) {
    ordinaryInputs();probeDenied=YES;
    T(STRuntimeApply(NO,NO)==EX_UNAVAILABLE&&!ordinaryWrites,"probe-denied-no-submit");
    T([coreRows()[knob][@"state"] isEqual:@"failed"],"probe-denied-not-missing");released();
    ordinaryInputs();probeWide=YES;
    T(STRuntimeApply(NO,NO)==EX_UNAVAILABLE&&!ordinaryWrites,"probe-wide-no-submit");released();
    ordinaryInputs();denyAfterSubmit=YES;
    T(STRuntimeApply(NO,NO)==EX_UNAVAILABLE&&ordinaryWrites==1,"probe-after-submit-unknown");
    T([object(ST_BACKUP_LEAF)[@"knobs"][knob][@"state"] isEqual:@"readback_unconfirmed"],"probe-after-submit-record");
    probeDenied=NO;T(STRuntimeApply(NO,NO)==EX_UNAVAILABLE&&ordinaryWrites==1,"probe-after-submit-no-replay");released();
}

static void testCoreRetargetSaveFailure(void) {
    ordinaryInputs();coreTargets(@{coreBand:@2,knob:@3});T(STRuntimeApply(NO,NO)==EX_OK,"retarget-save-setup");
    coreTargets(@{coreBand:@2,knob:@1});cancelAfterPending=YES;failBackupAt=backupAttempts+2;
    T(STRuntimeApply(NO,NO)!=EX_OK&&ordinaryWrites==1&&[knobs[knob] intValue]==3,"retarget-save-no-submit");
    NSDictionary *pending=object(ST_BACKUP_LEAF)[@"knobs"][knob];
    T([pending[@"state"] isEqual:@"pending"]&&[pending[@"previousAfter"] intValue]==3&&[pending[@"before"] intValue]==6,"retarget-save-keeps-evidence");
    canceled=NO;T(STRuntimeApply(NO,NO)==EX_UNAVAILABLE&&ordinaryWrites==1,"retarget-save-no-replay");released();
}
