#!/usr/bin/env python3
"""Exercise shell control flow with fake tools only: no compiler, signer, network or device."""
from pathlib import Path
import json,os,shutil,subprocess,sys,tempfile,unittest
HERE=Path(__file__).resolve().parent
class PipelineTests(unittest.TestCase):
 def setUp(self):
  self.tmp=tempfile.TemporaryDirectory(prefix='dyyy-pipeline-fake-');self.root=Path(self.tmp.name)/'work';self.root.mkdir()
  self.bin=self.root/'fake-bin';self.bin.mkdir();self.runner=self.root/'tmp';self.runner.mkdir()
  self.product=self.root/'source/debs/DYYY';self.product.mkdir(parents=True);(self.product/'DYYY.plist').write_text('<plist/>')
  scripts=self.root/'ci/dyyy-dylib';scripts.mkdir(parents=True)
  (scripts/'verify_thin.py').write_text("import pathlib,os,sys,json\nif os.environ.get('FAIL_VERIFY'):sys.exit(17)\no=pathlib.Path(sys.argv[sys.argv.index('--output')+1]);o.mkdir(parents=True);(o/'RESULT.json').write_text('{}')\n")
  (scripts/'check_source.py').write_text("import os,sys\nif os.environ.get('FAIL_SOURCE'):sys.exit(21)\nprint('{\"version\":\"41.1.26\",\"exact_inputs\":{\"version\":\"41.1.26\"}}')\n")
  shutil.copyfile(HERE/'seal_delivery.py',scripts/'seal_delivery.py')
  shutil.copyfile(HERE/'check_release.py',scripts/'check_release.py')
  (scripts/'check_release.py').write_text("import argparse,json\nVERSION='41.1.26'\nIMAGE='DYYY-41.1.26.dylib'\ndef check_source(meta):\n if meta.get('version')!=VERSION:raise ValueError('fixture release/source version differs')\nif __name__=='__main__':\n p=argparse.ArgumentParser();p.add_argument('--image');p.add_argument('--source');p.parse_args();print('{}')\n")
  self.tool('uname',"import sys,os\nprint(os.environ.get('FAKE_OS','Darwin') if sys.argv[1]=='-s' else 'x86_64')\n")
  self.tool('make',"import os,sys,pathlib,json\nr=pathlib.Path(os.environ['GITHUB_WORKSPACE']);(r/'MAKE-CALLED.json').write_text(json.dumps(sys.argv[1:]));k=os.environ.get('MAKE_MODE','ok')\nif k=='failure':sys.exit(73)\nif k=='cancel':sys.exit(143)\na=next(x.split('=',1)[1] for x in sys.argv if x.startswith('_THEOS_LOCAL_DATA_DIR='));p=pathlib.Path(a)/'obj/dyyy-dylib-only'\nif k=='missing':p=p/'arm64e'\np.mkdir(parents=True);(p/'DYYY.dylib').write_bytes(b'FAKE CONTROL FLOW FIXTURE - NOT MACH-O')\n")
  self.tool('shasum',"import hashlib,pathlib,sys\nfor l in pathlib.Path(sys.argv[-1]).read_text().splitlines():\n h,n=l.split('  ',1)\n if hashlib.sha256(pathlib.Path(n).read_bytes()).hexdigest()!=h:sys.exit(1)\nprint('FAKE_PROTOCOL_HASH_CHECK_OK')\n")
  (self.bin/'python3').symlink_to(sys.executable)
  self.env=dict(os.environ,PATH=str(self.bin)+os.pathsep+os.environ['PATH'],GITHUB_WORKSPACE=str(self.root),RUNNER_TEMP=str(self.runner),GITHUB_SHA='f'*40,THEOS=str(self.runner/'theos'),LDID=str(self.runner/'ldid'),PYTHONDONTWRITEBYTECODE='1')
 def tool(self,name,code):
  p=self.bin/name;p.write_text('#!'+sys.executable+'\n'+code);p.chmod(0o755)
 def tearDown(self):self.tmp.cleanup()
 def execute(self,**kw):
  return subprocess.run(['/bin/bash',str(HERE/'build.sh')],env=dict(self.env,**kw),capture_output=True,timeout=20)
 def test_01_fake_positive(self):
  r=self.execute();self.assertEqual(r.returncode,0,r.stderr)
  args=json.loads((self.root/'MAKE-CALLED.json').read_text());self.assertEqual(args[0],'all');self.assertIn('ARCHS=arm64e',args);self.assertIn('FINALPACKAGE=1',args)
  files=list((self.root/'artifacts').rglob('*'));self.assertTrue(any(p.name=='SHA256SUMS' for p in files));self.assertFalse(any(p.suffix=='.deb' for p in files))
  self.assertEqual({p.name for p in self.product.iterdir()},{'DYYY.plist'})
 def test_02_build_failure(self):
  r=self.execute(MAKE_MODE='failure');self.assertEqual(r.returncode,73);self.assertFalse((self.root/'artifacts').exists())
 def test_03_cancelled_build(self):
  r=self.execute(MAKE_MODE='cancel');self.assertEqual(r.returncode,143);self.assertFalse((self.root/'artifacts').exists())
 def test_04_intermediate_only_refused(self):
  self.assertNotEqual(self.execute(MAKE_MODE='missing').returncode,0);self.assertFalse((self.root/'artifacts').exists())
 def test_05_verify_failure(self):
  self.assertEqual(self.execute(FAIL_VERIFY='1').returncode,17);self.assertFalse((self.root/'artifacts').exists())
 def test_06_source_mutation(self):
  self.assertEqual(self.execute(FAIL_SOURCE='1').returncode,21);self.assertFalse((self.root/'artifacts').exists())
 def test_07_stale_output(self):
  (self.root/'artifacts').mkdir();self.assertNotEqual(self.execute().returncode,0);self.assertFalse((self.root/'MAKE-CALLED.json').exists())
 def test_08_stale_objects(self):
  (self.runner/'dyyy-build-data').mkdir();self.assertNotEqual(self.execute().returncode,0);self.assertFalse((self.root/'MAKE-CALLED.json').exists())
 def test_09_linux_refused_before_make(self):
  self.assertEqual(self.execute(FAKE_OS='Linux').returncode,2);self.assertFalse((self.root/'MAKE-CALLED.json').exists())
if __name__=='__main__':unittest.main(verbosity=2)
