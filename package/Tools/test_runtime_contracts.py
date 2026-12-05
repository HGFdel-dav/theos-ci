#!/usr/bin/env python3
"""Extract real Foundation authorization/journal code; Apple runner only."""
from pathlib import Path
import argparse,hashlib,json,os,platform,resource,signal,subprocess,tempfile
S=Path(__file__).resolve().parents[1]
def section(text,start,end):
    assert text.count(start)==1 and text.count(end)==1,(start,end)
    return start+text.split(start,1)[1].split(end,1)[0]
def production():
    policy=(S/'Sources/STPolicy.m').read_text();band=(S/'Sources/STBand.m').read_text()
    paths=(S/'Sources/STPaths.h').read_text();runtime=(S/'Sources/STRuntime.m').read_text();mut=(S/'Sources/STMutations.m').read_text()
    parts=[section(paths,'BOOL STPathsStrictBoolean(id _Nullable value) {','static NSData * _Nullable STPathsReadAt('),
      section(paths,'id _Nullable STPathsReadObjectSnapshot(NSString *leaf, NSData * _Nullable * _Nullable snapshot, NSError * _Nullable * _Nullable error) {','static BOOL STPathsWriteAt('),
      section(policy,'static _Thread_local BOOL gScope,','static NSString *STIdentity('),
      section(policy,'BOOL STPolicyTuningEnabled(void) {','#pragma mark - one-shot budget claim'),
      section(band,'static BOOL STBandMainPath(','static NSDictionary *STBandInfo('),
      section(band,'static STBPhase STBandPhase(','static STBInput STBandInput('),
      section(runtime,'static BOOL STRunInt32(','// syscall/write/readback is not atomic'),
      section(paths,'BOOL STPathsWriteDataAtomic(NSData *data, NSString *leaf, NSError **error) {','@interface STPathsSource'),
      section(mut,'int STMutationBackupSave(void) {','int STMutationBackupShow(')]
    joined='\n'.join(parts)
    for mark in ('STPolicyBeginRuntimeMutation','STRunValidJournal','STBandValidateRecords','运行防重记录不得'):
        assert mark in joined,mark
    return joined
MUTANTS=[('stale-plan','![settings isEqual:object?:@{}]','(NO && ![settings isEqual:object?:@{}])','plan-mismatch'),
 ('restore-change','if(gRollback||!same)','if(gRollback||(!same&&!gRestoring))','restore-withdrawn'),
 ('journal-identity','!STRunWhole(boot[@"seconds"])','NO','bad-boot'),
 ('journal-downgrade','if(ok&&[leaf isEqual:ST_BACKUP_LEAF]&&[previous[@"schema"] intValue]==5)','if(NO&&ok&&[leaf isEqual:ST_BACKUP_LEAF]&&[previous[@"schema"] intValue]==5)','retain-schema5')]
def source_check():
    code=production();fixture=(S/'Tools/test_runtime_contracts.m').read_text()
    runtime=(S/'Sources/STRuntime.m').read_text();mut=(S/'Sources/STMutations.m').read_text()
    assert 'STPolicyBeginRuntimeMutation(dry,!enabled,settings,&reason)' in runtime
    assert 'STPolicyBeginRuntimeMutation(dry,YES,settings,&reason)' in runtime
    assert runtime.index('!STRunValidJournal(previous)')<runtime.index('NSMutableDictionary *journal;')
    assert 'STPolicyBeginRuntimeMutation' not in mut
    assert 'if([prior[@"schema"] intValue]==3||[prior[@"schema"] intValue]==5)' in mut
    assert 'python3 Tools/test_runtime_contracts.py --native' in (S/'Tools/check_native.sh').read_text()
    for label,old,new,marker in MUTANTS:
        assert code.count(old)==1,label
        assert marker in fixture,marker
    return {'production_extracted_sha256':hashlib.sha256(code.encode()).hexdigest(),'negative_variants_prepared':len(MUTANTS),'Apple_executed':False}
def native():
    if platform.system()!='Darwin' or os.environ.get('GITHUB_ACTIONS')!='true':
        print('RUNTIME_CONTRACT_NATIVE_NOT_RUN: approved Apple CI required; no local/iSH execution');return 2
    source_check();resource.setrlimit(resource.RLIMIT_CORE,(0,0));code=production()
    with tempfile.TemporaryDirectory(prefix='swaptune-runtime-contract-') as tmp:
        d=Path(tmp)
        for label,text,marker in [('good',code,None)]+[(n,code.replace(a,b,1),m) for n,a,b,m in MUTANTS]:
            inc=d/'RuntimeContract.inc';inc.write_text(text);binary=d/label
            cmd=['xcrun','--sdk','macosx','clang','-fobjc-arc','-fblocks','-Wall','-Werror=nullability-completeness','-Werror=nullability','-Werror=nonnull','-I'+str(S/'Sources'),'-I'+str(d),str(S/'Tools/test_runtime_contracts.m'),'-framework','Foundation','-o',str(binary)]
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
