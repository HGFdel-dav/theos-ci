#!/usr/bin/env python3
"""Run setup.sh against deterministic fake host tools; never execute compiler or network."""
from pathlib import Path
import os,shutil,subprocess,tempfile,unittest,hashlib,sys,re
HERE=Path(__file__).resolve().parent
# Deliberately not a program: only fake curl/shasum/lipo inspect these bytes.
SIGNER_FIXTURE=b'fake ldid host-tool fixture\n'
PRODUCTION_SIGNER_SHA='d15baf446b7908b202210f3d852e8ba794c6fba4d7f83fe55f9db89b2a2ff9f6'

def put(p,text):p.write_text('#!'+sys.executable+'\n'+text);p.chmod(0o755)
class SetupTests(unittest.TestCase):
 def setUp(self):
  self.tmp=tempfile.TemporaryDirectory(prefix='dyyy-setup-fake-');self.root=Path(self.tmp.name);self.bin=self.root/'bin';self.bin.mkdir();self.runner=self.root/'runner';self.runner.mkdir();self.workspace=self.root/'workspace';self.workspace.mkdir();self.envfile=self.root/'env.out';self.calls=self.root/'calls.log'
  fixture=self.root/'fake-signer';fixture.write_bytes(SIGNER_FIXTURE)
  put(self.bin/'uname','import os,sys\nprint(os.environ.get("FAKE_UNAME","Darwin") if sys.argv[1]=="-s" else os.environ.get("FAKE_MACHINE","x86_64"))\n')
  put(self.bin/'curl','import os,sys,shutil\na=sys.argv;out=a[a.index("--output")+1];\nif os.environ.get("FAIL_CURL"):sys.exit(7)\nshutil.copyfile(os.environ["LDID_FIXTURE"],out)\n')
  put(self.bin/'shasum','import hashlib,sys,pathlib\na=sys.argv\nif "-c" in a:\n line=sys.stdin.readline();p=line.strip().split(None,1)[-1] if line.strip() else "";print((p+": OK"));sys.exit(0)\np=a[-1];print(hashlib.sha256(pathlib.Path(p).read_bytes()).hexdigest()+"  "+p)\n')
  put(self.bin/'xcrun','import os,sys,pathlib\nt=sys.argv[-1];open(os.environ["CALL_LOG"],"a").write("xcrun:"+t+"\\n")\nif t==os.environ.get("FAIL_XCRUN"):print("missing tool "+t,file=sys.stderr);sys.exit(42)\np=pathlib.Path(os.environ["TOOL_DIR"])/t;p.parent.mkdir(parents=True,exist_ok=True);p.write_text("fake");p.chmod(0o755);print(p)\n')
  put(self.bin/'file','import os,sys\nprint(os.environ.get("FILE_OUTPUT","Mach-O 64-bit x86_64 executable"))\n')
  put(self.bin/'lipo','import os,sys\na=sys.argv[1:]\nif a!=[os.path.join(os.environ["RUNNER_TEMP"],"dyyy-ldid"),"-verify_arch","x86_64"]:print("LIPO_ARGUMENT_ORDER_INVALID: expected <input> -verify_arch x86_64; got "+repr(a),file=sys.stderr);sys.exit(64)\nif os.environ.get("FAIL_LIPO"):print("bad arch",file=sys.stderr);sys.exit(9)\nprint("Architectures in the fat file: x86_64")\n')
  put(self.bin/'otool','import os,sys\nprint(os.environ.get("OTOOL_OUTPUT","ldid:\\n\\t/usr/lib/libSystem.B.dylib"))\n')
  put(self.bin/'git','import os,sys,pathlib\na=sys.argv[1:];open(os.environ["CALL_LOG"],"a").write("git:"+" ".join(a)+"\\n")\nif not a:sys.exit(0)\nif a[0]=="init":pathlib.Path(a[1]).mkdir(parents=True,exist_ok=True);sys.exit(0)\nif a[0]=="-C":\n root=pathlib.Path(a[1]);cmd=a[2:];\n if len(cmd)>=2 and cmd[0]=="rev-parse" and cmd[1]=="HEAD":print(os.environ["THEOS_COMMIT"] if root.name=="dyyy-theos" else os.environ["SDK_COMMIT"]);sys.exit(0)\n if cmd and cmd[0]=="checkout" and root.name=="dyyy-sdks":p=root/"iPhoneOS15.5.sdk/System/Library/Frameworks/UIKit.framework";p.mkdir(parents=True,exist_ok=True)\n if os.environ.get("FAIL_GIT") and cmd and cmd[0]==os.environ["FAIL_GIT"]:sys.exit(8)\n sys.exit(0)\nsys.exit(0)\n')
  for name in ['xcodebuild','sw_vers']:
   put(self.bin/name,'import sys\nprint("fake '+name+'")\n')
  fixture=self.root/'fake-signer';fixture.write_bytes(SIGNER_FIXTURE)
  base=dict(os.environ);base.update({'PATH':str(self.bin)+os.pathsep+base['PATH'],'GITHUB_WORKSPACE':str(self.workspace),'RUNNER_TEMP':str(self.runner),'GITHUB_ENV':str(self.envfile),'LDID_FIXTURE':str(fixture),'LDID_SHA':hashlib.sha256(SIGNER_FIXTURE).hexdigest(),'CALL_LOG':str(self.calls),'TOOL_DIR':str(self.root/'tools'),'THEOS_COMMIT':'958fea4f779943505b15b93c88bb4db8d97b346d','SDK_COMMIT':'4a48e5409f8ea6ac422c44d91b86fa0f8ae010ff','FAKE_UNAME':'Darwin','FAKE_MACHINE':'x86_64'})
  self.env=base
 def tearDown(self):self.tmp.cleanup()
 def run_script(self,script=None,extra=None):
  env=dict(self.env);env.update(extra or {});p=self.workspace/'ci/dyyy-dylib';shutil.rmtree(p,ignore_errors=True);p.mkdir(parents=True)
  for stale in [self.runner/'dyyy-ldid',self.runner/'dyyy-theos',self.runner/'dyyy-sdks']:
   shutil.rmtree(stale,ignore_errors=True) if stale.is_dir() else stale.unlink(missing_ok=True)
  shutil.rmtree(self.workspace/'test-evidence',ignore_errors=True);self.calls.write_text('')
  for name in ['setup.sh','resolve_xcrun_tools.sh']:shutil.copyfile(HERE/name,p/name)
  f=p/'setup.sh'
  if script:f.write_text(script)
  try:
   return subprocess.run(['/bin/bash',str(f)],env=env,cwd=self.workspace,text=True,capture_output=True,timeout=30)
  except subprocess.TimeoutExpired as e:
   # Keep the original 30s limit and surface bounded diagnostics instead of hiding them.
   out=(e.stdout or b'');err=(e.stderr or b'')
   if isinstance(out,bytes):out=out.decode(errors='replace')
   if isinstance(err,bytes):err=err.decode(errors='replace')
   raise AssertionError('fake setup exceeded 30s\nstdout tail:\n'+out[-4000:]+'\nstderr tail:\n'+err[-4000:]) from e
 def test_01_success_with_macOS_file_wording_variant(self):
  p=self.run_script(extra={'FILE_OUTPUT':'Mach-O 64-bit x86_64, executable, flags:<PIE>'});self.assertEqual(p.returncode,0,p.stderr);self.assertIn('XCRUN_TOOL_OK name=dyld_info',(self.workspace/'test-evidence/xcrun-tools.log').read_text());self.assertTrue((self.runner/'dyyy-theos/sdks/iPhoneOS15.5.sdk/System/Library/Frameworks/UIKit.framework').is_dir())
 def test_02_missing_xcrun_tool_reports_first_failure(self):
  p=self.run_script(extra={'FAIL_XCRUN':'dyld_info'});self.assertEqual(p.returncode,10);self.assertIn('XCRUN_TOOL_FAILED name=dyld_info rc=42',p.stderr);self.assertIn('missing tool dyld_info',p.stderr);self.assertFalse((self.runner/'dyyy-theos').exists())
 def test_03_wrong_ldid_arch_stops_before_theos(self):
  p=self.run_script(extra={'FAIL_LIPO':'1'});self.assertEqual(p.returncode,13);self.assertIn('LDID_ARCH_VERIFY_FAILED',p.stderr);self.assertFalse((self.runner/'dyyy-theos').exists())
 def test_04_fake_lipo_rejects_reversed_argument_order(self):
  setup=(HERE/'setup.sh').read_text();good='lipo "$LDID" -verify_arch x86_64';bad='lipo -verify_arch x86_64 "$LDID"'
  self.assertIn(good,setup);p=self.run_script(script=setup.replace(good,bad,1))
  self.assertEqual(p.returncode,13);self.assertIn('LIPO_ARGUMENT_ORDER_INVALID',p.stderr);self.assertFalse((self.runner/'dyyy-theos').exists())
 def test_05_ldid_download_failure_stops(self):
  p=self.run_script(extra={'FAIL_CURL':'1'});self.assertEqual(p.returncode,7);self.assertFalse((self.runner/'dyyy-theos').exists())
 def test_06_old_text_gate_rejects_variant_but_new_arch_gate_accepts(self):
  # Actually exercise the old predicate; do not run the full setup twice.
  old_gate='file -b "$LDID" | grep -q \'Mach-O 64-bit x86_64 executable\''
  env=dict(self.env);env['LDID']=env['LDID_FIXTURE']
  for wording,expected in [('Mach-O 64-bit x86_64 executable',0),('Mach-O 64-bit x86_64, executable, flags:<PIE>',1)]:
   env['FILE_OUTPUT']=wording;p=subprocess.run(['/bin/bash','-o','pipefail','-c',old_gate],env=env,text=True,capture_output=True,timeout=30)
   self.assertEqual(p.returncode,expected,p.stderr)
  # test_01 verifies the new architecture gate accepts the same comma variant.
 def test_07_setup_trace_names_failure_command_without_secrets(self):
  p=self.run_script(extra={'FAIL_XCRUN':'clang'});self.assertEqual(p.returncode,10);self.assertIn('XCRUN_TOOL_FAILED name=clang rc=42',p.stderr);self.assertNotIn('token',p.stderr.lower())
if __name__=='__main__':unittest.main(verbosity=2)
