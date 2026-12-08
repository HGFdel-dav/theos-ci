#!/usr/bin/env python3
"""Offline assembly/driver regressions. NO Foundation or native compiler execution."""
from pathlib import Path
from contextlib import ExitStack,redirect_stdout
from types import SimpleNamespace
from unittest.mock import patch
import io,json,os,re,signal,subprocess,tempfile,unittest
import native_context as context
import test_runtime_contracts as runtime
import test_service_runtime as service
ROOT=Path(__file__).resolve().parents[1]

# Deliberately narrow: these fixtures have a direct, unconditional import preamble.
# This is an offline regression contract, NOT a C preprocessor/compiler substitute.
REQUIRED_FIXTURE_HEADERS={
    'test_runtime_contracts.m':('STBootSessionCore.h','STPaths.h','STPolicy.h','STBand.h','STBandCore.h',
                               'STBandPathCore.h','STSmoothCore.h','STCapacity.h'),
    'test_service_runtime_native.m':('STBootSessionCore.h','STPaths.h','STPolicy.h','STProbe.h','STMutations.h',
        'STRuntime.h','STBand.h','STBandCore.h','STLocalRepairCore.h','STBandPathCore.h',
        'STSmoothCore.h','STCapacity.h','STLocate.h','STKernel.h'),
    'test_compat0620_native.m':('STKernel.h','STSafetyCore.h','STBandPathCore.h'),
}


def require_direct_fixture_headers(text,required):
    # Stop at the first declaration or unreviewed directive. A later string,
    # commented import or #if-hidden import cannot satisfy this fixed preamble.
    token=re.compile(r'\s+|//[^\n]*(?:\n|$)|/\*.*?\*/|'
        r'#[ \t]*(?:import|include)[ \t]+(?:"(?P<quoted>[^"\n]+)"|<[^>\n]+>)'
        r'[ \t]*(?:\n|$)',re.S)
    position=0;seen=[]
    while position<len(text):
        match=token.match(text,position)
        if not match:break
        if match.group('quoted') is not None:seen.append(match.group('quoted'))
        position=match.end()
    for name in required:
        if seen.count(name)!=1:
            raise AssertionError('fixture direct dependency missing/duplicate: '+name)
    return tuple(seen)


def inputs(kind):
    if kind=='runtime':return runtime.SPECS,runtime.FIXTURE,runtime.MARKER
    return service.specs(),service.FIXTURE,'#include "ServiceRuntime.inc"'


