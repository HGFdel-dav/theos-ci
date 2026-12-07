#!/usr/bin/env python3
import importlib.util,pathlib,tempfile,unittest,subprocess,sys,os,signal
from unittest.mock import patch
P=pathlib.Path(__file__).resolve().parent/'run_four_native.py';s=importlib.util.spec_from_file_location('four_native_driver',P);d=importlib.util.module_from_spec(s);s.loader.exec_module(d)
import run_native_mutations as negatives
class DriverTests(unittest.TestCase):
 def test_real_child_success(self):
  with tempfile.TemporaryDirectory() as t:
   p=pathlib.Path(t)/'ok.log';self.assertEqual(d.execute([sys.executable,'-S','-c','print("REAL_CHILD_OK")'],p,10),0);self.assertEqual(p.read_text(),'REAL_CHILD_OK\n')
 def test_real_child_failure_no_retry(self):
  with tempfile.TemporaryDirectory() as t:
   self.assertEqual(d.execute([sys.executable,'-S','-c','raise SystemExit(7)'],pathlib.Path(t)/'fail.log',10),7)
 def test_timeout_kills_owned_process_group(self):
  with tempfile.TemporaryDirectory() as t:
   p=pathlib.Path(t)/'timeout.log'
   with self.assertRaises(subprocess.TimeoutExpired):d.execute([sys.executable,'-S','-c','import os,signal;print(os.getpid(),flush=True);signal.pause()'],p,2)
   pid=int(p.read_text().strip())
   with self.assertRaises(ProcessLookupError):os.kill(pid,0)
 def test_keyboard_cancel_kills_child_no_retry(self):
  real=d.subprocess.Popen;created=[]
  def spawn(*a,**kw):
   proc=real(*a,**kw);created.append(proc);wait=proc.wait;first=[True]
   def cancel_once(*a,**kw):
    if first[0]:first[0]=False;raise KeyboardInterrupt()
    return wait(*a,**kw)
   proc.wait=cancel_once;return proc
  with tempfile.TemporaryDirectory() as t,patch.object(d.subprocess,'Popen',side_effect=spawn):
   with self.assertRaises(KeyboardInterrupt):d.execute([sys.executable,'-S','-c','import signal;signal.pause()'],pathlib.Path(t)/'cancel.log',10)
   self.assertEqual(len(created),1);self.assertIsNotNone(created[0].poll())
 def test_exact_single_summary_required(self):
  pattern=d.PATTERNS['observer'];line='PASS observer-production-class scenarios=7 assertions=12'
  self.assertEqual(d.summary(line+'\n',pattern),line)
  for text in [line+'\n'+line,line+' extra',line.replace('scenarios=7','scenarios=6'),'BEHAVIOR_FAILED\n'+line,'']:
   with self.assertRaises(ValueError):d.summary(text,pattern)
 def test_bad_verdict_replays_real_partial_progress_log(self):
  row={'label':'CACHE_RETAINS_MUTABLE_KEY','expect_run':-6,'expect_marker':'FAIL line','expect_assertion':'DYYYCachedParsedSpeedOptionsFromString(mutableText).count==4'}
  fixture=P.parent/'fixtures/CACHE_RETAINS_MUTABLE_KEY-run.log';raw=fixture.read_text()
  self.assertIn('FAIL line 455: '+row['expect_assertion'],raw)
  with self.assertRaisesRegex(ValueError,'success marker'):negatives.validate_bad_run(row,-6,raw)
  corrected=raw.replace('PASS additional-normalization-and-index-contracts','PROGRESS additional-normalization-and-index-contracts')
  negatives.validate_bad_run(row,-6,corrected)
 def test_bad_verdict_checks_numeric_exit_and_exact_assertion(self):
  row={'label':'CACHE_RETAINS_MUTABLE_KEY','expect_run':-6,'expect_marker':'FAIL line','expect_assertion':'DYYYCachedParsedSpeedOptionsFromString(mutableText).count==4'}
  good='FAIL line 455: '+row['expect_assertion']+'\n'
  with self.assertRaisesRegex(ValueError,'expected_exit_code=-6 actual_exit_code=7'):negatives.validate_bad_run(row,7,good)
  with self.assertRaisesRegex(ValueError,'wrong assertion'):negatives.validate_bad_run(row,-6,'FAIL line 455: unrelated==1\n')
  with self.assertRaisesRegex(ValueError,'marker missing'):negatives.validate_bad_run(row,-6,'unrelated failure\n')
  with self.assertRaisesRegex(ValueError,'success marker'):negatives.validate_bad_run(row,-6,good+'PASS something\n')
  behavior={'label':'OBSERVER_NO_INVALIDATION','expect_run':1,'expect_marker':'BEHAVIOR_FAILED','expect_assertion':'b==2&&c==2'}
  negatives.validate_bad_run(behavior,1,'BEHAVIOR_FAILED observer line=98 b==2&&c==2\n')
  with self.assertRaisesRegex(ValueError,'wrong assertion'):negatives.validate_bad_run(behavior,1,'BEHAVIOR_FAILED observer line=98 other==0\n')
 def test_native_stage_receipt_keeps_numeric_exit_before_verdict(self):
  with tempfile.TemporaryDirectory() as t:
   out=pathlib.Path(t);stages=[];log=out/'bad.log';row={'label':'fixture'}
   code=negatives.execute_recorded(row,'run',[sys.executable,'-S','-c','print(\"FAIL line 1: exact\");raise SystemExit(7)'],log,10,stages,out)
   self.assertEqual(code,7);saved=__import__('json').loads((out/'STAGES.json').read_text())
   self.assertEqual(len(saved),1);self.assertEqual(saved[0]['exit_code'],7);self.assertEqual(saved[0]['termination'],'exit');self.assertEqual(saved[0]['retry_count'],0)
 def test_timeout_and_cancellation_receipts_are_explicit_without_fake_exit_code(self):
  with tempfile.TemporaryDirectory() as t:
   out=pathlib.Path(t);stages=[];log=out/'timeout.log'
   with self.assertRaises(subprocess.TimeoutExpired):negatives.execute_recorded({'label':'timeout'},'run',[sys.executable,'-S','-c','import signal;signal.pause()'],log,0.05,stages,out)
   saved=__import__('json').loads((out/'STAGES.json').read_text());self.assertEqual(saved[0]['exit_code'],None);self.assertEqual(saved[0]['termination'],'TimeoutExpired');self.assertEqual(saved[0]['retry_count'],0)
   with patch.object(negatives.d,'execute',side_effect=negatives.d.Cancelled('signal TERM')):
    with self.assertRaises(negatives.d.Cancelled):negatives.execute_recorded({'label':'cancel'},'run',['mock'],out/'cancel.log',1,stages,out)
   saved=__import__('json').loads((out/'STAGES.json').read_text());self.assertEqual(saved[1]['exit_code'],None);self.assertEqual(saved[1]['termination'],'Cancelled');self.assertEqual(saved[1]['retry_count'],0)
 def test_non_mac_requires_native_refusal_before_output(self):
  if d.platform.system()=='Darwin':self.skipTest('non-Mac refusal host only')
  with tempfile.TemporaryDirectory() as t:
   out=pathlib.Path(t)/'must-not-exist';r=subprocess.run([sys.executable,'-S',str(P),'--output',str(out)],capture_output=True,timeout=20)
   self.assertEqual(r.returncode,2);self.assertIn(b'executed=0',r.stderr);self.assertFalse(out.exists())
if __name__=='__main__':unittest.main(verbosity=2)
