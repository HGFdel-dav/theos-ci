#!/usr/bin/env python3
"""Extract production lifecycle/authorization/restore code; never Apple on Linux.
Default: source/extraction checks only. --native: macOS GitHub Actions ONLY.
External IO is substituted; production function bodies are not reimplemented.
"""
from pathlib import Path
import argparse
import hashlib
import json
import os
import platform
import re
import resource
import signal
import subprocess
import tempfile
import native_context as context
import test_prefs_recovery as recovery
from native_context import extract
from service_test_oracles import require_good, require_mutant, report_result

S = Path(__file__).resolve().parents[1]
FIXTURE = S / 'Tools/test_service_runtime_native.m'


def section(text, start, end):
    if text.count(start) != 1 or (end and text.count(end) != 1):
        raise AssertionError(('extraction boundary changed', start, end))
    tail = text.split(start, 1)[1]
    return start + (tail.split(end, 1)[0] if end else tail)


def specs():
    return [
        ('STBootIdentity.h', 'static inline BOOL STBootUUIDObject(', '// End shared boot identity definitions.'),
        ('STProbe.m', 'typedef NS_ENUM(NSInteger, STReadMode) {', 'NSString *STKnobCanonicalName('),
        ('STProbe.m', 'BOOL STKnobRange(', 'BOOL STKnobIntegerValue('),
        ('STPaths.h', 'BOOL STPathsStrictBoolean(id _Nullable value) {', 'static NSData * _Nullable STPathsReadAt('),
        ('STPaths.h', 'id _Nullable STPathsReadObjectSnapshot(NSString *leaf, NSData * _Nullable * _Nullable snapshot, NSError * _Nullable * _Nullable error) {', 'static BOOL STPathsWriteAt('),
        ('STPolicy.m', 'static _Thread_local BOOL gScope,', 'static NSString *STIdentity('),
        ('STPolicy.m', 'BOOL STPolicyTuningEnabled(void) {', '#pragma mark - one-shot budget claim'),
        ('STMutations.m', 'NSDictionary *STCurrentSettings(void) {', 'BOOL STSaveSetting('),
        ('STBand.m', 'BOOL STBandSupported(void) {', 'int STBandSet('),
        ('STBand.m', 'int STBandQuery(', 'NSString *STBandBundleIdentifierForPid('),
        ('STBand.m', 'NSArray<NSString *> *STBandProtectedIdentifiers(void) {', 'static BOOL STBandChange('),
        ('STBand.m', 'static NSString *STBandCleanIdentifier(', 'BOOL STBandAddProtected('),
        ('STBand.m', 'static NSString *STBandBoot(void) {', 'static NSDictionary *STBandInfo('),
        ('STBand.m', 'static BOOL STBandMainInfo(', None),
        ('STCapacity.m', 'static BOOL STCapacityInteger(', None),
        ('STRuntime.m', 'static NSDictionary *STRunInputIdentity(', 'int STRuntimeWatch('),
    ]


def production():
    return extract(S, specs())


def render(root, fixture, marker, fragments, mutation=None):
    """Keep the original service fragments, then inline the real Prefs helper.
    Shared by normal and diagnostic services. No UIKit, fake function or decoder.
    """
    main, files = context.render(root, fixture, marker, fragments, mutation)
    raw = Path(fixture).read_text()
    following = raw[:raw.index(marker)].count('\n') + 2
    resume = '#line ' + str(following) + ' "Tools/' + Path(fixture).name + '"'
    body, line = recovery.recovery(root)
    if files[main].count(resume) != 1 or context._scope(files[main].split(resume)[0]) != 0:
        raise AssertionError('shared recovery insertion context')
    if any('static NSString *STPrefsRecoveryText(' in text for text in files.values()):
        raise AssertionError('shared recovery duplicate definition')
    files[main] = files[main].replace(resume,
        '#line ' + str(line) + ' "Sources/Prefs/STPrefs.m"\n' + body + resume, 1)
    return main, files