class RuntimeExtractionBoundaryTests(unittest.TestCase):
    """Pin the writer itself, independently of the driver's end-marker choice."""
    def broad_specs(self):
        return [(name,start,'@interface STPathsSource' if start.startswith('BOOL STPathsWriteDataAtomic(') else end)
                for name,start,end in runtime.SPECS]

    def test_writer_is_the_exact_complete_production_function(self):
        text=(ROOT/'Sources/STPaths.h').read_text()
        start=text.index('BOOL STPathsWriteDataAtomic(NSData *data, NSString *leaf, NSError **error) {')
        # In this reviewed function only the function-closing brace is unindented.
        # This independent oracle deliberately does not use runtime.SPECS's end.
        end=text.index('\n}\n',start)+len('\n}\n')
        wanted=text[start:end]
        rows=context.pieces(ROOT,runtime.SPECS)
        writer=[r for r in rows if r['start'].startswith('BOOL STPathsWriteDataAtomic(')]
        self.assertEqual(len(writer),1)
        self.assertEqual(writer[0]['body'].strip(),wanted.strip())
        main,files=context.render(ROOT,runtime.FIXTURE,runtime.MARKER,runtime.SPECS)
        self.assertEqual(sum(v.count(wanted) for v in files.values()),1)
        self.assertEqual(writer[0]['source_line'],text[:start].count('\n')+1)
        for name in ['STPathsReadDiagnostic','STPathsUpdateDiagnostic','STPathsOpenDirectory','stpMobile','stpGroup']:
            self.assertNotIn(name,writer[0]['body'])
            self.assertNotIn(name,runtime.FIXTURE.read_text())
        self.assertNotIn('#define ST_PATHS_IMPLEMENTATION',runtime.FIXTURE.read_text())
        self.assertIn('STPathsEndWrite(dir, lock);',wanted)
        self.assertIn('CFNotificationCenterPostNotification',wanted)

    def test_old_broad_boundary_reproduces_missing_dependencies_and_is_rejected(self):
        broad=self.broad_specs()
        self.assertNotEqual(broad,runtime.SPECS)
        code,_=context.extract(ROOT,broad)
        for name in ['STPathsReadDiagnostic','STPathsUpdateDiagnostic','STPathsOpenDirectory','stpMobile','stpGroup']:
            self.assertIn(name,code)
        self.assertNotIn('static int STPathsOpenDirectory(',code)
        self.assertNotIn('static uid_t stpMobile;',code)
        self.assertNotIn('static gid_t stpGroup;',code)
        with patch.object(runtime,'SPECS',broad):
            with self.assertRaisesRegex(AssertionError,'unrelated diagnostic storage'):
                runtime.source_check()

    def test_removing_the_real_writer_cannot_make_source_preparation_pass(self):
        missing=[r for r in runtime.SPECS if not r[1].startswith('BOOL STPathsWriteDataAtomic(')]
        self.assertEqual(len(missing),len(runtime.SPECS)-1)
        with patch.object(runtime,'SPECS',missing):
            with self.assertRaisesRegex(AssertionError,'complete production writer'):
                runtime.source_check()

    def test_invalid_extraction_stops_before_materialization_or_compiler(self):
        with patch.object(runtime,'SPECS',self.broad_specs()),patch.object(runtime.platform,'system',return_value='Darwin'),patch.dict(os.environ,{'GITHUB_ACTIONS':'true'}),patch.object(runtime,'materialize') as materialize,patch.object(runtime.subprocess,'run') as run,patch.object(runtime.resource,'setrlimit') as limits:
            with self.assertRaisesRegex(AssertionError,'unrelated diagnostic storage'):
                runtime.native()
            materialize.assert_not_called();run.assert_not_called();limits.assert_not_called()

    def test_adjacent_service_extraction_excludes_private_diagnostic_storage(self):
        code,_=service.production()
        for declaration in ['NSDictionary * _Nullable STPathsReadDiagnostic(',
                            'BOOL STPathsUpdateDiagnostic(',
                            'static int STPathsOpenDirectory(',
                            'static uid_t stpMobile;', 'static gid_t stpGroup;']:
            self.assertNotIn(declaration,code)
        report=service.source_check()
        self.assertEqual(report['scenarios_prepared'],73)
        self.assertEqual(report['negative_variants_prepared'],38)
        self.assertEqual(report['Apple_executed'],0)


