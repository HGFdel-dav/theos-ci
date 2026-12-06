#!/usr/bin/env python3
"""Complete source gates + exact new Foundation fixture + unchanged old speed native suite."""
import argparse, hashlib, importlib.util, io, json, os, pathlib, platform, shutil, subprocess, tarfile, tempfile
ROOT=pathlib.Path(__file__).resolve().parents[2]
C=ROOT/'ci/dyyy-regex-cache'; LEGACY=ROOT/'ci/dyyy-speed-label-sync'
BASE='23bed62248fd177f173b7a0998cae468b980be7a'
OLD='191fdc3a319f08739a15417cceebbf4f4acc6a51'

def hashfile(p): return hashlib.sha256(p.read_bytes()).hexdigest()
def require(ok,message):
    if not ok: raise ValueError(message)
def archive(commit,dest):
    # Ask Git for this subtree only: archive on a partial clone may prefetch unrelated blobs.
    raw=subprocess.run(['git','ls-tree','-rz',commit+':debs/DYYY'],cwd=ROOT,stdout=subprocess.PIPE,stderr=subprocess.PIPE,check=True,timeout=60).stdout
    entries=[]
    for line in raw.split(b'\0'):
        if not line: continue
        meta,name=line.split(b'\t',1); mode,kind,oid=meta.split(); name=name.decode()
        require(kind==b'blob' and mode in (b'100644',b'100755') and pathlib.PurePosixPath(name).name==name,'unexpected source tree entry')
        entries.append((name,mode,oid))
    require(len(entries)==83 and len({x[0] for x in entries})==83,'tree must have 83 project files')
    payload=subprocess.run(['git','cat-file','--batch'],cwd=ROOT,input=b'\n'.join(x[2] for x in entries)+b'\n',stdout=subprocess.PIPE,stderr=subprocess.PIPE,check=True,timeout=60).stdout
    stream=io.BytesIO(payload)
    for name,mode,oid in entries:
        header=stream.readline().split(); require(len(header)==3 and header[0]==oid and header[1]==b'blob','Git blob response mismatch')
        size=int(header[2]); data=stream.read(size); require(len(data)==size and stream.read(1)==b'\n','Git blob truncated')
        require(hashlib.sha1(b'blob '+str(size).encode()+b'\0'+data).hexdigest().encode()==oid,'Git blob hash mismatch')
        p=dest/name; p.parent.mkdir(parents=True,exist_ok=True); p.write_bytes(data); os.chmod(p,0o755 if mode==b'100755' else 0o644)
    require(stream.read()==b'','Git batch unexpected tail')

def inventory(root): return {p.name:(hashfile(p),p.stat().st_mode&0o777) for p in sorted(root.iterdir())}

p=argparse.ArgumentParser(); p.add_argument('--source-only',action='store_true'); p.add_argument('--output',required=True); args=p.parse_args()
OUT=pathlib.Path(args.output).resolve(); OUT.mkdir(parents=True,exist_ok=True)
if not args.source_only: require(platform.system()=='Darwin' and shutil.which('xcrun'),'REQUIRED_NATIVE_UNAVAILABLE')
receipts=[]
def run(label,command,cwd=None,env=None,limit=120):
    result=subprocess.run(command,cwd=cwd,env=env,stdout=subprocess.PIPE,stderr=subprocess.PIPE,timeout=limit)
    log=result.stdout+result.stderr; (OUT/(label+'.log')).write_bytes(log)
    receipts.append({'label':label,'command':command,'exit':result.returncode,'log_sha256':hashlib.sha256(log).hexdigest()})
    print('STAGE',label,'exit',result.returncode,flush=True)
    if result.returncode!=0:
        print(log.decode(errors='replace')[-6000:],flush=True)
        raise ValueError(label+' failed')
    return log

