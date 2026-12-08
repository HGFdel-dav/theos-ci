#!/usr/bin/env python3
"""Portable actual C policy plus source contracts; NOT Apple/iOS runtime."""
from pathlib import Path
import subprocess,tempfile,unittest,json
S=Path(__file__).resolve().parents[1]
class Smooth(unittest.TestCase):
 def test_real_c_policy(self):
  code='''#include "STSmoothCore.h"
#include <assert.h>
int main(void){int32_t n=-1; unsigned checks=0;
#define T(v) do{assert(v);checks++;}while(0)
T(STSmoothTarget("kern.memorystatus_freeze_pages_min",512,&n)&&n==64);
T(STSmoothTarget("kern.memorystatus_freeze_pages_min",64,&n)&&n==64);
T(STSmoothTarget("kern.memorystatus_freeze_min_processes",4,&n)&&n==0);
T(STSmoothTarget("kern.memorystatus_freeze_min_processes",0,&n)&&n==0);
T(STSmoothTarget("kern.memorystatus_freeze_private_shared_pages_ratio",2,&n)&&n==0);
T(STSmoothTarget("kern.memorystatus_freeze_pages_max",134272,&n)&&n==INT32_MAX);
T(!STSmoothTarget("kern.memorystatus_freeze_budget_pages_remaining",0,&n));
T(STSmoothTarget("kern.memorystatus_apps_idle_delay_time",10,&n)&&n==0);
T(STSmoothTarget("kern.memorystatus_sysprocs_idle_delay_time",10,&n)&&n==0);
T(!STSmoothTarget(0,10,&n));T(!STSmoothTarget("unknown",10,&n));
T(!STSmoothTarget("kern.memorystatus_freeze_pages_min",-1,&n));
T(STSmoothOwnedValue(128,512,128));T(STSmoothOwnedValue(512,512,128));T(!STSmoothOwnedValue(32,512,128));
T(STSmoothRecordBoot(20,3,20,3));T(!STSmoothRecordBoot(20,3,21,3));T(!STSmoothRecordBoot(0,3,0,3));
T(STSmoothKnownKnob("kern.memorystatus_freeze_min_processes"));
T(STSmoothKnownKnob("kern.memorystatus_swap_all_apps"));
T(!STSmoothKnownKnob("kern.memorystatus_freeze_budget_multiplier"));
T(!STSmoothKnownKnob("unknown"));T(!STSmoothKnownKnob(0));
T(STSmoothAttemptUnresolved("pending"));T(STSmoothAttemptUnresolved("write_failed_no_retry"));
T(STSmoothAttemptUnresolved("readback_unconfirmed"));T(STSmoothAttemptUnresolved("unknown"));
T(STSmoothAttemptUnresolved(0));T(!STSmoothAttemptUnresolved("readback_verified"));
T(!strcmp(STSmoothFreezerReceipt(true,false,"applied",false,true,false),"deferred"));
T(!strcmp(STSmoothFreezerReceipt(true,true,0,false,true,false),"deferred"));
T(!strcmp(STSmoothFreezerReceipt(true,true,"failed",false,true,false),"failed"));
T(!strcmp(STSmoothFreezerReceipt(true,true,"applied",false,true,false),"applied"));
T(!strcmp(STSmoothFreezerReceipt(false,false,0,false,true,false),"applied"));
T(!strcmp(STSmoothFreezerReceipt(false,false,0,false,false,false),"disabled"));
T(!strcmp(STSmoothFreezerReceipt(false,false,0,true,true,false),"failed"));
T(!strcmp(STSmoothFreezerReceipt(false,false,0,false,true,true),"planned"));
T(ST_SMOOTH_DEFAULT_COUNT==9);
for(size_t i=0;i<ST_SMOOTH_DEFAULT_COUNT;i++)T(STSmoothKnownKnob(STSmoothDefaults[i].key));
T(STSmoothKnownKnob("vm.vm_page_free_target"));
T(STSmoothKnownKnob("vm.vm_ripe_target_age_in_secs"));
T(!STSmoothTarget("vm.vm_page_free_target",20,&n));
T(!STSmoothTarget("kern.memorystatus_freeze_pages_min",20,0));
T(STSmoothRetargetAllowed(2,2,"readback_verified"));
T(!STSmoothRetargetAllowed(4,2,"readback_verified"));
T(!STSmoothRetargetAllowed(2,2,"pending"));
T(!STSmoothRetargetAllowed(2,2,"write_failed_no_retry"));
T(!STSmoothRetargetAllowed(2,2,0));
T(STSmoothTarget("kern.memorystatus_freeze_processes_max",20,&n)&&n==32);
T(STSmoothTarget("kern.memorystatus_max_freeze_demotions_daily",2,&n)&&n==4);
T(STSmoothTarget("kern.memorystatus_freeze_max_candidate_band",2,&n)&&n==40);
T(!STSmoothTargetForChoice("kern.memorystatus_freeze_max_candidate_band",2,&n,true,true));
T(STSmoothTargetForChoice("kern.memorystatus_freeze_pages_min",64,&n,true,true)&&n==64);
T(!STSmoothTargetForChoice("kern.memorystatus_freeze_pages_min",64,&n,true,false));
T(!STLocalCoreDefaultSelected("kern.memorystatus_freeze_max_candidate_band",true));
return checks==63?0:1;}'''
  with tempfile.TemporaryDirectory() as d:
   p=Path(d)/'test.c';p.write_text(code)
   for opt in ('-O0','-O2'):
    b=Path(d)/opt[1:];subprocess.run(['cc','-std=c11','-Wall','-Wextra','-Werror',opt,'-I'+str(S/'Sources'),str(p),'-o',str(b)],check=True,capture_output=True)
    subprocess.run([str(b)],check=True,capture_output=True)
 def test_compiled_core_regressions(self):
  header=(S/'Sources/STSmoothCore.h').read_text()
  body='''#include "STSmoothCore.h"
#include <stdio.h>
int main(void){int32_t n=-1;
#define T(v,label) do{if(!(v)){fputs(label "\\n",stderr);return 71;}}while(0)
T(STSmoothTarget("kern.memorystatus_freeze_pages_max",1,&n)&&n==INT32_MAX,"max-default");
T(STSmoothTarget("kern.memorystatus_freeze_max_candidate_band",2,&n)&&n==40,"band-not-clamped");
T(!STSmoothKnownKnob("kern.memorystatus_freeze_budget_multiplier"),"budget-not-ordinary");
T(!STSmoothRetargetAllowed(4,2,"readback_verified"),"external-not-retargeted");
T(!STSmoothRetargetAllowed(2,2,"pending"),"unknown-not-retargeted");
return 0;}'''
  variants=[('max','"kern.memorystatus_freeze_pages_max",INT32_MAX','"kern.memorystatus_freeze_pages_max",262144','max-default'),
   ('band','"kern.memorystatus_freeze_max_candidate_band",40','"kern.memorystatus_freeze_max_candidate_band",20','band-not-clamped'),
   ('external','current==previousAfter','current>=previousAfter','external-not-retargeted'),
   ('pending','!strcmp(state,"readback_verified")','(!strcmp(state,"readback_verified")||!strcmp(state,"pending"))','unknown-not-retargeted')]
  with tempfile.TemporaryDirectory() as temp:
   d=Path(temp);p=d/'case.c';p.write_text(body)
   for label,text,marker in [('good',header,None)]+[(name,header.replace(old,new,1),marker) for name,old,new,marker in variants]:
    for name,old,new,expected in variants:self.assertEqual(header.count(old),1,name)
    (d/'STSmoothCore.h').write_text(text);b=d/label
    subprocess.run(['cc','-std=c11','-Wall','-Wextra','-Werror','-O2','-I'+str(S/'Sources'),str(p),'-o',str(b)],check=True,capture_output=True)
    result=subprocess.run([str(b)],capture_output=True,text=True)
    self.assertEqual(result.returncode,71 if marker else 0,label)
    self.assertEqual(result.stderr,(marker+'\n') if marker else '',label)
 def test_expected_default_skip_truth_table(self):
  header=(S/'Sources/STSmoothCore.h').read_text()
  body=r'''#include "STSmoothCore.h"
#include <stdio.h>
int main(void){
 const char *keys[]={"kern.memorystatus_freeze_max_candidate_band","kern.memorystatus_swap_all_apps","unknown",NULL};
 const char *states[]={"unsupported","failed","deferred","partial",NULL};
 unsigned checks=0;
 for(unsigned k=0;k<4;k++)for(unsigned s=0;s<5;s++)for(unsigned flags=0;flags<8;flags++){
  bool expected=k==0&&s==0&&flags==1;
  bool actual=STSmoothDefaultSkip(keys[k],states[s],flags&1,flags&2,flags&4);
  if(actual!=expected){fputs("default-skip-only\n",stderr);return 73;}checks++;
 }
 printf("DEFAULT_SKIP_CORE_PASS %u actual_shared_C\n",checks);return checks==160?0:1;
}'''
  variants=[('opt-in','optedIn&&!explicitlyRequested','(optedIn||!optedIn)&&!explicitlyRequested'),
   ('explicit','!explicitlyRequested&&!hasRecord','(explicitlyRequested||!explicitlyRequested)&&!hasRecord'),
   ('record','!hasRecord&&key','(hasRecord||!hasRecord)&&key'),
   ('key','!strcmp(key,"kern.memorystatus_freeze_max_candidate_band")','true'),
   ('state','!strcmp(state,"unsupported")','true')]
  with tempfile.TemporaryDirectory(prefix='st-default-skip-') as temp:
   d=Path(temp);p=d/'case.c';p.write_text(body)
   for name,old,new in variants:self.assertEqual(header.count(old),1,name)
   runs=[('good-O0',header,'-O0',False),('good-O2',header,'-O2',False)]+[(name,header.replace(old,new,1),'-O2',True) for name,old,new in variants]
   for name,text,opt,bad in runs:
    (d/'STSmoothCore.h').write_text(text);binary=d/name
    subprocess.run(['cc','-std=c11','-Wall','-Wextra','-Werror',opt,'-I'+str(S/'Sources'),str(p),'-o',str(binary)],check=True,capture_output=True,timeout=120)
    result=subprocess.run([str(binary)],capture_output=True,text=True,timeout=30)
    self.assertEqual(result.returncode,73 if bad else 0,name)
    self.assertEqual(result.stderr,'default-skip-only\n' if bad else '',name)
    if not bad:self.assertEqual(result.stdout,'DEFAULT_SKIP_CORE_PASS 160 actual_shared_C\n')
 def test_default_skip_wiring_is_narrow(self):
  m=(S/'Sources/STRuntime.m').read_text()
  self.assertIn('enabled&&coreTuningSelected,[customKeys containsObject:key]||targets[key]!=nil,records[key]!=nil',m)
  self.assertIn('if(expectedSkip)defaultBandSkipped=YES;else failed=YES;',m)
  self.assertIn('else if(defaultBandSkipped)freezerState=dry?@"planned":@"applied_with_skips";',m)
  self.assertIn('if([freezer[@"state"] isEqual:@"applied_with_skips"])status[@"state"]=@"partial";',m)
  self.assertIn('exitCode=(failed||!sameInput||STPolicyCanceled())?EX_UNAVAILABLE:EX_OK;',m)
  for feature in ('capacity','protection','custom'):
   line=next(l for l in m.splitlines() if 'containsObject:'+feature+'[@"state"]])failed=YES' in l)
   self.assertNotIn('applied_with_skips',line)
  self.assertIn('@"applied_with_skips":@"可用项已处理 · 默认不支持项已跳过"',(S/'Sources/Prefs/STPrefs.m').read_text())
 def test_new_entry_is_real(self):
  m=(S/'Sources/main.m').read_text();self.assertIn('return STRuntimeApply(dryRun,NO);',m);self.assertIn('return STRuntimeWatch((unsigned)interval,dryRun);',m)
  self.assertNotIn('apply blocked before any write: saved capacity',m)
 def test_no_status_notification_feedback(self):
  p=(S/'Sources/STPaths.h').read_text();section=p[p.index('if(ok && [leaf isEqual:ST_STATUS_LEAF])'):p.index('@interface STPathsSource')]
  self.assertIn('STPathsRuntimeChangedNotification',section);self.assertNotIn('STPathsSettingsChangedNotification',section)
 def test_capability_failure_not_all_blocked(self):
  m=(S/'Sources/STRuntime.m').read_text();self.assertIn('BOOL freezerFailed=failed;',m);self.assertIn('if(!protectionOnly)',m)
  self.assertIn('STRunKnob(key,target,restore,dry,journal,records)',m)
 def test_no_budget_or_raw_kernel_retry(self):
  m=(S/'Sources/STRuntime.m').read_text()
  for bad in ('STBudgetCommand(','STKernelWrite','STLocateSwapSetConfig(','kill(','system(','task_for_pid(','vm_region_recurse'):
   self.assertNotIn(bad,m)
  self.assertIn('STSmoothAttemptUnresolved',m);self.assertIn('if(old&&!restoring&&!STSmoothRetargetAllowed',m)
  self.assertNotIn('if(!restoring&&old&&',m)
  self.assertIn('STRunValidKnobs(journal[@"knobs"])',m)
 def test_identity_and_exact_configuration(self):
  m=(S/'Sources/STRuntime.m').read_text();p=(S/'Sources/Prefs/STPrefs.m').read_text()
  for token in ('settingsSnapshot','protectionSnapshot'):
   self.assertIn(token,m);self.assertIn(token,p)
  self.assertIn('STRunBoot()',m);self.assertIn('STPathsMutationLock',m);self.assertIn('STPolicyEndMutation()',m)
 def test_intent_before_syscall(self):
  m=(S/'Sources/STRuntime.m').read_text();f=m[m.index('static NSDictionary *STRunKnob'):m.index('// The protection implementation')]
  self.assertLess(f.index('STRunStore(ST_BACKUP_LEAF,journal)'),f.index('STWriteKnob(key,target'))
  self.assertIn('last.signedValue!=current',f);self.assertIn('readback_unconfirmed',f)
 def test_service_receipt_and_missed_notification_contracts(self):
  m=(S/'Sources/STRuntime.m').read_text();p=(S/'Sources/Prefs/STPrefs.m').read_text()
  for text in (m,p):self.assertIn('[@"journalSnapshot"] isEqual:journal]',text)
  watch=m[m.index('static NSDictionary *STRunInputs('):]
  self.assertIn('@[ST_SETTINGS_LEAF,ST_PROTECT_LEAF]',watch)
  self.assertIn('if([before isEqual:lastInputs])return;',watch)
  self.assertIn('result==EX_OK||result==EX_UNAVAILABLE',watch)
  self.assertIn('if(![currentInputs isEqual:lastInputs]){applyFull();return;}',watch)
  self.assertIn('@autoreleasepool',watch)
  self.assertNotIn('STPathsLegacyDirectories',watch)
 def test_reference_guard_not_blindly_copied(self):
  m=(S/'Sources/STRuntime.m').read_text();self.assertNotIn('160',m);self.assertNotIn('setpriority',m)
  self.assertIn('@"budgetResetAttempted":@NO',m);self.assertIn('@"performanceValidated":@NO',m)
if __name__=='__main__':unittest.main(verbosity=2)
