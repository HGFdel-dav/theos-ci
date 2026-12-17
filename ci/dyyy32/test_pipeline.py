"""Contract tests for the pinned 41.1.32 diagnostic build and evidence flow."""
import argparse,ast,hashlib,json,pathlib,subprocess,sys,unittest,os
HERE=pathlib.Path(__file__).resolve().parent;ROOT=HERE.parents[1]
sys.path.insert(0,str(HERE));import identity
SOURCE=None
class DiagnosticPipeline(unittest.TestCase):
 def test_exact_source_pin_and_scope(self):
  r=identity.verify(SOURCE);self.assertEqual(r['status'],'EXACT_41_1_32_SOURCE_PIN_PASS');self.assertEqual(r['files'],1400);self.assertEqual(len(r['changed']),7);self.assertEqual(set(r['changed']),set(identity.BIND['approved_paths']))
 def test_build_is_two_scheme_no_install_and_bound_source(self):
  b=(HERE/'build.sh').read_text();self.assertIn('for scheme in roothide rootless;',b);self.assertIn("ARCHS='arm64 arm64e'",b);self.assertIn('INSTALL=0',b);self.assertNotIn('make install',b);self.assertIn('$ROOT/source32/debs/DYYY',b);self.assertIn('com.huami.dyyy_41.1.32_',b);self.assertIn('GITHUB_RUN_ATTEMPT',b)
 def test_workflow_is_single_push_branch_and_exact_source(self):
  w=(ROOT/'.github/workflows/build-dyyy-playbackdiag32.yml').read_text();self.assertNotIn('workflow_dispatch',w);self.assertIn('branches: [dyyy-deb-41.1.32-678-probe-20261217]',w);self.assertEqual(w.count('ref: '+identity.BIND['source_commit']),2);self.assertIn('test "$GITHUB_RUN_ATTEMPT" = 1',w);self.assertIn('ci/dyyy32/test_core.py',w);self.assertIn('ci/dyyy32/run_lifecycle.py',w);self.assertIn('ci/dyyy29/regressions.py',w);self.assertIn('DYYY-41.1.32-apple-packages',w);self.assertIn('DYYY-41.1.32-linux-verification',w)
 def test_detail_probes_present_and_control_version(self):
  xm=(SOURCE/'debs/DYYY/DYYY.xm').read_text();self.assertEqual(xm.count('DYYYPlaybackDiagDetailSetFrame(self, frame);'),1);self.assertEqual(xm.count('DYYYPlaybackDiagBeginControllerRole(&diag, self, D30Relation);'),1);self.assertIn('D30DetailSnapshot',xm)
  co=(SOURCE/'debs/DYYY/DYYYFullscreenCoordinator.m').read_text();self.assertEqual(co.count('DYYYPlaybackDiagFlag(D30DetailRowReconciled);'),1)
  m=(SOURCE/'debs/DYYY/Makefile').read_text();self.assertEqual(m.count('DYYYPlaybackLayoutDiagnostic.m'),1)
  c=(SOURCE/'debs/DYYY/control').read_text();self.assertIn('Version: 41.1.32',c)
 def test_python_and_shell_syntax(self):
  for p in HERE.glob('*.py'):ast.parse(p.read_text(),filename=str(p))
  for p in ('build.sh','setup.sh','resolve_xcrun_tools.sh'):subprocess.run(['bash','-n',str(HERE/p)],check=True)
  y=(ROOT/'.github/workflows/build-dyyy-playbackdiag32.yml').read_text();self.assertIn('runs-on: macos-15-intel',y);self.assertIn('runs-on: ubuntu-latest',y)
