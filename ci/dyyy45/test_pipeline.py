import argparse,ast,json,pathlib,sys,unittest,subprocess,importlib.util,os
HERE=pathlib.Path(__file__).resolve().parent;ROOT=HERE.parents[1];sys.path.insert(0,str(HERE));import identity
SOURCE=None
class Pipeline(unittest.TestCase):
 def test_exact_scope(self):
  r=identity.verify(SOURCE);self.assertEqual((r['files'],r['changed'],r['status']),(1408,['debs/DYYY/AGENTS.md', 'debs/DYYY/AwemeHeaders.h', 'debs/DYYY/DYYYConstants.h', 'debs/DYYY/DYYYLoginBypassHooks.xm', 'debs/DYYY/DYYYLoginBypassManager.h', 'debs/DYYY/DYYYLoginBypassManager.m', 'debs/DYYY/DYYYLoginRepairHooks.h', 'debs/DYYY/DYYYLoginRepairHooks.m', 'debs/DYYY/DYYYSettingViewController.m', 'debs/DYYY/DYYYSettings.xm', 'debs/DYYY/Makefile', 'debs/DYYY/README.md', 'debs/DYYY/control'],'EXACT_41_1_45_SOURCE_PIN_PASS'))
 def test_one_push_one_run(self):
  w=(ROOT/'.github/workflows/build-dyyy-joint45.yml').read_text();self.assertIn('branches: ['+identity.BIND['config_branch']+']',w);self.assertNotIn('workflow_dispatch',w);self.assertEqual(w.count('ref: '+identity.BIND['source_commit']),2);self.assertIn('GITHUB_RUN_ATTEMPT',w);self.assertIn('persist-credentials: false',w)
 def test_required_history_immutable(self):
  w=(ROOT/'.github/workflows/build-dyyy-joint45.yml').read_text();self.assertIn('ref: '+identity.BIND['reviewed_29'],w);self.assertIn('ci/dyyy29/regressions.py',w)
 def test_required_native_joint(self):
  w=(ROOT/'.github/workflows/build-dyyy-joint45.yml').read_text();self.assertIn('ci/dyyy45/joint/run.py',w);self.assertIn('--require-native',w);self.assertNotIn('|| true',w)
 def test_two_scheme_no_install(self):
  b=(HERE/'build.sh').read_text();self.assertIn('for scheme in roothide rootless;',b);self.assertIn("ARCHS='arm64 arm64e'",b);self.assertIn('INSTALL=0',b);self.assertNotIn('make install',b);self.assertIn('TARGET=iphone:clang:15.5:14.0',b)
 def test_compile_requires_both_gate_results(self):
  b=(HERE/'build.sh').read_text();self.assertLess(b.index('APPLE_JOINT45_REQUIRED_PASS'),b.index('make package'));self.assertLess(b.index('APPLE_29_TARGET_AND_EXACT_27_COMPLETE_PASS'),b.index('make package'))
 def test_exact_artifact_and_independent_recheck(self):
  w=(ROOT/'.github/workflows/build-dyyy-joint45.yml').read_text();self.assertIn('DYYY-41.1.45-apple-packages',w);self.assertIn('DYYY-41.1.45-linux-verification',w);self.assertIn('needs: apple',w);self.assertIn('verify_delivery.py',w);self.assertIn('if: always()',w)
 def test_release_and_symbol_gate(self):
  m=(SOURCE/'debs/DYYY/Makefile').read_text();self.assertIn('-fvisibility=hidden',m);self.assertIn('-DDYYY_STRIP_LOGS=1',m);self.assertIn('-DDYYY_DISABLE_DIAGNOSTICS=1',m);self.assertIn('-include DYYYRelease.h',m);self.assertIn('-Wl,-dead_strip',m)
  b=(HERE/'build.sh').read_text();self.assertIn('DYYY45_SOURCE_ROOT=',b);self.assertIn('"$CI/verify_symbols.py"',b)
 def test_python_and_shell_syntax(self):
  for p in HERE.rglob('*.py'):ast.parse(p.read_text(),filename=str(p))
  for n in ('setup.sh','build.sh','resolve_xcrun_tools.sh'):subprocess.run(['bash','-n',str(HERE/n)],check=True)
 def test_tools_pin_and_sdk(self):
  s=(HERE/'setup.sh').read_text();self.assertIn('iPhoneOS15.5.sdk',s);self.assertIn('958fea4f779943505b15b93c88bb4db8d97b346d',s);self.assertIn('4a48e5409f8ea6ac422c44d91b86fa0f8ae010ff',s)
 def test_symbol_gate_rejects_forbidden_and_accepts_stripped(self):
  os.environ['DYYY45_SOURCE_ROOT']=str(SOURCE);spec=importlib.util.spec_from_file_location('s33',HERE/'verify_symbols.py');m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
  self.assertEqual(m.nm_names(''),[]);self.assertEqual(m.export_names('Exports trie:\n'),[])
  with self.assertRaises(ValueError):m.nm_names('bad text with spaces')
  with self.assertRaises(ValueError):m.export_names('wrong format')
  self.assertTrue(m.BAD.search('_applyTopBarTransparency'));self.assertFalse(m.BAD.search('_objc_msgSend'))
 def test_pinned_host_tools_before_unchanged_tests(self):
  w=(ROOT/'.github/workflows/build-dyyy-joint45.yml').read_text()
  self.assertNotIn('brew install',w);self.assertNotIn('brew upgrade',w)
  section=w.split('      - name: Verify and prepare pinned Intel host package tools\n',1)[1]
  prep,remaining=section.split('      - name: Run exact 29 checker and both DEB regression suites\n',1)
  self.assertIn('test_host_tools.py',prep);self.assertIn('prepare_host_tools.py',prep)
  self.assertNotIn('test_verify_deb.py',prep)
  for command in ['ci/dyyy29/test_identity.py','ci/dyyy29/test_verify_deb.py','ci/dyyy29/test_pipeline.py','ci/dyyy45/test_identity.py','ci/dyyy45/test_verify_deb.py','ci/dyyy45/test_pipeline.py','ci/dyyy45/joint/test_protocol.py']:
   self.assertIn(command,remaining)
  self.assertIn('runs-on: macos-15-intel',w);self.assertIn('runs-on: ubuntu-latest',w)
 def test_host_tools_locked_and_not_executed_in_local_tests(self):
  spec=importlib.util.spec_from_file_location('host36',HERE/'prepare_host_tools.py');m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
  lock=m.load_lock();self.assertEqual([r['name'] for r in lock['bottles']],['dpkg','libmd','xz','gettext'])
  self.assertEqual(lock['host'],'macos-15-intel')
  self.assertIn('runtime_context();lock=load_lock()', (HERE/'prepare_host_tools.py').read_text())
 def test_real_helper_gate_before_build_after_identity(self):
  b=(HERE/'build.sh').read_text();gate='"$CI/joint/diagnostics/run.py"'
  self.assertEqual(b.count(gate),1);self.assertLess(b.index('"$CI/identity.py"'),b.index(gate));self.assertLess(b.index(gate),b.index('"$CI/prepare_dm.py"'));self.assertLess(b.index(gate),b.index('make package'))
  self.assertIn('--source "$ROOT/source45/debs/DYYY"',b);self.assertIn('set -euo pipefail',b)
  proto='"$CI/joint/diagnostics/test_runner.py"';self.assertEqual(b.count(proto),1);self.assertLess(b.index('"$CI/identity.py"'),b.index(proto));self.assertLess(b.index(proto),b.index(gate))
 def test_real_helper_no_host_substitution(self):
  d=(HERE/'joint/diagnostics/run.py').read_text()
  for flag in ('-fsyntax-only','-fobjc-arc','-fmodules','arm64e','iPhoneOS15.5.sdk','DYYY_LIVE_PREVIEW_DIAGNOSTICS=1','missing-import','late-import'):
   self.assertIn(flag,d)
  self.assertNotIn('platform.system() ==',d);self.assertNotIn('gnustep',d);self.assertNotIn('fobjc-runtime=gnustep',d)
  old=(HERE/'joint/layout/run.py').read_text();self.assertIn('ReadOverlay',old);self.assertIn('disabled_diagnostic_preamble',old)
 def test_native_carrier_gate_required_before_package(self):
  b=(HERE/'build.sh').read_text();gate='"$CI/carrier/run.py"';proto='"$CI/carrier/test_runner.py"'
  self.assertEqual(b.count(gate),2);self.assertEqual(b.count(proto),1)
  self.assertLess(b.index('"$CI/identity.py"'),b.index(proto));self.assertLess(b.index(proto),b.index(gate));self.assertLess(b.index('--check-result'),b.index('make package'))
  self.assertIn('--source-commit '+identity.BIND['source_commit'],b)
  self.assertIn('--source "$ROOT/source45" --output "$ROOT/test-evidence/carrier45"',b)
  self.assertNotIn('|| true',b);self.assertIn('set -euo pipefail',b)
 def test_carrier_gate_uses_frozen_real_inputs_not_rewritten_recorder(self):
  r=(HERE/'carrier/run.py').read_text()
  for token in ('DYYYCarrierEvidenceStore.c','store/store_tests.c','policy_tests.c','test_protocol.py','native_storage_executed','uikit_runtime_executed','source_before_after_exact'):
   self.assertIn(token,r)
  host=(HERE/'carrier/host_python.py').read_text()
  for token in ('test_disk_protocol.py','run_mutants.py','_DARWIN_C_SOURCE=1','-isysroot','Apple clang version','REAL_HOST_COMPILER_PINNED_TEST_SCRIPT_UNCHANGED'):
   self.assertIn(token,host)
  self.assertIn('-D_DARWIN_C_SOURCE=1',r);self.assertIn("'/usr/bin/sudo','-n'",r)
  self.assertIn("platform.system()=='Darwin'",r);self.assertNotIn('gnustep',r)
  for mode in ('diag','release'):self.assertIn(mode,r)
if __name__=='__main__':
 ap=argparse.ArgumentParser();ap.add_argument('--source',required=True);a,rest=ap.parse_known_args();SOURCE=pathlib.Path(a.source).resolve();unittest.main(argv=[sys.argv[0]]+rest,verbosity=2)
