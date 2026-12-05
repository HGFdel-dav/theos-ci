#!/usr/bin/env python3
"""Entry orchestration and preparation only; does not compile/run Foundation."""
from pathlib import Path
import unittest
from unittest.mock import patch
import test_local as portable
import test_service_runtime as service
S=Path(__file__).resolve().parents[1]
class Boundary(Exception):pass
class CapacityIntegrationTests(unittest.TestCase):
    def files(self):
        return {str(p.relative_to(S)):p.read_text() for p in S.rglob('*') if p.is_file() and p.suffix in ('.m','.h')}
    def test_approved_chain_includes_capacity(self):
        self.assertIn('logged PORTABLE.log python3 Tools/test_local.py',(S/'Tools/st_ci_build.sh').read_text())
        self.assertIn('python3 Tools/test_service_runtime.py --native',(S/'Tools/check_native.sh').read_text())
        self.assertIn('for source in Sources/*.m',(S/'Tools/check_target_sdk.sh').read_text())
        self.assertIn('swaptune_FILES = $(wildcard Sources/*.m)',(S/'Makefile').read_text())
        self.assertIn('test_capacity_core.py',portable.PORTABLE_SUITE)
        self.assertIn('test_capacity_writer.py',portable.PORTABLE_SUITE)
    def test_production_entry_dispatches_all_before_c_suite(self):
        calls=[]
        def record(cmd,expected=0):calls.append(Path(cmd[-1]).name);return {}
        with patch.object(portable,'run',side_effect=record),patch.object(portable.tempfile,'TemporaryDirectory',side_effect=Boundary):
            with self.assertRaises(Boundary):portable.execute()
        self.assertEqual(calls,['test_paths_input.py','test_budget.py',*portable.PORTABLE_SUITE])
    def test_child_failure_stops_at_exact_capacity_stage(self):
        for target in ('test_capacity_core.py','test_capacity_writer.py'):
            calls=[]
            def record(cmd,expected=0):
                name=Path(cmd[-1]).name;calls.append(name)
                if name==target:raise RuntimeError('injected capacity child failure')
                return {}
            with patch.object(portable,'run',side_effect=record):
                with self.assertRaisesRegex(RuntimeError,'injected capacity child failure'):portable.execute()
            self.assertEqual(calls[-1],target)
            self.assertNotIn('test_smooth_prefs.py',calls)
    def test_cancel_propagates_before_next_stage(self):
        calls=[]
        def record(cmd,expected=0):
            name=Path(cmd[-1]).name;calls.append(name)
            if name=='test_capacity_core.py':raise KeyboardInterrupt
            return {}
        with patch.object(portable,'run',side_effect=record):
            with self.assertRaises(KeyboardInterrupt):portable.execute()
        self.assertNotIn('test_capacity_writer.py',calls)
    def test_source_gate_rejects_wrong_writer_attempt(self):
        files=self.files();self.assertGreaterEqual(portable.source_gate(files),66)
        files['Sources/STKernel.m']=files['Sources/STKernel.m'].replace('result.submitted=true;','result.submitted=false;')
        with self.assertRaisesRegex(AssertionError,'capacity exact single writer'):portable.source_gate(files)
    def test_exact_missing_bracket_is_detected(self):
        text=(S/'Tools/test_service_runtime_native.m').read_text();service.check_delimiters(text,'current')
        old='isEqual:@"pending"], "capacity-durable-intent"'
        self.assertEqual(text.count(old),1)
        with self.assertRaisesRegex(AssertionError,'unbalanced'):
            service.check_delimiters(text.replace(old,'isEqual:@"pending", "capacity-durable-intent"'),'bad')
    def test_native_preparation_is_not_execution(self):
        report=service.source_check()
        self.assertEqual(report['Apple_executed'],0)
        self.assertGreaterEqual(report['scenarios_prepared'],44)
        self.assertGreaterEqual(report['negative_variants_prepared'],27)
        self.assertIn('STCapacity.m',[r['source'] for r in report['extraction_ranges']])
if __name__=='__main__':unittest.main(verbosity=2)
