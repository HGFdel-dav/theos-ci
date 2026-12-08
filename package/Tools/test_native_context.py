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

class ServiceRecoveryContextTests(unittest.TestCase):
    """Independent source/real-temp checks, never Foundation compilation."""
    def expected_function(self, root=ROOT):
        text=(root/'Sources/Prefs/STPrefs.m').read_text()
        start='static NSString *STPrefsRecoveryText(NSDictionary *status) {'
        self.assertEqual(text.count(start),1)
        a=text.index(start);b=text.index('\n}\n',a)+len('\n}\n')
        return text[a:b],text[:a].count('\n')+1

    def assert_real_definition(self, text, root=ROOT):
        body,line=self.expected_function(root)
        self.assertEqual(text.count(body),1,'shared-recovery-definition-missing-or-changed')
        self.assertEqual(text.count('static NSString *STPrefsRecoveryText('),1)
        self.assertIn('#line '+str(line)+' "Sources/Prefs/STPrefs.m"\n'+body,text)
        self.assertLess(text.index(body),text.index('#include "test_capacity_runtime_cases.inc"'))
        self.assertNotIn('#import <UIKit',text)
        self.assertNotIn('NS_ASSUME_NONNULL_BEGIN',text)

    def test_both_real_materializers_contain_recovery_before_capacity(self):
        import test_diagnostics_runtime as diagnostic
        with tempfile.TemporaryDirectory(prefix='st-recovery-context-') as tmp:
            for name,module in [('service',service),('diagnostic',diagnostic)]:
                with self.subTest(entry=name):
                    folder=Path(tmp)/name
                    primary=module.materialize(ROOT,service.FIXTURE,'#include "ServiceRuntime.inc"',service.specs(),folder)
                    self.assert_real_definition(primary.read_text())

    def test_shared_entry_identity_and_preserved_base_fragments(self):
        import test_diagnostics_runtime as diagnostic
        self.assertIs(diagnostic.render,service.render)
        self.assertIs(diagnostic.materialize,service.materialize)
        args=(ROOT,service.FIXTURE,'#include "ServiceRuntime.inc"',service.specs())
        main,base=context.render(*args);name,actual=service.render(*args)
        body,line=service.recovery.recovery(ROOT)
        addition='#line '+str(line)+' "Sources/Prefs/STPrefs.m"\n'+body
        self.assertEqual(name,main);self.assertEqual(actual[main].count(addition),1)
        self.assertEqual(actual[main].replace(addition,'',1),base[main])
        self.assertEqual({k:v for k,v in actual.items() if k!=main},
                         {k:v for k,v in base.items() if k!=main})

    def test_all_38_service_and_3_diagnostic_mutations_preserve_recovery(self):
        import test_diagnostics_runtime as diagnostic
        main,good=service.render(ROOT,service.FIXTURE,'#include "ServiceRuntime.inc"',service.specs())
        self.assertEqual(len(service.MUTANTS),38);self.assertEqual(len(diagnostic.MUTANTS),3)
        for name,old,new,case,label in service.MUTANTS+diagnostic.MUTANTS:
            with self.subTest(mutant=name):
                badmain,bad=diagnostic.render(ROOT,service.FIXTURE,'#include "ServiceRuntime.inc"',service.specs(),(old,new))
                self.assertEqual(main,badmain);self.assertEqual(set(good),set(bad))
                changed=[k for k in good if good[k]!=bad[k]];self.assertEqual(len(changed),1)
                k=changed[0];self.assertEqual(good[k].count(old),1)
                self.assertEqual(bad[k],good[k].replace(old,new,1))
                self.assert_real_definition(bad[main])

    def source_copy(self, tmp):
        import shutil
        root=Path(tmp)/'source'
        shutil.copytree(ROOT/'Sources',root/'Sources')
        return root

    def test_explicit_root_never_falls_back_to_global_recovery_source(self):
        with tempfile.TemporaryDirectory(prefix='st-recovery-root-') as tmp:
            root=self.source_copy(tmp);p=root/'Sources/Prefs/STPrefs.m'
            original=p.read_text();old='仍有参数 %@ 项';new='root-local 参数 %@ 项'
            self.assertEqual(original.count(old),1)
            p.write_text('\n\n'+original.replace(old,new,1))
            changed_body,changed_line=self.expected_function(root)
            original_body,original_line=self.expected_function(ROOT)
            self.assertNotEqual(changed_body,original_body);self.assertEqual(changed_line,original_line+2)
            self.assertIn(new,changed_body);self.assertNotIn(new,original_body)
            with patch.object(service.recovery,'S',Path(tmp)/'nonexistent-global'):
                main,files=service.render(root,service.FIXTURE,'#include "ServiceRuntime.inc"',service.specs())
                self.assert_real_definition(files[main],root)

    def test_missing_prefs_stops_before_creating_output_in_both_entries(self):
        import test_diagnostics_runtime as diagnostic
        with tempfile.TemporaryDirectory(prefix='st-recovery-missing-') as tmp:
            root=self.source_copy(tmp);(root/'Sources/Prefs/STPrefs.m').unlink()
            for module in [service,diagnostic]:
                folder=Path(tmp)/module.__name__
                with self.assertRaises(FileNotFoundError):
                    module.materialize(root,service.FIXTURE,'#include "ServiceRuntime.inc"',service.specs(),folder)
                self.assertFalse(folder.exists())

    def test_changed_boundary_scope_or_include_is_rejected_without_output(self):
        with tempfile.TemporaryDirectory(prefix='st-recovery-shape-') as tmp:
            root=self.source_copy(tmp);p=root/'Sources/Prefs/STPrefs.m';raw=p.read_text()
            start='static NSString *STPrefsRecoveryText(NSDictionary *status) {'
            variants=[raw.replace(start,start.replace('Text','Missing'),1),raw+'\n'+start,
                      raw.replace(start,'NS_ASSUME_NONNULL_BEGIN\n'+start,1),
                      raw.replace(start,start+'\n#import "Unexpected.h"',1)]
            for i,text in enumerate(variants):
                p.write_text(text);folder=Path(tmp)/('output-'+str(i))
                with self.assertRaises(AssertionError):
                    service.materialize(root,service.FIXTURE,'#include "ServiceRuntime.inc"',service.specs(),folder)
                self.assertFalse(folder.exists())

    def test_fake_or_duplicate_recovery_definition_in_fixture_refused(self):
        with tempfile.TemporaryDirectory(prefix='st-recovery-duplicate-') as tmp:
            fixture=Path(tmp)/'test_service_runtime_native.m'
            fixture.write_text(service.FIXTURE.read_text()+'\nstatic NSString *STPrefsRecoveryText(NSDictionary *status) {return @"fake";}\n')
            with self.assertRaisesRegex(AssertionError,'duplicate definition'):
                service.render(ROOT,fixture,'#include "ServiceRuntime.inc"',service.specs())

    def test_original_missing_definition_and_late_definition_rejected_by_oracle(self):
        main,files=context.render(ROOT,service.FIXTURE,'#include "ServiceRuntime.inc"',service.specs())
        with self.assertRaisesRegex(AssertionError,'shared-recovery-definition'):
            self.assert_real_definition(files[main])
        body,line=self.expected_function();late=files[main]+'\n#line '+str(line)+' "Sources/Prefs/STPrefs.m"\n'+body
        with self.assertRaises(AssertionError):self.assert_real_definition(late)

    def test_source_gate_rejects_bypassed_insertion_and_deleted_capacity_assertion(self):
        with patch.object(service,'render',side_effect=context.render),self.assertRaisesRegex(AssertionError,'shared recovery real definition'):
            service.source_check()
        with tempfile.TemporaryDirectory(prefix='st-recovery-call-') as tmp:
            import shutil
            root=self.source_copy(tmp);shutil.copytree(ROOT/'Tools',root/'Tools')
            p=root/'Tools/test_capacity_runtime_cases.inc';text=p.read_text()
            line='    T([STPrefsRecoveryText(status) containsString:@"容量 1 项记录"],"capacity-recovery-display-one");\n'
            self.assertEqual(text.count(line),1);p.write_text(text.replace(line,'',1))
            with patch.object(service,'S',root),patch.object(service,'FIXTURE',root/'Tools/test_service_runtime_native.m'):
                with self.assertRaisesRegex(AssertionError,'capacity assertion must remain'):service.source_check()

    def test_dependency_hashes_include_prefs_and_existing_extractor(self):
        import hashlib
        import test_diagnostics_runtime as diagnostic
        reports=[];original=service.source_check
        def capture_real_check():
            report=original();reports.append(report);return report
        with patch.object(service,'source_check',side_effect=capture_real_check):
            other=diagnostic.prepare()
        self.assertEqual(len(reports),1);report=reports[0]
        for name in ['Sources/Prefs/STPrefs.m','Tools/test_prefs_recovery.py','Tools/native_context.py']:
            wanted=hashlib.sha256((ROOT/name).read_bytes()).hexdigest()
            self.assertEqual(report['recovery_inputs'][name],wanted)
            self.assertEqual(other['inputs'][name],wanted)
        self.assertEqual((report['scenarios_prepared'],report['negative_variants_prepared']),(73,38))
        self.assertEqual((len(other['cases']),other['mutants']),(15,3))

    def test_actual_native_entries_materialize_before_fake_compile_failure_timeout_cancel(self):
        import test_diagnostics_runtime as diagnostic
        for module in [service,diagnostic]:
            for failure in ['compile','timeout','cancel']:
                folders=[];calls=[];verified=[]
                def execute(cmd,*args,**kwargs):
                    calls.append(cmd);self.assertEqual(cmd[0],'xcrun')
                    self.assertEqual(kwargs.get('timeout') if module is service else args[0],120)
                    primary=next(Path(x) for x in cmd if str(x).endswith('-assembled.m'))
                    folders.append(primary.parent);self.assert_real_definition(primary.read_text())
                    verified.append(primary)
                    if failure=='timeout':raise subprocess.TimeoutExpired(cmd,120)
                    if failure=='cancel':raise KeyboardInterrupt()
                    if module is service:raise subprocess.CalledProcessError(19,cmd)
                    return subprocess.CompletedProcess(cmd,19,'','synthetic compile failure')
                expected={'timeout':subprocess.TimeoutExpired,'cancel':KeyboardInterrupt}.get(failure,
                         subprocess.CalledProcessError if module is service else AssertionError)
                with self.subTest(entry=module.__name__,failure=failure),ExitStack() as stack:
                    stack.enter_context(patch.object(module.platform,'system',return_value='Darwin'))
                    stack.enter_context(patch.dict(os.environ,{'GITHUB_ACTIONS':'true'}))
                    stack.enter_context(patch.object(module.resource,'setrlimit'))
                    stack.enter_context(redirect_stdout(io.StringIO()))
                    if module is service:
                        stack.enter_context(patch.object(module,'source_check',return_value={'scenario_names':['capacity-grow']}))
                        stack.enter_context(patch.object(module.subprocess,'run',side_effect=execute))
                        invoke=module.native
                    else:
                        stack.enter_context(patch.object(module,'prepare',return_value={'cases':['diag-apply'],'inputs':{}}))
                        stack.enter_context(patch.object(module,'run',side_effect=execute))
                        stack.enter_context(patch.object(__import__('sys'),'argv',['driver','--native']))
                        invoke=module.main
                    with self.assertRaises(expected):invoke()
                self.assertEqual(len(calls),1);self.assertEqual(len(folders),1)
                self.assertEqual(len(verified),1,'definition-verified-before-injected-failure')
                self.assertTrue(all(not p.exists() for p in folders))

    def test_real_materialized_files_match_render_and_refuse_existing_directory(self):
        main,files=service.render(ROOT,service.FIXTURE,'#include "ServiceRuntime.inc"',service.specs())
        with tempfile.TemporaryDirectory(prefix='st-recovery-write-') as tmp:
            folder=Path(tmp)/'fixture'
            primary=service.materialize(ROOT,service.FIXTURE,'#include "ServiceRuntime.inc"',service.specs(),folder)
            self.assertEqual(primary,folder/main)
            self.assertEqual({p.name:p.read_text() for p in folder.iterdir()},files)
            with self.assertRaises(FileExistsError):
                service.materialize(ROOT,service.FIXTURE,'#include "ServiceRuntime.inc"',service.specs(),folder)