def materialize(root, fixture, marker, fragments, folder, mutation=None):
    # Render/validate before creating output; caller retains its original cleanup.
    main, files = render(root, fixture, marker, fragments, mutation)
    folder = Path(folder); folder.mkdir()
    for name, text in files.items():
        (folder / name).write_text(text)
    return folder / main


# Each mutant executes an isolated scenario and MUST abort with exactly its label.
# Compiler failure, timeout, crash without the label, and unrelated assertion fail
# are failures of this test driver, not evidence of detecting the intended defect.
MUTANTS = [
    ('stale-receipt', '[value[@"lifecycle"][@"journalSnapshot"] isEqual:journal]', 'YES', 'receipt', 'receipt-stale-restore-rejected'),
    ('restore-delegation', 'result=STRunApply(dry,NO,YES);', 'result=STRunApply(dry,NO,NO);', 'restore-dispatch', 'restore-dispatch-only-recorded-undo'),
    ('restore-master', 'BOOL enabled=configuredEnabled&&!restoreOnly;', 'BOOL enabled=configuredEnabled;', 'restore-dispatch', 'restore-dispatch-only-recorded-undo'),
    ('restore-lock', 'if(!dry&&daemonLease<0)', 'if(NO&&!dry&&daemonLease<0)', 'restore-lock', 'restore-lock-refused'),
    ('settings-binding', 'if(gRollback||!same)', 'if(gRollback)', 'settings-change', 'settings-no-submit'),
    ('quiesce-first', 'journal[@"quiesced"]=@YES;', '[journal removeObjectForKey:@"quiesced"];', 'master-on', 'master-on-quiesced-before-submit'),
    ('unknown-replay', 'if(old&&STSmoothAttemptUnresolved([old[@"state"] UTF8String])&&!(restoring&&current==target))', 'if(NO&&old&&STSmoothAttemptUnresolved([old[@"state"] UTF8String])&&!(restoring&&current==target))', 'unknown', 'unknown-no-replay'),
    ('journal-validation', 'if(previous&&(!STRunValidJournal(previous)||![previous[@"device"] isEqual:device]))return EX_DATAERR;', 'if(previous&&![previous[@"device"] isEqual:device])return EX_DATAERR;', 'malformed', 'malformed-exit'),
    ('boot-rollover', '&&STBootSame(previous[@"boot"],boot)&&', '&&', 'prior-boot', 'prior-boot-no-submit'),
    ('false-success', 'exitCode=(failed||!sameInput||STPolicyCanceled())?EX_UNAVAILABLE:EX_OK;', 'exitCode=EX_OK;', 'residual', 'residual-not-success'),
    ('quiesced-apply', 'if(!restoreOnly&&[previous[@"quiesced"] boolValue])', 'if(NO&&!restoreOnly&&[previous[@"quiesced"] boolValue])', 'quiesced', 'quiesced-apply-refused'),
    ('resume-pending', 'if(STBootSame(journal[@"boot"],boot)&&([journal[@"knobs"] count]||[journal[@"protectionRecords"] count]||journal[@"capacity"]))return EX_TEMPFAIL;', 'if(NO)return EX_TEMPFAIL;', 'resume-pending', 'resume-pending-refused'),
    ('resume-lock', 'if(mutationLease<0)return EX_TEMPFAIL;', 'if(NO&&mutationLease<0)return EX_TEMPFAIL;', 'resume-lock', 'resume-mutation-lock'),
    ('restore-enable', 'if(enable&&STPolicyRuntimeRestoreOnly())return EPERM;', 'if(NO&&enable&&STPolicyRuntimeRestoreOnly())return EPERM;', 'gate', 'restore-gate-enable'),
    ('core-defaults', '[work addObjectsFromArray:targets.allKeys];', '[work addObjectsFromArray:@[]];', 'core-original', 'core-original-ten-items'),
    ('core-override', 'else if(!errors[key])targets[key]=value;', 'else if(!errors[key]){}', 'core-override', 'core-override-applied'),
    ('core-range', 'target>high', 'NO', 'core-invalid', 'core-band-range-rejected'),
    ('core-retarget', 'if(old&&!restoring&&!STSmoothRetargetAllowed', 'if(NO&&old&&!restoring&&!STSmoothRetargetAllowed', 'core-external', 'core-external-before-not-retargeted'),
    ('core-old-receipt', '[value[@"parameterPolicy"] isEqual:@"explicit-core-v2"]', 'YES', 'core-policy', 'core-old-policy-receipt-rejected'),
    ('core-cancel-record', 'if(old)records[key]=old;else [records removeObjectForKey:key];', '(void)old;', 'core-retarget-cancel', 'retarget-cancel-prior-record'),
    ('core-target-collision', 'if(targetContainerInvalid)break;', 'if(targetContainerInvalid||errors[@"targets"])break;', 'core-target-name', 'target-name-keeps-valid-items'),
    ('core-prior-evidence', 'if(old)row[@"previousAfter"]=old[@"after"];', '(void)old;', 'core-retarget-save', 'retarget-save-keeps-evidence'),
    ('capacity-stale-time', '&&STRunReceiptFresh(time)&&', '&&', 'capacity-fresh', 'capacity-old-time-rejected'),
    ('capacity-restore-false-success', 'case STCapRestoreDeferred:state=@"deferred";', 'case STCapRestoreDeferred:state=@"unchanged";', 'capacity-decrease', 'capacity-restore-not-fake-success'),
    ('capacity-record-binding', '![value[@"capacityRecord"] isEqual:journal[@"capacity"]?:@{}]', 'NO', 'capacity-persistence', 'capacity-stale-record-refused'),
    ('capacity-restore-permission', 'gDryRun||gRestoring||gRestoreOnly||gRollback||', 'gDryRun||gRollback||', 'capacity-permission', 'capacity-no-restore-permission'),
    ('restore-clear', '!enable&&!STPolicyRuntimeRestoreOnly()&&!STBClearStillRequested', '!enable&&!STBClearStillRequested', 'gate', 'restore-gate-clear'),
    ('keyboard-selection', 'return STKEnabled(settings)&&STKSelected(settings,key[@"parentIdentifier"],key[@"extensionIdentifier"]);', 'return NO;', 'keyboard-apply', 'keyboard-only-apply'),
    ('keyboard-recovery-binding', '[recovery[@"journalSnapshot"] isEqual:journal?:@{}]', 'YES', 'keyboard-off', 'keyboard-recovery-stale-rejected'),
    ('keyboard-stable-save', 'NSDictionary *comparable=STRunComparableStatus(status),*oldComparable=STRunComparableStatus(prior);', 'NSDictionary *comparable=status,*oldComparable=prior;', 'keyboard-time', 'keyboard-stable-no-periodic-save'),
    ('boot-clock-equality', '[a[@"sessionUUID"] isEqual:b[@"sessionUUID"]]', '[a isEqual:b]', 'boot-clock', 'boot-microseconds-same-session'),
    ('boot-session-bypass', '[a[@"sessionUUID"] isEqual:b[@"sessionUUID"]]', 'YES', 'boot-other', 'boot-different-uuid-same-time'),
    ('boot-legacy-adopt', 'if(STBootLegacyNeedsHold(previous,boot))', 'if(NO)', 'boot-legacy-hold', 'boot-legacy-hold-no-submit'),
    ('boot-read-recheck', '!STBSSameUUID(uuid,sizeof(uuid),again,n)', 'NO', 'boot-read-race', 'boot-read-race-refused'),
    ('boot-trim-history', 'journal[@"priorSnapshot"]=[previous copy];', 'NSMutableDictionary *trim=[previous mutableCopy];[trim removeObjectForKey:@"priorSnapshot"];journal[@"priorSnapshot"]=trim;', 'boot-legacy-rollover', 'boot-legacy-nested-history-retained'),
    ('default-skip-error', 'if(expectedSkip)defaultBandSkipped=YES;else failed=YES;', 'failed=YES;', 'core-default-skip', 'default-skip-handled-exit'),
    ('default-skip-owned', '[customKeys containsObject:key]||targets[key]!=nil,records[key]!=nil', '[customKeys containsObject:key]||targets[key]!=nil,NO', 'core-skip-failures', 'default-skip-existing-band-record-unresolved'),
    ('default-skip-display', 'if([freezer[@"state"] isEqual:@"applied_with_skips"])status[@"state"]=@"partial";', '(void)0;', 'core-default-skip', 'default-skip-visible-partial'),
]


