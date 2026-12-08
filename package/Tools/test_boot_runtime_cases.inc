// Real production lifecycle with fake external IO; no copied implementation.
static NSMutableDictionary *legacyBootJournal(void) {
    NSMutableDictionary *old=journal(YES,@"active",NO,NO);
    old[@"boot"]=@{@"seconds":@123,@"microseconds":@4};
    NSMutableDictionary *row=[record(@"active",NO) mutableCopy];row[@"boot"]=@"123:4";
    old[@"protectionRecords"]=@[row];
    old[@"priorSnapshot"]=@{@"schema":@5,@"retainedSentinel":@"never-trim"};
    return old;
}
static void testBootClock(void) {
    ordinaryInputs();T(STRuntimeApply(NO,NO)==EX_OK,"boot-clock-setup");NSData *saved=disk[ST_BACKUP_LEAF];unsigned native=ordinaryWrites;
    fixtureBootUsec=999999;T(STRuntimeApply(NO,YES)==EX_OK,"boot-microseconds-same-session");
    T([saved isEqual:disk[ST_BACKUP_LEAF]]&&ordinaryWrites==native,"boot-clock-preserve-journal");
    fixtureBootSec=100;fixtureBootUsec=0;T(STRuntimeApply(NO,YES)==EX_OK,"boot-seconds-same-session");
    T([saved isEqual:disk[ST_BACKUP_LEAF]]&&[STRuntimeStatus()[@"state"] isEqual:@"applied"],"boot-clock-valid-receipt");released();
}
static void testBootPending(void) {
    reset();NSMutableDictionary *j=journal(YES,nil,NO,NO);j[@"knobs"]=@{knob:@{@"before":@6,@"after":@2,@"state":@"pending"}};put(ST_BACKUP_LEAF,j);
    fixtureBootSec=100;fixtureBootUsec=765432;
    T(STRuntimeRestore(NO)!=EX_OK&&!knobWrites&&!ordinaryWrites,"boot-pending-no-replay");
    T([object(ST_BACKUP_LEAF)[@"knobs"] isEqual:j[@"knobs"]],"boot-pending-record-kept");released();
}
static void testBootOther(void) {
    reset();NSMutableDictionary *j=journal(YES,@"active",YES,NO);NSMutableDictionary *stamp=[j[@"boot"] mutableCopy];stamp[@"seconds"]=@123;j[@"boot"]=stamp;put(ST_BACKUP_LEAF,j);
    T(!STBootSame(stamp,STRunBoot()),"boot-different-uuid-same-time");
    T(STRuntimeRestore(NO)==EX_OK&&!knobWrites&&!clearCalls&&!enableCalls,"boot-other-no-replay");
    T([object(ST_BACKUP_LEAF)[@"priorSnapshot"] isEqual:j],"boot-other-archive-exact");released();
}
static void testBootReadError(void) {
    ordinaryInputs();fixtureUUIDFailure=YES;
    T(STRuntimeApply(NO,NO)==EX_UNAVAILABLE&&!writes&&!ordinaryWrites&&!capacityWrites,"boot-unreadable-no-work");released();
}
static void testBootReadRace(void) {
    ordinaryInputs();fixtureFlipAt=2;
    T(STRuntimeApply(NO,NO)==EX_UNAVAILABLE&&!writes&&!ordinaryWrites,"boot-read-race-refused");released();
}
static void testBootModuleRace(void) {
    keyboardInputs(YES);NSMutableDictionary *settings=[object(ST_SETTINGS_LEAF) mutableCopy];settings[@"capacity_mb"]=@4096;put(ST_SETTINGS_LEAF,settings);
    put(ST_BACKUP_LEAF,journal(NO,nil,NO,NO));NSData *saved=disk[ST_BACKUP_LEAF];fixtureFlipAt=5;
    T(STRuntimeApply(NO,NO)!=EX_OK&&!enableCalls&&!clearCalls&&!capacityReads&&!capacityWrites,"boot-module-race-no-submit");
    T([saved isEqual:disk[ST_BACKUP_LEAF]]&&STRunValidJournal(object(ST_BACKUP_LEAF)),"boot-module-race-no-mixed-backup");released();
}
static void testBootLegacyHold(void) {
    ordinaryInputs();NSMutableDictionary *old=legacyBootJournal();put(ST_BACKUP_LEAF,old);
    T(STRuntimeApply(NO,NO)==EX_TEMPFAIL&&!ordinaryWrites&&!enableCalls&&!capacityWrites,"boot-legacy-hold-no-submit");
    NSMutableDictionary *held=[object(ST_BACKUP_LEAF) mutableCopy];
    T([held[@"legacyObservedSession"] isEqual:bootNow]&&!held[@"boot"][@"sessionUUID"],"boot-legacy-not-adopted");
    [held removeObjectForKey:@"legacyObservedSession"];T([held isEqual:old],"boot-legacy-whole-tree-kept");
    NSData *bytes=disk[ST_BACKUP_LEAF];T(STRuntimeApply(NO,YES)==EX_TEMPFAIL&&[bytes isEqual:disk[ST_BACKUP_LEAF]],"boot-legacy-no-periodic-backup-save");
    T([STRuntimeStatus()[@"state"] isEqual:@"conflict"],"boot-legacy-visible-hold");
    NSDictionary *status=object(ST_STATUS_LEAF);NSDictionary *recovery=status[@"recovery"];
    T(STPathsStrictBoolean(status[@"tuningEnabled"])&&[status[@"tuningEnabled"] boolValue],"boot-legacy-tuning-enabled-cfboolean");
    T(STPathsStrictBoolean(recovery[@"remainingCapacity"])&&![recovery[@"remainingCapacity"] boolValue],"boot-legacy-empty-capacity-cfboolean");
    NSDictionary *savedStatus=[status copy];
    for(id bad in @[@0,@1]) {
        NSMutableDictionary *badStatus=[savedStatus mutableCopy];badStatus[@"tuningEnabled"]=bad;put(ST_STATUS_LEAF,badStatus);
        T([STRuntimeStatus()[@"state"] isEqual:@"not_applied"],"boot-legacy-numeric-tuning-bool-rejected");put(ST_STATUS_LEAF,savedStatus);
        NSMutableDictionary *badRecovery=[savedStatus[@"recovery"] mutableCopy];badRecovery[@"remainingCapacity"]=bad;
        T(!STPathsStrictBoolean(badRecovery[@"remainingCapacity"]),"boot-legacy-numeric-capacity-bool-rejected");
    }
    NSMutableDictionary *disabledSettings=[object(ST_SETTINGS_LEAF) mutableCopy];disabledSettings[@"tuning_enabled"]=@NO;put(ST_SETTINGS_LEAF,disabledSettings);
    T(STRuntimeApply(NO,NO)==EX_TEMPFAIL&&!ordinaryWrites&&!knobWrites&&!clearCalls&&!enableCalls&&!capacityWrites,"boot-legacy-disabled-no-submit");
    NSDictionary *disabled=object(ST_STATUS_LEAF);
    T([disabled[@"state"] isEqual:@"conflict"]&&STPathsStrictBoolean(disabled[@"tuningEnabled"])&&![disabled[@"tuningEnabled"] boolValue],"boot-legacy-disabled-cfboolean");
    NSDictionary *enabledSettings=@{@"tuning_enabled":@YES,@"core_tuning_selected":@YES,@"swap_all_apps":@YES,@"targets":@{@"kern.memorystatus_freeze_max_candidate_band":@2}};put(ST_SETTINGS_LEAF,enabledSettings);
    T(STRuntimeApply(NO,NO)==EX_TEMPFAIL&&!ordinaryWrites&&!knobWrites&&!clearCalls&&!enableCalls&&!capacityWrites,"boot-legacy-reenabled-no-submit");
    NSDictionary *reenabled=object(ST_STATUS_LEAF);
    T([reenabled[@"state"] isEqual:@"conflict"]&&STPathsStrictBoolean(reenabled[@"tuningEnabled"])&&[reenabled[@"tuningEnabled"] boolValue],"boot-legacy-reenabled-cfboolean");
    NSDictionary *visible=[STRuntimeStatus() copy];T([visible[@"state"] isEqual:@"conflict"],"boot-legacy-status-restored-visible");released();
}
static void testBootLegacySave(void) {
    ordinaryInputs();put(ST_BACKUP_LEAF,legacyBootJournal());NSData *old=disk[ST_BACKUP_LEAF];failBackupAt=1;
    T(STRuntimeApply(NO,NO)==EX_IOERR&&[old isEqual:disk[ST_BACKUP_LEAF]]&&!ordinaryWrites&&!enableCalls,"boot-legacy-save-refused");released();
}
static void testBootLegacyCancel(void) {
    ordinaryInputs();put(ST_BACKUP_LEAF,legacyBootJournal());NSData *old=disk[ST_BACKUP_LEAF];canceled=YES;
    T(STRuntimeApply(NO,NO)==EX_TEMPFAIL&&[old isEqual:disk[ST_BACKUP_LEAF]]&&!writes&&!ordinaryWrites,"boot-legacy-cancel-preserves");released();
}
static void testBootLegacyResume(void) {
    reset();NSMutableDictionary *old=legacyBootJournal();old[@"quiesced"]=@YES;put(ST_BACKUP_LEAF,old);NSData *bytes=disk[ST_BACKUP_LEAF];
    T(STRuntimeResume()==EX_TEMPFAIL&&[bytes isEqual:disk[ST_BACKUP_LEAF]]&&!writes,"boot-legacy-resume-refused");
    T(STRuntimeRestore(NO)==EX_TEMPFAIL&&!knobWrites&&!clearCalls,"boot-legacy-restore-refused");
    T([STRuntimeStatus()[@"state"] isEqual:@"conflict"],"boot-legacy-quiesced-visible");released();
}
static void testBootLegacyRollover(void) {
    reset();NSMutableDictionary *old=legacyBootJournal();old[@"legacyObservedSession"]=bootOld;put(ST_BACKUP_LEAF,old);
    T(STRuntimeRestore(NO)==EX_OK&&!knobWrites&&!clearCalls&&!enableCalls&&!procReads,"boot-legacy-later-session-no-replay");
    T([object(ST_BACKUP_LEAF)[@"priorSnapshot"] isEqual:old],"boot-legacy-nested-history-retained");released();
}
static void testBootArchiveFailure(void) {
    reset();put(ST_BACKUP_LEAF,journal(YES,@"active",YES,NO));NSData *bytes=disk[ST_BACKUP_LEAF];failBackupAt=1;
    T(STRuntimeRestore(NO)==EX_IOERR&&[bytes isEqual:disk[ST_BACKUP_LEAF]]&&!knobWrites&&!clearCalls,"boot-archive-before-work");released();
}
static void testBootInvalid(void) {
    reset();NSDictionary *current=STRunBoot();T(STBootModern(current),"boot-modern-valid");
    T(!STBootSame(@{@"seconds":@123,@"microseconds":@4},current),"boot-time-only-never-identity");
    for(id value in @[@YES,@1,@"",@"01d8eac7-c513-424d-84ab-5ecd2e769d91",@"01D8EAC7-C513-124D-84AB-5ECD2E769D91"]) {
        NSMutableDictionary *bad=[current mutableCopy];bad[@"sessionUUID"]=value;
        T(!STBootValid(bad)&&!STBootSame(bad,current),"boot-malformed-uuid");
    }
    NSMutableDictionary *old=legacyBootJournal();old[@"legacyObservedSession"]=@YES;
    T(!STRunValidJournal(old),"boot-malformed-observation");released();
}