class QuiesceMutantContractTests(unittest.TestCase):
    """Fixed source/assembly contract; not native execution or a schema emulator."""
    EXPECTED=('quiesce-first','journal[@"quiesced"]=@YES;',
              '[journal removeObjectForKey:@"quiesced"];','master-on',
              'master-on-quiesced-before-submit')
    PINNED=(
        ('Sources/STRuntime.m','static BOOL STRunValidJournal(id journal) {',
         '704e223951e47ff296bd054c6c5b3d66baddb1b6757823d5c534328a90e716ef'),
        ('Tools/test_service_runtime_native.m','static void testMaster(void) {',
         '9d5cd84f2f8bddd37e9e813dd7a4065860bfcda6b6db42f63dccd08b994790ac'),
        ('Tools/test_service_runtime_native.m','static void observeSubmission(BOOL protection,NSString *name) {',
         '2d44224b4f3104bb6412498d1513e0c6e541ea8aa0764405771b6774f0ad6c59'),
        ('Tools/test_service_runtime_native.m','static NSMutableDictionary *journal(BOOL withKnob,NSString *phase,BOOL prior,BOOL quiesced) {',
         '77761f5034a79e9172def1ab03ea1b0d866b4f1d9a94ed4fe383aa2b4ea67804'),
    )

    def row(self):
        rows=[r for r in service.MUTANTS if r[0]=='quiesce-first']
        self.assertEqual(len(rows),1,'quiesce-single-mutant-required')
        self.assertEqual(rows[0],self.EXPECTED,'quiesce-single-condition-required')
        return rows[0]

    def body(self,text,start):
        # These four reviewed functions have only their final brace unindented.
        self.assertEqual(text.count(start),1,'quiesce-original-function-required')
        a=text.index(start);b=text.index('\n}\n',a)+len('\n}\n')
        return text[a:b]

    def test_only_absent_marker_mutation_preserves_original_target(self):
        self.assertEqual(service.MUTANTS[5],self.row())
        self.assertEqual(len(service.MUTANTS),38)

    def test_original_validity_submit_observer_and_normal_case_are_pinned(self):
        import hashlib
        for name,start,wanted in self.PINNED:
            with self.subTest(function=start):
                body=self.body((ROOT/name).read_text(),start)
                self.assertEqual(hashlib.sha256(body.encode()).hexdigest(),wanted,
                                 'quiesce-original-contract-must-remain')
        text=(ROOT/'Sources/STRuntime.m').read_text()
        self.assertIn('if(journal[@"quiesced"]&&(!STPathsStrictBoolean(journal[@"quiesced"])||![journal[@"quiesced"] boolValue]))return NO;',text)
        self.assertIn('if(!STRunValidJournal(next)||(!dry&&!STRunStore(ST_BACKUP_LEAF,next)))return NO;',text)
        self.assertIn('if([protection[@"state"] isEqual:@"journal-failed"])return EX_IOERR;',text)

    def test_real_mutant_materialization_changes_only_the_marker_operation(self):
        import hashlib
        _,old,new,case,label=self.row()
        main,good=service.render(ROOT,service.FIXTURE,'#include "ServiceRuntime.inc"',service.specs())
        with tempfile.TemporaryDirectory(prefix='st-quiesce-mutant-') as tmp:
            folder=Path(tmp)/'bad'
            primary=service.materialize(ROOT,service.FIXTURE,'#include "ServiceRuntime.inc"',service.specs(),folder,(old,new))
            actual={p.name:p.read_text() for p in folder.iterdir()}
            self.assertEqual(primary.name,main);self.assertEqual(set(actual),set(good))
            changed=[name for name in good if actual[name]!=good[name]]
            self.assertEqual(len(changed),1,'quiesce-one-source-fragment-only')
            name=changed[0];self.assertEqual(good[name].count(old),1)
            self.assertEqual(actual[name],good[name].replace(old,new,1))
            self.assertIn('journal[@"quiesced"]=@YES;',good[name])
            self.assertNotIn('journal[@"quiesced"]=@NO;',actual[name])
            self.assertIn('[journal removeObjectForKey:@"quiesced"];\n            if(!STRunStore(ST_BACKUP_LEAF,journal))return EX_IOERR;',actual[name])
            for relative,start,wanted in self.PINNED:
                text=actual[name] if relative.startswith('Sources/') else actual[main]
                self.assertEqual(hashlib.sha256(self.body(text,start).encode()).hexdigest(),wanted,
                                 'quiesce-assembled-original-contract-must-remain')

    def test_exact_oracle_rejects_old_wrong_label_and_nonmatching_failure(self):
        from service_test_oracles import require_mutant
        case='master-on';label='master-on-quiesced-before-submit'
        begin='SERVICE_RUNTIME_CASE_BEGIN '+case+'\n'
        def result(rc,reason):
            return subprocess.CompletedProcess(['synthetic-only'],rc,begin,
                'restore-only exit=74; nonzero means unresolved: retain journal, do not remove package\nSERVICE_RUNTIME_FAIL '+reason+'\n')
        require_mutant(result(-signal.SIGABRT,label),case,label)
        for rc,reason in [(-signal.SIGABRT,'master-on-ok'),(74,label),(1,label),(0,label),(-signal.SIGSEGV,label)]:
            with self.subTest(exit=rc,label=reason),self.assertRaisesRegex(AssertionError,'service-mutant-result'):
                require_mutant(result(rc,reason),case,label)

