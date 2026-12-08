#!/usr/bin/env python3
"""Portable behavioral/source checks, never iOS compilation or device access."""
from pathlib import Path
import argparse,json,os,re,shutil,subprocess,tempfile,sys,hashlib
ROOT=Path(__file__).resolve().parents[1]
PORTABLE_SUITE=('test_boot_session.py','test_keyboard_entry.py','test_prefs_recovery.py','test_prefs_recovery_driver.py','test_check_trace.py','test_diagnostics_ui.py','test_diagnostics_storage.py','test_diagnostics_runtime.py','test_diagnostics_drivers.py','test_diagnostics.py','test_keyboard_core.py','test_keyboard_contracts.py','test_compat0620.py','test_fixture_macros.py','test_service_oracles.py','test_capacity_core.py','test_capacity_writer.py','test_capacity_integration.py','test_smooth_prefs.py','test_smooth_runtime.py','test_local_repair_core.py','test_swap_scan.py','test_swap_identity.py','test_swap_identity_entry.py','test_band.py','test_runtime_contracts.py','test_service_runtime.py','test_native_context.py')
def require(value,message):
    if not value:raise AssertionError(message)
def source_gate(files):
    transaction=(ROOT/'Sources/STMigrationTransaction.inc').read_text()
    batch=files['Sources/STMigrationBatchCore.h']
    scan=files['Sources/STMaintenanceScanCore.h'];maintenance=files['Sources/STMaintenance.m']
    main=files['Sources/main.m'];paths=files['Sources/STPaths.h'];policy=files['Sources/STPolicy.m'];mut=files['Sources/STMutations.m'];prefs=files['Sources/Prefs/STPrefs.m'];loc=files['Sources/STLocate.m'];kernel=files['Sources/STKernel.m']
    runtime=files['Sources/STRuntime.m']
    tests=[
        ('compatibility checks wired without replacing original gates','test_compat0620.py' in PORTABLE_SUITE and 'python3 Tools/test_compat0620.py --native' in (ROOT/'Tools/check_native.sh').read_text()),
        ('optional zero size preserves all real identity validation','if (c.virtSize&&(' in files['Sources/STSafetyCore.h'] and 'if (a==b)return false;' in files['Sources/STSafetyCore.h'] and 'memcmp(p+8,STSI_UUID,16)' in files['Sources/STSwapIdentityCore.h']),
        ('main app uses lexical classifier and preserves raw identity','return STBPClassify(path.UTF8String)==STBPMain;' in files['Sources/STBand.m'] and 'path.stringByStandardizingPath' not in files['Sources/STBand.m'] and '[path isEqual:again]' in files['Sources/STBand.m']),
        ('no real-var writes outside resolver',all('/var/mobile/Library/Preferences' not in text for name,text in files.items() if name.startswith('Sources/') and name.endswith('.m'))),
        ('same storage implementation', '#define ST_PATHS_IMPLEMENTATION 1' in prefs and '#define ST_PATHS_IMPLEMENTATION 1' in files['Sources/STPaths.m']),
        ('plist leaves',all('dev.pear.swaptune.'+k+'.plist' in paths for k in ['settings','protect','status','backup'])),
        ('no NSUserDefaults fallback','NSUserDefaults' not in main+prefs+policy),
        ('runtime sysctl target scoped','BOOL STPolicyRuntimeMutationAvailable(void){return STPolicyTargetSupported(NULL);}' in policy and '!STPolicyRuntimeMutationAvailable()' in policy),
        ('strict opt-in','STPathsStrictBoolean(value) && [value boolValue]' in policy),
        ('cancellation gate','!gRollback && STPolicyCanceled()' in policy),
        ('serial mutation and cleanup','STPathsMutationLock' in mut and '@finally' in mut and 'STPolicyEndMutation()' in mut),
        ('all target preflight before journal',mut.index('ALL targets must validate')<mut.index('verified journal required')<mut.index('STCoreTransaction(')),
        ('boot-bound restore','STBootIdentity().count!=2' in mut and 'gRestoreProof' in mut),
        ('journal retained','one journal already exists; retain/review' in mut),
        ('ordinary read does not migrate','STPathsMigrate' not in main),
        ('notification after readback','CFNotificationCenterPostNotification' in paths and 'notify_register_dispatch' in prefs+runtime and 'STPathsRuntimeChangedNotification' in paths),
        ('cached root and current inode','dispatch_once(&stpOnce' in paths and 'STPathsCIdentity(s, stpAnchorInfo)' in paths),
        ('legacy consent discarded','converted' in paths and 'dictionaryWithObject:@NO forKey:@"tuning_enabled"' in paths),
        ('legacy cleanup blocked before commit','if(!source->current)' in paths and 'unlinkat(fd, source->sourceLeaf' not in paths),
        ('invalid input not treated as absent','已有配置损坏；禁止自动覆盖或迁移' in paths and '已有配置字段无效' in paths),
        ('watch follows explicit opt-in without raw retries','STPolicyTuningEnabled()' in runtime and 'STSmoothAttemptUnresolved' in runtime and 'STApplyRun' not in main and 'STBandEnforceProtected' not in main),
        ('original parameter table is explicit and runtime-scoped','STSmoothDefaults' in files['Sources/STSmoothCore.h'] and 'STRunTargets(settings,errors,customKeys)' in runtime and 'STKnobRange(key,&low,&high,&why)' in runtime and 'STSmoothRetargetAllowed' in runtime),
        ('freeze group requires separate explicit opt-in','core_tuning_selected' in runtime and 'STLocalCoreDefaultSelected(STSmoothDefaults[i].key,explicitlySelected)' in runtime and 'setCoreTuningSelected:' in prefs),
        ('out-of-range band is not silently clamped','freeze_max_candidate_band",40' in files['Sources/STSmoothCore.h'] and '不自动夹成20' in runtime and 'STLocalCoreDefaultSelected' in runtime),
        ('capacity failure stage and primitive code retained','STLocateSwapObserveDetailed' in loc and 'STKernelReadBufferDetailed' in kernel and '@"diagnosticStage"' in files['Sources/STCapacity.m'] and '@"diagnosticCode"' in files['Sources/STCapacity.m']),
        ('protection skip reasons are bounded and path-free','STBandDiscoverySkip' in files['Sources/STBand.m'] and 'extension-not-main-app' in files['Sources/STLocalRepairCore.h'] and 'if(used++>=16)break;' in files['Sources/STBand.m']),
        ('failed features reported','@"features":features' in runtime and '@"customTargets":custom' in runtime and '@"performanceValidated":@NO' in runtime and 'failed?@"partial"' in runtime),
        ('raw writes refused','(void)address;(void)value;return NO;' in kernel and '(void)address;(void)value;' in loc),
        ('swap deletion removed','unlink(' not in files['Sources/STSwapFiles.m'] and 'NOT deletion candidates' in files['Sources/STSwapFiles.m']),
        ('no band95/environment override','SWAPTUNE_ALLOW_BAND' not in files['Sources/STBand.m'] and 'band 95' not in main+prefs),
        ('workspace first','LSApplicationWorkspace' in prefs and prefs.index('LSApplicationWorkspace')<prefs.index('@"/Applications"')),
        ('real cached specifiers','_specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self]' in prefs and '_specifiers = list' in prefs),
        ('source report failures propagate','return (check||settings||locate||swap||plan||clean)?EX_UNAVAILABLE:EX_OK;' in main),
        ('official aliases reused','STKnobCanonicalName' in files['Sources/STProbe.h'] and '@"kern.memorystatus_"' in files['Sources/STProbe.m']),
        ('migration inventory read-only','STPathsMigrationInventory' in main and 'writesPerformed' in paths and 'migrationAvailable' in paths),
        ('unclosed evidence precedes every scan',paths.index('存在未完成迁移证据')<paths.index('NSArray *directories = STPathsLegacyDirectories(error);',paths.index('static BOOL STPathsMigrateLocked('))),
        ('old domain always scanned','if ([leaf isEqual:@"dev.pear.swaptune.settings.plist"])' in paths and 'if (!winner &&' not in paths),
        ('invalid legacy dictionary refused','旧设置不是字典；原件保留且拒绝保存' in paths),
        ('capture only explicit gated maintenance','STCaptureBegin(' not in main+paths and 'STCaptureBegin(' in transaction and 'return NO; // New multi-file adapter' in transaction),
        ('native capture requires capability','--require-exclusive' in (ROOT/'Tools/check_native.sh').read_text()),
        ('ordinary saves never invoke maintenance','STPathsRunMaintenance' not in prefs and paths.count('STPathsRunMaintenance')==1),
        ('maintenance requires explicit command','--maintenance-confirmed' in main and 'STMaintenanceCheck' in main),
        ('resume derives meaning from original bytes','STMigrationExpectedValue' in transaction and '![value isEqual:expected]' in transaction),
        ('rolled-back apply is still failure','[action isEqual:@"rollback"]&&[result[@"rolledBack"] boolValue]' in main),
        ('archive scans never share directory position','fdopendir(openat(dir,"."' in paths),
        ('explicit migration no data deletion','unlinkat(' not in transaction and 'unlink(' not in transaction),
        ('batch source verification precedes target publication',batch.index('o->verify_capture(ctx,i)')<batch.index('o->publish(ctx,i)')),
        ('commit uncertainty never auto rollback','if(!o->persist(ctx,STBatchCommitted))return r;' in batch),
        ('archive uncertainty precedes every scan',paths.index('存在尚未封存的迁移收据')<paths.index('NSArray *directories = STPathsLegacyDirectories(error);',paths.index('static BOOL STPathsMigrateLocked('))),
        ('immutable append-only checkpoints','O_WRONLY|O_CREAT|O_EXCL' in transaction and 'checkpoint-%08u' in transaction),
        ('new native full migration cases','test_migration_transaction.m' in (ROOT/'Tools/check_native.sh').read_text()),
        ('actual maintenance uses tested core','STMSnapshotScan(&queries' in maintenance and 'proc_listallpids(pids' not in maintenance),
        ('legacy cache is not inferred from PID absence','if(hasDomain)return STMaintenanceRefuse' in maintenance and 'STMScanCacheUncoordinated' in scan),
        ('zero-fd path still checks identity','if(need>0)' in scan and scan.index('STMProcessIdentity(before,after)')>scan.index('if(need>0)')),
        ('process cohort rechecked','STMScanCohortChanged' in scan and 'STMProcessIdentity(identities[i],final)' in scan),
        ('unknown file detail blocks','STM_STOP(STMScanFDDetail' in scan and 'errno==EBADF)continue' not in scan),
        ('nullability is enforced not suppressed','-Werror=nullability-completeness' in (ROOT/'Tools/check_native.sh').read_text() and '-Wno-nullability' not in (ROOT/'Tools/check_native.sh').read_text()),
        ('target validation uses real fixed sysroot','arm64e-apple-ios15.5' in (ROOT/'Tools/check_target_sdk.sh').read_text() and '-isysroot "$sdk"' in (ROOT/'Tools/check_target_sdk.sh').read_text()),
        ('mandatory scalar output remains required','long long *value,' in files['Sources/STProbe.h'] and 'ST_PROBE_EXPECT_INVALID_NONNULL' in (ROOT/'Tools/test_probe_contracts.m').read_text()),
        ('no reusable successful migration preflight','stpMigrated' not in paths+transaction),
        ('new late-input native regression connected','python3 Tools/test_paths_recheck.py --native' in (ROOT/'Tools/check_native.sh').read_text()),
        ('budget action is separate from ordinary writes','STPolicyClaimBudgetRenewal' in policy and 'if(gScope)' in policy and 'STBudgetCommand(' not in runtime and 'STSmoothKnownKnob' in runtime),
        ('budget confirmation is command-specific','if(budgetConfirmed&&![command isEqual:@"budget"])return EX_USAGE;' in main),
        ('budget native checks connected','python3 Tools/test_budget.py --native' in (ROOT/'Tools/check_native.sh').read_text()),
        ('budget no kernel fallback','STBudgetCommand' in files['Sources/STProbe.m'] and 'STKernelWrite' not in files['Sources/STProbe.m']),
        ('capacity exact single writer','result.submitted=true;' in kernel and kernel.count('result.result=write32(current.configAddress,files);')==1 and 'files<=expected->configRaw||files>32' in kernel),
        ('capacity scope bound to saved option','gDryRun||gRestoring||gRestoreOnly||gRollback||' in policy and 'settings[@"capacity_mb"]' in policy and 'STPolicyCapacityIncreaseAllowed(files)' in kernel),
        ('capacity durable intent before submit',files['Sources/STCapacityCore.h'].index('ops->persist(ops->context,&next)')<files['Sources/STCapacityCore.h'].index('ops->increase(ops->context,&last,requested)')),
        ('capacity unknown never replayed','old.phase==STCapPending||old.phase==STCapUnknown' in files['Sources/STCapacityCore.h']),
        ('capacity unresolved restoration reported','STCapRestoreDeferred' in files['Sources/STCapacityCore.h'] and runtime.count('@"remainingCapacity":(journal[@"capacity"]!=nil)?@YES:@NO')==2 and runtime.count('@"remainingCapacity":@(journal[@"capacity"]!=nil)')==0),
        ('receipt freshness and generation binding','STRunReceiptFresh(time)' in runtime and 'snapshot[leaf]=@{ @"bytes":bytes?:NSNull.null,@"identity":identity };' in runtime),
        ('capacity portable tests wired',all(n in PORTABLE_SUITE for n in ('test_capacity_core.py','test_capacity_writer.py'))),
        ('capacity service extraction wired',all(n in (ROOT/'Tools/test_service_runtime.py').read_text() for n in ('STCapacity.m','test_capacity_runtime_cases.inc','check_delimiters(fixture'))),
    ]
    for label,ok in tests:require(ok,label)
    return len(tests)