def check_delimiters(text, label):
    """Lexical preparation check only; never a substitute for Apple compilation."""
    tokens = r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\''
    cleaned = re.sub(tokens, lambda m: ''.join('\n' if c == '\n' else ' ' for c in m[0]), text, flags=re.S)
    stack = []; pairs = {')': '(', ']': '[', '}': '{'}
    for position, c in enumerate(cleaned):
        if c in '([{': stack.append(c)
        elif c in pairs:
            if not stack or stack.pop() != pairs[c]:
                raise AssertionError(('unbalanced prepared source', label, text.count('\n', 0, position) + 1))
    if stack: raise AssertionError(('unclosed prepared source', label, stack))


def source_check():
    code, manifest = production()
    fixture = FIXTURE.read_text() + '\n' + '\n'.join(
        (S / 'Tools' / name).read_text() for name in
        ('test_core_runtime_cases.inc', 'test_capacity_runtime_cases.inc', 'test_service_mutant_cases.inc',
         'legacy0621_band_validation.inc', 'test_keyboard_runtime_cases.inc',
         'diagnostic_service_io.inc', 'test_diagnostic_runtime_cases.inc', 'test_boot_runtime_cases.inc'))
    check_delimiters(code, 'production-extraction')
    check_delimiters(fixture, 'fixture-and-cases')
    check_delimiters('T([x isEqual:@"pending"], "label"); /* [ignored */', 'lexical-positive')
    try: check_delimiters('T([x isEqual:@"pending", "label");', 'missing-bracket-negative')
    except AssertionError: pass
    else: raise AssertionError('lexical checker failed to reject missing bracket')
    required = ('STRunApply', 'STRunKnob', 'STRuntimeApply', 'STRuntimeRestore',
                'STRuntimeResume', 'STPolicyBeginRuntimeRestore',
                'STPolicyBeginRuntimeMutation', 'STPolicyWriteAllowed',
                'STBandGate', 'STBandReconcile', 'STBandOperate', 'STBandSubmit')
    for name in required:
        pattern = r'^(?:static )?(?:int|BOOL|void|NSDictionary\s*\*)\s*\b' + name + r'\([^;]*?\)\s*\{'
        if len(re.findall(pattern, code, re.M)) != 1:
            raise AssertionError(('missing/duplicate production definition', name))
        if re.search(pattern, fixture, re.M):
            raise AssertionError(('production function faked in fixture', name))
    if '#include "ServiceRuntime.inc"' not in fixture:
        raise AssertionError('fixture must compile verbatim extraction')
    scenarios = re.findall(r'\{ "([a-z-]+)", test\w+ \}', fixture)
    if len(scenarios) != 73 or len(scenarios) != len(set(scenarios)):
        raise AssertionError(('scenario table incomplete', scenarios))
    if len(MUTANTS) != 38 or len({row[0] for row in MUTANTS}) != 38:
        raise AssertionError('all 35 legacy + 3 default-skip distinct mutants are required')
    main, assembled = render(S, FIXTURE, '#include "ServiceRuntime.inc"', specs())
    body, line = recovery.recovery(S)
    if assembled[main].count(body) != 1 or assembled[main].count('static NSString *STPrefsRecoveryText(') != 1:
        raise AssertionError('shared recovery real definition missing/duplicate')
    if assembled[main].index(body) >= assembled[main].index('#include "test_capacity_runtime_cases.inc"'):
        raise AssertionError('shared recovery must precede capacity cases')
    if 'T([STPrefsRecoveryText(status) containsString:@"容量 1 项记录"],"capacity-recovery-display-one");' not in fixture:
        raise AssertionError('shared recovery capacity assertion must remain')
    for name, old, new, scenario, label in MUTANTS:
        if code.count(old) != 1 or old == new:
            raise AssertionError(('mutant anchor changed', name, code.count(old)))
        if scenario not in scenarios or '"' + label + '"' not in fixture:
            raise AssertionError(('mutant scenario/label missing', name))
        render(S, FIXTURE, '#include "ServiceRuntime.inc"', specs(), (old, new))
    recovery_inputs = {n: hashlib.sha256((S/n).read_bytes()).hexdigest() for n in
        ('Sources/Prefs/STPrefs.m', 'Tools/test_prefs_recovery.py', 'Tools/native_context.py')}
    return {'generated_files': sorted(assembled), 'mode': 'source/extraction ONLY', 'production_sha256': hashlib.sha256(code.encode()).hexdigest(),
            'recovery_sha256': hashlib.sha256(body.encode()).hexdigest(), 'recovery_source_line': line,
            'recovery_inputs': recovery_inputs,
            'extraction_ranges': manifest, 'scenarios_prepared': len(scenarios), 'scenario_names': scenarios,
            'negative_variants_prepared': len(MUTANTS), 'Apple_builds': 0,
            'Apple_executed': 0, 'device_executed': 0}


