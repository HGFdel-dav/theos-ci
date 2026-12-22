#!/usr/bin/env python3
"""Offline protocol refusal tests; never claim native execution."""
from pathlib import Path
import copy,importlib.util,json,unittest,tempfile,unittest.mock as mock,contextlib,io
HERE=Path(__file__).resolve().parent
spec=importlib.util.spec_from_file_location('carrier45_native_gate',HERE/'run.py');m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
PIN=m.identity.BIND['source_commit']
def good():
 names=['store-production-build','store-fault-build','store-production-user','store-fault-user','store-production-owner','store-fault-owner','policy-build','policy-run','protocol','disk-protocol','policy-mutants','trace-arm64-diag','trace-arm64-release','trace-arm64e-diag','trace-arm64e-release','store-arm64','store-arm64e']
 rows=[dict(name=n,rc=0,**{'pass':True},log_sha256='a'*64) for n in names]
 for role in ('user','owner'):
  for build,cases in (('production',64),('fault',117)):
   report=f'store-{build}-{role}'
   if role=='owner':
    summary=dict(cases=cases,checks=1128,failures=0,skips=0,expected_orphans=10 if cases==117 else 0)
   else:
    summary=dict(cases=cases,checks=1128,failures=0,skips=2,expected_orphans=10 if cases==117 else 0)
   rows[[x['name'] for x in rows].index(report)]['summary']=summary
  for r in rows:
   if r['name']=='policy-run':r['summary']={'assertions':53}
   if r['name'] in ('protocol','disk-protocol'):r['summary']={'tests':28 if r['name']=='protocol' else 5,'failures':0,'skips':0}
   if r['name']=='policy-mutants':r['summary']={'status':'PASS','rows':[dict(name=str(i),compile_rc=0,runtime_rc=1,runtime_rejected=True) for i in range(6)]}
 return dict(status=m.STATUS,source_commit=PIN,source_before={'commit':PIN},source_after={'commit':PIN},native_storage_executed=True,ios_target_syntax_only=True,uikit_runtime_executed=False,source_before_after_exact=True,
             context={'system':'Darwin','machine':'x86_64','compiler_version':'Apple clang version 17.0','compiler':'/usr/bin/clang','mac_sdk':'/Mock/MacOSX.sdk','euid':501,'sdk_settings':{'Version':'15.5','CanonicalName':'iphoneos15.5'}},rows=rows)
class Receipt(unittest.TestCase):
 def reject(self,r):
  with self.assertRaises((ValueError,KeyError,StopIteration,TypeError)):m.check_result(r,PIN)
 def test_complete_protocol_only_fixture(self):self.assertTrue(m.check_result(good(),PIN))
 def test_missing_every_row_rejected(self):
  for i in range(17):
   r=good();r['rows'].pop(i)
   with self.subTest(i=i):self.reject(r)
 def test_duplicate_rejected(self):r=good();r['rows'][1]=copy.deepcopy(r['rows'][0]);self.reject(r)
 def test_failure_and_notrun_and_signal_rejected(self):
  for rc in (1,3,77,124,-9):
   r=good();r['rows'][0]['rc']=rc;self.reject(r)
 def test_wrong_or_missing_sha(self):
  for s in ('','0'*39,'b'*40):r=good();r['source_commit']=s;self.reject(r)
 def test_ios_runtime_claim_refused(self):r=good();r['uikit_runtime_executed']=True;self.reject(r)
 def test_host_pass_cannot_be_native(self):
  for k,v in [('system','Linux'),('machine','arm64'),('compiler_version','clang version 19')]:
   r=good();r['context'][k]=v;self.reject(r)
 def test_wrong_sdk_refused(self):r=good();r['context']['sdk_settings']['Version']='16.5';self.reject(r)
 def test_changed_identity_refused(self):r=good();r['source_after']['commit']='0'*40;self.reject(r)
 def test_root_owner_skips_refused(self):
  r=good();next(x for x in r['rows'] if x['name']=='store-production-owner')['summary']['skips']=2;self.reject(r)
 def test_protocol_count_refused(self):r=good();next(x for x in r['rows'] if x['name']=='protocol')['summary']['tests']=27;self.reject(r)
 def test_uncompiled_mutant_refused(self):r=good();next(x for x in r['rows'] if x['name']=='policy-mutants')['summary']['rows'][0]['compile_rc']=1;self.reject(r)
 def test_absent_log_digest_refused(self):r=good();r['rows'][0].pop('log_sha256');self.reject(r)
 def test_assertion_count_refused(self):r=good();next(x for x in r['rows'] if x['name']=='policy-run')['summary']['assertions']=52;self.reject(r)
 def test_missing_native_flags_refused(self):
  for k in ('source_before_after_exact','native_storage_executed','ios_target_syntax_only'):r=good();r[k]=False;self.reject(r)
