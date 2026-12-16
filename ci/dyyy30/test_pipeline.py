"""Contract tests for the pinned 41.1.30 diagnostic build and evidence flow."""
import argparse,ast,hashlib,json,pathlib,subprocess,sys,unittest,os
HERE=pathlib.Path(__file__).resolve().parent;ROOT=HERE.parents[1]
sys.path.insert(0,str(HERE));import identity
SOURCE=None
class DiagnosticPipeline(unittest.TestCase):
 def test_exact_source_and_reversible_projection(self):
  r=identity.verify(SOURCE);self.assertEqual(r['status'],'EXACT_41_1_30_SOURCE_AND_LAYOUT_PROJECTION_PASS');self.assertEqual(r['files'],1400);self.assertEqual(len(r['changed']),8);self.assertEqual(r['projection']['DYYY.xm']['reversed_blocks'],8);self.assertEqual(r['projection']['DYYYFullscreenCoordinator.m']['reversed_blocks'],6)
 def test_build_is_two_scheme_no_install_and_bound_source(self):
  b=(HERE/'build.sh').read_text();self.assertIn('for scheme in roothide rootless;',b);self.assertIn("ARCHS='arm64 arm64e'",b);self.assertIn('INSTALL=0',b);self.assertNotIn('make install',b);self.assertIn('$ROOT/source30/debs/DYYY',b);self.assertIn('com.huami.dyyy_41.1.30_',b);self.assertIn('GITHUB_RUN_ATTEMPT',b)
 def test_workflow_is_single_push_branch_and_exact_source(self):
  w=(ROOT/'.github/workflows/build-dyyy-playbackdiag30.yml').read_text();self.assertNotIn('workflow_dispatch',w);self.assertIn('branches: [dyyy-deb-41.1.30-playback-diag-20261217]',w);self.assertEqual(w.count('ref: '+identity.BIND['source_commit']),2);self.assertIn('test "$GITHUB_RUN_ATTEMPT" = 1',w);self.assertIn('ci/dyyy30/test_core.py',w);self.assertIn('ci/dyyy30/run_lifecycle.py',w);self.assertIn('ci/dyyy29/regressions.py',w);self.assertIn('DYYY-41.1.30-apple-packages',w);self.assertIn('DYYY-41.1.30-linux-verification',w)
 def test_diagnostic_sampling_is_not_geometry_rewrite(self):
  r=identity.verify_projection(SOURCE);self.assertTrue(all(x['exact_baseline'] for x in r.values()))
  m=(SOURCE/'debs/DYYY/Makefile').read_text();self.assertEqual(m.count('DYYYPlaybackLayoutDiagnostic.m'),1)
  c=(SOURCE/'debs/DYYY/control').read_text();self.assertIn('Version: 41.1.30',c)
 def test_python_and_shell_syntax(self):
  for p in HERE.glob('*.py'):ast.parse(p.read_text(),filename=str(p))
  for p in ('build.sh','setup.sh','resolve_xcrun_tools.sh'):subprocess.run(['bash','-n',str(HERE/p)],check=True)
  y=(ROOT/'.github/workflows/build-dyyy-playbackdiag30.yml').read_text();self.assertIn('runs-on: macos-15-intel',y);self.assertIn('runs-on: ubuntu-latest',y)
if __name__=='__main__':
 ap=argparse.ArgumentParser();ap.add_argument('--source',required=True);a,rest=ap.parse_known_args();SOURCE=pathlib.Path(a.source).resolve();unittest.main(argv=[sys.argv[0]]+rest,verbosity=2)
