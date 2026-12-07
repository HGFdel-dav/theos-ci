#!/usr/bin/env python3
"""Parser/driver tests only. Fake tools do not establish native timer behavior."""
import json, pathlib, sys, unittest
from unittest.mock import patch
sys.dont_write_bytecode=True
import driver

class DriverTests(unittest.TestCase):
    def test_success_exact_order_and_single_case(self):
        for labels in (['A'],['A','B']):
            text=''.join('PASS ['+x+']\n' for x in labels)+'NATIVE_RESULT cases=%d passed=%d failed=0 assertions=3\n'%(len(labels),len(labels))
            self.assertTrue(driver.parse_protocol(text,'',0,labels)['ok'])
    def test_missing_duplicate_misordered_extra_and_false_summary_refused(self):
        good='PASS [A]\nPASS [B]\nNATIVE_RESULT cases=2 passed=2 failed=0 assertions=4\n'
        for bad in (good.replace('PASS [A]\n',''),good.replace('PASS [A]\n','PASS [A]\nPASS [A]\n'),good.replace('PASS [A]\nPASS [B]','PASS [B]\nPASS [A]'),good+'EXTRA\n',good+good.splitlines()[-1]+'\n',good.replace('assertions=4','assertions=0'),good.replace('cases=2','cases=1'),good.replace('failed=0','failed=1'),good.replace('PASS [A]','FAIL [A] expected')):
            self.assertFalse(driver.parse_protocol(bad,'',0,['A','B'])['ok'],bad)
    def test_nonzero_and_stderr_failure_refused(self):
        text='PASS [A]\nNATIVE_RESULT cases=1 passed=1 failed=0 assertions=1\n'
        self.assertFalse(driver.parse_protocol(text,'',1,['A'])['ok'])
        self.assertFalse(driver.parse_protocol(text,'FAIL [A] late\n',0,['A'])['ok'])
    def test_real_behavior_failure_report_distinguished_from_build_error(self):
        result=driver.parse_protocol('FAIL [A] line1\nNATIVE_RESULT cases=1 passed=0 failed=1 assertions=2\n','',1,['A'])
        self.assertFalse(result['ok']); self.assertEqual(result['labels_failed'],['A']); self.assertEqual(result['assertions'],2)
    def test_linux_refuses_before_any_prepare_or_subprocess(self):
        with patch.object(sys,'argv',['driver','--require-native']),patch.object(driver.platform,'system',return_value='Linux'),patch.object(driver.shutil,'which',return_value=None),patch.object(driver.prep,'prepare',side_effect=AssertionError('must not prepare')),patch.object(driver.subprocess,'run',side_effect=AssertionError('must not run')):
            self.assertEqual(driver.main(),2)
    def test_cancel_is_not_transformed_into_success_or_retried(self):
        with patch.object(sys,'argv',['driver','--require-native']),patch.object(driver.platform,'system',return_value='Darwin'),patch.object(driver.shutil,'which',return_value='/fake/xcrun'),patch.object(driver.subprocess,'run',side_effect=KeyboardInterrupt) as run:
            with self.assertRaises(KeyboardInterrupt): driver.main()
            self.assertEqual(run.call_count,1)

if __name__=='__main__': unittest.main(verbosity=2)
