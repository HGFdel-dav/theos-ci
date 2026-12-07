#!/usr/bin/env python3
import importlib.util,pathlib,tempfile,unittest,subprocess,sys,os,signal
from unittest.mock import patch
P=pathlib.Path(__file__).resolve().parent/'run_four_native.py';s=importlib.util.spec_from_file_location('four_native_driver',P);d=importlib.util.module_from_spec(s);s.loader.exec_module(d)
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
 def test_non_mac_requires_native_refusal_before_output(self):
  if d.platform.system()=='Darwin':self.skipTest('non-Mac refusal host only')
  with tempfile.TemporaryDirectory() as t:
   out=pathlib.Path(t)/'must-not-exist';r=subprocess.run([sys.executable,'-S',str(P),'--output',str(out)],capture_output=True,timeout=20)
   self.assertEqual(r.returncode,2);self.assertIn(b'executed=0',r.stderr);self.assertFalse(out.exists())
if __name__=='__main__':unittest.main(verbosity=2)
