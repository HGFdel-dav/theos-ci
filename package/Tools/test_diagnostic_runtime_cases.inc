// Separate diag-* commands: no additions to the legacy 57-case scenario table.
// All service entry calls below execute the actual extracted STRuntime bodies.
static NSArray *diagEvents(void) {return diagObject(diagRuntime)[@"events"]?:@[];}
static NSArray *diagEnds(void) {
    NSMutableArray *out=[NSMutableArray array];
    for(NSDictionary *row in diagEvents())if([row[@"state"] isEqual:@"end"])[out addObject:row];
    return out;
}
static void diagEnd(NSDictionary *row,NSString *operation,NSString *stage,int code) {
    T([row[@"state"] isEqual:@"end"],"diag-final-is-end");
    T([row[@"operation"] isEqual:operation],"diag-final-operation");
    T([row[@"stage"] isEqual:stage],"diag-final-stage");
    T(!STPathsStrictBoolean(row[@"code"])&&[row[@"code"] intValue]==code,"diag-final-original-code");
    T([[NSUUID alloc] initWithUUIDString:row[@"id"]]!=nil,"diag-final-valid-id");
}
static void diagLast(NSString *operation,NSString *stage,int code) {
    diagEnd(diagEvents().lastObject,operation,stage,code);
}
static void diagRestoreEnds(NSString *stage,int code) {
    NSArray *ends=diagEnds();T(ends.count==2,"diag-restore-two-real-entries");
    diagEnd(ends[0],@"restore",stage,code);diagEnd(ends[1],@"restore",@"daemon_lock",code);
    T(![ends[0][@"id"] isEqual:ends[1][@"id"]],"diag-restore-nested-distinct-ids");
}
static void diagNoLegacyWrite(NSDictionary *before) {
    T([disk isEqual:before],"diag-refusal-original-files-byte-identical");
    T(!writes&&!settingsWrites&&!knobWrites&&!ordinaryWrites&&!enableCalls&&!clearCalls&&!capacityWrites,
      "diag-refusal-original-no-submit");released();
}
static void diagApply(void) {
    ordinaryInputs();NSData *settings=disk[ST_SETTINGS_LEAF],*selection=disk[ST_PROTECT_LEAF];
    T(STRuntimeApply(NO,NO)==EX_OK,"diag-apply-original-return");
    T([diagEvents().lastObject[@"state"] isEqual:@"end"],"diag-apply-has-end");
    diagLast(@"apply",@"status_save",EX_OK);
    NSArray *stages=@[@"begin",@"identity",@"boot",@"mutation_lock",@"settings_read",@"journal_read",@"policy",@"freezer",@"protection",@"capacity",@"status_save",@"status_save"];
    NSArray *rows=diagEvents();T(rows.count==stages.count,"diag-apply-complete-stages");
    for(NSUInteger i=0;i<rows.count;i++) {
        T([rows[i][@"stage"] isEqual:stages[i]],"diag-apply-stage-order");
        T([rows[i][@"id"] isEqual:rows[0][@"id"]],"diag-apply-one-correlated-id");
        T([rows[i][@"state"] isEqual:i==0?@"begin":i+1==rows.count?@"end":@"step"],"diag-apply-event-order");
    }
    T(diagEnds().count==1&&diagWrites==rows.count,"diag-apply-one-end-real-saves");
    T(ordinaryWrites==1&&!knobWrites&&!enableCalls&&!clearCalls,"diag-apply-original-submit");
    T([settings isEqual:disk[ST_SETTINGS_LEAF]]&&[selection isEqual:disk[ST_PROTECT_LEAF]],"diag-apply-input-bytes");released();
}
static void diagRestore(void) {
    reset();put(ST_BACKUP_LEAF,journal(YES,@"active",NO,NO));
    NSData *settings=disk[ST_SETTINGS_LEAF],*selection=disk[ST_PROTECT_LEAF];
    T(STRuntimeRestore(NO)==EX_OK,"diag-restore-original-return");diagRestoreEnds(@"status_save",EX_OK);
    T(knobWrites==1&&clearCalls==1&&!ordinaryWrites&&!enableCalls,"diag-restore-original-undo-only");
    T([object(ST_BACKUP_LEAF)[@"quiesced"] boolValue]&&![object(ST_BACKUP_LEAF)[@"knobs"] count]&&
      ![object(ST_BACKUP_LEAF)[@"protectionRecords"] count],"diag-restore-drained-quiesced");
    T([settings isEqual:disk[ST_SETTINGS_LEAF]]&&[selection isEqual:disk[ST_PROTECT_LEAF]],"diag-restore-input-bytes");released();
}
static void diagResume(void) {
    reset();NSMutableDictionary *old=journal(NO,nil,NO,YES);put(ST_BACKUP_LEAF,old);
    NSData *settings=disk[ST_SETTINGS_LEAF],*selection=disk[ST_PROTECT_LEAF];
    T(STRuntimeResume()==EX_OK,"diag-resume-original-return");diagLast(@"resume",@"status_save",EX_OK);
    [old removeObjectForKey:@"quiesced"];
    T([object(ST_BACKUP_LEAF) isEqual:old]&&writes==1&&!ordinaryWrites&&!knobWrites&&!enableCalls&&!clearCalls,
      "diag-resume-only-clears-quiesced");
    T([settings isEqual:disk[ST_SETTINGS_LEAF]]&&[selection isEqual:disk[ST_PROTECT_LEAF]],"diag-resume-input-bytes");released();
    reset();NSDictionary *before=[disk copy];T(STRuntimeResume()==EX_OK,"diag-resume-missing-return");
    diagLast(@"resume",@"journal_read",EX_OK);diagNoLegacyWrite(before);
}
static void diagIdentity(void) {
    for(unsigned kind=0;kind<3;kind++)for(unsigned fault=0;fault<2;fault++) {
        reset();requireDaemon=kind!=0;if(fault) supported=NO;else root=NO;NSDictionary *before=[disk copy];
        int rc=kind==0?STRuntimeApply(NO,NO):kind==1?STRuntimeRestore(NO):STRuntimeResume();
        T(rc==EX_NOPERM,"diag-identity-original-return");
        // Restore's outer identity guard currently precedes its daemon_lock step.
        diagLast(kind==0?@"apply":kind==1?@"restore":@"resume",kind==1?@"begin":@"identity",EX_NOPERM);
        T(!daemonCalls&&!mutationCalls,"diag-identity-before-locks");diagNoLegacyWrite(before);
    }
}
static void diagBoot(void) {
    ordinaryInputs();diagBootFailure=YES;NSDictionary *before=[disk copy];
    T(STRuntimeApply(NO,NO)==EX_UNAVAILABLE,"diag-boot-original-return");
    T([diagEvents().lastObject[@"stage"] isEqual:@"boot"],"diag-boot-stage");
    diagLast(@"apply",@"boot",EX_UNAVAILABLE);diagNoLegacyWrite(before);
    reset();diagBootFailure=YES;before=[disk copy];T(STRuntimeRestore(NO)==EX_UNAVAILABLE,"diag-restore-boot-return");
    diagRestoreEnds(@"boot",EX_UNAVAILABLE);diagNoLegacyWrite(before);
    reset();put(ST_BACKUP_LEAF,journal(NO,nil,NO,YES));diagBootFailure=YES;before=[disk copy];
    T(STRuntimeResume()==EX_DATAERR,"diag-resume-boot-original-dataerr");
    diagLast(@"resume",@"journal_read",EX_DATAERR);diagNoLegacyWrite(before);
}
static void diagLocks(void) {
    for(unsigned kind=0;kind<3;kind++)for(unsigned lock=0;lock<2;lock++) {
        if(kind==0&&lock==0)continue;
        reset();requireDaemon=kind!=0;if(lock)mutationBusy=YES;else daemonBusy=YES;
        NSDictionary *before=[disk copy];int rc=kind==0?STRuntimeApply(NO,NO):kind==1?STRuntimeRestore(NO):STRuntimeResume();
        T(rc==EX_TEMPFAIL,"diag-lock-original-return");
        if(kind==1&&lock)diagRestoreEnds(@"mutation_lock",EX_TEMPFAIL);
        else diagLast(kind==0?@"apply":kind==1?@"restore":@"resume",lock?@"mutation_lock":@"daemon_lock",EX_TEMPFAIL);
        T(closes==(kind!=0&&lock?1u:0u),"diag-lock-original-unwind");diagNoLegacyWrite(before);
    }
}
static void diagSettings(void) {
    for(unsigned restore=0;restore<2;restore++)for(unsigned bad=0;bad<3;bad++) {
        ordinaryInputs();requireDaemon=restore;
        if(bad==0)put(ST_SETTINGS_LEAF,@[]);
        if(bad==1)put(ST_SETTINGS_LEAF,@{@"tuning_enabled":@1});
        if(bad==2)diagReadFailureLeaf=ST_SETTINGS_LEAF;
        NSDictionary *before=[disk copy];int rc=restore?STRuntimeRestore(NO):STRuntimeApply(NO,NO);
        T(rc==EX_DATAERR,"diag-settings-original-return");
        if(restore)diagRestoreEnds(@"settings_read",EX_DATAERR);else diagLast(@"apply",@"settings_read",EX_DATAERR);
        diagNoLegacyWrite(before);
    }
}
static void diagJournal(void) {
    for(unsigned kind=0;kind<3;kind++)for(unsigned bad=0;bad<2;bad++) {
        reset();requireDaemon=kind!=0;if(bad)diagReadFailureLeaf=ST_BACKUP_LEAF;else put(ST_BACKUP_LEAF,@{@"schema":@5});
        NSDictionary *before=[disk copy];int rc=kind==0?STRuntimeApply(NO,NO):kind==1?STRuntimeRestore(NO):STRuntimeResume();
        T(rc==EX_DATAERR,"diag-journal-original-return");
        if(kind==1)diagRestoreEnds(@"journal_read",EX_DATAERR);else diagLast(kind==0?@"apply":@"resume",@"journal_read",EX_DATAERR);
        diagNoLegacyWrite(before);
    }
    reset();put(ST_BACKUP_LEAF,journal(YES,nil,NO,YES));NSDictionary *before=[disk copy];
    T(STRuntimeResume()==EX_TEMPFAIL,"diag-resume-pending-original-return");
    diagLast(@"resume",@"journal_read",EX_TEMPFAIL);diagNoLegacyWrite(before);
}
static void diagPolicy(void) {
    for(unsigned restore=0;restore<2;restore++) {
        ordinaryInputs();requireDaemon=restore;NSDictionary *before=[disk copy];
        // Exercise the actual nested-scope predicate; do not fake policy functions.
        T(STPolicyBeginRuntimeMutation(NO,NO,object(ST_SETTINGS_LEAF),NULL),"diag-policy-real-scope-setup");
        int rc=restore?STRuntimeRestore(NO):STRuntimeApply(NO,NO);STPolicyEndMutation();
        T(rc==EX_NOPERM,"diag-policy-original-return");
        if(restore)diagRestoreEnds(@"policy",EX_NOPERM);else diagLast(@"apply",@"policy",EX_NOPERM);
        diagNoLegacyWrite(before);
    }
    reset();canceled=YES;NSDictionary *before=[disk copy];
    T(STRuntimeRestore(NO)==EX_TEMPFAIL,"diag-restore-pre-cancel-original-return");
    diagRestoreEnds(@"policy",EX_TEMPFAIL);diagNoLegacyWrite(before);
    reset();canceled=YES;before=[disk copy];T(STRuntimeResume()==EX_NOPERM,"diag-resume-cancel-original-return");
    diagLast(@"resume",@"identity",EX_NOPERM);diagNoLegacyWrite(before);
}
static void diagStatusSave(void) {
    ordinaryInputs();diagFailStatusSave=YES;
    T(STRuntimeApply(NO,NO)==EX_IOERR,"diag-status-save-original-ioerr");
    diagLast(@"apply",@"status_save",EX_IOERR);T(!disk[ST_STATUS_LEAF]&&ordinaryWrites==1,"diag-status-save-keeps-actual-journal");released();
    reset();diagFailStatusSave=YES;
    T(STRuntimeRestore(NO)==EX_IOERR,"diag-restore-status-save-original-ioerr");
    diagRestoreEnds(@"status_save",EX_IOERR);T([object(ST_BACKUP_LEAF)[@"quiesced"] boolValue],"diag-restore-status-save-retains-quiesce");released();
    reset();put(ST_BACKUP_LEAF,journal(NO,nil,NO,YES));failBackupAt=1;NSDictionary *before=[disk copy];
    T(STRuntimeResume()==EX_IOERR,"diag-resume-save-original-ioerr");
    diagLast(@"resume",@"status_save",EX_IOERR);diagNoLegacyWrite(before);
    reset();put(ST_BACKUP_LEAF,journal(YES,nil,NO,NO));failBackupAt=1;before=[disk copy];
    T(STRuntimeRestore(NO)==EX_IOERR,"diag-quiesce-save-original-ioerr");
    diagRestoreEnds(@"policy",EX_IOERR);diagNoLegacyWrite(before);
}
static void diagCancel(void) {
    ordinaryInputs();cancelAfterPending=YES;
    T(STRuntimeApply(NO,NO)==EX_UNAVAILABLE,"diag-cancel-original-unavailable");
    diagLast(@"apply",@"status_save",EX_UNAVAILABLE);
    T([diagObject(diagRuntime)[@"lastFailure"] isEqual:diagEvents().lastObject],"diag-cancel-last-failure");
    T(canceled&&!ordinaryWrites&&!knobWrites&&!enableCalls&&!clearCalls,"diag-cancel-never-submit");released();
    reset();put(ST_BACKUP_LEAF,journal(YES,nil,NO,NO));cancelAfterPending=YES;
    T(STRuntimeRestore(NO)==EX_UNAVAILABLE,"diag-restore-cancel-original-return");
    diagRestoreEnds(@"status_save",EX_UNAVAILABLE);T(canceled&&!knobWrites&&!clearCalls,"diag-restore-cancel-no-submit");released();
}
static void diagNonzero(void) {
    ordinaryInputs();failNative=YES;
    T(STRuntimeApply(NO,NO)==EX_UNAVAILABLE,"diag-submit-failure-original-return");
    diagLast(@"apply",@"status_save",EX_UNAVAILABLE);
    T(ordinaryWrites==1&&[object(ST_STATUS_LEAF)[@"state"] isEqual:@"partial"],"diag-submit-failure-not-success");released();
    reset();put(ST_BACKUP_LEAF,journal(NO,@"pending-disable",NO,NO));
    T(STRuntimeRestore(NO)==EX_UNAVAILABLE,"diag-restore-residual-original-return");
    diagRestoreEnds(@"status_save",EX_UNAVAILABLE);
    T(!clearCalls&&[object(ST_BACKUP_LEAF)[@"protectionRecords"] count]==1,"diag-residual-never-replayed");released();
}
static void diagDry(void) {
    for(unsigned restore=0;restore<2;restore++)for(unsigned detail=0;detail<2;detail++) {
        ordinaryInputs();requireDaemon=restore;if(restore)put(ST_BACKUP_LEAF,journal(YES,@"active",NO,NO));
        T(STDiagnosticsSetDetailed(detail,NULL),"diag-dry-control-setup");
        NSDictionary *before=[disk copy],*diagnosticBefore=[diagStore copy];NSUInteger readsBefore=diagReads.count,updatesBefore=diagUpdates.count,saved=diagWrites;
        int rc=restore?STRuntimeRestore(YES):STRuntimeApply(YES,NO);
        T(rc==(restore?EX_UNAVAILABLE:EX_OK),"diag-dry-original-return");
        T(diagReads.count==readsBefore&&diagUpdates.count==updatesBefore&&diagWrites==saved&&[diagStore isEqual:diagnosticBefore],"diag-dry-no-diagnostic-io");
        T(!daemonCalls&&!mutationCalls,"diag-dry-original-no-leases");diagNoLegacyWrite(before);
    }
}
static void diagTick(void) {
    for(unsigned detail=0;detail<2;detail++) {
        ordinaryInputs();T(STRuntimeApply(NO,NO)==EX_OK,"diag-tick-apply-setup");
        T(STDiagnosticsSetDetailed(detail,NULL),"diag-tick-control-setup");
        NSDictionary *before=[disk copy];NSUInteger saved=diagWrites,attempts=diagUpdates.count;unsigned legacyWrites=writes,submitted=ordinaryWrites;
        for(unsigned tick=0;tick<5;tick++)T(STRuntimeApply(NO,YES)==EX_OK,"diag-tick-stable-original-return");
        T(diagWrites==saved&&diagUpdates.count==attempts,"diag-tick-no-periodic-diagnostic-save");
        T(writes==legacyWrites&&ordinaryWrites==submitted&&[disk isEqual:before],"diag-tick-no-periodic-legacy-save");
        mutationBusy=YES;T(STRuntimeApply(NO,YES)==EX_TEMPFAIL,"diag-tick-first-lock-failure");
        diagLast(@"protection_tick",@"mutation_lock",EX_TEMPFAIL);T(diagWrites==saved+1,"diag-tick-first-failure-saved");
        for(unsigned tick=0;tick<3;tick++)T(STRuntimeApply(NO,YES)==EX_TEMPFAIL,"diag-tick-repeated-lock-failure");
        T(diagWrites==saved+1&&diagUpdates.count==attempts+1,"diag-tick-repeated-failure-dedup");
        mutationBusy=NO;T(STRuntimeApply(NO,YES)==EX_OK,"diag-tick-recovery");
        mutationBusy=YES;T(STRuntimeApply(NO,YES)==EX_TEMPFAIL,"diag-tick-failure-after-recovery");
        T(diagWrites==saved+2&&[disk isEqual:before]&&writes==legacyWrites,"diag-tick-new-failure-original-files");released();
    }
}

