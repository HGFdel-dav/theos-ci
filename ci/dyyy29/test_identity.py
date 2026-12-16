"""Real local source/patch tests; all negative writes are temporary fixtures only."""
import argparse,copy,hashlib,importlib.util,json,os,pathlib,shutil,subprocess,sys,tempfile,unittest
from unittest.mock import patch
sys.dont_write_bytecode=True
HERE=pathlib.Path(__file__).resolve().parent;sys.path.insert(0,str(HERE))
import identity as new
SOURCE=None;OLD=None;OUT=None

def module(path,name):
 s=importlib.util.spec_from_file_location(name,path);m=importlib.util.module_from_spec(s);s.loader.exec_module(m);return m

def git_env(options):
 env={k:v for k,v in os.environ.items() if not k.startswith('GIT_')}
 env.update(GIT_CONFIG_NOSYSTEM='1',GIT_CONFIG_GLOBAL=os.devnull,GIT_CONFIG_COUNT=str(len(options)))
 for i,(k,v) in enumerate(options):env['GIT_CONFIG_KEY_'+str(i)]=k;env['GIT_CONFIG_VALUE_'+str(i)]=v
 return env

class Stability(unittest.TestCase):
 @classmethod
 def setUpClass(cls):
  cls.temp=tempfile.TemporaryDirectory(prefix='dyyy29-checker-tests-');cls.work=pathlib.Path(cls.temp.name)
  # Copy file inputs, not the original index or object store. The alternate is read-only.
  cls.fixture=cls.work/'source';shutil.copytree(SOURCE,cls.fixture,ignore=shutil.ignore_patterns('.git','__pycache__'))
  db=cls.fixture/'.git';(db/'objects/info').mkdir(parents=True);(db/'refs').mkdir()
  objects=pathlib.Path(new.git(SOURCE,'rev-parse','--git-path','objects').decode().strip())
  if not objects.is_absolute():objects=SOURCE/objects
  (db/'objects/info/alternates').write_text(str(objects.resolve())+'\n')
  (db/'HEAD').write_text(new.BIND['source_commit']+'\n');(db/'config').write_text('[core]\n\tbare=false\n')
  new.git(cls.fixture,'read-tree',new.BIND['source_commit'])
  if new.git(cls.fixture,'status','--porcelain'):raise ValueError('test fixture not exact clean source')
 @classmethod
 def tearDownClass(cls):cls.temp.cleanup()
 def bundle(self):
  path=self.work/('bundle-'+self._testMethodName);path.mkdir()
  for name in ('SOURCE-REPAIR.patch','BINDING.json','SOURCE-INPUTS.json'):shutil.copy2(HERE/name,path/name)
  return path
 def test_01_exact1397_and_inverse_projection(self):
  r=new.verify(SOURCE);self.assertEqual(r['files'],1397);self.assertEqual(len(r['changed']),5)
  self.assertEqual(new.verify(self.fixture),r)
 def test_02_same_source_old_fails_new_passes_format_matrix(self):
  settings=[('default',[],False),('abbrev12',[('core.abbrev','12')],True),('abbrev40',[('core.abbrev','40')],True),('no-prefix',[('diff.noprefix','true')],True),('context5',[('diff.context','5')],True),('patience',[('diff.algorithm','patience')],False),('no-indent',[('diff.indentHeuristic','false')],False)]
  rows=[]
  for label,options,must_refuse in settings:
   with self.subTest(setting=label),patch.dict(os.environ,git_env(options),clear=True):
    raw=new.git(SOURCE,'diff','--binary',new.BASE,'HEAD');old_hash=new.sha(raw)
    if must_refuse:
     with self.assertRaisesRegex(ValueError,'source patch'):OLD.verify(SOURCE)
    else:
     if old_hash==new.BIND['source_patch_sha256']:self.assertEqual(OLD.verify(SOURCE)['files'],1397)
    self.assertEqual(new.verify(SOURCE)['files'],1397)
    rows.append(dict(label=label,git_options=options,old_diff_sha256=old_hash,old_hash_matches=old_hash==new.BIND['source_patch_sha256'],new_source_gate='PASS'))
  OUT.mkdir(parents=True,exist_ok=True);(OUT/'FORMAT-MATRIX.json').write_text(json.dumps(rows,indent=2)+'\n')
 def test_03_original_patch_hash_and_real_forward_reverse(self):
  r=new.verify_reviewed_patch(SOURCE)
  self.assertEqual(r['bytes'],4309);self.assertEqual(r['sha256'],'d73fc848673e206a2bc96f6fc6fd94899713783dd0aa895530e43679cc329f50')
  self.assertEqual(r['status'],'REVIEWED_PATCH_SHA_FORWARD_REVERSE_BYTES_MODES_PASS')
 def test_04_damaged_patch_sha_refused(self):
  b=self.bundle();p=b/'SOURCE-REPAIR.patch';raw=p.read_bytes();p.write_bytes(raw.replace(b'collection drawer',b'collection table',1))
  with patch.object(new,'HERE',b),self.assertRaisesRegex(ValueError,'reviewed patch SHA256'):new.verify_reviewed_patch(SOURCE)
 def test_05_missing_linked_or_wrong_mode_patch_refused(self):
  b=self.bundle();p=b/'SOURCE-REPAIR.patch';p.unlink()
  with patch.object(new,'HERE',b),self.assertRaisesRegex(ValueError,'reviewed patch file'):new.verify_reviewed_patch(SOURCE)
  p.symlink_to(HERE/'SOURCE-REPAIR.patch')
  with patch.object(new,'HERE',b),self.assertRaisesRegex(ValueError,'reviewed patch file'):new.verify_reviewed_patch(SOURCE)
  p.unlink();shutil.copy2(HERE/'SOURCE-REPAIR.patch',p);p.chmod(0o755)
  with patch.object(new,'HERE',b),self.assertRaisesRegex(ValueError,'reviewed patch file'):new.verify_reviewed_patch(SOURCE)
 def test_06_even_repinned_wrong_content_fails_exact_bytes(self):
  b=self.bundle();p=b/'SOURCE-REPAIR.patch';raw=p.read_bytes().replace(b'collection drawer',b'collection table',1);p.write_bytes(raw)
  bind=dict(new.BIND,source_patch_sha256=new.sha(raw))
  with patch.object(new,'HERE',b),patch.object(new,'BIND',bind),self.assertRaisesRegex(ValueError,'forward byte/mode mismatch'):new.verify_reviewed_patch(SOURCE)
 def test_07_even_repinned_malformed_patch_fails_apply(self):
  b=self.bundle();p=b/'SOURCE-REPAIR.patch';raw=b'invalid patch\n';p.write_bytes(raw)
  with patch.object(new,'HERE',b),patch.object(new,'BIND',dict(new.BIND,source_patch_sha256=new.sha(raw))),self.assertRaisesRegex(ValueError,'forward check failed'):new.verify_reviewed_patch(SOURCE)
 def test_08_even_repinned_extra_path_fails_inventory(self):
  b=self.bundle();p=b/'SOURCE-REPAIR.patch';raw=p.read_bytes()+b'diff --git a/extra.txt b/extra.txt\nnew file mode 100644\n--- /dev/null\n+++ b/extra.txt\n@@ -0,0 +1 @@\n+extra\n';p.write_bytes(raw)
  with patch.object(new,'HERE',b),patch.object(new,'BIND',dict(new.BIND,source_patch_sha256=new.sha(raw))),self.assertRaisesRegex(ValueError,'fixture path set'):new.verify_reviewed_patch(SOURCE)
 def test_09_check_operation_must_not_write(self):
  real=new.apply_reviewed_patch
  def writing(root,raw,reverse=False,check=False):
   real(root,raw,reverse,check)
   if check and not reverse:
    p=root/new.PIN['approved_paths'][0];p.write_bytes(p.read_bytes()+b'\n')
  with patch.object(new,'apply_reviewed_patch',writing),self.assertRaisesRegex(ValueError,'check changed fixture'):new.verify_reviewed_patch(SOURCE)
 def test_10_reverse_restoration_is_checked(self):
  real=new.apply_reviewed_patch
  def wrong_reverse(root,raw,reverse=False,check=False):
   real(root,raw,reverse,check)
   if reverse and not check:
    p=root/new.PIN['approved_paths'][0];p.write_bytes(p.read_bytes()+b'\n')
  with patch.object(new,'apply_reviewed_patch',wrong_reverse),self.assertRaisesRegex(ValueError,'reverse byte/mode mismatch'):new.verify_reviewed_patch(SOURCE)
 def test_11_changed_source_content_mode_and_extra_still_refused(self):
  f=self.fixture;n=new.PIN['approved_paths'][0];p=f/n;data=p.read_bytes();mode=p.stat().st_mode&511
  try:
   p.write_bytes(data+b'\n')
   with self.assertRaisesRegex(ValueError,'dirty source'):new.verify(f)
   # Even if the worktree status layer is made to report clean, the byte pin rejects it.
   real=new.git
   def clean_status(root,*args):
    return b'' if args==('status','--porcelain') else real(root,*args)
   with patch.object(new,'git',clean_status),self.assertRaisesRegex(ValueError,'source changed:'):new.verify(f)
   p.write_bytes(data);p.chmod(0o755 if mode==0o644 else 0o644)
   with patch.object(new,'git',clean_status),self.assertRaisesRegex(ValueError,'source changed:'):new.verify(f)
  finally:p.write_bytes(data);p.chmod(mode)
  extra=f/'unapproved.txt';extra.write_text('negative input only\n')
  try:
   with self.assertRaisesRegex(ValueError,'dirty source'):new.verify(f)
  finally:extra.unlink()
 def test_12_wrong_commit_tree_parent_and_path_set_refused(self):
  real=new.git
  for name,args in [('commit',('rev-parse','HEAD')),('tree',('rev-parse','HEAD^{tree}')),('parents',('rev-list','--parents','-n','1','HEAD'))]:
   def wrong(root,*a):
    return b'0'*40+b'\n' if a==args else real(root,*a)
   with self.subTest(layer=name),patch.object(new,'git',wrong),self.assertRaisesRegex(ValueError,'source '+name):new.verify(self.fixture)
  def wrong_paths(root,*a):
   if a and a[0]=='diff-tree':return b'debs/DYYY/Makefile\n'
   return real(root,*a)
  with patch.object(new,'git',wrong_paths),self.assertRaisesRegex(ValueError,'source scope'):new.verify(self.fixture)
 def test_13_candidate_inventory_is_required(self):
  pin=copy.deepcopy(new.PIN);pin['files'].pop(next(iter(pin['files'])))
  with patch.object(new,'PIN',pin),self.assertRaisesRegex(ValueError,'source inventory'):new.verify(SOURCE)
  pin=copy.deepcopy(new.PIN);pin['approved_paths']=pin['approved_paths'][:-1]
  with patch.object(new,'PIN',pin),self.assertRaisesRegex(ValueError,'source scope'):new.verify(SOURCE)
 def test_14_inverse_projection_still_runs_and_rejects(self):
  altered=copy.deepcopy(new.PIN)
  self.assertIn('other coordinator edits',new.scope.__code__.co_consts)
  # Exercise the real inverse algorithm against a temporary unapproved coordinator.
  n='debs/DYYY/DYYYFullscreenCoordinator.m';p=self.fixture/n;raw=p.read_bytes()
  try:
   p.write_bytes(raw+b'\n// unapproved adjacent layout edit\n')
   with self.assertRaisesRegex(ValueError,'other coordinator edits'):new.scope(self.fixture)
  finally:p.write_bytes(raw)
  with patch.object(new,'scope',side_effect=ValueError('inverse invoked')) as invoked:
   with self.assertRaisesRegex(ValueError,'inverse invoked'):new.verify(SOURCE)
   invoked.assert_called_once_with(SOURCE.resolve())
 def test_15_apply_subprocess_cannot_inherit_git_redirects(self):
  raw=(HERE/'SOURCE-REPAIR.patch').read_bytes();captured=[]
  class Completed:
   returncode=0;stdout=b'';stderr=b''
  def record(cmd,**kwargs):captured.append((cmd,kwargs));return Completed()
  dangerous={'GIT_DIR':'/not-a-repo','GIT_INDEX_FILE':'/not-an-index','GIT_WORK_TREE':'/not-a-tree','GIT_CONFIG_COUNT':'1','GIT_CONFIG_KEY_0':'apply.ignorewhitespace','GIT_CONFIG_VALUE_0':'change'}
  with patch.dict(os.environ,dangerous),patch.object(new.subprocess,'run',side_effect=record):
   new.apply_reviewed_patch(self.work,raw)
  cmd,kwargs=captured[0];env=kwargs['env']
  self.assertNotIn('GIT_DIR',env);self.assertNotIn('GIT_INDEX_FILE',env);self.assertNotIn('GIT_WORK_TREE',env);self.assertNotIn('GIT_CONFIG_COUNT',env)
  self.assertEqual(env['GIT_CONFIG_GLOBAL'],os.devnull);self.assertIn('apply.ignorewhitespace=no',cmd);self.assertIn('--no-index',cmd)
  self.assertNotIn('--3way',cmd);self.assertNotIn('--reject',cmd);self.assertNotIn('--ignore-whitespace',cmd)
 def test_16_forward_mode_mismatch_refused(self):
  real=new.apply_reviewed_patch
  def mode_change(root,raw,reverse=False,check=False):
   real(root,raw,reverse,check)
   if not reverse and not check:(root/new.PIN['approved_paths'][0]).chmod(0o755)
  with patch.object(new,'apply_reviewed_patch',mode_change),self.assertRaisesRegex(ValueError,'forward byte/mode mismatch'):new.verify_reviewed_patch(SOURCE)

