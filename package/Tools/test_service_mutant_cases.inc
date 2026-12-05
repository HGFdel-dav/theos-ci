// One additional focused control. All original normal/restore/cancel cases stay.
// Every default is available and in range through ordinaryInputs(), including
// the explicit band override. No protection/capacity work can mask dispatch.
static void testRestoreDispatch(void) {
    ordinaryInputs();requireDaemon=YES;knobs[knob]=@2;
    put(ST_BACKUP_LEAF,journal(YES,nil,NO,NO));
    NSData *settings=disk[ST_SETTINGS_LEAF],*selected=disk[ST_PROTECT_LEAF];
    int rc=STRuntimeRestore(NO);
    // Check the operation actually used BEFORE its return code. Both damaged
    // implementations tune towards 0 instead of restoring the recorded 6.
    T(knobWrites==1&&ordinaryWrites==0&&[knobs[knob] intValue]==6,
      "restore-dispatch-only-recorded-undo");
    T(rc==EX_OK,"restore-dispatch-result");
    T(!enableCalls&&!clearCalls&&!lists&&!capacityWrites,"restore-dispatch-no-new-work");
    T(!badQuiesce&&!badIntent,"restore-dispatch-durable-intent");
    NSDictionary *j=object(ST_BACKUP_LEAF);
    T([j[@"quiesced"] boolValue]&&![j[@"knobs"] count],"restore-dispatch-drained");
    T([object(ST_STATUS_LEAF)[@"state"] isEqual:@"quiesced"],"restore-dispatch-receipt");
    T([settings isEqual:disk[ST_SETTINGS_LEAF]]&&[selected isEqual:disk[ST_PROTECT_LEAF]],
      "restore-dispatch-inputs-preserved");released();
}
