"""Acceptance protocol tests ONLY: memory-only synthetic strings, never native receipts."""
import ast
import copy
import importlib.util
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('px_window_acceptance', ROOT/'tools/require_window_continuity.py')
gate = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gate)


class WindowContinuityReceipt(unittest.TestCase):
    def setUp(self):
        self.binding = {'commit': 'example', 'run': '1', 'attempt': '1', 'version': gate.VERSION,
                        'sha256': {'debs/ParallelX/Common/PXWindowMemory.m': 'sample'}}
        self.trace = ['adapter extraction: functions=60 classes=3 source_sha256=sample',
                      '+ /usr/bin/xcrun --sdk macosx clang -framework Foundation '
                      '-framework CoreGraphics -o /example/adapter']
        for case in gate.REQUIRED:
            self.trace += ['+ /example/adapter '+case, 'PASS '+case+' checks=2']
        self.out = '\n'.join(self.trace) + '\n'
        self.err = 'Ran 1 test in 0.001s\n\nOK\n'

    def test_driver_is_complete_and_independently_enumerated(self):
        tree = ast.parse((ROOT/gate.DRIVER).read_text())
        decl, = [n for n in tree.body if isinstance(n, ast.Assign) and
                 getattr(n.targets[0], 'id', None) == 'CASES']
        self.assertEqual(ast.literal_eval(decl.value), gate.REQUIRED)
        self.assertEqual(len(set(gate.REQUIRED)), 28)
        self.assertEqual(len([k for k in gate.REQUIRED if k.startswith('canvas_')]), 8)
        self.assertEqual(len([k for k in gate.REQUIRED if k.startswith('scene_')]), 9)
        hashes = gate.file_hashes()
        added = {'debs/ParallelX/Common/PXWindowSourceLayout.h',
                 'debs/ParallelX/tests/test_window_source_layout.py',
                 'debs/ParallelX/tests/window_source_layout_harness.c'}
        self.assertEqual(len(hashes), 23)
        self.assertTrue(added <= hashes.keys())
        self.assertEqual(len(hashes.keys() - added), 20)

    def test_complete_example_is_parseable(self):
        self.assertEqual(gate.parse_result(0, self.out, self.err, 'sample'), dict.fromkeys(gate.REQUIRED, 2))

    def test_each_omission_and_duplicate_is_rejected(self):
        for i, name in enumerate(gate.REQUIRED):
            j = 2+2*i
            for n in [0, 2]:
                broken = self.trace[:j] + self.trace[j:j+2]*n + self.trace[j+2:]
                with self.subTest(case=name, copies=n), self.assertRaises(ValueError):
                    gate.parse_result(0, '\n'.join(broken), self.err, 'sample')

    def test_skips_failures_empty_counts_and_syntax_only_are_rejected(self):
        for rc, out, err, src in [
                (1, self.out, self.err, 'sample'), (0, self.out, self.err+' (skipped=1)', 'sample'),
                (0, self.out, self.err.replace('1 test', '0 tests'), 'sample'),
                (0, self.out, self.err, 'different'), (0, '', self.err, 'sample'),
                (0, self.out.replace('checks=2', 'checks=0', 1), self.err, 'sample'),
                (0, self.out.replace('clang ', 'clang -fsyntax-only '), self.err, 'sample'),
                (0, self.out.replace('PASS queue ', 'PASS foreign '), self.err, 'sample'),
                (0, self.out.replace('+ /example/adapter queue\n', ''), self.err, 'sample')]:
            with self.assertRaises(ValueError):
                gate.parse_result(rc, out, err, src)

    def test_new_run_attempt_commit_version_or_source_cannot_reuse_result(self):
        record = dict(identity=self.binding, stdout=self.out, stderr=self.err, returncode=0,
                      checks=dict.fromkeys(gate.REQUIRED, 2))
        self.assertEqual(len(gate.validate(record, self.binding)), 28)
        for field in self.binding:
            wrong = copy.deepcopy(self.binding)
            wrong[field] = 'different'
            with self.subTest(field=field), self.assertRaises(ValueError):
                gate.validate(record, wrong)
        record['checks']['canvas_repair'] = 4
        with self.assertRaises(ValueError):
            gate.validate(record, self.binding)


if __name__ == '__main__':
    unittest.main()
