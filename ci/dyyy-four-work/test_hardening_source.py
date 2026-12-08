#!/usr/bin/env python3
"""Source-only scope proof and rejection tests. Not a link/ABI/runtime proof."""
import hashlib,json,pathlib,shutil,sys,tempfile,unittest
sys.dont_write_bytecode=True
C=pathlib.Path(__file__).resolve().parent;ROOT=C.parents[1]
OLD='void applyTopBarTransparency(UIView *_Nullable topBar);'
NEW='__attribute__((visibility("hidden"))) '+OLD
V4='2.3-1+niubi41.1.4';V5='2.3-1+niubi41.1.9'
class Refused(ValueError):pass
def require(ok,why):
 if not ok:raise Refused(why)
def validate(root):
 root=pathlib.Path(root);p=root/'debs/DYYY';m=json.loads((C/'hardening-baseline.json').read_text());rows=m['files']
 require(len(rows)==83 and {x.name for x in p.iterdir()}==set(rows),'product paths differ')
 for n,row in rows.items():
  f=p/n;require(f.is_file() and not f.is_symlink(),'unsafe product');b=f.read_bytes();require(f.stat().st_mode&511==row['mode'],'product mode differs')
  if n=='DYYYFullscreenCoordinator.m':
   require(m.get('fullscreen_snapshot_candidate_sha256')==hashlib.sha256(b).hexdigest(),'unapproved fullscreen snapshot implementation')
   continue
  if n in ('DYYYFloatSpeedButton.m','DYYYFloatingButtonCoordinator.m'):
   hot=json.loads((C/'hotpath-baseline.json').read_text())
   require(hot['commit']=='dab2c4cf983008508e394853cb7f261db776ff7e','wrong hot-path baseline')
   for edit in reversed(hot['edits'][n]):
    new=edit['new'].encode();old=edit['old'].encode()
    require(b.count(new)==1 and hashlib.sha256(new).hexdigest()==edit['new_sha256'],'unapproved hot-path edit')
    b=b.replace(new,old,1)
   require(hashlib.sha256(b).hexdigest()==hot['files'][n]['sha256'],'hot-path inverse differs')
  if n=='DYYYUtils.h':
   require(b.count(NEW.encode())==1 and b.count(b'visibility("hidden")')==1,'exact single hidden declaration required');b=b.replace(NEW.encode(),OLD.encode(),1)
  elif n in ('control','DYYYConstants.h'):
   require(b.count(V5.encode())==1,'new version required');b=b.replace(V5.encode(),V4.encode(),1)
  require(hashlib.sha256(b).hexdigest()==row['sha256'],'unapproved product bytes: '+n)
 return {'status':'PRESERVED_SINGLE_HIDDEN_DECLARATION_WITH_SCOPED_HOTPATH_EDITS_PASS','source_files':83,'other_body_caller_flags_logs_unchanged':True,'not_verified':['Apple compilation/linkage','actual4116nm/export/dSYM','UIKit/CPU/device']}
class HardeningSourceTests(unittest.TestCase):
 @classmethod
 def setUpClass(cls):
  cls.tmp=tempfile.TemporaryDirectory(prefix='dyyy4115-source-');cls.root=pathlib.Path(cls.tmp.name);shutil.copytree(ROOT/'debs',cls.root/'debs')
 @classmethod
 def tearDownClass(cls):cls.tmp.cleanup()
 def reject(self,name,old,new,why=None):
  f=self.root/'debs/DYYY'/name;b=f.read_bytes();self.assertEqual(b.count(old),1);f.write_bytes(b.replace(old,new,1))
  try:
   with self.assertRaisesRegex(Refused,why or 'unapproved product bytes|exact single hidden'):validate(self.root)
  finally:f.write_bytes(b)
 def test_01_exact_current_source(self):self.assertEqual(validate(ROOT)['source_files'],83)
 def test_02_hidden_removed_rejected(self):self.reject('DYYYUtils.h',NEW.encode(),OLD.encode())
 def test_03_static_linkage_rejected(self):self.reject('DYYYUtils.h',NEW.encode(),('static '+OLD).encode())
 def test_04_c_linkage_change_rejected(self):self.reject('DYYYUtils.h',b'extern "C" {',b'/* removed C linkage */')
 def test_05_function_name_change_rejected(self):self.reject('DYYYUtils.h',NEW.encode(),NEW.replace('applyTopBarTransparency','safeName').encode())
 def test_06_body_change_rejected(self):self.reject('DYYYUtils.m',b'void applyTopBarTransparency(UIView *topBar)',b'void applyTopBarTransparency(UIView *otherBar)')
 def test_07_caller_change_rejected(self):self.reject('DYYY.xm',b'applyTopBarTransparency(self);',b'/* call removed */')
 def test_08_global_flags_change_rejected(self):self.reject('Makefile',b'DYYY_CFLAGS = -fobjc-arc -w',b'DYYY_CFLAGS = -fobjc-arc -w -fvisibility=hidden')
 def test_09_logger_change_rejected(self):self.reject('AwemeHeaders.h',b'#define NSLog(...) DYYYNSLog(__VA_ARGS__)',b'#define NSLog(...) ((void)0)')
 def test_10_old_version_rejected(self):self.reject('control',V5.encode(),V4.encode(),'new version')
 def test_11_extra_product_rejected(self):
  f=self.root/'debs/DYYY/EXTRA';f.write_bytes(b'bad')
  try:
   with self.assertRaisesRegex(Refused,'product paths'):validate(self.root)
  finally:f.unlink()
 def test_12_mode_rejected(self):
  f=self.root/'debs/DYYY/control';mode=f.stat().st_mode&511;f.chmod(0o755)
  try:
   with self.assertRaisesRegex(Refused,'product mode'):validate(self.root)
  finally:f.chmod(mode)
 def test_13_cancel_propagates_once(self):
  from unittest.mock import patch
  with patch.object(pathlib.Path,'read_bytes',side_effect=KeyboardInterrupt) as call:
   with self.assertRaises(KeyboardInterrupt):validate(self.root)
   self.assertEqual(call.call_count,1)
if __name__=='__main__':unittest.main(verbosity=2)