class AssemblyTests(unittest.TestCase):
    def test_direct_dependencies_in_runtime_service_and_compat_fixtures(self):
        for name,required in REQUIRED_FIXTURE_HEADERS.items():
            with self.subTest(fixture=name):
                require_direct_fixture_headers((ROOT/'Tools'/name).read_text(),required)
                for header in required:self.assertTrue((ROOT/'Sources'/header).is_file(),header)

    def test_missing_header_is_rejected_for_every_adjacent_dependency(self):
        for name,required in REQUIRED_FIXTURE_HEADERS.items():
            text=(ROOT/'Tools'/name).read_text()
            for header in required:
                with self.subTest(fixture=name,header=header):
                    line='#import "'+header+'"\n';self.assertEqual(text.count(line),1)
                    with self.assertRaisesRegex(AssertionError,re.escape(header)):
                        require_direct_fixture_headers(text.replace(line,'',1),required)

    def test_disabled_commented_duplicate_and_late_path_imports_cannot_pass(self):
        line='#import "STBandPathCore.h"\n'
        for name,required in REQUIRED_FIXTURE_HEADERS.items():
            text=(ROOT/'Tools'/name).read_text();self.assertEqual(text.count(line),1)
            variants=[text.replace(line,'// '+line,1),
                      text.replace(line,'/*\n'+line+'*/\n',1),
                      text.replace(line,'#if 0\n'+line+'#endif\n',1),
                      text.replace(line,'#ifdef UNKNOWN_FIXTURE_CONDITION\n'+line+'#endif\n',1),
                      text.replace(line,line+line,1),
                      text.replace(line,'',1)+'\n'+line]
            for index,bad in enumerate(variants):
                with self.subTest(fixture=name,variant=index):
                    with self.assertRaisesRegex(AssertionError,'fixture direct dependency'):
                        require_direct_fixture_headers(bad,required)
        require_direct_fixture_headers('// heading\n/* #if ignored */\n'+line,('STBandPathCore.h',))
        with self.assertRaisesRegex(AssertionError,'fixture direct dependency'):
            require_direct_fixture_headers('const char *fake="header follows";\n'+line,('STBandPathCore.h',))

    def test_real_path_header_precedes_unmodified_extracted_adapter(self):
        original=(ROOT/'Sources/STBand.m').read_text()
        begin=original.index('static BOOL STBandMainPath(');end=original.index('static NSDictionary *STBandInfo(',begin)
        body=original[begin:end]
        self.assertIn('#import "STBandPathCore.h"',original[:begin])
        self.assertIn('return STBPClassify(path.UTF8String)==STBPMain;',body)
        for kind in ['runtime','service']:
            specs,fixture,marker=inputs(kind);main,files=context.render(ROOT,fixture,marker,specs)
            text=files[main];self.assertEqual(text.count(body),1)
            self.assertLess(text.index('#import "STBandPathCore.h"'),text.index(body))
            self.assertNotRegex(fixture.read_text(),r'\bSTBPClassify\s*\(')
            self.assertNotRegex(fixture.read_text(),r'\bSTBPMain\b')

    def test_header_fragments_keep_the_original_scoped_context(self):
        for kind,expected in [('runtime',4),('service',3)]:
            specs,fixture,marker=inputs(kind);rows=context.pieces(ROOT,specs)
            main,files=context.render(ROOT,fixture,marker,specs)
            self.assertEqual(len(files),expected+1)
            self.assertTrue(main.endswith('.m'))
            self.assertNotIn('NS_ASSUME_NONNULL_BEGIN',files[main])
            for index,row in enumerate(rows):
                if row['source'].endswith('.h'):
                    name='SourceContext-'+str(index)+'.inc';text=files[name]
                    if row['source']=='STBootIdentity.h':
                        self.assertFalse(row['assume_nonnull'])
                        self.assertNotIn('NS_ASSUME_NONNULL_',text)
                    else:
                        self.assertEqual(row['source'],'STPaths.h')
                        self.assertTrue(row['assume_nonnull'])
                        self.assertTrue(text.startswith('NS_ASSUME_NONNULL_BEGIN\n'))
                        self.assertTrue(text.endswith('NS_ASSUME_NONNULL_END\n'))
                    self.assertEqual(text.count(row['body']),1)
                    self.assertEqual(files[main].count('#include "'+name+'"'),1)

    def test_implementation_fragments_are_primary_file_not_included(self):
        for kind in ['runtime','service']:
            specs,fixture,marker=inputs(kind);main,files=context.render(ROOT,fixture,marker,specs)
            for row in context.pieces(ROOT,specs):
                if row['source'].endswith('.m'):
                    self.assertFalse(row['assume_nonnull'])
                    self.assertEqual(files[main].count(row['body']),1)
                    self.assertTrue(all(row['body'] not in data for name,data in files.items() if name!=main))
                    self.assertIn('#line '+str(row['source_line'])+' "Sources/'+row['source']+'"',files[main])

    def test_every_extracted_byte_and_source_line_matches_original(self):
        for kind in ['runtime','service']:
            specs,_,_=inputs(kind)
            for row in context.pieces(ROOT,specs):
                raw=(ROOT/'Sources'/row['source']).read_text();start=raw.index(row['start'])
                end=raw.index(row['end'],start+len(row['start'])) if row['end'] else len(raw)
                self.assertEqual(row['body'],raw[start:end]);self.assertEqual(row['source_line'],raw[:start].count('\n')+1)

    def test_fixture_pre_and_post_bytes_unchanged(self):
        for kind in ['runtime','service']:
            specs,fixture,marker=inputs(kind);raw=fixture.read_text();before,after=raw.split(marker)
            main,files=context.render(ROOT,fixture,marker,specs)
            self.assertTrue(files[main].startswith(before));self.assertTrue(files[main].endswith(after));self.assertNotIn(marker,files[main])

    def test_all_mutants_change_only_the_exact_anchor(self):
        for kind,mutants in [('runtime',runtime.MUTANTS),('service',service.MUTANTS)]:
            specs,fixture,marker=inputs(kind);main,good=context.render(ROOT,fixture,marker,specs)
            for row in mutants:
                _,old,new,*_=row;badmain,bad=context.render(ROOT,fixture,marker,specs,(old,new))
                self.assertEqual(main,badmain);self.assertEqual(set(good),set(bad))
                touched=[name for name in good if good[name]!=bad[name]];self.assertEqual(len(touched),1)
                name=touched[0];self.assertEqual(good[name].count(old),1);self.assertEqual(bad[name],good[name].replace(old,new,1))

    def test_capacity_decoder_is_real_and_precedes_journal(self):
        specs,fixture,marker=inputs('runtime');main,files=context.render(ROOT,fixture,marker,specs);text=files[main]
        self.assertIn('#import "STCapacity.h"',text)
        capacity=(ROOT/'Sources/STCapacity.m').read_text();start=capacity.index('static BOOL STCapacityInteger(');end=capacity.index('static NSDictionary *STCapacityEncode(')
        self.assertEqual(text.count(capacity[start:end]),1)
        self.assertLess(text.index('BOOL STCapacityDecodeRecord('),text.index('static BOOL STRunValidJournal('))
        self.assertNotIn('STCapacityReconcile(',text)
        self.assertNotIn('BOOL STCapacityDecodeRecord(',fixture.read_text())

    def test_materialize_files_match_pure_render(self):
        with tempfile.TemporaryDirectory(prefix='st-context-') as tmp:
            for kind in ['runtime','service']:
                specs,fixture,marker=inputs(kind);main,files=context.render(ROOT,fixture,marker,specs)
                folder=Path(tmp)/kind;primary=context.materialize(ROOT,fixture,marker,specs,folder)
                self.assertEqual(primary,folder/main)
                self.assertEqual({p.name:p.read_text() for p in folder.iterdir()},files)
                with self.assertRaises(FileExistsError):context.materialize(ROOT,fixture,marker,specs,folder)

    def test_no_suppression_or_synthetic_scope_in_driver(self):
        for name in ['native_context.py','test_runtime_contracts.py','test_service_runtime.py']:
            text=(ROOT/'Tools'/name).read_text()
            for forbidden in ['-Wno-', '#pragma clang diagnostic ignored', '#pragma clang system_header','-isystem']:
                self.assertNotIn(forbidden,text)

    def synthetic(self,body,start='int *f(void)',end=None,fixture='// top\n#include "Body.inc"\n// end\n'):
        temp=tempfile.TemporaryDirectory(prefix='st-context-shape-');self.addCleanup(temp.cleanup)
        root=Path(temp.name);(root/'Sources').mkdir();(root/'Sources/X.h').write_text(body);p=root/'fixture.m';p.write_text(fixture)
        return root,p,[('X.h',start,end)]

    def test_missing_or_duplicate_boundary_is_rejected(self):
        for body in ['int *g(void);','int *f(void);\nint *f(void);']:
            root,fixture,specs=self.synthetic(body)
            with self.assertRaisesRegex(AssertionError,'boundary'):context.render(root,fixture,'#include "Body.inc"',specs)

    def test_crossing_context_is_rejected(self):
        root,fixture,specs=self.synthetic('NS_ASSUME_NONNULL_BEGIN\nint *f(void);\nNS_ASSUME_NONNULL_END\n')
        with self.assertRaisesRegex(AssertionError,'crosses'):context.render(root,fixture,'#include "Body.inc"',specs)

    def test_context_ended_before_fragment_stays_unassumed(self):
        root,fixture,specs=self.synthetic('NS_ASSUME_NONNULL_BEGIN\nint *other;\nNS_ASSUME_NONNULL_END\nint *f(void);')
        main,files=context.render(root,fixture,'#include "Body.inc"',specs)
        self.assertFalse(context.pieces(root,specs)[0]['assume_nonnull'])
        self.assertNotIn('NS_ASSUME_NONNULL_BEGIN',files['SourceContext-0.inc'])

    def test_new_include_in_fragment_is_rejected(self):
        root,fixture,specs=self.synthetic('int *f(void);\n#include "surprise.h"\n')
        with self.assertRaisesRegex(AssertionError,'unreviewed includes'):context.render(root,fixture,'#include "Body.inc"',specs)

    def test_bad_marker_or_blanket_fixture_scope_is_rejected(self):
        for raw in ['// no marker','\n#include "Body.inc"\n#include "Body.inc"','NS_ASSUME_NONNULL_BEGIN\n#include "Body.inc"\nNS_ASSUME_NONNULL_END']:
            root,fixture,specs=self.synthetic('int *f(void);',fixture=raw)
            with self.assertRaisesRegex(AssertionError,'fixture marker'):context.render(root,fixture,'#include "Body.inc"',specs)

    def test_ambiguous_or_noop_mutation_is_rejected(self):
        specs,fixture,marker=inputs('runtime')
        for change in [('', 'x'),('NO','YES'),('missing_unique','YES'),('return NO;','return NO;')]:
            with self.assertRaisesRegex(AssertionError,'mutation'):context.render(ROOT,fixture,marker,specs,change)

    def test_source_filename_cannot_escape_or_change_language(self):
        for name in ['../STPaths.h','STPaths.hpp','/STPaths.h']:
            with self.assertRaisesRegex(AssertionError,'source name'):context.pieces(ROOT,[(name,'x',None)])


