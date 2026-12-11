#!/usr/bin/env python3
"""Source-only scope proof and rejection tests. Not a link/ABI/runtime proof."""
import hashlib,json,pathlib,shutil,sys,tempfile,unittest,subprocess
sys.dont_write_bytecode=True
C=pathlib.Path(__file__).resolve().parent;ROOT=C.parents[1]
OLD='void applyTopBarTransparency(UIView *_Nullable topBar);'
NEW='__attribute__((visibility("hidden"))) '+OLD
V4='2.3-1+niubi41.1.4';V5='2.3-1+niubi41.1.14'
MARK_A=b'// DYYYPlayerGeomProbe-BEGIN';MARK_Z=b'// DYYYPlayerGeomProbe-END'
NEW_A=b'// DYYYPlayerGeom41113-BEGIN';NEW_Z=b'// DYYYPlayerGeom41113-END'
PARENT='ccb1b29b2165d081bdbf33892ce37a5687454364'
OLD_COND=b'    if ((DYYYGetBool(@"DYYYEnableFullScreen") || DYYYGetBool(@"DYYYEnableCommentBlur")) &&\n        ![DYYYFullscreenCoordinator isInLivePlayerHierarchy:self]) {'
NEW_COND=b'    if (blackScanEnabled && !skipLiveBlackScan) {'
def strip_marked(data):
 while MARK_A in data:
  i=data.index(MARK_A);ls=data.rfind(b'\n',0,i)+1
  if not data[ls:i].strip():i=ls
  j=data.index(MARK_Z,i)+len(MARK_Z)
  if data[j:j+1]==b'\n':j+=1
  data=data[:i]+data[j:]
 return data
def require_marked(data,why):
 require(data.count(MARK_A)>=1 and data.count(MARK_A)==data.count(MARK_Z),why)
def strip_new_marked(data):
 while NEW_A in data:
  i=data.index(NEW_A);ls=data.rfind(b'\n',0,i)+1
  if not data[ls:i].strip():i=ls
  j=data.index(NEW_Z,i)+len(NEW_Z)
  if data[j:j+1]==b'\n':j+=1
  data=data[:i]+data[j:]
 return data
def parent_blob(name):
 rel='debs/DYYY/'+name
 return subprocess.check_output(['git','-C',str(ROOT),'show',PARENT+':'+rel],stderr=subprocess.PIPE,timeout=30)
def inverse_xm(data):
 # 41.1.14 restores the original global UIView hot path byte-for-byte.
 require(NEW_A not in data and NEW_Z not in data,'global setter diagnostics forbidden')
 require(data.count(OLD_COND)==1 and NEW_COND not in data,'original black scan gate required')
 bounds=b'    %orig([DYYYFullscreenCoordinator boundsForMediaHost:self proposed:bounds]);'
 center=b'    %orig([DYYYFullscreenCoordinator centerForMediaHost:self proposed:center]);'
 require(data.count(bounds)==1 and data.count(center)==1,'original setter forwarding required')
 return data
def inverse_registered_extension(data,name,rows):
 # 41.1.15 tab-bar extension: the only approved additions, registered with their exact bytes.
 for row in reversed(rows.get(name,[])):
  new=row['new'].encode();old=row['old'].encode()
  require(data.count(new)==1 and hashlib.sha256(new).hexdigest()==row['new_sha256'],'unapproved tab-bar extension edit: '+name)
  data=data.replace(new,old,1)
 return data
def inverse_marked_section(data,base,why):
 a=b'// DYYYPlayerGeomProbe-BEGIN';z=b'// DYYYPlayerGeomProbe-END'
 require(data.count(a)==data.count(z)==1,why+' candidate section count')
 require(base.count(a)==base.count(z)==1,why+' parent section count')
 i=data.index(a);j=data.index(z,i)+len(z)
 bi=base.index(a);bj=base.index(z,bi)+len(z)
 return data[:i]+base[bi:bj]+data[j:]
