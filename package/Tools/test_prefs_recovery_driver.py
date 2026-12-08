#!/usr/bin/env python3
"""Offline preparation and fake native-driver regressions; no Foundation execution."""
from pathlib import Path
from contextlib import redirect_stdout
from unittest.mock import patch
import io,json,os,subprocess,tempfile,unittest
import test_prefs_recovery as m
class RecoveryDriver(unittest.TestCase):
    def test_legacy_number_fixture_has_independent_matching_inputs(self):
        # Source preparation contract, not an Objective-C/CFBoolean execution.
        # Fixed expectations deliberately do not derive counts from the fixture.
        fixture=m.FIXTURE.read_text()
        start='static void mixed(void) {';end='static void integers(void) {'
        self.assertEqual(fixture.count(start),1);self.assertEqual(fixture.count(end),1)
        self.assertEqual(fixture.count('"legacy-marker-strict-bool"'),1)
        mixed=fixture.split(start,1)[1].split(end,1)[0]
        compact=lambda text:''.join(text.split())
        journal='''NSDictionary *j=@{@"knobs":@{@"one":@{},@"two":@{}},@"protectionRecords":@[
            @{@"origin":@"stband-v1"},@{@"origin":@"stkeyboard-v1"},@{@"origin":@"stkeyboard-v1"}],
            @"capacity":@{@"state":@"pending"}};'''
        self.assertEqual(compact(mixed.split('NSMutableDictionary *r=R(j);',1)[0]),
                         compact(journal),'legacy-number-independent-journal-shape')
        self.assertEqual(mixed.count('r=R(j);'),3,'legacy-number-rebuild-sites')
        expected='''r[@"remainingKnobs"]=@2;r[@"remainingMainProtection"]=@1;
            r[@"remainingKeyboardProtection"]=@2;r[@"remainingCapacity"]=@YES;
            r[@"legacyUnbound"]=@1;Has(r,@"仍有参数 2 项","legacy-marker-strict-bool");
        }'''
        self.assertEqual(compact(mixed.rsplit('r=R(j);',1)[1]),compact(expected),
                         'legacy-number-normal-fixture-inputs')
    def test_real_fragments_and_no_fake_decoder(self):
        report=m.source_check();self.assertEqual(report['Apple'],0);self.assertEqual(report['groups'],8)
        main,files=m.render();body,line=m.recovery();self.assertEqual(files[main].count(body),1)
        self.assertIn('#line '+str(line)+' "Sources/Prefs/STPrefs.m"',files[main])
        strict=(m.S/'Sources/STPaths.h').read_text();a=strict.index(m.SPECS[0][1]);b=strict.index(m.SPECS[0][2],a)
        self.assertEqual(sum(s.count(strict[a:b]) for s in files.values()),1)
        self.assertIn('NS_ASSUME_NONNULL_BEGIN',files['SourceContext-0.inc'])
        self.assertNotIn('NS_ASSUME_NONNULL_BEGIN',files[main])
    def test_six_mutants_touch_only_exact_original_anchor(self):
        main,good=m.render()
        for name,a,b,case,label in m.MUTANTS:
            with self.subTest(name=name):
                badmain,bad=m.render((a,b));self.assertEqual(main,badmain)
                self.assertEqual(bad[main],good[main].replace(a,b,1))
                self.assertEqual(good['SourceContext-0.inc'],bad['SourceContext-0.inc'])
    def test_compile_negative_is_the_original_one_expression(self):
        main,good=m.render();_,bad=m.render(('if([journal count])','if(journal.count)'))
        self.assertEqual(bad[main],good[main].replace('if([journal count])','if(journal.count)',1))
    def test_materialized_bytes_match_prepared_inputs(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder=Path(tmp)/'fixture';primary=m.materialize(folder);main,files=m.render()
            self.assertEqual(primary.name,main);self.assertEqual({p.name:p.read_text() for p in folder.iterdir()},files)
            with self.assertRaises(FileExistsError):m.materialize(folder)
    def test_bad_or_ambiguous_mutation_refused(self):
        for change in (('absent','YES'),('NO','YES'),('if([journal count])','if([journal count])')):
            with self.assertRaises(AssertionError):m.render(change)
    def test_original_dot_and_removed_dictionary_guard_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp);(root/'Sources/Prefs').mkdir(parents=True)
            source=(m.S/'Sources/Prefs/STPrefs.m').read_text()
            for old,new in [('if([journal count])','if(journal.count)'),('if(![journal isKindOfClass:NSDictionary.class])','if(NO)')]:
                p=root/'Sources/Prefs/STPrefs.m';p.write_text(source.replace(old,new,1))
                with patch.object(m,'S',root),self.assertRaises(AssertionError):m.source_check()
    def test_bad_boundaries_and_scope_are_not_guessed(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp);(root/'Sources/Prefs').mkdir(parents=True);p=root/'Sources/Prefs/STPrefs.m'
            body,_=m.recovery()
            for text in [body,body+body+m.END,'NS_ASSUME_NONNULL_BEGIN\n'+body+m.END]:
                p.write_text(text)
                with patch.object(m,'S',root),self.assertRaises(AssertionError):m.recovery()
    def exercise(self,fail=None):
        calls=[];folders=[];labels={n:(c,l) for n,a,b,c,l in m.MUTANTS}
        def fake(argv,timeout,env=None):
            calls.append((argv,timeout));compile=argv[0]=='xcrun'
            folder=Path(argv[-1]).parent if compile else Path(argv[0]).parent
            folders.append(folder)
            self.assertTrue(folder.is_dir());name=folder.name
            if fail and name==fail[0] and compile==fail[1]:
                if isinstance(fail[2],BaseException):raise fail[2]
                return fail[2]
            result=dict(returncode=0,stdout='',stderr='',seconds=0)
            if compile:
                self.assertEqual(timeout,120);self.assertIn('-Werror=nonnull',argv)
                if name=='old-dot-syntax':result.update(returncode=1,stderr="error: property 'count' not found on object of type '__strong id'")
            else:
                self.assertEqual(timeout,30)
                if name in labels:
                    case,label=labels[name];self.assertEqual(argv[1:],[case])
                    result.update(returncode=73,stderr='PREFS_RECOVERY_FAIL '+label+'\n')
                else:result['stdout']='PREFS_RECOVERY_PASS 8 groups 100 checks REAL_EXTRACTED_FOUNDATION_NOT_UI_OR_DEVICE\n'
            return result
        try:
            with patch.object(m,'execute',side_effect=fake),redirect_stdout(io.StringIO()):r=m.run_native()
        finally:
            self.assertTrue(all(not p.exists() for p in folders),'owned temporary fixture directories removed')
            self.calls=calls
        return r
    def test_driver_success_calls_every_variant_once(self):
        r=self.exercise();self.assertEqual(len(r['rows']),9);self.assertEqual(len(self.calls),17)
        self.assertEqual(r['rows'][-1]['name'],'old-dot-syntax');self.assertIsNone(r['rows'][-1]['run'])
    def test_compile_failure_is_not_mutant_success_and_stops(self):
        with self.assertRaisesRegex(AssertionError,'build-failure-not-negative-success'):
            self.exercise(('skip-count',True,dict(returncode=1,stdout='',stderr='bad compile',seconds=0)))
        self.assertEqual(len(self.calls),5)
    def test_runtime_failure_wrong_label_or_missing_pass_stops(self):
        cases=[('good-O0',False,dict(returncode=0,stdout='',stderr='',seconds=0)),
               ('skip-count',False,dict(returncode=73,stdout='',stderr='PREFS_RECOVERY_FAIL wrong\n',seconds=0))]
        for c in cases:
            with self.subTest(name=c[0]),self.assertRaises(AssertionError):self.exercise(c)
    def test_timeout_and_cancellation_propagate_without_next_variant(self):
        for failure in (AssertionError('timeout-not-success'),KeyboardInterrupt()):
            with self.subTest(kind=type(failure).__name__),self.assertRaises(type(failure)):
                self.exercise(('good-O0',True,failure))
            self.assertEqual(len(self.calls),1)
    def test_old_compile_false_success_and_wrong_error_refused(self):
        for code,err in [(0,''),(1,'other compiler error')]:
            with self.subTest(code=code),self.assertRaisesRegex(AssertionError,'old-type-error-not-reproduced'):
                self.exercise(('old-dot-syntax',True,dict(returncode=code,stdout='',stderr=err,seconds=0)))
    def test_native_refusal_before_any_prepare_or_compiler(self):
        with patch.object(m.platform,'system',return_value='Linux'),patch.object(m,'run_native',side_effect=AssertionError('called')),redirect_stdout(io.StringIO()):
            self.assertEqual(m.main(['--native']),2)
        with patch.object(m.platform,'system',return_value='Darwin'),patch.dict(os.environ,{},clear=True),patch.object(m,'run_native',side_effect=AssertionError('called')),redirect_stdout(io.StringIO()):
            self.assertEqual(m.main(['--native']),2)
    def test_default_prepares_without_dispatch(self):
        with patch.object(m,'execute',side_effect=AssertionError('compiler called')),redirect_stdout(io.StringIO()):self.assertEqual(m.main([]),0)
if __name__=='__main__':unittest.main(verbosity=2)
