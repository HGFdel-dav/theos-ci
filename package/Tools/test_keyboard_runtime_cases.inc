// New cases call the same extracted production functions as the 45 legacy cases.
static NSDictionary *keyboardPair(void){return @{@"parent":keyboardParent,@"extension":keyboardID};}
static void keyboardInputs(BOOL enabled){
    reset();keyboardFixture=YES;requireDaemon=NO;put(ST_PROTECT_LEAF,@[]);
    put(ST_SETTINGS_LEAF,@{@"tuning_enabled":@YES,@"keyboard_protection_enabled":@(enabled),@"keyboard_targets":@[keyboardPair()]});
}
static NSDictionary *keyboardRecord(NSString *phase){
    NSDictionary *identity=STBandKeyboardIdentity(keyboardPath);
    T(identity!=nil,"keyboard-fixture-identity");
    return STBandRecord(@{@"pid":@35,@"birthSec":@126,@"birthUSec":@6,@"executable":keyboardPath,
        @"bundleIdentifier":keyboardID,@"boot":[@"session:" stringByAppendingString:bootNow],@"keyboardIdentity":identity},STBandPhase(phase),0);
}
static void testKeyboardDefault(void){
    keyboardInputs(NO);T(STRuntimeApply(NO,NO)==EX_OK,"keyboard-default-apply");
    T(!enableCalls&&!lists,"keyboard-default-no-discovery");released();
    keyboardInputs(YES);NSMutableDictionary *settings=[object(ST_SETTINGS_LEAF) mutableCopy];[settings removeObjectForKey:@"keyboard_protection_enabled"];put(ST_SETTINGS_LEAF,settings);
    T(STRuntimeApply(NO,NO)==EX_OK&&!enableCalls&&!lists,"keyboard-missing-default-off");released();
}
static void testKeyboardApply(void){
    keyboardInputs(YES);T(STRuntimeApply(NO,NO)==EX_OK,"keyboard-only-apply");
    NSArray *rows=object(ST_BACKUP_LEAF)[@"protectionRecords"];
    T(rows.count==1&&enableCalls==1&&!clearCalls,"keyboard-one-submit");
    T([rows[0][@"origin"] isEqual:@"stkeyboard-v1"]&&[rows[0][@"phase"] isEqual:@"active"],"keyboard-independent-record");
    T(STBandValidateRecords(rows),"keyboard-valid-record");
    T([object(ST_STATUS_LEAF)[@"features"][@"protection"][@"keyboardRecordCount"] intValue]==1,"keyboard-separate-count");
    T(STRuntimeApply(NO,YES)==EX_OK&&enableCalls==1,"keyboard-active-no-refresh");released();
}
static void testKeyboardBadIdentity(void){
    keyboardInputs(YES);keyboardBadInfo=YES;(void)STRuntimeApply(NO,NO);
    T(!enableCalls&&!clearCalls,"keyboard-other-extension-refused");released();
    keyboardInputs(YES);keyboardNoApplication=YES;(void)STRuntimeApply(NO,NO);
    T(!enableCalls&&!clearCalls,"keyboard-application-required");released();
    keyboardInputs(YES);NSMutableDictionary *row=[keyboardRecord(@"active") mutableCopy];
    row[@"schema"]=@YES;T(!STBandValidateRecords(@[row]),"keyboard-bool-schema-refused");
    row=[keyboardRecord(@"active") mutableCopy];row[@"origin"]=@"stband-v1";row[@"schema"]=@1;
    T(!STBandValidateRecords(@[row]),"keyboard-cannot-masquerade-main");released();
}
static void testKeyboardIdentityRace(void){
    keyboardInputs(YES);keyboardVersionChange=YES;(void)STRuntimeApply(NO,NO);
    T(!enableCalls&&!clearCalls,"keyboard-version-race-refused");released();
    keyboardInputs(YES);keyboardPIDChange=YES;(void)STRuntimeApply(NO,NO);
    T(!enableCalls&&!clearCalls,"keyboard-pid-race-refused");released();
    keyboardInputs(YES);NSMutableDictionary *j=journal(NO,nil,NO,NO);j[@"protectionRecords"]=@[keyboardRecord(@"active")];put(ST_BACKUP_LEAF,j);
    keyboardVersionChange=YES;(void)STRuntimeApply(NO,YES);
    T(!enableCalls&&!clearCalls&&[object(ST_BACKUP_LEAF)[@"protectionRecords"] count]==1,"keyboard-conflict-retains-record");released();
}
static void testKeyboardCancel(void){
    keyboardInputs(YES);keyboardCancelPending=YES;T(STRuntimeApply(NO,NO)!=EX_OK,"keyboard-cancel-not-success");
    T(!enableCalls&&!clearCalls,"keyboard-cancel-after-pending-no-submit");
    NSArray *rows=object(ST_BACKUP_LEAF)[@"protectionRecords"];
    T(rows.count==1&&[rows[0][@"phase"] isEqual:@"not-submitted"],"keyboard-cancel-retains-record");released();
}
static void testKeyboardSaveFailure(void){
    keyboardInputs(YES);failBackupAt=1;T(STRuntimeApply(NO,NO)!=EX_OK,"keyboard-save-failed");
    T(!enableCalls&&!clearCalls,"keyboard-save-failure-no-submit");released();
}
static void testKeyboardMixedRestore(void){
    keyboardInputs(YES);requireDaemon=YES;keyboardPriority=4;
    NSMutableDictionary *j=journal(NO,@"active",NO,NO);j[@"protectionRecords"]=@[record(@"active",NO),keyboardRecord(@"active")];put(ST_BACKUP_LEAF,j);
    T(STBandValidateRecords(j[@"protectionRecords"]),"keyboard-mixed-valid");
    T(!STLegacyBandValidateRecords(j[@"protectionRecords"]),"keyboard-old-version-refuses-mixed");
    T(STLegacyBandValidateRecords(@[record(@"active",NO)]),"keyboard-old-version-accepts-main");
    T(STRuntimeRestore(NO)==EX_OK,"keyboard-mixed-restore");
    T(clearCalls==2&&!enableCalls&&![object(ST_BACKUP_LEAF)[@"protectionRecords"] count],"keyboard-mixed-clear-both");released();
}
static void testKeyboardUnknown(void){
    keyboardInputs(YES);keyboardFailedSubmit=YES;T(STRuntimeApply(NO,NO)!=EX_OK,"keyboard-unknown-first");
    T(enableCalls==1&&!clearCalls,"keyboard-unknown-one-submit");keyboardFailedSubmit=NO;
    T(STRuntimeApply(NO,YES)!=EX_OK&&enableCalls==1&&!clearCalls,"keyboard-unknown-no-replay");released();
}
static void testKeyboardNormalOff(void){
    keyboardInputs(YES);NSMutableDictionary *settings=[object(ST_SETTINGS_LEAF) mutableCopy];settings[@"tuning_enabled"]=@NO;put(ST_SETTINGS_LEAF,settings);
    NSMutableDictionary *j=journal(NO,nil,NO,NO);j[@"protectionRecords"]=@[keyboardRecord(@"pending-disable")];put(ST_BACKUP_LEAF,j);
    T(STRuntimeApply(NO,NO)!=EX_OK,"keyboard-off-not-fake-success");NSDictionary *s=object(ST_STATUS_LEAF);
    T([s[@"state"] isEqual:@"partial"]&&[s[@"recovery"][@"remainingKeyboardProtection"] intValue]==1,"keyboard-off-remaining-visible");
    T(!enableCalls&&!clearCalls,"keyboard-off-no-replay");
    T([STRuntimeStatus()[@"state"] isEqual:@"partial"],"keyboard-receipt-current");
    j=[object(ST_BACKUP_LEAF) mutableCopy];j[@"protectionRecords"]=@[];put(ST_BACKUP_LEAF,j);
    T([STRuntimeStatus()[@"state"] isEqual:@"not_applied"],"keyboard-recovery-stale-rejected");released();
}
static void testKeyboardSelectionOff(void){
    keyboardInputs(NO);keyboardPriority=4;put(ST_PROTECT_LEAF,@[bundle]);
    NSMutableDictionary *j=journal(NO,@"active",NO,NO);j[@"protectionRecords"]=@[record(@"active",NO),keyboardRecord(@"active")];put(ST_BACKUP_LEAF,j);
    T(STRuntimeApply(NO,NO)==EX_OK,"keyboard-selection-off-apply");NSArray *rows=object(ST_BACKUP_LEAF)[@"protectionRecords"];
    T(clearCalls==1&&!enableCalls&&rows.count==1&&[rows[0][@"origin"] isEqual:@"stband-v1"],"keyboard-only-clear-main-preserved");released();
}
static void testKeyboardTimes(void){
    ordinaryInputs();T(STRuntimeApply(NO,NO)==EX_OK,"keyboard-time-setup");
    NSDictionary *first=object(ST_STATUS_LEAF);unsigned saved=writes;
    T(first[@"features"][@"freezer"][@"observedAt"]!=nil&&first[@"features"][@"customTargets"][@"observedAt"]!=nil,"keyboard-times-recorded");
    T(STRuntimeApply(NO,YES)==EX_OK,"keyboard-time-tick");NSDictionary *second=object(ST_STATUS_LEAF);
    T([first[@"features"][@"freezer"] isEqual:second[@"features"][@"freezer"]]&&[first[@"features"][@"customTargets"] isEqual:second[@"features"][@"customTargets"]],"keyboard-old-time-preserved");
    T(writes==saved,"keyboard-stable-no-periodic-save");released();
}
static void testKeyboardSettings(void){
    keyboardInputs(YES);NSDictionary *a=object(ST_SETTINGS_LEAF);T(STKSettingsValid(a)&&STKEnabled(a),"keyboard-settings-valid");
    NSMutableDictionary *bad=[a mutableCopy];bad[@"keyboard_protection_enabled"]=@1;T(!STKSettingsValid(bad),"keyboard-strict-bool");
    bad=[a mutableCopy];bad[@"keyboard_targets"]=@[keyboardPair(),keyboardPair()];T(!STKSettingsValid(bad),"keyboard-duplicate-target");
    bad=[a mutableCopy];bad[@"keyboard_targets"]=@[@{@"parent":keyboardParent,@"extension":@"com.apple.keyboard"}];T(!STKSettingsValid(bad),"keyboard-apple-refused");
    bad=[a mutableCopy];bad[@"keyboard_targets"]=@[@{@"parent":keyboardParent,@"extension":keyboardID,@"other":@YES}];T(!STKSettingsValid(bad),"keyboard-extra-key-refused");
    NSDictionary *identity=STBandKeyboardIdentity(keyboardPath);T([STKValidatedIdentity(identity) isEqual:identity],"keyboard-identity-roundtrip");
    NSMutableDictionary *changed=[identity mutableCopy];changed[@"extensionVersion"]=@1;T(!STKValidatedIdentity(changed),"keyboard-version-type");
    changed=[identity mutableCopy];changed[@"parentIdentifier"]=@"com.apple.input";T(!STKValidatedIdentity(changed),"keyboard-system-parent");
    NSMutableDictionary *settings=[a mutableCopy];put(ST_SETTINGS_LEAF,settings);T(STRuntimeApply(NO,NO)==EX_OK,"keyboard-aba-setup");
    settings[@"keyboard_protection_enabled"]=@NO;put(ST_SETTINGS_LEAF,settings);T([STRuntimeStatus()[@"state"] isEqual:@"not_applied"],"keyboard-changed-settings-rejects-receipt");
    put(ST_SETTINGS_LEAF,a);inputMtime=NSDate.date.timeIntervalSince1970+1;inputGeneration++;
    T([STRuntimeStatus()[@"state"] isEqual:@"not_applied"],"keyboard-aba-time-rejects-receipt");released();
}