class Refused(ValueError):pass
def require(ok,why):
 if not ok:raise Refused(why)
def validate(root):
 root=pathlib.Path(root);p=root/'debs/DYYY';m=json.loads((C/'hardening-baseline.json').read_text());rows=m['files']
 require(len(rows)==83 and {x.name for x in p.iterdir()}==set(rows),'product paths differ')
 for n,row in rows.items():
  f=p/n;require(f.is_file() and not f.is_symlink(),'unsafe product');b=f.read_bytes();require(f.stat().st_mode&511==row['mode'],'product mode differs')
  if n in ('DYYY.xm','DYYYFullscreenCoordinator.h','DYYYFullscreenCoordinator.m'):
   key={'DYYY.xm':'live_probe_xm_candidate_sha256','DYYYFullscreenCoordinator.h':'live_probe_header_candidate_sha256','DYYYFullscreenCoordinator.m':'fullscreen_snapshot_candidate_sha256'}[n]
   require(m.get(key)==hashlib.sha256(b).hexdigest(),{'DYYY.xm':'unapproved live layout diagnostic hook','DYYYFullscreenCoordinator.h':'unapproved live probe header API','DYYYFullscreenCoordinator.m':'unapproved live diagnostic coordinator'}[n])
   base=parent_blob(n)
   if n=='DYYY.xm':
    require_marked(b,'existing 41.1.12 diagnostic block missing')
    b=inverse_xm(b)
   else:
    b=inverse_marked_section(b,base,'41.1.13 '+n)
   b=inverse_registered_extension(b,n,m.get('tabbar_extension_edits',{}))
   require(b==base,'41.1.13 inverse differs from exact 41.1.12 parent: '+n)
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
  elif n=='DYYYConstants.h':
   require(b.count(V5.encode())==1,'new version required');b=b.replace(V5.encode(),V4.encode(),1)
  elif n=='control':
   require(b.count(V5.encode())==1,'new version required');b=b.replace(V5.encode(),V4.encode(),1)
  require(hashlib.sha256(b).hexdigest()==row['sha256'],'unapproved product bytes: '+n)
 return {'status':'LIVE_LAYOUT_DIAGNOSTIC_SOURCE_SCOPE_PASS','source_files':83,'diagnostic_calls':2,'diagnostic_gates':['explicit full-screen toggle','accepted agreement','IESLiveAudienceViewController only','window-attached main-thread layout only','orientation-phase deduplication','12 global samples/24 attempts','16 nodes/depth4/4096-byte cap','ordered asynchronous logging'],'preserved':['media geometry','comment/audio/lifecycle behavior','other hooks'],'not_verified':['iOS15.5 Theos compile/link','UIKit real hierarchy completeness','device log persistence/readback','actual live player surface if hierarchy is truncated']}
class HardeningSourceTests(unittest.TestCase):
 @classmethod
 def setUpClass(cls):
  cls.tmp=tempfile.TemporaryDirectory(prefix='dyyy4115-source-');cls.root=pathlib.Path(cls.tmp.name);shutil.copytree(ROOT/'debs',cls.root/'debs')
 @classmethod
 def tearDownClass(cls):cls.tmp.cleanup()
 def reject(self,name,old,new,why=None):
  f=self.root/'debs/DYYY'/name;b=f.read_bytes();self.assertEqual(b.count(old),1);f.write_bytes(b.replace(old,new,1))
  try:
   with self.assertRaisesRegex(Refused,why or 'unapproved product bytes|exact single hidden|unapproved live layout diagnostic hook'):validate(self.root)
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
 def test_14_player_geometry_probe_mutation_rejected(self):
  self.reject('DYYYFullscreenCoordinator.m',b'static NSUInteger gDYYYPlayerGeomAttempts;',b'static NSUInteger gDYYYPlayerGeomAttempts;\nstatic CGRect gDYYYPlayerGeomForbidden;','unapproved live diagnostic coordinator')
if __name__=='__main__':unittest.main(verbosity=2)