class OutputParsing(unittest.TestCase):
 def test_store_summary_and_skips_are_separate(self):
  s='production-no-wrappers: cases=64 checks=830 failures=0 skips=2 expected-orphans=0\n'
  self.assertEqual(m.parse_store(s,64,2,'production-no-wrappers')['skips'],2)
  with self.assertRaises(ValueError):m.parse_store(s,64,0,'production-no-wrappers')
 def test_store_duplicate_missing_failure_refused(self):
  s='production-no-wrappers: cases=64 checks=836 failures=0 skips=0 expected-orphans=0\n'
  for t in ('',s+s,s.replace('failures=0','failures=1'),s.replace('checks=836','checks=2')):
   with self.assertRaises(ValueError):m.parse_store(t,64,0,'production-no-wrappers')
 def test_unit_skip_not_success(self):
  for t in ('Ran 28 tests in 1.0s\nOK (skipped=1)\n','Ran 27 tests in 1.0s\nOK\n','Ran 28 tests in 1.0s\nFAILED\n'):
   with self.assertRaises(ValueError):m.parse_unittest(t,28)
 def test_unit_exact(self):self.assertEqual(m.parse_unittest('Ran 28 tests in 1.0s\n\nOK\n',28)['tests'],28)
 def test_linux_context_refuses_before_tools(self):
  with mock.patch.object(m.platform,'system',return_value='Linux'),mock.patch.object(m.subprocess,'check_output') as q:
   with self.assertRaises(ValueError):m.context()
   q.assert_not_called()
 def test_full_compiler_test_macro_present(self):self.assertIn('-D_DARWIN_C_SOURCE=1',m.CFLAGS)
