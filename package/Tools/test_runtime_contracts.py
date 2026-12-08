#!/usr/bin/env python3
"""Extract real Foundation authorization/journal code; Apple runner only."""
from pathlib import Path
import argparse,hashlib,json,os,platform,resource,signal,subprocess,tempfile
from native_context import extract, materialize, render
S=Path(__file__).resolve().parents[1]
FIXTURE=S/'Tools/test_runtime_contracts.m'
MARKER='#include "RuntimeContract.inc"'
SPECS=[
 ('STBootIdentity.h','static inline BOOL STBootUUIDObject(', '// End shared boot identity definitions.'),
 ('STPaths.h','BOOL STPathsStrictBoolean(id _Nullable value) {','static NSData * _Nullable STPathsReadAt('),
 ('STPaths.h','id _Nullable STPathsReadObjectSnapshot(NSString *leaf, NSData * _Nullable * _Nullable snapshot, NSError * _Nullable * _Nullable error) {','static BOOL STPathsWriteAt('),
 ('STPolicy.m','static _Thread_local BOOL gScope,','static NSString *STIdentity('),
 ('STPolicy.m','BOOL STPolicyTuningEnabled(void) {','#pragma mark - one-shot budget claim'),
 ('STBand.m','static BOOL STBandMainPath(','static NSDictionary *STBandInfo('),
 ('STBand.m','static BOOL STBandIsKeyboard(','static BOOL STBandChosen('),
 ('STBand.m','static STBPhase STBandPhase(','static STBInput STBandInput('),
 ('STCapacity.m','static BOOL STCapacityInteger(','static NSDictionary *STCapacityEncode('),
 ('STRuntime.m','static BOOL STRunInt32(','// syscall/write/readback is not atomic'),
 ('STPaths.h','BOOL STPathsWriteDataAtomic(NSData *data, NSString *leaf, NSError **error) {','// Diagnostic access shares the verified root and atomic primitive, not the'),
 ('STMutations.m','int STMutationBackupSave(void) {','int STMutationBackupShow(')]
def production():
    joined,_=extract(S,SPECS)
    # This fixture tests the real preference/journal writer, not diagnostic I/O.
    # Fail during source preparation if a future range again includes unrelated
    # diagnostic functions without their private root/account dependencies.
    if joined.count('BOOL STPathsWriteDataAtomic(')!=1:
        raise AssertionError('runtime extraction must retain the complete production writer')
    if any(name in joined for name in ('STPathsReadDiagnostic','STPathsUpdateDiagnostic',
                                      'STPathsOpenDirectory','stpMobile','stpGroup')):
        raise AssertionError('runtime extraction includes unrelated diagnostic storage')
    for mark in ('STPolicyBeginRuntimeMutation','STRunValidJournal','STBandValidateRecords','运行防重记录不得'):
        assert mark in joined,mark
    return joined
MUTANTS=[('stale-plan','![settings isEqual:object?:@{}]','(NO && ![settings isEqual:object?:@{}])','plan-mismatch'),
 ('restore-change','if(gRollback||!same)','if(gRollback||(!same&&!gRestoring))','restore-withdrawn'),
 ('journal-identity','!STBootWhole(boot[@"seconds"])','NO','bad-boot'),
 ('journal-downgrade','if(ok&&[leaf isEqual:ST_BACKUP_LEAF]&&[previous[@"schema"] intValue]==5)','if(NO&&ok&&[leaf isEqual:ST_BACKUP_LEAF]&&[previous[@"schema"] intValue]==5)','retain-schema5'),
 ('capacity-journal-bypass','if(!STCapacityDecodeRecord(journal[@"capacity"],&capacityRecord))return NO;','if(NO&&!STCapacityDecodeRecord(journal[@"capacity"],&capacityRecord))return NO;','capacity-malformed-journal'),
 ('capacity-boolean','CFGetTypeID((__bridge CFTypeRef)value)!=CFNumberGetTypeID()||','NO||','capacity-malformed-decode')]
def source_check():
    code=production();fixture=(S/'Tools/test_runtime_contracts.m').read_text()
    runtime=(S/'Sources/STRuntime.m').read_text();mut=(S/'Sources/STMutations.m').read_text()
    assert 'STPolicyBeginRuntimeMutation(dry,!enabled,settings,&reason)' in runtime
    assert 'STPolicyBeginRuntimeMutation(dry,YES,settings,&reason)' in runtime
    assert runtime.index('!STRunValidJournal(previous)')<runtime.index('NSMutableDictionary *journal;')
    assert 'STPolicyBeginRuntimeMutation' not in mut
    assert 'if([prior[@"schema"] intValue]==3||[prior[@"schema"] intValue]==5)' in mut
    assert 'python3 Tools/test_runtime_contracts.py --native' in (S/'Tools/check_native.sh').read_text()
    _,assembled=render(S,FIXTURE,MARKER,SPECS)
    assert '#import "STCapacity.h"' in fixture
    for definition in ('static BOOL STCapacityInteger(', 'BOOL STCapacityDecodeRecord('):
        assert code.count(definition)==1,definition
        assert definition not in fixture,'production decoder must not be faked'
    for label,old,new,marker in MUTANTS:
        assert code.count(old)==1,label
        assert marker in fixture,marker
        render(S,FIXTURE,MARKER,SPECS,(old,new))
    return {'production_extracted_sha256':hashlib.sha256(code.encode()).hexdigest(),'generated_files':sorted(assembled),'negative_variants_prepared':len(MUTANTS),'Apple_executed':False}
def native():
    if platform.system()!='Darwin' or os.environ.get('GITHUB_ACTIONS')!='true':
        print('RUNTIME_CONTRACT_NATIVE_NOT_RUN: approved Apple CI required; no local/iSH execution');return 2
    source_check();resource.setrlimit(resource.RLIMIT_CORE,(0,0))
    with tempfile.TemporaryDirectory(prefix='swaptune-runtime-contract-') as tmp:
        d=Path(tmp)
        for label,mutation,marker in [('good',None,None)]+[(n,(a,b),m) for n,a,b,m in MUTANTS]:
            folder=d/(label+'-source');primary=materialize(S,FIXTURE,MARKER,SPECS,folder,mutation);binary=d/label
            cmd=['xcrun','--sdk','macosx','clang','-fobjc-arc','-fblocks','-Wall','-Werror=nullability-completeness','-Werror=nullability','-Werror=nonnull','-I'+str(S/'Sources'),'-I'+str(folder),'-I'+str(S/'Tools'),str(primary),'-framework','Foundation','-o',str(binary)]
            print('RUNTIME_CONTRACT_BUILD '+label,flush=True);subprocess.run(cmd,check=True)
            p=subprocess.run([str(binary)],capture_output=True,text=True,timeout=30)
            print(p.stdout,end='',flush=True);print(p.stderr,end='',flush=True)
            if marker:
                assert p.returncode==-signal.SIGABRT and ('RUNTIME_CONTRACT_FAIL '+marker) in p.stderr,(label,p.returncode)
            else:assert p.returncode==0 and 'RUNTIME_CONTRACT_PASS' in p.stdout,p.returncode
    print('RUNTIME_CONTRACT_COMPLETE real_extracted_Foundation_with_fake_external_IO; NOT_DEVICE_OR_FULL_DAEMON');return 0
if __name__=='__main__':
    ap=argparse.ArgumentParser();ap.add_argument('--native',action='store_true');args=ap.parse_args()
    if args.native:raise SystemExit(native())
    print(json.dumps(source_check(),indent=2))
