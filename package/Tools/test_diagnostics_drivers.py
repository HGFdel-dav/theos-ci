#!/usr/bin/env python3
"""Actual diagnostic Python drivers with injected compiler outcomes, NOT Apple.
Real preparation/temp cleanup and real host child cancellation/timeout tests.
No target build, device, network, or assertions/limits weakened.
"""
from pathlib import Path
import contextlib,io,json,os,signal,subprocess,sys,tempfile,unittest
from unittest.mock import patch
import test_diagnostics as core
import test_diagnostics_storage as storage
import test_diagnostics_runtime as runtime

class Drivers(unittest.TestCase):
 @classmethod
 def setUpClass(cls):
  cls.prepared=runtime.prepare()
 def storage_run(self,fault=None):
  roots=[];calls=[]
  def execute(cmd,limit,env=None):
   calls.append((cmd,limit))
   if cmd[0]=='xcrun':
    if fault=='compile':return dict(returncode=1,stdout='',stderr='synthetic compile error')
    return dict(returncode=0,stdout='',stderr='')
   root=Path(cmd[1]);root.mkdir();(root/'sentinel').write_text('owned fixture only');roots.append(root)
   if fault=='cancel':raise KeyboardInterrupt()
   if fault=='timeout':raise subprocess.TimeoutExpired(cmd,limit)
   name=Path(cmd[0]).parent.name
   mutant=next((m for m in storage.MUTANTS if m[0]==name),None)
   if fault=='wrong-label' and mutant:return dict(returncode=73,stdout='',stderr='DIAGNOSTICS_STORAGE_FAIL wrong\n')
   if mutant:return dict(returncode=73,stdout='',stderr='DIAGNOSTICS_STORAGE_FAIL '+mutant[3]+'\n')
   return dict(returncode=0,stdout='DIAGNOSTICS_STORAGE_PASS 1 checks; REAL_TEMP_ROOT_FAKE_NOTIFICATION_NOT_DEVICE\n',stderr='')
  try:
   with patch.object(sys,'argv',['storage','--native']),patch.object(storage.platform,'system',return_value='Darwin'),patch.dict(os.environ,{'GITHUB_ACTIONS':'true'}),patch.object(storage.core,'execute',side_effect=execute),contextlib.redirect_stdout(io.StringIO()):
    result=storage.main()
   self.assertEqual(result,0);self.assertEqual(len(roots),5)
  finally:
   self.assertTrue(all(not p.exists() for p in roots),'owned roots cleaned even after driver error/cancel')
  return calls
 def test_storage_good_and_three_exact_bad_outcomes(self):
  calls=self.storage_run();self.assertEqual(len(calls),10)
  self.assertEqual([t for _,t in calls],[120,30]*5)
 def test_storage_failure_timeout_cancel_cleanup(self):
  for fault,kind in [('compile',AssertionError),('wrong-label',AssertionError),('timeout',subprocess.TimeoutExpired),('cancel',KeyboardInterrupt)]:
   with self.subTest(fault=fault),self.assertRaises(kind):self.storage_run(fault)
 def runtime_run(self,fault=None):
  calls=[];parents=[]
  def run(cmd,timeout):
   cmd=[str(c) for c in cmd];calls.append((cmd,timeout))
   if cmd[0]=='xcrun':
    parents.append(Path(cmd[-1]).parent)
    return subprocess.CompletedProcess(cmd,1 if fault=='compile' else 0,'','')
   if fault=='cancel':raise KeyboardInterrupt()
   if fault=='timeout':raise subprocess.TimeoutExpired(cmd,timeout)
   name=Path(cmd[0]).name;case=cmd[1]
   mutation=next((m for m in runtime.MUTANTS if m[0]==name),None)
   if mutation:
    label='wrong' if fault=='wrong-label' else mutation[4]
    return subprocess.CompletedProcess(cmd,-signal.SIGABRT,'','SERVICE_RUNTIME_FAIL '+label+'\n')
   if fault=='missing-marker':return subprocess.CompletedProcess(cmd,0,'','')
   return subprocess.CompletedProcess(cmd,0,'DIAGNOSTIC_RUNTIME_CASE_PASS '+case+'\nDIAGNOSTIC_RUNTIME_PASS 1 scenario\n','')
  # Production prepare is tested separately. Use its real names; avoid running
  # the identical 30-old-mutant preparation six times in this driver test.
  original=self.prepared
  try:
   with patch.object(sys,'argv',['runtime','--native']),patch.object(runtime.platform,'system',return_value='Darwin'),patch.dict(os.environ,{'GITHUB_ACTIONS':'true'}),patch.object(runtime,'prepare',return_value=original),patch.object(runtime,'run',side_effect=run),patch.object(runtime.resource,'setrlimit'),contextlib.redirect_stdout(io.StringIO()):
    result=runtime.main()
   self.assertEqual(result,0);self.assertEqual(len(calls),25)
  finally:self.assertTrue(all(not p.exists() for p in parents),'runtime private source cleaned')
 def test_runtime_good_and_labelled_mutants(self):self.runtime_run()
 def test_runtime_error_cancel_and_wrong_marker(self):
  for fault,kind in [('compile',AssertionError),('wrong-label',AssertionError),('missing-marker',AssertionError),('timeout',subprocess.TimeoutExpired),('cancel',KeyboardInterrupt)]:
   with self.subTest(fault=fault),self.assertRaises(kind):self.runtime_run(fault)
 def test_real_prepare_all_local_dependencies(self):
  report=runtime.prepare();names=report['inputs']
  for name in ['Sources/STPaths.h','Sources/STKeyboard.h','Sources/STCapacity.m','Tools/test_core_runtime_cases.inc','Tools/test_capacity_runtime_cases.inc','Tools/test_service_mutant_cases.inc','Tools/legacy0621_band_validation.inc','Tools/test_keyboard_runtime_cases.inc','Tools/native_context.py','Tools/service_test_oracles.py']:
   self.assertIn(name,names)
  self.assertEqual((report['old_scenarios_prepared'],report['old_mutants_prepared']),(57,30))
 def test_two_real_dedup_source_mutants_rejected(self):
  sources,_=core.snapshot();core.dedup_source_contract(sources[core.INC].decode())
  for change in core.native_mutations():
   if change[0].startswith('consume-'):
    with self.assertRaisesRegex(AssertionError,'dedup-requires-confirmed-storage'):
     core.dedup_source_contract(core.altered(sources[core.INC],change).decode())
 def test_optimized_driver_execution_refused(self):
  for script in ['test_diagnostics_storage.py','test_diagnostics_runtime.py']:
   for mode in ['-O','-OO']:
    p=subprocess.run([sys.executable,mode,'-B',str(Path(__file__).with_name(script))],capture_output=True,text=True,timeout=30)
    self.assertNotEqual(p.returncode,0);self.assertIn('optimized Python refused',p.stderr)
 def test_real_executor_exit_timeout_and_interrupt(self):
  p=core.execute([sys.executable,'-c','raise SystemExit(23)'],30)
  self.assertEqual(p['returncode'],23)
  with self.assertRaisesRegex(AssertionError,'timeout-not-success'):
   core.execute([sys.executable,'-c','import signal; signal.pause()'],1)
  p=core.execute([sys.executable,'-c','import os,signal; os.kill(os.getpid(),signal.SIGINT)'],30)
  self.assertNotEqual(p['returncode'],0)
if __name__=='__main__':unittest.main(verbosity=2)