COMMAND_RECEIPTS=[]
def run(command,expected=0):
    command=[str(x) for x in command]
    print('HOST_COMMAND '+json.dumps(command),flush=True)
    try:
        result=subprocess.run(command,stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True,timeout=120)
        row=dict(command=command,exit=result.returncode,stdout=result.stdout,stderr=result.stderr,expected=expected)
    except subprocess.TimeoutExpired as error:
        def text(value):return value.decode(errors='replace') if isinstance(value,bytes) else (value or '')
        row=dict(command=command,exit=None,stdout=text(error.stdout),stderr=text(error.stderr),expected=expected,timed_out=True)
        COMMAND_RECEIPTS.append(row)
        print(json.dumps(row),flush=True)
        raise
    COMMAND_RECEIPTS.append(row)
    for stream in (row['stdout'],row['stderr']):
        if stream:print(stream,end='' if stream.endswith('\n') else '\n',flush=True)
    print('HOST_COMMAND_EXIT '+str(row['exit']),flush=True)
    if expected==0:require(row['exit']==0,str(command)+'\n'+row['stdout']+row['stderr'])
    elif expected is not None:require(row['exit']!=0,'bad variant escaped: '+str(command))
    return row
def execute():
    cc=shutil.which('cc') or shutil.which('clang');require(cc,'portable C compiler missing')
    files={p.relative_to(ROOT).as_posix():p.read_text() for p in ROOT.rglob('*') if p.is_file() and p.suffix in ('.h','.m')}
    count=source_gate(files);logs=[]
    logs.append(run([sys.executable,str(ROOT/'Tools/test_paths_input.py')]))
    logs.append(run([sys.executable,str(ROOT/'Tools/test_budget.py')]))
    for name in PORTABLE_SUITE:
        logs.append(run([sys.executable,str(ROOT/'Tools'/name)]))
    with tempfile.TemporaryDirectory(prefix='swaptune-portable-') as temp:
        temp=Path(temp)
        for opt in ['-O0','-O2']:
            for name in ['test_safety_core','test_paths_core','test_migration_batch','test_maintenance_scan']:
                binary=temp/(name+opt)
                logs.append(run([cc,'-std=c11','-Wall','-Wextra','-Werror',opt,'-I'+str(ROOT/'Sources'),str(ROOT/'Tools'/f'{name}.c'),'-o',str(binary)]))
                logs.append(run([str(binary)]))
        # This compiled bad variant must escape the wrong-group refusal and
        # therefore be rejected by the unchanged strict fixture assertion.
        group_folder=temp/'ignore_fresh_group';group_folder.mkdir()
        group_base=files['Sources/STPaths.h'];require(group_base.count('fresh.st_gid != group')==1,'group mutant anchor')
        (group_folder/'STPaths.h').write_text(group_base.replace('fresh.st_gid != group','false'))
        for header in ['STMigrationCore.h','STMigrationBatchCore.h']:
            (group_folder/header).write_text(files['Sources/'+header])
        group_binary=group_folder/'host'
        logs.append(run([cc,'-std=c11','-Wall','-Wextra','-Werror','-O2','-I'+str(group_folder),str(ROOT/'Tools/test_paths_core.c'),'-o',str(group_binary)]))
        logs.append(run([str(group_binary)],expected=1))
        base=files['Sources/STSafetyCore.h']
        mutants=[('ignore_preflight','v!=ops[i].before','false'),('ignore_permission','if(!permit(ctx))','if(false)'),('overwrite_foreign','if(current!=ops[i].after)','if(false)'),('skip_rollback','if(!attempted[i])continue;','if(attempted[i])continue;')]
        for label,old,new in mutants:
            require(old in base,'mutant anchor '+label)
            folder=temp/label;folder.mkdir();(folder/'STSafetyCore.h').write_text(base.replace(old,new))
            binary=folder/'host'
            logs.append(run([cc,'-std=c11','-Wall','-Wextra','-Werror','-O2','-I'+str(folder),str(ROOT/'Tools/test_safety_core.c'),'-o',str(binary)]))
            logs.append(run([str(binary)],expected=1))
        scan_base=files['Sources/STMaintenanceScanCore.h']
        scan_mutants=[
            ('scan_cache','if(legacyCacheRisk){r.state=STMScanCacheUncoordinated;r.error=ENOTSUP;return r;}','if(false && legacyCacheRisk){r.state=STMScanCacheUncoordinated;r.error=ENOTSUP;return r;}'),
            ('scan_zero','if(need>0) {','if(need==0){continue;} if(need>0) {'),
            ('scan_cohort','if(memcmp(pids,afterPids,(size_t)count*sizeof(*pids)))','if(false && memcmp(pids,afterPids,(size_t)count*sizeof(*pids)))'),
            ('scan_inode','files[j].device==value.vnode.stat.device&&files[j].inode==value.vnode.stat.inode','files[j].inode==value.vnode.stat.inode'),
        ]
        for label,old,new in scan_mutants:
            require(old in scan_base,'maintenance bad variant anchor '+label)
            folder=temp/label;folder.mkdir()
            (folder/'STMaintenanceABI.h').write_text(files['Sources/STMaintenanceABI.h'])
            (folder/'STMaintenanceScanCore.h').write_text(scan_base.replace(old,new))
            binary=folder/'host'
            logs.append(run([cc,'-std=c11','-Wall','-Wextra','-Werror','-O2','-I'+str(folder),str(ROOT/'Tools/test_maintenance_scan.c'),'-o',str(binary)]))
            logs.append(run([str(binary)],expected=1))
        capture_logs=[]
        for opt in ['-O0','-O2']:
            binary=temp/('capture'+opt)
            capture_logs.append(run([cc,'-std=c11','-Wall','-Wextra','-Werror',opt,'-I'+str(ROOT/'Sources'),str(ROOT/'Tools/test_migration_core.c'),'-o',str(binary)]))
            capture_logs.append(run([str(binary)]))
        require_only=run([str(binary),'--require-exclusive'],expected=None)
        unsupported='CAPTURE_HOST_UNSUPPORTED' in require_only['stdout']
        require(require_only['exit']==(77 if unsupported else 0),'native gate must not silently skip unsupported exclusive rename')
        capture_logs.append(require_only)
        capture_base=(ROOT/'Sources/STMigrationCore.h').read_text()
        capture_mutants=[('ignore_bytes','snapshotSize==actualSize&&!memcmp(snapshot,actual,actualSize)','snapshotSize==actualSize'),('ignore_intent_checksum','record->checksum!=STCaptureChecksum(record)','false')]
        for label,old,new in capture_mutants:
            require(old in capture_base,'capture bad variant anchor '+label)
            folder=temp/label;folder.mkdir()
            (folder/'STPaths.h').write_text(files['Sources/STPaths.h'])
            (folder/'STMigrationBatchCore.h').write_text(files['Sources/STMigrationBatchCore.h'])
            (folder/'STMigrationCore.h').write_text(capture_base.replace(old,new))
            bad=folder/'bad'
            capture_logs.append(run([cc,'-std=c11','-Wall','-Wextra','-Werror','-O2','-I'+str(folder),str(ROOT/'Tools/test_migration_core.c'),'-o',str(bad)]))
            capture_logs.append(run([str(bad)],expected=1))
    return dict(capture_logs=capture_logs,capture_host_unsupported=unsupported,exclusive_capture_success_runs=0 if unsupported else 3,staged_inspection_runs=3 if unsupported else 0,capture_compiled_mutants_rejected=2,status='PORTABLE_PASS',source_contracts=count,paths_group_mutants_rejected=1,host_program_runs=8,compiled_runtime_mutants_rejected=4,maintenance_mutants_rejected=4,logs=logs,native_iOS_build=False,device_tested=False)
def main(argv=None):
    parser=argparse.ArgumentParser();parser.add_argument('--output');args=parser.parse_args(argv)
    COMMAND_RECEIPTS.clear()
    try:
        result=execute()
    except Exception as error:
        result=dict(status='PORTABLE_FAILED',error_type=type(error).__name__,error=str(error),
                    command_receipts=COMMAND_RECEIPTS,native_iOS_build=False,device_tested=False)
        if args.output:Path(args.output).write_text(json.dumps(result,indent=2)+'\n')
        raise
    if args.output:Path(args.output).write_text(json.dumps(result,indent=2)+'\n')
    print(json.dumps({k:v for k,v in result.items() if k not in ('logs','capture_logs')},indent=2))
if __name__=='__main__':main()