def main():
 global SOURCE,OLD,OUT
 ap=argparse.ArgumentParser();ap.add_argument('--source',required=True);ap.add_argument('--output',required=True);ap.add_argument('--old-checker');a=ap.parse_args()
 SOURCE=pathlib.Path(a.source).resolve();OUT=pathlib.Path(a.output).resolve()
 if OUT.exists():raise ValueError('test output already exists')
 if SOURCE==OUT or SOURCE in OUT.parents:raise ValueError('test output must be outside source')
 OUT.mkdir(parents=True)
 old_code=pathlib.Path(a.old_checker).read_bytes() if a.old_checker else subprocess.check_output(['git','--no-replace-objects','-c','protocol.allow=never','cat-file','blob','6dfee13706ec27f9ebd7bea7b4e1a09424c89ab6:ci/dyyy29/identity.py'],cwd=HERE,stderr=subprocess.PIPE,timeout=90)
 with tempfile.TemporaryDirectory(prefix='dyyy29-old-checker-') as temp:
  p=pathlib.Path(temp)
  for name in ('BINDING.json','SOURCE-INPUTS.json'):shutil.copy2(HERE/name,p/name)
  (p/'identity.py').write_bytes(old_code);OLD=module(p/'identity.py','dyyy29_old_identity')
  suite=unittest.defaultTestLoader.loadTestsFromTestCase(Stability)
  result=unittest.TextTestRunner(stream=sys.stdout,verbosity=2).run(suite)
  report=dict(status='PASS' if result.wasSuccessful() else 'FAIL',tests=result.testsRun,failures=len(result.failures),errors=len(result.errors),skipped=len(result.skipped),source_commit=new.BIND['source_commit'],old_checker_sha256=new.sha(old_code),new_checker_sha256=new.sha((HERE/'identity.py').read_bytes()),reviewed_patch_sha256=new.sha((HERE/'SOURCE-REPAIR.patch').read_bytes()),git_version=new.git(SOURCE,'--version').decode().strip(),boundary='Local Git/configuration and temporary exact-source negatives. No Apple/Git2.55/cloud build, iOS or device validation.')
  (OUT/'RESULT.json').write_text(json.dumps(report,indent=2)+'\n')
  raise SystemExit(0 if result.wasSuccessful() else 1)
if __name__=='__main__':main()