class DriverTests(unittest.TestCase):
    """Mock dispatch only: the fake executor never invokes clang or a binary."""
    def exercise(self,kind,behavior='good'):
        module=runtime if kind=='runtime' else service
        specs,fixture,marker=inputs(kind);calls=[];builds=[];prepared=[]
        mutants=module.MUTANTS
        labels={row[0]:row[-1] for row in mutants}
        scenarios=re.findall(r'\{ "([a-z-]+)", test\w+ \}',service.FIXTURE.read_text())
        def materialize(root,passed_fixture,passed_marker,passed_specs,folder,mutation=None):
            self.assertEqual(root,ROOT);self.assertEqual(passed_fixture,fixture)
            self.assertEqual(passed_marker,marker);self.assertEqual(passed_specs,specs)
            prepared.append(mutation);return folder/'mock-primary.m'
        def run(cmd,**kwargs):
            calls.append((cmd,kwargs))
            if cmd[0]=='xcrun':
                name=Path(cmd[-1]).name;builds.append(name)
                self.assertEqual(cmd[:4],['xcrun','--sdk','macosx','clang'])
                self.assertIn('-fobjc-arc',cmd);self.assertIn('-fblocks',cmd);self.assertIn('-Wall',cmd)
                strict=['-Werror=nullability-completeness','-Werror=nullability','-Werror=nonnull'] if kind=='runtime' else ['-Werror=implicit-function-declaration','-Werror=incompatible-pointer-types']
                for flag in strict:self.assertIn(flag,cmd)
                self.assertIn('-I'+str(ROOT/'Sources'),cmd);self.assertIn('-I'+str(ROOT/'Tools'),cmd)
                self.assertTrue(any(str(x).endswith('/mock-primary.m') for x in cmd))
                self.assertNotIn(str(fixture),cmd);self.assertTrue(kwargs['check'])
                if kind=='service':self.assertEqual(kwargs['timeout'],120)
                if behavior=='build-fail':raise subprocess.CalledProcessError(9,cmd)
                if behavior=='cancel-build':raise KeyboardInterrupt
                return SimpleNamespace(returncode=0,stdout='',stderr='')
            name=Path(cmd[0]).name;self.assertEqual(kwargs['timeout'],30)
            if behavior=='timeout':raise subprocess.TimeoutExpired(cmd,30)
            if behavior=='cancel-run':raise KeyboardInterrupt
            if name=='good':
                if behavior=='good-fail':return SimpleNamespace(returncode=1,stdout='',stderr='injected')
                if kind=='service':
                    selected=[cmd[1]] if len(cmd)==2 else scenarios
                    out=''.join('SERVICE_RUNTIME_CASE_'+kind+' '+case+'\n' for case in selected for kind in ('BEGIN','PASS'))
                    out+='SERVICE_RUNTIME_PASS %d scenarios 999 assertions REAL_PRODUCTION_FAKE_EXTERNAL_IO\n'%len(selected)
                    return SimpleNamespace(returncode=0,stdout=out,stderr='')
                return SimpleNamespace(returncode=0,stdout='RUNTIME_CONTRACT_PASS MOCK_NOT_NATIVE\n',stderr='')
            if behavior=='mutant-escape':return SimpleNamespace(returncode=0,stdout='',stderr='')
            label=labels[name] if behavior!='wrong-marker' else 'wrong-assertion'
            code=-signal.SIGABRT if behavior!='wrong-signal' else -signal.SIGSEGV
            prefix='RUNTIME_CONTRACT_FAIL ' if kind=='runtime' else 'SERVICE_RUNTIME_FAIL '
            out='SERVICE_RUNTIME_CASE_BEGIN '+cmd[1]+'\n' if kind=='service' else ''
            return SimpleNamespace(returncode=code,stdout=out,stderr=prefix+label+'\n')
        with ExitStack() as stack:
            stack.enter_context(patch.object(module.platform,'system',return_value='Darwin'))
            stack.enter_context(patch.dict(os.environ,{'GITHUB_ACTIONS':'true'}))
            stack.enter_context(patch.object(module.resource,'setrlimit'))
            stack.enter_context(patch.object(module,'source_check',return_value={'scenario_names':scenarios}))
            stack.enter_context(patch.object(module,'materialize',side_effect=materialize))
            stack.enter_context(patch.object(module.subprocess,'run',side_effect=run))
            stack.enter_context(redirect_stdout(io.StringIO()))
            if behavior=='good':
                self.assertEqual(module.native(),0)
                self.assertEqual(builds,['good']+[row[0] for row in mutants])
                self.assertEqual(prepared,[None]+[(row[1],row[2]) for row in mutants])
                self.assertEqual(len(calls),2+(3 if kind=='service' else 2)*len(mutants))
                if kind=='service':
                    runs=[cmd for cmd,_ in calls if cmd[0]!='xcrun']
                    self.assertEqual([Path(cmd[0]).name for cmd in runs],['good']+[n for row in mutants for n in ('good',row[0])])
                    self.assertEqual([cmd[1] for cmd in runs[1:]],[row[3] for row in mutants for _ in range(2)])
            else:
                error={'build-fail':subprocess.CalledProcessError,'cancel-build':KeyboardInterrupt,'cancel-run':KeyboardInterrupt,'timeout':subprocess.TimeoutExpired}.get(behavior,AssertionError)
                with self.assertRaises(error):module.native()
                if behavior in ['build-fail','cancel-build']:self.assertEqual(len(calls),1)
                elif behavior in ['good-fail','cancel-run','timeout']:self.assertEqual(len(calls),2)
                else:self.assertEqual(len(calls),5 if kind=='service' else 4)
        return calls

    def test_all_native_variants_dispatch_once_with_original_strict_flags(self):
        for kind in ['runtime','service']:self.exercise(kind)

    def test_compile_failure_and_cancel_never_execute_a_binary(self):
        for kind in ['runtime','service']:
            for mode in ['build-fail','cancel-build']:self.exercise(kind,mode)

    def test_runtime_failure_timeout_cancel_stop_before_next_variant(self):
        for kind in ['runtime','service']:
            for mode in ['good-fail','timeout','cancel-run']:self.exercise(kind,mode)

    def test_mutant_compile_or_wrong_failure_is_not_detection(self):
        for kind in ['runtime','service']:
            for mode in ['mutant-escape','wrong-marker','wrong-signal']:self.exercise(kind,mode)

    def test_actual_linux_platform_refuses_before_source_or_executor(self):
        for module in [runtime,service]:
            with patch.object(module.platform,'system',return_value='Linux'),patch.object(module,'source_check',side_effect=AssertionError('must not extract')),patch.object(module.subprocess,'run',side_effect=AssertionError('must not compile')),redirect_stdout(io.StringIO()):
                self.assertEqual(module.native(),2)

    def test_non_actions_darwin_refuses(self):
        for module in [runtime,service]:
            with patch.object(module.platform,'system',return_value='Darwin'),patch.dict(os.environ,{'GITHUB_ACTIONS':'false'}),patch.object(module.subprocess,'run',side_effect=AssertionError('must not compile')),redirect_stdout(io.StringIO()):
                self.assertEqual(module.native(),2)

    def test_existing_source_checks_prepare_all_original_scenarios(self):
        report=runtime.source_check();self.assertFalse(report['Apple_executed']);self.assertEqual(report['negative_variants_prepared'],6)
        report=service.source_check();self.assertEqual(report['scenarios_prepared'],73);self.assertEqual(report['negative_variants_prepared'],38);self.assertEqual(report['Apple_executed'],0)
        # Fixed 0.6.21 table, then the twelve additions; count alone cannot hide removal.
        legacy='missing master-on restore-lock settings-change unknown malformed prior-boot residual quiesced resume-pending resume-lock resume-clean gate dry refusals save-failure already-restored ordinary receipt core-original core-override core-unknown core-external core-invalid core-missing core-cancel core-refusal core-swap core-tick core-policy core-retarget-cancel core-retarget-unknown core-target-name core-typed-input core-probe-failures core-retarget-save capacity-grow capacity-decrease capacity-unknown capacity-cancel capacity-persistence capacity-malformed capacity-fresh capacity-permission restore-dispatch'.split()
        added='keyboard-default keyboard-apply keyboard-bad-identity keyboard-identity-race keyboard-cancel keyboard-save-failed keyboard-mixed-restore keyboard-unknown keyboard-off keyboard-selection-off keyboard-time keyboard-settings'.split()
        boot_cases='boot-clock boot-pending boot-other boot-read-error boot-read-race boot-module-race boot-legacy-hold boot-legacy-save boot-legacy-cancel boot-legacy-resume boot-legacy-rollover boot-archive-failure boot-invalid'.split()
        skip_cases='core-default-skip core-skip-failures core-skip-tick'.split()
        self.assertEqual(report['scenario_names'],legacy+added+boot_cases+skip_cases)
        legacy_mutants='stale-receipt restore-delegation restore-master restore-lock settings-binding quiesce-first unknown-replay journal-validation boot-rollover false-success quiesced-apply resume-pending resume-lock restore-enable core-defaults core-override core-range core-retarget core-old-receipt core-cancel-record core-target-collision core-prior-evidence capacity-stale-time capacity-restore-false-success capacity-record-binding capacity-restore-permission restore-clear'.split()
        self.assertEqual([r[0] for r in service.MUTANTS],legacy_mutants+['keyboard-selection','keyboard-recovery-binding','keyboard-stable-save']+['boot-clock-equality','boot-session-bypass','boot-legacy-adopt','boot-read-recheck','boot-trim-history']+['default-skip-error','default-skip-owned','default-skip-display'])

if __name__=='__main__':unittest.main(verbosity=2)
