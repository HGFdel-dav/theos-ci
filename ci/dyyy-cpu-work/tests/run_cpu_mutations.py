#!/usr/bin/env python3
"""Mutate real candidate files and demand exact source-contract assertion rejection, not runtime evidence."""
import hashlib,json,os,pathlib,shutil,subprocess,tempfile
D=pathlib.Path(__file__).resolve().parents[1]; TEST=D/'tests/test_cpu_source.py'; OUT=D/'evidence/mutations'; OUT.mkdir(exist_ok=False)
CASES=[
 ('idle_timer', 'DYYYFloatClearButton.xm','self.window != nil && self.isElementsHidden && self.dyyyMaintenanceApplicationActive','self.window != nil && self.dyyyMaintenanceApplicationActive','test_07_needed_policy_three_facts_not_button_hidden'),
 ('background_timer', 'DYYYFloatClearButton.xm','self.window != nil && self.isElementsHidden && self.dyyyMaintenanceApplicationActive','self.window != nil && self.isElementsHidden','test_07_needed_policy_three_facts_not_button_hidden'),
 ('hidden_button_breaks_pure', 'DYYYFloatClearButton.xm','return self.window != nil && self.isElementsHidden && self.dyyyMaintenanceApplicationActive;','return self.window != nil && self.isElementsHidden && self.dyyyMaintenanceApplicationActive && !self.hidden;','test_07_needed_policy_three_facts_not_button_hidden'),
 ('recreate_valid_timer', 'DYYYFloatClearButton.xm','    if (self.checkTimer.isValid) return;\n','', 'test_10_current_active_timer_preserved_and_old_invalid_stopped'),
 ('old_timer_stops_new', 'DYYYFloatClearButton.xm','if (!strongSelf || strongSelf.checkTimer != timer)', 'if (!strongSelf)', 'test_12_owner_and_old_callback_cancel_only_themselves'),
 ('drop_callback_recheck', 'DYYYFloatClearButton.xm','if (![strongSelf dyyyShouldRunPeriodicCheck])','if (NO)', 'test_13_callback_revalidates_facts_before_work'),
 ('drop_enter_start', 'DYYYFloatClearButton.xm','self.isElementsHidden = YES;\n    [self startPeriodicCheck];','self.isElementsHidden = YES;', 'test_15_enter_and_exit_hook_before_original_return'),
 ('drop_exit_stop', 'DYYYFloatClearButton.xm','self.isElementsHidden = NO;\n    [self stopPeriodicCheck];','self.isElementsHidden = NO;', 'test_15_enter_and_exit_hook_before_original_return'),
 ('drop_lifecycle_forward','DYYYFloatingButtonCoordinator.m','        [hideButton updatePeriodicCheckForApplicationActive:coordinator.applicationActive];\n','', 'test_04_coordinator_only_one_lifecycle_forward'),
 ('frequency_changed','DYYYFloatClearButton.xm','[NSTimer scheduledTimerWithTimeInterval:0.2','[NSTimer scheduledTimerWithTimeInterval:1.0','test_11_schedule_same_interval_repeat_and_default_mode')]
rows=[]; env=dict(os.environ,PYTHONDONTWRITEBYTECODE='1')
for name,file,old,new,case in CASES:
    selected='SourceContracts.'+case
    good=subprocess.run([os.sys.executable,'-S',str(TEST),selected],env=env,capture_output=True,timeout=40)
    (OUT/(name+'-good.log')).write_bytes(good.stdout+good.stderr); assert good.returncode==0,name+' good'
    with tempfile.TemporaryDirectory(prefix='dyyy-cpu-bad-') as temp:
        root=pathlib.Path(temp)/'source'; shutil.copytree(D/'source',root); p=root/file; original=p.read_text(); assert original.count(old)==1,(name,'unique')
        p.write_text(original.replace(old,new)); badenv=dict(env,DYYY_CPU_SOURCE=str(root))
        bad=subprocess.run([os.sys.executable,'-S',str(TEST),selected],env=badenv,capture_output=True,timeout=40)
        text=(bad.stdout+bad.stderr).decode(errors='replace'); (OUT/(name+'-bad.log')).write_text(text)
        assert bad.returncode==1 and '\nFAIL: '+case in text and '\nERROR:' not in text and 'FAILED (failures=1)' in text,(name,'wrong rejection',bad.returncode,text[-1000:])
        rows.append({'name':name,'file':file,'good_exit':0,'bad_exit':1,'exact_assertion_case':case,'scope':'source contract, not timer runtime','bad_file_sha256':hashlib.sha256(p.read_bytes()).hexdigest()})
        print('PASS_REAL_SOURCE_BAD_COPY',name,'good0 bad1 preciseFAIL',flush=True)
(D/'evidence/MUTATION-RESULT.json').write_text(json.dumps({'cases':rows,'count':len(rows),'native_behavior':False},indent=2)+'\n')