def native():
    if platform.system() != 'Darwin' or os.environ.get('GITHUB_ACTIONS') != 'true':
        print('SERVICE_RUNTIME_NATIVE_NOT_RUN: Darwin + GITHUB_ACTIONS=true required; local execution refused')
        return 2
    report = source_check()
    cases = report['scenario_names']
    resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
    variants = [('good', None, None, None)] + [
        (name, (old, new), case, label)
        for name, old, new, case, label in MUTANTS]
    with tempfile.TemporaryDirectory(prefix='swaptune-service-runtime-') as tmp:
        d = Path(tmp)
        for name, mutation, case, label in variants:
            if label:
                print('SERVICE_RUNTIME_CONTROL ' + name + ' ' + case, flush=True)
                control = subprocess.run([str(d / 'good'), case], capture_output=True,
                                         text=True, timeout=30)
                report_result(name, 'unmodified-control', case, control)
                require_good(control, [case])
            folder = d / (name + '-source')
            primary = materialize(S, FIXTURE, '#include "ServiceRuntime.inc"', specs(), folder, mutation)
            binary = d / name
            cmd = ['xcrun', '--sdk', 'macosx', 'clang', '-fobjc-arc', '-fblocks', '-Wall',
                   '-Werror=implicit-function-declaration', '-Werror=incompatible-pointer-types',
                   '-I' + str(S / 'Sources'), '-I' + str(folder), '-I' + str(S / 'Tools'), str(primary),
                   '-framework', 'Foundation', '-o', str(binary)]
            print('SERVICE_RUNTIME_BUILD ' + name, flush=True)
            subprocess.run(cmd, check=True, timeout=120)
            result = subprocess.run([str(binary)] + ([case] if case else []),
                                    capture_output=True, text=True, timeout=30)
            report_result(name, 'mutant' if label else 'unmodified-full', case, result)
            if label:
                require_mutant(result, case, label)
                print('SERVICE_RUNTIME_MUTANT_KILLED ' + name + ' SIGABRT ' + label, flush=True)
            else:
                require_good(result, cases)
                print(result.stdout, end='', flush=True)
    print('SERVICE_RUNTIME_COMPLETE REAL_PRODUCTION_FAKE_EXTERNAL_IO; NOT_DEVICE_OR_WATCH_INTEGRATION')
    return 0


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--native', action='store_true')
    parser.add_argument('--source-check', action='store_true')
    args = parser.parse_args()
    if args.native and args.source_check:
        parser.error('choose --native OR --source-check')
    if args.native:
        raise SystemExit(native())
    print(json.dumps(source_check(), ensure_ascii=False, indent=2))
