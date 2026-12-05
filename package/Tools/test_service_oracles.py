#!/usr/bin/env python3
"""Offline protocol and control-flow regressions; NO Apple compiler/execution."""
from pathlib import Path
from contextlib import ExitStack, redirect_stdout
from types import SimpleNamespace
from unittest.mock import patch
import io,json,os,re,signal,subprocess,unittest
import service_test_oracles as oracle
import test_service_runtime as service

CASES=re.findall(r'\{ "([a-z-]+)", test\w+ \}',service.FIXTURE.read_text())

def good(cases=('one',)):
    out=''.join('SERVICE_RUNTIME_CASE_'+kind+' '+case+'\n' for case in cases for kind in ('BEGIN','PASS'))
    out+='SERVICE_RUNTIME_PASS %d scenarios 100 assertions REAL_PRODUCTION_FAKE_EXTERNAL_IO\n'%len(cases)
    return SimpleNamespace(returncode=0,stdout=out,stderr='normal native diagnostic\n')

def bad(case='one',label='expected'):
    return SimpleNamespace(returncode=-signal.SIGABRT,stdout='SERVICE_RUNTIME_CASE_BEGIN '+case+'\n',stderr='SERVICE_RUNTIME_FAIL '+label+'\n')

class ResultTests(unittest.TestCase):
    def test_complete_and_isolated_good_results(self):
        self.assertEqual(oracle.require_good(good(CASES),CASES),100)
        for case in CASES:self.assertEqual(oracle.require_good(good([case]),[case]),100)
    def test_returncode_cannot_be_replaced_by_success_text(self):
        for code in [1,69,-signal.SIGABRT,-signal.SIGSEGV]:
            r=good();r.returncode=code
            with self.assertRaises(AssertionError):oracle.require_good(r,['one'])
    def test_all_cases_and_exact_order_are_required(self):
        for selected in [('one',),('two','one'),('one','one'),('one','two','extra')]:
            with self.assertRaises(AssertionError):oracle.require_good(good(selected),['one','two'])
    def test_missing_begin_or_pass_is_not_success(self):
        for removed in ['SERVICE_RUNTIME_CASE_BEGIN one\n','SERVICE_RUNTIME_CASE_PASS one\n']:
            r=good();r.stdout=r.stdout.replace(removed,'')
            with self.assertRaises(AssertionError):oracle.require_good(r,['one'])
    def test_totals_must_match_and_have_assertions(self):
        for total in ['','2 scenarios 100 assertions REAL_PRODUCTION_FAKE_EXTERNAL_IO','1 scenarios 0 assertions REAL_PRODUCTION_FAKE_EXTERNAL_IO','MOCK_NOT_NATIVE']:
            r=good();r.stdout=r.stdout.rsplit('SERVICE_RUNTIME_PASS ',1)[0]+'SERVICE_RUNTIME_PASS '+total+'\n'
            with self.assertRaises(AssertionError):oracle.require_good(r,['one'])
    def test_total_must_follow_all_case_events(self):
        for selected in [('one',), ('one','two'), tuple(CASES)]:
            original=good(selected);lines=original.stdout.splitlines();total=lines.pop()
            for index in range(len(lines)):
                r=good(selected);reordered=lines[:index]+[total]+lines[index:]
                r.stdout='\n'.join(reordered)+'\n'
                with self.assertRaises(AssertionError):oracle.require_good(r,selected)
            original.stdout='diagnostic before\n'+original.stdout+'diagnostic after\n'
            self.assertEqual(oracle.require_good(original,selected),100)
    def test_duplicate_or_failure_on_good_is_rejected(self):
        for stream,extra in [('stdout','SERVICE_RUNTIME_CASE_PASS one\n'),('stdout','SERVICE_RUNTIME_PASS 1 scenarios 100 assertions REAL_PRODUCTION_FAKE_EXTERNAL_IO\n'),('stderr','SERVICE_RUNTIME_FAIL expected\n')]:
            r=good();setattr(r,stream,getattr(r,stream)+extra)
            with self.assertRaises(AssertionError):oracle.require_good(r,['one'])
    def test_exact_mutant_for_every_configured_row(self):
        for name,old,new,case,label in service.MUTANTS:
            oracle.require_mutant(bad(case,label),case,label)
    def test_sigabrt_is_mandatory_not_any_failure(self):
        for code in [0,1,69,128+signal.SIGABRT,-signal.SIGSEGV,-signal.SIGTERM]:
            r=bad();r.returncode=code
            with self.assertRaises(AssertionError):oracle.require_mutant(r,'one','expected')
    def test_missing_wrong_or_multiple_labels_fail(self):
        for text in ['', 'SERVICE_RUNTIME_FAIL other\n','SERVICE_RUNTIME_FAIL expected\nSERVICE_RUNTIME_FAIL expected\n','SERVICE_RUNTIME_FAIL other\nSERVICE_RUNTIME_FAIL expected\n']:
            r=bad();r.stderr=text
            with self.assertRaises(AssertionError):oracle.require_mutant(r,'one','expected')
    def test_wrong_missing_or_duplicate_case_fails(self):
        for text in ['', 'SERVICE_RUNTIME_CASE_BEGIN other\n','SERVICE_RUNTIME_CASE_BEGIN one\nSERVICE_RUNTIME_CASE_BEGIN one\n']:
            r=bad();r.stdout=text
            with self.assertRaises(AssertionError):oracle.require_mutant(r,'one','expected')
    def test_bad_cannot_also_report_success(self):
        for extra in ['SERVICE_RUNTIME_CASE_PASS one\n','SERVICE_RUNTIME_PASS 1 scenarios 1 assertions REAL_PRODUCTION_FAKE_EXTERNAL_IO\n']:
            r=bad();r.stdout+=extra
            with self.assertRaises(AssertionError):oracle.require_mutant(r,'one','expected')
    def test_malformed_or_wrong_channel_protocol_fails(self):
        for make,verify in [(good,lambda r:oracle.require_good(r,['one'])),(bad,lambda r:oracle.require_mutant(r,'one','expected'))]:
            for stream,extra in [('stdout','SERVICE_RUNTIME_FAIL extra\n'),('stderr','SERVICE_RUNTIME_CASE_PASS one\n'),('stdout','SERVICE_RUNTIME_CASE_BEGIN\n')]:
                r=make();setattr(r,stream,getattr(r,stream)+extra)
                with self.assertRaises(AssertionError):verify(r)
    def test_0617_failure_is_not_relabelled_as_detection(self):
        r=bad('master-on','master-on-ok')
        with self.assertRaises(AssertionError):oracle.require_mutant(r,'master-on','master-on-restored')
        with self.assertRaises(AssertionError):oracle.require_mutant(r,'restore-dispatch','restore-dispatch-only-recorded-undo')
    def test_report_and_exception_details_are_bounded(self):
        r=bad();r.stdout=('SERVICE_RUNTIME_CASE_BEGIN '+'x'*10000+'\n')*100
        r.stderr='y'*50000+'\nSERVICE_RUNTIME_FAIL expected\n';out=io.StringIO()
        with redirect_stdout(out):oracle.report_result('test','mutant','one',r)
        self.assertLess(len(out.getvalue()),40000)
        data=json.loads(out.getvalue().split(' ',1)[1]);self.assertTrue(data['stdout']['truncated']);self.assertTrue(data['stderr']['truncated'])
        self.assertEqual(data['returncode'],-signal.SIGABRT)
        with self.assertRaises(AssertionError) as error:oracle.require_mutant(r,'one','expected')
        self.assertLess(len(str(error.exception)),5000)