class DiskReceipt(unittest.TestCase):
 def reject(self,r):
  with self.assertRaises((ValueError,KeyError,StopIteration,TypeError)):m.check_result(r,PIN)
 def fixture(self,root):
  report=good();ctx=report['context'];ctx.update(euid=501,compiler='/usr/bin/clang',mac_sdk='/Mock/MacOSX.sdk')
  for row in report['rows']:
   name=row['name'];row['log']=name+'.log'
   if (name.startswith('store-') and name.endswith('-build')) or name=='policy-build':row['command']=['/usr/bin/clang','-isysroot','/Mock/MacOSX.sdk']
   if name.startswith('store-') and name.endswith('-user'):row['summary']['skips']=2
   if name.startswith('store-') and name.endswith('-owner'):row['summary']['skips']=0
   if name.startswith('store-') and name.endswith('-build'):text='compiler completed without diagnostics\n'
   elif name in ('store-production-user','store-production-owner'):
    role='user' if name.endswith('user') else 'owner';text=f'production-no-wrappers: cases=64 checks=1128 failures=0 skips={2 if role=="user" else 0} expected-orphans=0\n'
   elif name in ('store-fault-user','store-fault-owner'):
    role='user' if name.endswith('user') else 'owner';text=f'fault-enabled-real-core: cases=117 checks=1128 failures=0 skips={2 if role=="user" else 0} expected-orphans=10\n'
   elif name=='policy-build':text='compiler completed without diagnostics\n'
   elif name=='policy-run':text='POLICY_ASSERTIONS_PASS 53 verified\n'
   elif name=='protocol':text='Ran 28 tests in 0.1s\n\nOK\n'
   elif name=='disk-protocol':text='Ran 5 tests in 0.1s\n\nOK\n'
   else:text='native command completed\n'
   log=root/(name+'.log');log.write_text(text);row['log_sha256']=m.sha(log)
  scratch=root/'scratch';(scratch/'checks/mutants').mkdir(parents=True)
  mutants=next(x['summary'] for x in report['rows'] if x['name']=='policy-mutants')
  (scratch/'checks/mutants/RESULT.json').write_text(json.dumps(mutants))
  for file,count in [('disk-inner-compiler.json',1),('mutants-inner-compiler.json',6)]:
   commands=[['/usr/bin/clang','-D_DARWIN_C_SOURCE=1','-isysroot','/Mock/MacOSX.sdk','-std=c11'] for _ in range(count)]
   (root/file).write_text(json.dumps({'status':'REAL_HOST_COMPILER_PINNED_TEST_SCRIPT_UNCHANGED','compiler':'/usr/bin/clang','mac_sdk':'/Mock/MacOSX.sdk','commands':commands,'expected_compiler_calls':count,'before_sha256':'a'*64,'after_sha256':'a'*64}))
  report['root_fixture_cleanup']=True
  result=root/'RESULT.json';result.write_text(json.dumps(report));return result,report
 def test_mocked_disk_receipt_only(self):
  with tempfile.TemporaryDirectory() as t:
   p,_=self.fixture(Path(t))
   with contextlib.redirect_stdout(io.StringIO()):rc=m.main(['--check-result',str(p),'--source-commit',PIN])
   self.assertEqual(rc,0) # schema fixture only; never an Apple execution receipt
 def test_store_summary_missing_refused(self):
  r=good();next(x for x in r['rows'] if x['name']=='store-production-user').pop('summary');self.reject(r)
 def test_user_skip_mismatch_refused(self):
  r=good();next(x for x in r['rows'] if x['name']=='store-fault-user')['summary']['skips']=0;self.reject(r)
 def test_owner_floor_refused(self):
  r=good();next(x for x in r['rows'] if x['name']=='store-fault-owner')['summary']['checks']=1;self.reject(r)
 def test_expected_orphan_mismatch_refused(self):
  r=good();next(x for x in r['rows'] if x['name']=='store-fault-owner')['summary']['expected_orphans']=0;self.reject(r)
 def test_log_readback_complete(self):
  with tempfile.TemporaryDirectory() as t:
   p,_=self.fixture(Path(t));(Path(t)/'policy-run.log').write_text('changed\n')
   with self.assertRaises(ValueError):m.main(['--check-result',str(p),'--source-commit',PIN])
 def test_missing_log_refused(self):
  with tempfile.TemporaryDirectory() as t:
   p,_=self.fixture(Path(t));(Path(t)/'store-production-user.log').unlink()
   with self.assertRaises(ValueError):m.main(['--check-result',str(p),'--source-commit',PIN])
 def test_inner_compiler_macro_refused(self):
  for name in ('disk-inner-compiler.json','mutants-inner-compiler.json'):
   with self.subTest(name=name),tempfile.TemporaryDirectory() as t:
    p,_=self.fixture(Path(t));f=Path(t)/name;d=json.loads(f.read_text());d['commands'][0].remove('-D_DARWIN_C_SOURCE=1');f.write_text(json.dumps(d))
    with self.assertRaises(ValueError):m.main(['--check-result',str(p),'--source-commit',PIN])
 def test_uncleaned_root_fixture_refused(self):
  with tempfile.TemporaryDirectory() as t:
   p,r=self.fixture(Path(t));r['root_fixture_cleanup']=False;p.write_text(json.dumps(r))
   with self.assertRaises(ValueError):m.main(['--check-result',str(p),'--source-commit',PIN])
if __name__=='__main__':unittest.main(verbosity=2)
