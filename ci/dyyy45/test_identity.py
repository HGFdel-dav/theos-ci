"""Temporary-copy refusal tests for the immutable 41.1.45 source gate."""
import pathlib,shutil,tempfile,unittest,sys,subprocess,os
HERE=pathlib.Path(__file__).resolve().parent;sys.path.insert(0,str(HERE));import identity
SOURCE=None
class SourceIdentity(unittest.TestCase):
 @classmethod
 def setUpClass(cls):
  cls.tmp=tempfile.TemporaryDirectory(prefix='dyyy45-source-gate-');cls.root=pathlib.Path(cls.tmp.name)/'source';shutil.copytree(SOURCE,cls.root,ignore=shutil.ignore_patterns('.git','__pycache__'))
  db=cls.root/'.git';(db/'objects/info').mkdir(parents=True);(db/'refs').mkdir()
  obj=pathlib.Path(subprocess.check_output(['git','-C',str(SOURCE),'rev-parse','--git-path','objects'],text=True).strip());obj=obj if obj.is_absolute() else SOURCE/obj
  (db/'objects/info/alternates').write_text(str(obj.resolve())+'\n');(db/'HEAD').write_text(identity.BIND['source_commit']+'\n');(db/'config').write_text('[core]\n\tbare=false\n')
  subprocess.run(['git','-C',str(cls.root),'read-tree',identity.BIND['source_commit']],check=True,stdout=subprocess.PIPE,stderr=subprocess.PIPE)
  if identity.git(cls.root,'status','--porcelain'):raise ValueError('identity fixture is dirty')
 @classmethod
 def tearDownClass(cls):cls.tmp.cleanup()
 def test_exact_commit_and_scope(self):
  r=identity.verify(self.root);self.assertEqual(r['files'],1408);self.assertEqual(r['status'],'EXACT_41_1_45_SOURCE_PIN_PASS');self.assertEqual(r['changed'],['debs/DYYY/AGENTS.md', 'debs/DYYY/AwemeHeaders.h', 'debs/DYYY/DYYYConstants.h', 'debs/DYYY/DYYYLoginBypassHooks.xm', 'debs/DYYY/DYYYLoginBypassManager.h', 'debs/DYYY/DYYYLoginBypassManager.m', 'debs/DYYY/DYYYLoginRepairHooks.h', 'debs/DYYY/DYYYLoginRepairHooks.m', 'debs/DYYY/DYYYSettingViewController.m', 'debs/DYYY/DYYYSettings.xm', 'debs/DYYY/Makefile', 'debs/DYYY/README.md', 'debs/DYYY/control'])
 def test_content_mutation_refused(self):
  p=self.root/'debs/DYYY/control';raw=p.read_bytes()
  try:
   p.write_bytes(raw+b'\n')
   with self.assertRaisesRegex(ValueError,'dirty source'):identity.verify(self.root)
  finally:p.write_bytes(raw)
 def test_extra_file_refused(self):
  p=self.root/'unapproved.txt'
  try:
   p.write_text('negative fixture only\n')
   with self.assertRaisesRegex(ValueError,'dirty source'):identity.verify(self.root)
  finally:p.unlink(missing_ok=True)
 def test_missing_file_refused(self):
  p=self.root/'debs/DYYY/DYYYRelease.h';raw=p.read_bytes()
  try:
   p.unlink()
   with self.assertRaisesRegex(ValueError,'dirty source'):identity.verify(self.root)
  finally:p.write_bytes(raw)
 def test_wrong_commit_refused(self):
  p=self.root/'.git/HEAD';old=p.read_bytes()
  try:
   p.write_text(identity.BIND['source_parent']+'\n')
   with self.assertRaisesRegex(ValueError,'source commit'):identity.verify(self.root)
  finally:p.write_bytes(old)
if __name__=='__main__':
 import argparse
 ap=argparse.ArgumentParser();ap.add_argument('--source',required=True);a,rest=ap.parse_known_args();SOURCE=pathlib.Path(a.source).resolve();unittest.main(argv=[sys.argv[0]]+rest,verbosity=2)
