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

S = Path(__file__).resolve().parents[1]
FIXTURE = S / 'Tools/test_service_runtime_native.m'


def section(text, start, end):
    if text.count(start) != 1 or (end and text.count(end) != 1):
        raise AssertionError(('extraction boundary changed', start, end))
    tail = text.split(start, 1)[1]
    return start + (tail.split(end, 1)[0] if end else tail)


def production():
    names = ('STPaths.h', 'STPolicy.m', 'STBand.m', 'STRuntime.m', 'STMutations.m', 'STProbe.m', 'STCapacity.m')
    texts = {n: (S / 'Sources' / n).read_text() for n in names}
    specs = [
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
    pieces = []
    manifest = []
    for name, start, end in specs:
        body = section(texts[name], start, end)
        manifest.append({'source': name, 'start': start, 'end': end,
                         'sha256': hashlib.sha256(body.encode()).hexdigest()})
        pieces.append('// Verbatim extracted from Sources/' + name + '\n' + body)
    return '\n'.join(pieces), manifest


# Each mutant executes an isolated scenario and MUST abort with exactly its label.
# Compiler failure, timeout, crash without the label, and unrelated assertion fail
# are failures of this test driver, not evidence of detecting the intended defect.
MUTANTS = [
    ('stale-receipt', '[value[@"lifecycle"][@"journalSnapshot"] isEqual:journal]', 'YES', 'receipt', 'receipt-stale-restore-rejected'),
    ('restore-delegation', 'result=STRunApply(dry,NO,YES);', 'result=STRunApply(dry,NO,NO);', 'master-on', 'master-on-restored'),
    ('restore-master', 'BOOL enabled=configuredEnabled&&!restoreOnly;', 'BOOL enabled=configuredEnabled;', 'master-on', 'master-on-ok'),
    ('restore-lock', 'if(!dry&&daemonLease<0)', 'if(NO&&!dry&&daemonLease<0)', 'restore-lock', 'restore-lock-refused'),
    ('settings-binding', 'if(gRollback||!same)', 'if(gRollback)', 'settings-change', 'settings-no-submit'),
    ('quiesce-first', 'journal[@"quiesced"]=@YES;', 'journal[@"quiesced"]=@NO;', 'master-on', 'master-on-quiesced-before-submit'),
    ('unknown-replay', 'if(old&&STSmoothAttemptUnresolved([old[@"state"] UTF8String])&&!(restoring&&current==target))', 'if(NO&&old&&STSmoothAttemptUnresolved([old[@"state"] UTF8String])&&!(restoring&&current==target))', 'unknown', 'unknown-no-replay'),
    ('journal-validation', 'if(previous&&(!STRunValidJournal(previous)||![previous[@"device"] isEqual:device]))return EX_DATAERR;', 'if(previous&&![previous[@"device"] isEqual:device])return EX_DATAERR;', 'malformed', 'malformed-exit'),
    ('boot-rollover', '&&[previous[@"boot"] isEqual:boot]&&', '&&', 'prior-boot', 'prior-boot-no-submit'),
    ('false-success', 'exitCode=(failed||!sameInput||STPolicyCanceled())?EX_UNAVAILABLE:EX_OK;', 'exitCode=EX_OK;', 'residual', 'residual-not-success'),
    ('quiesced-apply', 'if(!restoreOnly&&[previous[@"quiesced"] boolValue])', 'if(NO&&!restoreOnly&&[previous[@"quiesced"] boolValue])', 'quiesced', 'quiesced-apply-refused'),
    ('resume-pending', 'if([journal[@"boot"] isEqual:boot]&&([journal[@"knobs"] count]||[journal[@"protectionRecords"] count]||journal[@"capacity"]))return EX_TEMPFAIL;', 'if(NO)return EX_TEMPFAIL;', 'resume-pending', 'resume-pending-refused'),
    ('resume-lock', 'if(mutationLease<0)return EX_TEMPFAIL;', 'if(NO&&mutationLease<0)return EX_TEMPFAIL;', 'resume-lock', 'resume-mutation-lock'),
    ('restore-enable', 'if(enable&&STPolicyRuntimeRestoreOnly())return EPERM;', 'if(NO&&enable&&STPolicyRuntimeRestoreOnly())return EPERM;', 'gate', 'restore-gate-enable'),
    ('core-defaults', '[work addObjectsFromArray:targets.allKeys];', '[work addObjectsFromArray:@[]];', 'core-original', 'core-original-partial'),
    ('core-override', 'else if(!errors[key])targets[key]=value;', 'else if(!errors[key]){}', 'core-override', 'core-override-applied'),
    ('core-range', 'target>high', 'NO', 'core-original', 'core-original-partial'),
    ('core-retarget', 'if(old&&!restoring&&!STSmoothRetargetAllowed', 'if(NO&&old&&!restoring&&!STSmoothRetargetAllowed', 'core-external', 'core-external-before-not-retargeted'),
    ('core-old-receipt', '[value[@"parameterPolicy"] isEqual:@"original-core-v1"]', 'YES', 'core-policy', 'core-old-policy-receipt-rejected'),
    ('core-cancel-record', 'if(old)records[key]=old;else [records removeObjectForKey:key];', '(void)old;', 'core-retarget-cancel', 'retarget-cancel-prior-record'),
    ('core-target-collision', 'if(targetContainerInvalid)break;', 'if(targetContainerInvalid||errors[@"targets"])break;', 'core-target-name', 'target-name-keeps-valid-items'),
    ('core-prior-evidence', 'if(old)row[@"previousAfter"]=old[@"after"];', '(void)old;', 'core-retarget-save', 'retarget-save-keeps-evidence'),
    ('capacity-stale-time', '&&STRunReceiptFresh(time)&&', '&&', 'capacity-fresh', 'capacity-old-time-rejected'),
    ('capacity-restore-false-success', 'case STCapRestoreDeferred:state=@"deferred";', 'case STCapRestoreDeferred:state=@"unchanged";', 'capacity-decrease', 'capacity-restore-not-fake-success'),
    ('capacity-record-binding', '![value[@"capacityRecord"] isEqual:journal[@"capacity"]?:@{}]', 'NO', 'capacity-persistence', 'capacity-stale-record-refused'),
    ('capacity-restore-permission', 'gDryRun||gRestoring||gRestoreOnly||gRollback||', 'gDryRun||gRollback||', 'capacity-permission', 'capacity-no-restore-permission'),
    ('restore-clear', '!enable&&!STPolicyRuntimeRestoreOnly()&&!STBClearStillRequested', '!enable&&!STBClearStillRequested', 'gate', 'restore-gate-clear'),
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
    fixture = FIXTURE.read_text() + '\n' + (S / 'Tools/test_core_runtime_cases.inc').read_text() + '\n' + (S / 'Tools/test_capacity_runtime_cases.inc').read_text()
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
    if len(scenarios) < 15 or len(scenarios) != len(set(scenarios)):
        raise AssertionError(('scenario table incomplete', scenarios))
    for name, old, new, scenario, label in MUTANTS:
        if code.count(old) != 1 or old == new:
            raise AssertionError(('mutant anchor changed', name, code.count(old)))
        if scenario not in scenarios or '"' + label + '"' not in fixture:
            raise AssertionError(('mutant scenario/label missing', name))
    return {'mode': 'source/extraction ONLY', 'production_sha256': hashlib.sha256(code.encode()).hexdigest(),
            'extraction_ranges': manifest, 'scenarios_prepared': len(scenarios),
            'negative_variants_prepared': len(MUTANTS), 'Apple_builds': 0,
            'Apple_executed': 0, 'device_executed': 0}


def native():
    if platform.system() != 'Darwin' or os.environ.get('GITHUB_ACTIONS') != 'true':
        print('SERVICE_RUNTIME_NATIVE_NOT_RUN: Darwin + GITHUB_ACTIONS=true required; local execution refused')
        return 2
    source_check()
    resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
    code, _ = production()
    variants = [('good', code, None, None)] + [
        (name, code.replace(old, new, 1), case, label)
        for name, old, new, case, label in MUTANTS]
    with tempfile.TemporaryDirectory(prefix='swaptune-service-runtime-') as tmp:
        d = Path(tmp)
        for name, body, case, label in variants:
            (d / 'ServiceRuntime.inc').write_text(body)
            binary = d / name
            cmd = ['xcrun', '--sdk', 'macosx', 'clang', '-fobjc-arc', '-fblocks', '-Wall',
                   '-Werror=implicit-function-declaration', '-Werror=incompatible-pointer-types',
                   '-I' + str(S / 'Sources'), '-I' + str(d), str(FIXTURE),
                   '-framework', 'Foundation', '-o', str(binary)]
            print('SERVICE_RUNTIME_BUILD ' + name, flush=True)
            subprocess.run(cmd, check=True, timeout=120)
            result = subprocess.run([str(binary)] + ([case] if case else []),
                                    capture_output=True, text=True, timeout=30)
            if label:
                failures = re.findall(r'^SERVICE_RUNTIME_FAIL (.+)$', result.stderr, re.M)
                if result.returncode != -signal.SIGABRT or failures != [label]:
                    raise AssertionError((name, result.returncode, failures, result.stdout, result.stderr))
                print('SERVICE_RUNTIME_MUTANT_KILLED ' + name + ' SIGABRT ' + label, flush=True)
            elif result.returncode or 'SERVICE_RUNTIME_PASS ' not in result.stdout:
                raise AssertionError(('good', result.returncode, result.stdout, result.stderr))
            else:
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
