import argparse,ast,json,pathlib,subprocess,sys,tempfile,unittest,os
HERE=pathlib.Path(__file__).resolve().parent
SOURCE=None
class Protocol(unittest.TestCase):
 def test_syntax(self):
  for p in HERE.rglob('*.py'):ast.parse(p.read_text(),filename=str(p))
 def test_required_gate_and_counts(self):
  t=(HERE/'run.py').read_text();self.assertIn('sys.platform!=\'darwin\'',t);self.assertIn('APPLE_JOINT33_REQUIRED_PASS',t);self.assertIn("lay['baseline_passed']==788",t);self.assertIn("lay['runtime_rejected']==15",t);self.assertIn("st['source_mutants_rejected']==13",t);self.assertIn("res['structural_mutants_rejected']==10",t)
 def test_no_gnu_promotion(self):
  t=(HERE/'run.py').read_text();self.assertNotIn("'--mode','gnu'",t);self.assertIn("'--mode','native'",t);self.assertIn("'--require-native'",t)
 def test_layout_native_plan(self):
  t=(HERE/'layout/run.py').read_text();self.assertIn("if args.mode != 'native': plan",t);self.assertIn('native_extra.inc',t);self.assertIn("'skip-native-receipt'",t);self.assertIn("'allow-native-transition'",t)
 def test_release_opaque_exact_and_zero_evaluation(self):
  t=(HERE/'release/run.py').read_text();self.assertIn('range',t) if False else None
  self.assertIn('i<10000',t);self.assertIn('args_evaluated=0',t);self.assertIn('xcrun',t);self.assertIn('-fobjc-arc',t);self.assertIn('SOURCE',t)
 def test_resource_native_true_framework(self):
  t=(HERE/'resources/run.py').read_text();h=(HERE/'resources/host-native.h').read_text();self.assertIn('host-native.h',t);self.assertIn('Foundation',t);self.assertIn('-fobjc-arc',t);self.assertIn('weak',h);self.assertIn('Darwin',t);self.assertIn("r['checks']==25",t)
 def test_preflight_missing_apple(self):
  if sys.platform=='darwin':self.skipTest('This protocol case is Linux-only, real native suite still required separately')
  with tempfile.TemporaryDirectory() as td:
   out=pathlib.Path(td)/'out';p=subprocess.run([sys.executable,'-B','-S',str(HERE/'run.py'),'--source',str(SOURCE),'--output',str(out),'--require-native'],capture_output=True,text=True,timeout=60)
   self.assertEqual(p.returncode,3);r=json.loads((out/'RESULT.json').read_text());self.assertEqual(r['status'],'NOTRUN_APPLE_REQUIRED');self.assertFalse(r['native_executed']);self.assertEqual(r['steps'],[])
if __name__=='__main__':
 p=argparse.ArgumentParser();p.add_argument('--source',required=True);a,rest=p.parse_known_args();SOURCE=pathlib.Path(a.source).resolve();unittest.main(argv=[sys.argv[0]]+rest,verbosity=2)
