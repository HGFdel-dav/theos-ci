#!/usr/bin/env python3
import pathlib,json,hashlib,unittest,sys,subprocess
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parent));from test_speed_local import function
R=pathlib.Path(__file__).resolve().parents[1]
class Prepared(unittest.TestCase):
 def test_all_fixtures_bound_to_actual_inputs(self):
  for suite in ['speed-native-prepared','config-native-prepared']:
   O=R/'evidence'/suite;m=json.loads((O/'MANIFEST.json').read_text());rows=m.get('fixtures',m.get('rows'))
   self.assertEqual({r['phase'] for r in rows},{'before','candidate'})
   for row in rows:
    p=O/row.get('fixture',row['phase']+'.m');self.assertEqual(hashlib.sha256(p.read_bytes()).hexdigest(),row.get('sha256',row.get('fixture_sha256')))
 def test_speed_bodies_exact_except_single_counter(self):
  for phase in ['before','candidate']:
   O=R/'evidence/speed-native-prepared';row=next(x for x in json.loads((O/'MANIFEST.json').read_text())['fixtures'] if x['phase']==phase);fixture=(O/row['fixture']).read_text()
   for entry in row['bodies']:
    raw=function((R/phase/'debs/DYYY'/entry['source']).read_text(),entry['signature']);self.assertEqual(hashlib.sha256(raw.encode()).hexdigest(),entry['raw_sha256'])
    if entry.get('instrumentation'):
     counter={'gParses entry counter only':'gParses','gOptionReads entry counter only':'gOptionReads'}[entry['instrumentation']]
     i=raw.index('{');raw=raw[:i+1]+'\n    '+counter+'++;'+raw[i+1:]
    self.assertEqual(fixture.count(raw),1)
 def test_reload_exact_allowlisted_bridge(self):
  for phase in ['before','candidate']:
   raw=function((R/phase/'debs/DYYY/DYYYFloatSpeedButton.m').read_text(),'+ (void)reloadConfiguration')
   fixture=(R/'evidence/config-native-prepared'/(phase+'.m')).read_text()
   self.assertEqual(fixture.count(raw.replace('[NSValue valueWithCGRect:','[NSValue valueWithRect:')),1)
 def test_speed_midpoint_is_progress_not_success(self):
  O=R/'evidence/speed-native-prepared';row=next(x for x in json.loads((O/'MANIFEST.json').read_text())['fixtures'] if x['phase']=='candidate');text=(O/row['fixture']).read_text()
  self.assertIn('PROGRESS additional-normalization-and-index-contracts\\n',text)
  self.assertNotIn('PASS additional-normalization-and-index-contracts',text)
  progress=text.index('printf(\"PROGRESS additional-normalization-and-index-contracts')
  hotpath=text.index('printf(\"PASS hotpath-speed-cache')
  final=text.index('printf(\"PASS production-excerpt speed-label')
  self.assertLess(progress,hotpath);self.assertLess(hotpath,final)
 def test_old_fifteen_case_body_preserved(self):
  old=(R/'before/ci/dyyy-speed-label-sync/tests/native_speed_label.m').read_text();span=old[old.index('    Reset(); [gCurrent viewDidLayoutSubviews]'):old.index('    printf("PASS production-excerpt')]
  for phase in ['before','candidate']:
   self.assertIn(span,(R/'evidence/speed-native-prepared'/(phase+'-speed.m')).read_text())
 def test_local_native_requires_platform(self):
  import platform
  if platform.system()=='Darwin':self.skipTest('not a non-Mac refusal host')
  p=R/'evidence/MUST-NOT-EXIST-NATIVE-OUTPUT';self.assertFalse(p.exists())
  run=subprocess.run([sys.executable,'-S',str(R/'tests/run_speed_native.py'),'--output',str(p)],capture_output=True,timeout=20)
  self.assertEqual(run.returncode,2);self.assertIn(b'executed=0',run.stderr);self.assertFalse(p.exists())
if __name__=='__main__':unittest.main(verbosity=2)