class DriverTests(unittest.TestCase):
    def exercise(self,stage,behavior):
        calls=[];materialized=[]
        def fake_run(cmd,**kw):
            building=cmd[0]=='xcrun';name=Path(cmd[-1] if building else cmd[0]).name
            role='build' if building else ('control' if name=='good' and len(cmd)==2 else 'full' if name=='good' else 'mutant')
            calls.append((name,role));self.assertEqual(kw['timeout'],120 if building else 30)
            if (role==stage or (stage=='mutant-build' and building and name=='broken')):
                if behavior=='cancel':raise KeyboardInterrupt
                if behavior=='exit':raise SystemExit(7)
                if behavior=='timeout':raise subprocess.TimeoutExpired(cmd,kw['timeout'])
                if behavior=='oserror':raise OSError('injected before dispatch')
                if behavior=='build-error':raise subprocess.CalledProcessError(4,cmd)
                if behavior=='wrong-label':return bad('one','not-the-target')
                if behavior=='failed':return SimpleNamespace(returncode=69,stdout='',stderr='injected')
            if building:return SimpleNamespace(returncode=0,stdout='',stderr='')
            return bad('one','expected') if role=='mutant' else good()
        def materialize(*args):materialized.append(args[-1]);return Path('/mock/input.m')
        with ExitStack() as s:
            s.enter_context(patch.object(service.platform,'system',return_value='Darwin'))
            s.enter_context(patch.dict(os.environ,{'GITHUB_ACTIONS':'true'}))
            s.enter_context(patch.object(service.resource,'setrlimit'))
            s.enter_context(patch.object(service,'source_check',return_value={'scenario_names':['one']}))
            s.enter_context(patch.object(service,'MUTANTS',[('broken','old','new','one','expected'),('never-reached','a','b','one','expected')]))
            s.enter_context(patch.object(service,'materialize',side_effect=materialize))
            s.enter_context(patch.object(service.subprocess,'run',side_effect=fake_run))
            text=io.StringIO();s.enter_context(redirect_stdout(text))
            expected={'cancel':KeyboardInterrupt,'exit':SystemExit,'timeout':subprocess.TimeoutExpired,'oserror':OSError,'build-error':subprocess.CalledProcessError}.get(behavior,AssertionError)
            with self.assertRaises(expected):service.native()
            self.assertNotIn('SERVICE_RUNTIME_COMPLETE',text.getvalue())
            if behavior in ('failed','wrong-label'):self.assertIn('SERVICE_RUNTIME_RESULT',text.getvalue())
        self.assertTrue(all(name!='never-reached' for name,role in calls))
        if stage=='control':self.assertEqual(calls,[('good','build'),('good','full'),('good','control')]);self.assertEqual(len(materialized),1)
        elif stage=='mutant-build':self.assertEqual(calls[-1],('broken','build'));self.assertEqual(len(calls),4)
        elif stage=='mutant':self.assertEqual(calls[-1],('broken','mutant'));self.assertEqual(len(calls),5)
        elif stage=='full':self.assertEqual(len(calls),2)
    def test_control_failure_stops_before_mutant_build(self):self.exercise('control','failed')
    def test_control_cancel_and_system_exit_propagate(self):
        for mode in ('cancel','exit'):self.exercise('control',mode)
    def test_control_timeout_and_spawn_failure_propagate(self):
        for mode in ('timeout','oserror'):self.exercise('control',mode)
    def test_mutant_compile_errors_cancellation_timeout_stop(self):
        for mode in ('build-error','cancel','exit','timeout','oserror'):self.exercise('mutant-build',mode)
    def test_mutant_run_cancellation_timeout_stop(self):
        for mode in ('cancel','exit','timeout','oserror'):self.exercise('mutant',mode)
    def test_wrong_mutant_result_stops_and_is_recorded(self):
        for mode in ('wrong-label','failed'):self.exercise('mutant',mode)
    def test_failed_full_control_stops_before_any_mutant(self):self.exercise('full','failed')
    def test_full_case_list_is_required_not_any_pass_marker(self):
        with self.assertRaises(AssertionError):oracle.require_good(good(CASES[:-1]),CASES)

if __name__=='__main__':unittest.main(verbosity=2)