static NSDictionary *diagLegacyOutcome(void) {
    NSDictionary *state=object(ST_STATUS_LEAF)?:@{};
    return @{ @"trace":[diagServiceTrace copy],@"knobs":[knobs copy],@"journal":object(ST_BACKUP_LEAF)?:@{},
        @"state":state[@"state"]?:@"none",@"writes":@(writes),@"submitted":@(ordinaryWrites),@"restore":@(knobWrites),
        @"enable":@(enableCalls),@"clear":@(clearCalls),@"capacity":@(capacityWrites),@"closes":@(closes) };
}
static void diagFaultIsolation(void) {
    for(unsigned kind=0;kind<3;kind++) {
        ordinaryInputs();if(kind==1){requireDaemon=YES;put(ST_BACKUP_LEAF,journal(YES,@"active",NO,NO));}
        if(kind==2){requireDaemon=YES;put(ST_BACKUP_LEAF,journal(NO,nil,NO,YES));}
        int expected=kind==0?STRuntimeApply(NO,NO):kind==1?STRuntimeRestore(NO):STRuntimeResume();
        NSDictionary *before=diagLegacyOutcome();released();
        for(unsigned failure=0;failure<3;failure++) {
            ordinaryInputs();if(kind==1){requireDaemon=YES;put(ST_BACKUP_LEAF,journal(YES,@"active",NO,NO));}
            if(kind==2){requireDaemon=YES;put(ST_BACKUP_LEAF,journal(NO,nil,NO,YES));}
            if(failure==0)diagUpdateError=EIO;
            if(failure==1)diagThrowUpdate=YES;
            if(failure==2)diagThrowRead=YES;
            int actual=kind==0?STRuntimeApply(NO,NO):kind==1?STRuntimeRestore(NO):STRuntimeResume();
            T(actual==expected,"diag-storage-fault-original-return");
            T([before isEqual:diagLegacyOutcome()],"diag-storage-fault-original-actions");
            T(diagWrites==0,"diag-storage-fault-not-fake-success");released();
        }
    }
}
static const struct Case diagnosticScenarios[]={
    {"diag-apply",diagApply},{"diag-restore",diagRestore},{"diag-resume",diagResume},
    {"diag-identity",diagIdentity},{"diag-boot",diagBoot},{"diag-locks",diagLocks},
    {"diag-settings",diagSettings},{"diag-journal",diagJournal},{"diag-policy",diagPolicy},
    {"diag-status-save",diagStatusSave},{"diag-cancel",diagCancel},{"diag-nonzero",diagNonzero},
    {"diag-dry",diagDry},{"diag-tick",diagTick},{"diag-fault-isolation",diagFaultIsolation}
};
static int diagnosticCommand(const char *name) {
    for(size_t i=0;i<sizeof(diagnosticScenarios)/sizeof(diagnosticScenarios[0]);i++)if(!strcmp(name,diagnosticScenarios[i].name)) {
        printf("DIAGNOSTIC_RUNTIME_CASE_BEGIN %s\n",name);fflush(stdout);
        diagnosticScenarios[i].run();
        printf("DIAGNOSTIC_RUNTIME_CASE_PASS %s\n",name);
        printf("DIAGNOSTIC_RUNTIME_PASS 1 scenario %u assertions REAL_SERVICE_AND_DIAGNOSTICS_FAKE_IO\n",checks);fflush(stdout);return 0;
    }
    T(NO,"diag-command-selected");return 1;
}
