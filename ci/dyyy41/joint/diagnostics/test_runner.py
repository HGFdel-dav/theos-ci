"""Offline protocol tests, NOT proof of Apple compiler execution."""
import argparse
import importlib.util
import json
import pathlib
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

HERE = pathlib.Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location('real_helper_probe', HERE / 'run.py')
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
SOURCE = None

class Protocol(unittest.TestCase):
    def setUp(self):
        self.data = (SOURCE / 'DYYYFullscreenCoordinator.m').read_bytes()
        self.variants = m.units(self.data)

    def test_fixed_is_continuous_product_prefix(self):
        self.assertTrue(self.data.startswith(self.variants['fixed']))
        self.assertEqual(list(self.variants), ['fixed', 'late-import', 'missing-import'])
        self.assertEqual(len(m.FUNCTIONS), 7)

    def test_late_negative_restores_exact_old_order(self):
        fixed = self.variants['fixed']
        late = self.variants['late-import']
        self.assertEqual(late.replace(m.RUNTIME, b''), fixed.replace(m.RUNTIME, b''))
        self.assertGreater(late.index(m.RUNTIME), late.index(b'static void DYYYLP41Mark'))
        self.assertIn(b'#endif\n\n#import <objc/runtime.h>\n#import <math.h>', late)

    def test_missing_negative_removes_only_runtime_import(self):
        self.assertEqual(self.variants['missing-import'], self.variants['fixed'][len(m.RUNTIME):])
        self.assertNotIn(m.RUNTIME, self.variants['missing-import'])

    def test_all_boundary_tampering_rejected(self):
        changes = [self.data.replace(m.ANCHOR, b'\n@protocol Wrong\n'),
                   self.data + m.ANCHOR, self.data.replace(m.GATE, b'#if 0\n'),
                   self.data.replace(m.RUNTIME, b''), m.RUNTIME + self.data,
                   self.data.replace(b'DYYYLP41Save(DYYYLP41Batch sample)', b'DYYYLP41Gone(DYYYLP41Batch sample)'),
                   self.data.replace(b'object_getClass(view)', b'other(view)'),
                   self.data.replace(b'live-preview-41-diagnostic-1', b'wrong-marker'),
                   self.data.replace(b'#define DYYYLP41End() do {} while (0)', b'// missing disabled macro')]
        for i, data in enumerate(changes):
            with self.subTest(i=i), self.assertRaises(ValueError):
                m.units(data)
        with self.assertRaises(ValueError):
            m.units(self.variants['late-import'] + m.ANCHOR)

    def test_compiler_arguments_keep_real_helper_enabled(self):
        ctx = {'compiler': '/Apple/clang', 'sdk': '/theos/sdks/iPhoneOS15.5.sdk', 'theos': '/theos'}
        for arch in ('arm64', 'arm64e'):
            cmd = m.command(ctx, SOURCE, HERE / 'fixed.m', HERE / 'cache', arch)
            for flag in ('-fsyntax-only', '-fobjc-arc', '-fblocks', '-fmodules', '-ferror-limit=0',
                         '-DDYYY_LIVE_PREVIEW_DIAGNOSTICS=1', arch + '-apple-ios14.0'):
                self.assertIn(flag, cmd)
            self.assertIn(str(SOURCE / 'DYYYRelease.h'), cmd)
            self.assertNotIn('-c', cmd)
            self.assertNotIn('-o', cmd)

    def test_declaration_diagnostics_require_all_three_symbols(self):
        text = '\n'.join("probe.m:2: error: call to undeclared function '" + s + "'" for s in m.SYMBOLS)
        self.assertTrue(m.classify('late-import', 1, text))
        self.assertTrue(m.classify('missing-import', 1, text))
        for symbol in m.SYMBOLS:
            self.assertFalse(m.classify('late-import', 1, '\n'.join(x for x in text.splitlines() if symbol not in x)))
        for rc, value in [(0, text), (-9, text), (1, 'error: UIKit missing'),
                          (1, text + '\nerror: SDK broken'), (1, ''), (1, 'error: timeout')]:
            self.assertFalse(m.classify('late-import', rc, value))
        self.assertTrue(m.classify('fixed', 0, 'warning: unused'))
        self.assertFalse(m.classify('fixed', 1, text))
        self.assertFalse(m.classify('fixed', 0, text))

    def test_saved_real_failure_has_exact_nine_declaration_errors(self):
        data = (HERE / 'fixtures/failed41-make.log').read_bytes()
        self.assertEqual(m.sha(data), '4e16da46e1c423900e7d5fe6c245353bea3ad73ce78b79e7acdab088d5bb3c5b')
        text = data.decode()
        self.assertEqual(text.count('error:'), 9)
        self.assertTrue(m.classify('late-import', 1, text))
        self.assertTrue(m.classify('missing-import', 1, text))

    def test_review_mixed_error_and_similar_name_regressions(self):
        text = '\n'.join("p.m:2:4: error: call to undeclared function '" + s + "'" for s in m.SYMBOLS)
        extra = ["p.m:3:1: error: redefinition of 'object_getClass'",
                 "p.m:3:1: error: too few arguments to function call 'object_getClass'",
                 "SDK/object_getClass.h:1:1: fatal error: 'UnrelatedSDKHeader.h' file not found",
                 "SDK/object_getClass.h:1:1: error: header unavailable",
                 "p.m:4:2: error: call to undeclared function 'class_getNameNotTheRuntime'"]
        for line in extra:
            with self.subTest(line=line):
                self.assertFalse(m.classify('late-import', 1, text + '\n' + line))
        self.assertFalse(m.classify('late-import', 1, text.replace("object_getClass'", "object_getClassNotTheRuntime'")))
        self.assertFalse(m.classify('unknown', 1, text))

    def test_abnormal_exits_and_crash_markers_never_pass(self):
        text = '\n'.join("p.m:2:4: error: call to undeclared function '" + s + "'" for s in m.SYMBOLS)
        for rc in (-11, -9, 0, 2, 134, 139, 254):
            self.assertFalse(m.classify('late-import', rc, text))
        for marker in ('PLEASE submit a bug report', 'Stack dump:', 'LLVM ERROR: broken',
                       'Segmentation fault', 'std::bad_alloc', 'out of memory',
                       'clang: error: clang frontend command failed', 'Assertion x failed'):
            with self.subTest(marker=marker):
                self.assertFalse(m.classify('late-import', 1, text + '\n' + marker))
                self.assertFalse(m.classify('fixed', 0, marker))

    def test_conflicting_types_require_prior_primary_error(self):
        body = []
        for symbol in m.SYMBOLS:
            body += ["p.m:2:3: error: call to undeclared function '" + symbol + "'",
                     "p.m:2:3: error: conflicting types for '" + symbol + "'"]
        self.assertTrue(m.classify('late-import', 1, '\n'.join(body)))
        body = body[1:2] + body[:1] + body[2:]
        self.assertFalse(m.classify('late-import', 1, '\n'.join(body)))

    def test_non_apple_host_stops_before_tool_resolution(self):
        with mock.patch.object(m.platform, 'system', return_value='Linux'), \
             mock.patch.object(m.subprocess, 'check_output', side_effect=AssertionError('must not run compiler')):
            with self.assertRaisesRegex(RuntimeError, 'Darwin'):
                m.context()

    def test_missing_theos_never_uses_another_sdk(self):
        with mock.patch.object(m.platform, 'system', return_value='Darwin'), \
             mock.patch.dict(m.os.environ, {}, clear=True):
            with self.assertRaisesRegex(RuntimeError, 'THEOS'):
                m.context()

    def test_mocked_matrix_receipts_not_native_proof(self):
        text = '\n'.join("p.m:2: error: call to undeclared function '" + s + "'" for s in m.SYMBOLS)
        ctx = {'compiler': '/mock/Apple/clang', 'sdk': '/mock/iPhoneOS15.5.sdk', 'theos': '/mock'}
        for failing in (None, 'false-green-negative', 'bad-positive', 'timeout',
                        'mixed-error', 'similar-name', 'crash-marker', 'abnormal139'):
            with self.subTest(failing=failing), tempfile.TemporaryDirectory() as tmp:
                out = pathlib.Path(tmp) / 'probe'
                calls = []
                def fake(cmd, stdout, **kwargs):
                    case = pathlib.Path(cmd[-1]).stem
                    calls.append((cmd[cmd.index('-target') + 1], case))
                    if failing == 'timeout':
                        raise subprocess.TimeoutExpired(cmd, 180)
                    rc = 0 if case == 'fixed' else 1
                    if failing == 'false-green-negative' and case != 'fixed':
                        rc = 0
                    if failing == 'bad-positive' and case == 'fixed':
                        rc = 1
                    value = text if rc else ''
                    if case != 'fixed':
                        if failing == 'mixed-error':
                            value += "\nSDK/object_getClass.h:1:1: fatal error: 'Other.h' file not found"
                        elif failing == 'similar-name':
                            value = value.replace("object_getClass'", "object_getClassNotTheRuntime'")
                        elif failing == 'crash-marker':
                            value += '\nStack dump:'
                        elif failing == 'abnormal139':
                            rc = 139
                    stdout.write(value.encode())
                    return subprocess.CompletedProcess(cmd, rc)
                with mock.patch.object(m, 'context', return_value=ctx), \
                     mock.patch.object(m.subprocess, 'run', side_effect=fake):
                    rc = m.main(['--source', str(SOURCE), '--output', str(out)])
                report = json.loads((out / 'RESULT.json').read_bytes())
                self.assertFalse(report['helper_runtime_executed'])
                self.assertTrue(report['syntax_only'])
                if failing is None:
                    self.assertEqual(rc, 0)
                    self.assertEqual(len(calls), 6)
                    self.assertEqual(len(report['rows']), 6)
                    self.assertTrue(all(c['expected_result_observed'] for c in report['rows']))
                else:
                    self.assertNotEqual(rc, 0)
                    self.assertEqual(report['status'], 'FAILED')

    def test_missing_source_still_records_failure(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = pathlib.Path(tmp) / 'probe'
            rc = m.main(['--source', str(pathlib.Path(tmp) / 'missing'), '--output', str(out)])
            report = json.loads((out / 'RESULT.json').read_bytes())
            self.assertEqual(rc, 1); self.assertFalse(report['apple_compiler_executed'])
            self.assertEqual(report['status'], 'FAILED_SOURCE_CHANGED_OR_MISSING')

    def test_compiler_spawn_failure_not_native_execution(self):
        ctx = {'compiler': '/missing/clang', 'sdk': '/mock/iPhoneOS15.5.sdk', 'theos': '/mock'}
        with tempfile.TemporaryDirectory() as tmp, mock.patch.object(m, 'context', return_value=ctx), \
             mock.patch.object(m.subprocess, 'run', side_effect=FileNotFoundError('clang missing')):
            out = pathlib.Path(tmp) / 'probe'
            self.assertEqual(m.main(['--source', str(SOURCE), '--output', str(out)]), 1)
            report = json.loads((out / 'RESULT.json').read_bytes())
            self.assertFalse(report['apple_compiler_executed']); self.assertEqual(report['rows'], [])

    @unittest.skipIf(sys.platform == 'darwin', 'real non-Apple refusal is Linux-only')
    def test_real_cli_refuses_local_compiler_without_apple(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = pathlib.Path(tmp) / 'probe'
            p = subprocess.run([sys.executable, '-B', '-S', str(HERE / 'run.py'),
                                '--source', str(SOURCE), '--output', str(out)], capture_output=True)
            self.assertEqual(p.returncode, 3)
            r = json.loads((out / 'RESULT.json').read_bytes())
            self.assertEqual(r['status'], 'BLOCKED_NATIVE_ENVIRONMENT_NOTRUN')
            self.assertFalse(r['apple_compiler_executed'])
            self.assertFalse(r['helper_runtime_executed'])
            self.assertEqual(r['rows'], [])

    def test_optimized_cli_is_rejected(self):
        p = subprocess.run([sys.executable, '-O', '-B', '-S', str(HERE / 'run.py'), '--help'], capture_output=True)
        self.assertNotEqual(p.returncode, 0)

if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--source', required=True)
    args, rest = parser.parse_known_args()
    SOURCE = pathlib.Path(args.source).resolve()
    unittest.main(argv=[sys.argv[0]] + rest, verbosity=2)