class HostSyntaxCommands(unittest.TestCase):
    """Exercise the real driver, intercepting only the compiler subprocess.

    These tests verify arguments and exit handling. The separate workflow
    invocation of run_lifecycle.py must still run all three real syntax checks.
    """
    def invoke(self, host, exits=(0, 0, 0), digest=None):
        import contextlib, io, tempfile
        from unittest.mock import patch
        import run_lifecycle as driver
        src = SOURCE / 'debs/DYYY'
        bundle = '928cebb67224c6db3e0bd798f46e1fde94131cdd8f786936bc9e177940a9f355'
        commands = []
        def capture(cmd, **kwargs):
            i = len(commands)
            commands.append(cmd)
            return subprocess.CompletedProcess(cmd, exits[i], 'fixture %d\n' % i)
        with tempfile.TemporaryDirectory() as out, contextlib.ExitStack() as stack:
            argv = ['run_lifecycle.py', '--source', str(src), '--output', out,
                    '--expected-bundle-sha256', digest or bundle,
                    '--clang', 'test-cc', '--clangxx', 'test-cxx']
            err = stack.enter_context(contextlib.redirect_stderr(io.StringIO()))
            stack.enter_context(contextlib.redirect_stdout(io.StringIO()))
            stack.enter_context(patch.object(sys, 'argv', argv))
            stack.enter_context(patch.object(sys, 'platform', host))
            stack.enter_context(patch.object(driver, 'SOURCE', None))
            stack.enter_context(patch.object(driver, 'CHECKS', None))
            stack.enter_context(patch.object(driver.subprocess, 'run', capture))
            code = driver.main()
            results = list(pathlib.Path(out).glob('run-*/RESULT.json'))
            result = json.loads(results[0].read_bytes()) if results else None
            if commands:
                self.assertEqual(len(results), 1)
                self.assertEqual([c['command'] for c in result['compiles']], commands)
                self.assertEqual([c['exit_code'] for c in result['compiles']], list(exits))
                for i, c in enumerate(result['compiles']):
                    self.assertEqual((results[0].parent / c['log']).read_text(), 'fixture %d\n' % i)
            return code, commands, result, err.getvalue()

    def check_commands(self, host, runtime):
        code, commands, result, err = self.invoke(host)
        self.assertEqual(code, 0, err)
        self.assertEqual(result['status'], 'PASS_HOST_SYNTAX_AND_STATIC')
        self.assertFalse(result['machine_code_emitted'])
        self.assertFalse(result['runtime_tests_executed'])
        fake = HERE / 'fake'
        src = SOURCE / 'debs/DYYY'
        flags = ['-fsyntax-only', *runtime, '-fobjc-arc', '-fblocks',
                 '-Werror=return-type', '-Werror=implicit-function-declaration',
                 '-Wno-objc-root-class', '-DDYYY_PLAYBACK_DIAG_TEST=1',
                 '-include', str(fake / 'UIKit/UIKit.h'), '-I'+str(fake), '-I'+str(src)]
        self.assertEqual(commands, [
            ['test-cc', '-x', 'objective-c', *flags, str(src / 'DYYYPlaybackLayoutDiagnostic.m')],
            ['test-cc', '-x', 'objective-c', *flags, str(HERE / 'api_smoke.m')],
            ['test-cxx', '-x', 'objective-c++', *flags, str(HERE / 'api_smoke.mm')],
        ])

    def test_darwin_uses_default_runtime(self):
        self.check_commands('darwin', [])

    def test_linux_preserves_original_runtime(self):
        self.check_commands('linux', ['-fobjc-runtime=gnustep-2.0'])

    def test_unsupported_host_fails_before_launch(self):
        code, commands, _, err = self.invoke('unknown-host')
        self.assertEqual((code, commands), (2, []))
        self.assertIn('unsupported syntax host', err)

    def test_sha_mismatch_still_prevents_launch(self):
        code, commands, result, err = self.invoke('darwin', digest='0'*64)
        self.assertEqual((code, commands, result['status']), (2, [], 'NOT_RUN'))
        self.assertIn('SHA mismatch', err)

    def test_each_syntax_error_remains_fatal(self):
        for i in range(3):
            with self.subTest(failed_command=i):
                exits = [0, 0, 0]
                exits[i] = 1
                code, commands, result, _ = self.invoke('darwin', exits)
                self.assertEqual((code, len(commands), result['status']), (1, 3, 'FAIL'))

if __name__=='__main__':
 ap=argparse.ArgumentParser();ap.add_argument('--source',required=True);a,rest=ap.parse_known_args();SOURCE=pathlib.Path(a.source).resolve();unittest.main(argv=[sys.argv[0]]+rest,verbosity=2)