class SharedBootHeaderContractTests(unittest.TestCase):
    """Exact declaration-only repair; source checks are not Apple compilation."""
    DECLARATIONS=(
        'BOOL STBootUUIDObject(id value)', 'BOOL STBootWhole(id value)',
        'BOOL STBootValid(id boot)', 'BOOL STBootModern(id boot)',
        'BOOL STBootSame(id a,id b)', 'NSString *STBootStamp(id boot)',
        'NSDictionary *STBootRead(void)',
        'BOOL STBootLegacyNeedsHold(NSDictionary *journal,NSDictionary *current)',
        'BOOL STBootLegacyReceiptBound(id status,id journal,NSDictionary *current)',
    )
    BOUNDARY=('STBootIdentity.h','static inline BOOL STBootUUIDObject(',
              '// End shared boot identity definitions.')
    def require_header(self,text):
        import hashlib
        normalized=text
        for declaration in self.DECLARATIONS:
            mark='static inline '+declaration+' {'
            self.assertEqual(text.count(mark),1,'boot-header-internal-inline-required')
            normalized=normalized.replace(mark,'static '+declaration+' {',1)
        self.assertEqual(hashlib.sha256(normalized.encode()).hexdigest(),
            '93a86e115f80001103e5a00e5f96e2b7e401591e60279428188f667835ac097e',
            'boot-header-body-and-linkage-must-remain')

    def require_target_gate(self,text):
        import hashlib
        self.assertEqual(text.count(' -Werror=unused-function'),2,'both-target-loops-must-reject-unused')
        self.assertEqual(hashlib.sha256(text.replace(' -Werror=unused-function','').encode()).hexdigest(),
            'b77ebfc92d7ec65718c6e96f428a7c53fb597b24bd7f50321733a121a1d7a301',
            'target-gate-original-guards-flags-and-loops-must-remain')

    def test_all_nine_definitions_are_internal_inline_with_original_bodies(self):
        self.require_header((ROOT/'Sources/STBootIdentity.h').read_text())

    def test_old_partial_external_suppressed_or_changed_header_is_rejected(self):
        text=(ROOT/'Sources/STBootIdentity.h').read_text();self.require_header(text)
        bad=[text.replace('static inline ','static '),
             text.replace('static inline ','inline ',1),
             text.replace('static inline ','static __attribute__((unused)) ',1),
             '#pragma clang diagnostic ignored "-Wunused-function"\n'+text,
             text.replace('!STBSSameUUID(uuid,sizeof(uuid),again,n)','NO',1)]
        for declaration in self.DECLARATIONS:
            bad.append(text.replace('static inline '+declaration,'static '+declaration,1))
        for index,value in enumerate(bad):
            with self.subTest(variant=index),self.assertRaises(AssertionError):self.require_header(value)

    def test_both_exact_extractors_keep_full_header_bytes_scope_and_line(self):
        text=(ROOT/'Sources/STBootIdentity.h').read_text();self.require_header(text)
        a=text.index(self.BOUNDARY[1]);b=text.index(self.BOUNDARY[2]);body=text[a:b]
        for fragments in (runtime.SPECS,service.specs()):
            self.assertEqual([r for r in fragments if r[0]=='STBootIdentity.h'],[self.BOUNDARY],
                             'boot-header-exact-inline-anchor-required')
            rows=[r for r in context.pieces(ROOT,fragments) if r['source']=='STBootIdentity.h']
            self.assertEqual(len(rows),1);row=rows[0]
            self.assertEqual(row['body'],body);self.assertFalse(row['assume_nonnull'])
            self.assertEqual(row['source_line'],text[:a].count('\n')+1)

    def test_runtime_service_and_diagnostic_materialize_real_header_once(self):
        import test_diagnostics_runtime as diagnostic
        text=(ROOT/'Sources/STBootIdentity.h').read_text();self.require_header(text)
        body=text[text.index(self.BOUNDARY[1]):text.index(self.BOUNDARY[2])]
        entries=((context.materialize,runtime.FIXTURE,runtime.MARKER,runtime.SPECS),
                 (service.materialize,service.FIXTURE,'#include "ServiceRuntime.inc"',service.specs()),
                 (diagnostic.materialize,service.FIXTURE,'#include "ServiceRuntime.inc"',service.specs()))
        with tempfile.TemporaryDirectory(prefix='st-boot-inline-') as tmp:
            for index,(materialize,fixture,marker,fragments) in enumerate(entries):
                folder=Path(tmp)/str(index);primary=materialize(ROOT,fixture,marker,fragments,folder)
                files={p.name:p.read_text() for p in folder.iterdir()}
                owners=[name for name,data in files.items() if body in data]
                self.assertEqual(len(owners),1);self.assertNotEqual(owners[0],primary.name)
                self.assertEqual(files[owners[0]].count(body),1)
                self.assertEqual(files[primary.name].count('#include "'+owners[0]+'"'),1)
                self.assertIn('#line 11 "Sources/STBootIdentity.h"',files[owners[0]])

    def test_old_extraction_anchor_still_fails_closed(self):
        old=(self.BOUNDARY[0],'static BOOL STBootUUIDObject(',self.BOUNDARY[2])
        with self.assertRaisesRegex(AssertionError,'extraction boundary changed'):
            context.pieces(ROOT,[old])

    def test_both_target_source_loops_require_unused_errors_without_suppression(self):
        text=(ROOT/'Tools/check_target_sdk.sh').read_text();self.require_target_gate(text)
        for bad in (text.replace(' -Werror=unused-function',''),
                    text.replace(' -Werror=unused-function','',1),
                    text.replace(' -Werror=unused-function',' -Wno-unused-function',1),
                    text.replace(' -fobjc-arc',' -w -fobjc-arc',1),
                    text+'\n# -Werror=unused-function\n'):
            with self.assertRaises(AssertionError):self.require_target_gate(bad)

    def test_target_gate_still_refuses_unapproved_host_without_compilation(self):
        env=os.environ.copy();env['GITHUB_ACTIONS']='false'
        result=subprocess.run(['sh',str(ROOT/'Tools/check_target_sdk.sh')],env=env,
                              capture_output=True,text=True,timeout=15)
        self.assertEqual(result.returncode,2);self.assertEqual(result.stdout,'')
        self.assertIn('TARGET_SDK_NOT_RUN:',result.stderr)
        self.assertNotIn('TARGET_SYNTAX_PASS',result.stderr)

if __name__=='__main__':unittest.main(verbosity=2)
