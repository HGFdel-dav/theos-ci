#!/usr/bin/env python3
"""Real temporary-file negative checks for the diagnostic scope and input gate."""
import copy,json,pathlib,shutil,subprocess,sys,tempfile,unittest
sys.dont_write_bytecode=True
from inputs28 import ROOT,META,HERE,PARENT,COORDINATOR,VERSION,Refused,baseline,git,validate,candidate_bytes,new_paths,inventory,project_coordinator,digest
from projection import materialize

class ScopeTests(unittest.TestCase):
 @classmethod
 def setUpClass(cls):
  cls.temp=tempfile.TemporaryDirectory(prefix='dyyy28-scope-');cls.root=pathlib.Path(cls.temp.name)/'source'
  # Parent local object graph only; no commit, real index, remote or network.
  subprocess.run(['git','clone','--shared','--no-hardlinks','--no-checkout',str(ROOT),str(cls.root)],check=True,capture_output=True,timeout=180)
  subprocess.run(['git','-C',str(cls.root),'checkout','--detach',PARENT],check=True,capture_output=True,timeout=180)
  subprocess.run(['git','-C',str(cls.root),'remote','remove','origin'],check=True,capture_output=True)
  files=inventory(ROOT)
  for n in files:
   p=cls.root/n;p.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(ROOT/n,p);p.chmod((ROOT/n).stat().st_mode&511)
  shutil.copyfile(ROOT/META,cls.root/META)
  cls.original={n:(cls.root/n).read_bytes() for n in files|{META:None}}
 @classmethod
 def tearDownClass(cls):cls.temp.cleanup()
 def setUp(self):
  self.changed=[];self.extra=[]
 def tearDown(self):
  for p in self.extra:
   if p.exists() or p.is_symlink():p.unlink()
  for name in self.changed:
   p=self.root/name
   if p.exists() or p.is_symlink():p.unlink()
   p.write_bytes(self.original[name]);p.chmod((ROOT/name).stat().st_mode&511)
 def replace(self,name,old,new):
  p=self.root/name;b=p.read_bytes();self.assertEqual(b.count(old),1);self.changed.append(name);p.write_bytes(b.replace(old,new,1))
 def refuse(self,phrase=None):
  with self.assertRaises(Refused) as cm:validate(self.root,local_candidate=True)
  if phrase:self.assertIn(phrase,str(cm.exception))
 def test_01_candidate_and_projection(self):
  r=validate(self.root,local_candidate=True);self.assertEqual(r['version'],VERSION)
  self.assertEqual(project_coordinator(self.root),git(ROOT,['cat-file','blob',PARENT+':'+COORDINATOR]))
 def test_02_stale_manifest_bytes(self):
  n=HERE+'projection.py';self.changed.append(n);(self.root/n).write_bytes(self.original[n]+b'\n')
  self.refuse('reviewed bytes')
 def test_03_old_hook_tamper(self):
  n='debs/DYYY/DYYY.xm';self.changed.append(n);(self.root/n).write_bytes(self.original[n]+b'\n')
  self.refuse('hooks changed')
 def test_04_unrelated_layout_tamper(self):
  # Outside preview additions and never authorized for a diagnostic patch.
  n=COORDINATOR;self.replace(n,b'// Shared by settled feed and bar changes.',b'// changed old layout boundary.')
  self.refuse()
 def test_05_version_not_advanced(self):
  n='debs/DYYY/control';self.replace(n,b'Version: 41.1.28',b'Version: 41.1.27');self.refuse('metadata')
 def test_06_protected_mode(self):
  n='debs/DYYY/DYYY.plist';self.changed.append(n);(self.root/n).chmod(0o755);self.refuse('mode')
 def test_07_extra_product(self):
  p=self.root/'debs/DYYY/Unapproved.h';p.write_text('extra');self.extra.append(p);self.refuse('extra/missing')
 def test_08_symlink(self):
  n='debs/DYYY/DYYY.plist';p=self.root/n;self.changed.append(n);p.unlink();p.symlink_to(ROOT/n);self.refuse('symlink')
 def test_09_additions_escape(self):
  n=HERE+'ADDITIONS.json';self.changed.append(n);j=json.loads(self.original[n]);j['paths']=sorted(j['paths']+['../outside']);(self.root/n).write_text(json.dumps(j));self.refuse('reviewed bytes')
 def test_10_mapping_target(self):
  n=HERE+'PRODUCT-EDITS.json';self.changed.append(n);j=json.loads(self.original[n]);j['path']='debs/DYYY/DYYY.xm';(self.root/n).write_text(json.dumps(j));self.refuse('reviewed bytes')
 def test_11_old_test_assertion(self):
  n='ci/dyyy-rotation-fix/ui/cases.m';b=(self.root/n).read_bytes();i=b.index(b'CHECK(');self.changed.append(n);(self.root/n).write_bytes(b[:i]+b'CHECK_NOT_RUN('+b[i+6:]);self.refuse('protected parent input')
 def test_12_committed_gate_rejects_uncommitted(self):
  with self.assertRaises(Refused):validate(self.root,local_candidate=False)
 def test_13_wrong_parent(self):
  n=META;self.changed.append(n);j=json.loads(self.original[n]);j['parent']='0'*40;(self.root/n).write_text(json.dumps(j));self.refuse('version/parent')
 def test_14_projection_preserves_all_189(self):
  with tempfile.TemporaryDirectory(prefix='dyyy28-inverse-') as td:
   dest=pathlib.Path(td)/'source';r=materialize(dest,self.root);self.assertEqual(r['files'],189)
   old=baseline(self.root)['files']
   for n,v in old.items():self.assertEqual(digest((dest/n).read_bytes()),v['sha256'])
 def test_15_no_hidden_source_modification(self):
  p=self.root/'unexpected.txt';p.write_text('not authorized');self.extra.append(p);self.refuse('dirty paths outside')

 def rehash(self):
  # Model the exact exploit: refresh candidate metadata after hostile edits,
  # without changing the independently reviewed verifier/pins.
  from inputs28 import row
  self.changed.append(META);j=json.loads(self.original[META])
  for n in self.changed:
   if n in j['files']:j['files'][n]=row(self.root,n)
  (self.root/META).write_text(json.dumps(j,sort_keys=True,indent=2)+'\n')
 def mapped_layout_change(self,old,new):
  self.replace(COORDINATOR,old.encode(),new.encode())
  n=HERE+'PRODUCT-EDITS.json';self.changed.append(n);j=json.loads(self.original[n]);j['replacements'].append({'old':old,'new':new});(self.root/n).write_text(json.dumps(j))
  self.rehash();self.refuse('reviewed bytes')
 def test_16_mapped_geometry_plus_seven(self):
  self.mapped_layout_change('bounds.size.height+=gap;','bounds.size.height+=gap+7;')
 def test_17_mapped_node_limit(self):
  self.mapped_layout_change('DYYYPreviewDiagReject(count==32,','DYYYPreviewDiagReject(count==64,')
 def test_18_mapped_group_limit(self):
  self.mapped_layout_change('DYYYPreviewDiagReject(n==8,','DYYYPreviewDiagReject(n==16,')
 def test_19_old_main_early_return_all_checks_retained(self):
  self.replace('ci/dyyy-rotation-fix/ui/cases.m',b'int main(void){Smoke();',b'int main(void){return 0;Smoke();');self.rehash();self.refuse('protected parent input')
 def test_20_old_call_skipped_all_checks_retained(self):
  self.replace('ci/dyyy-rotation-fix/ui/cases.m',b'();Preview27();printf',b'();/*Preview27();*/printf');self.rehash();self.refuse('protected parent input')
 def test_21_ui_executor_replaced(self):
  n='ci/dyyy-rotation-fix/ui/run.py';self.changed.append(n);(self.root/n).write_text('raise SystemExit(0)\n');self.rehash();self.refuse('reviewed bytes')
 def test_22_fake_diag_executor(self):
  n='ci/dyyy-preview-diagnostic/run.py';self.changed.append(n);(self.root/n).write_text('print("pass=true; actual_diagnostic_executed=true; 462")\n');self.rehash();self.refuse('reviewed bytes')
 def test_23_product_header_side_effect(self):
  n='debs/DYYY/DYYYPreviewDiagnostic.h';self.changed.append(n);(self.root/n).write_bytes(self.original[n]+b'\n#define BAD_LAYOUT_MUTATION 1\n');self.rehash();self.refuse('reviewed bytes')

if __name__=='__main__':unittest.main(verbosity=2)