with tempfile.TemporaryDirectory(prefix='dyyy-complete-regex-') as temp:
    W=pathlib.Path(temp); R=W/'regex'; R.mkdir(); archive(BASE,R/'before')
    shutil.copytree(ROOT/'debs/DYYY',R/'source')
    shutil.copytree(C/'tests',R/'tests')
    (R/'evidence/baseline-recovery').mkdir(parents=True)
    shutil.copy2(C/'baseline-tree.json',R/'evidence/baseline-recovery/dyyy-tree.json')
    env=dict(os.environ); env.pop('DYYY_REGEX_SOURCE',None)
    native_original=hashfile(R/'tests/native_regex.m')
    run('regex-fixture-prepared',[os.sys.executable,'-S',str(R/'tests/prepare_native_regex.py')],env=env)
    require(hashfile(R/'tests/native_regex.m')==native_original,'prepared fixture changed from committed input')
    run('regex-source-14',[os.sys.executable,'-S',str(R/'tests/test_regex_source.py')],env=env)
    run('regex-real-mutants-9',[os.sys.executable,'-S',str(R/'tests/run_regex_mutations.py')],env=env)
    spec=importlib.util.spec_from_file_location('regex_contract',R/'tests/test_regex_source.py'); contracts=importlib.util.module_from_spec(spec); spec.loader.exec_module(contracts)
    before=inventory(R/'before'); actual=inventory(R/'source')
    normalized=R/'source/DYYY.xm'; inverse=normalized.read_text()
    for old,new in contracts.replacements():
        require(inverse.count(new)==1,'normalization caller mismatch'); inverse=inverse.replace(new,old)
    require(inverse==(R/'before/DYYY.xm').read_text(),'old source normalization mismatch')
    body=contracts.method((R/'source/DYYYUtils.m').read_text())
    require((R/'source/DYYYUtils.m').read_text().replace('#pragma mark - 固定正则缓存\n\n'+body+'\n\n','')==(R/'before/DYYYUtils.m').read_text(),'tool normalization mismatch')
    O=W/'legacy'; (O/'tests').mkdir(parents=True); (O/'evidence').mkdir()
    archive(OLD,O/'old-before')
    (O/'source/debs').mkdir(parents=True); shutil.copytree(R/'before',O/'source/debs/DYYY')
    for name in ('test_speed_label_sync.py','native_speed_label.m'): shutil.copy2(LEGACY/'tests'/name,O/'tests'/name)
    old_manifest=json.loads((LEGACY/'BASELINE.json').read_text()); old_manifest['source']=str(O/'old-before')
    (O/'evidence/BASELINE.json').write_text(json.dumps(old_manifest,indent=2)+'\n')
    old_env=dict(env,DYYY_TEST_ROOT=str(O),DYYY_BASELINE_JSON=str(O/'evidence/BASELINE.json'))
    run('legacy-source-7-normalized-only-new-regex-delta',[os.sys.executable,'-S',str(O/'tests/test_speed_label_sync.py'),'SourceContract'],env=old_env)
    previous_env={k:os.environ.get(k) for k in ('DYYY_TEST_ROOT','DYYY_BASELINE_JSON')}
    os.environ.update({k:old_env[k] for k in previous_env})
    try:
        spec=importlib.util.spec_from_file_location('legacy_contract',O/'tests/test_speed_label_sync.py'); legacy=importlib.util.module_from_spec(spec); spec.loader.exec_module(legacy)
        normalized_native=legacy.native_source()
        for source in (R/'source').iterdir(): shutil.copy2(source,O/'source/debs/DYYY'/source.name)
        actual_native=legacy.native_source()
        require(actual_native==normalized_native,'speed native excerpts changed after new regex addition')
    finally:
        for key,value in previous_env.items():
            if value is None: os.environ.pop(key,None)
            else: os.environ[key]=value
    result={'source_contracts':14,'real_bad_source_copies':9,'legacy_source_contracts':7,'legacy_tests_unchanged_sha256':hashfile(LEGACY/'tests/test_speed_label_sync.py'),'legacy_normalization_scope':'exact inverse of reviewed new regex delta; original native test later reads actual candidate','actual_speed_native_source_sha256':hashlib.sha256(actual_native.encode()).hexdigest(),'actual_regex_fixture_sha256':native_original,'native_required':not args.source_only,'native_results':[]}
    if not args.source_only:
        native=R/'tests/native_regex.m'; binary=W/'regex-native'
        run('regex-native-compile',['xcrun','--sdk','macosx','clang','-std=gnu11','-fobjc-arc','-fblocks','-Wall','-Wextra','-Werror','-framework','Foundation',str(native),'-o',str(binary)],limit=90)
        native_log=run('regex-native-run',[str(binary)],limit=30)
        labels=json.loads((R/'evidence/NATIVE-PREPARED.json').read_text())['native_pass_labels']
        actual_labels=[line[5:] for line in native_log.decode().splitlines() if line.startswith('PASS ')]
        require(actual_labels==labels and 'NATIVE_REGEX_FIXTURE_PASS' in native_log.decode(),'native labels incomplete')
        result['native_results'].append({'suite':'regex','cases':6,'binary_sha256':hashfile(binary),'status':'PASS'})
        run('legacy-native-actual-candidate',[os.sys.executable,'-S',str(O/'tests/test_speed_label_sync.py'),'--require-native','NativeBehavior.test_production_excerpt_runtime'],env=old_env,limit=120)
        result['native_results'].append({'suite':'legacy_speed','status':'PASS','exact_original_test':True})
    require(inventory(R/'source')==actual,'source altered during gates')
    result['stages']=receipts; result['scope']='source and macOS Foundation only; not iOS app hooks, trust or effects'
    (OUT/'TEST-RESULT.json').write_text(json.dumps(result,indent=2)+'\n')
    print('COMPLETE_SOURCE_AND_NATIVE_GATES_PASS' if not args.source_only else 'SOURCE_GATES_PASS_NATIVE_NOT_RUN',flush=True)
