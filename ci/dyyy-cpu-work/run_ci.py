#!/usr/bin/env python3
"""CPU source gates and exact production fixture; legacy gates use a proved inverse projection."""
import argparse, hashlib, importlib.util, io, json, os, pathlib, platform, shutil, subprocess, sys, tempfile
sys.dont_write_bytecode=True
ROOT=pathlib.Path(__file__).resolve().parents[2]; C=ROOT/'ci/dyyy-cpu-work'
BASE='81342042c2092c3a4fe6a24d0b351db458767c22'
def sha(p): return hashlib.sha256(p.read_bytes()).hexdigest()
def require(ok,msg):
    if not ok: raise ValueError(msg)
def inventory(root): return {p.name:(sha(p),p.stat().st_mode&511) for p in sorted(root.iterdir())}
def archive(commit,dest):
    raw=subprocess.run(['git','ls-tree','-rz',commit+':debs/DYYY'],cwd=ROOT,capture_output=True,check=True,timeout=60).stdout
    entries=[]
    for line in raw.split(b'\0'):
        if not line: continue
        meta,name=line.split(b'\t',1); mode,kind,oid=meta.split(); name=name.decode()
        require(kind==b'blob' and mode in (b'100644',b'100755') and pathlib.PurePosixPath(name).name==name,'unexpected baseline tree')
        entries.append((name,mode,oid))
    require(len(entries)==83 and len({e[0] for e in entries})==83,'baseline incomplete')
    rawfile=tempfile.TemporaryFile()
    subprocess.run(['git','cat-file','--batch'],cwd=ROOT,input=b'\n'.join(e[2] for e in entries)+b'\n',stdout=rawfile,check=True,timeout=60)
    rawfile.seek(0);stream=rawfile;dest.mkdir()
    for name,mode,oid in entries:
        head=stream.readline().split(); require(len(head)==3 and head[:2]==[oid,b'blob'],'bad baseline blob header')
        size=int(head[2]);p=dest/name;h=hashlib.sha1();h.update(b'blob '+str(size).encode()+b'\0');remaining=size
        with p.open('wb') as out:
            while remaining:
                data=stream.read(min(65536,remaining));require(bool(data),'truncated baseline blob');out.write(data);h.update(data);remaining-=len(data)
            require(stream.read(1)==b'\n','truncated baseline separator')
        require(h.hexdigest().encode()==oid,'wrong baseline blob');os.chmod(p,int(mode[-3:],8))
    require(stream.read()==b'','extra baseline bytes')
    rawfile.close()

def main():
    p=argparse.ArgumentParser(); p.add_argument('--source-only',action='store_true'); p.add_argument('--output',required=True); args=p.parse_args()
    out=pathlib.Path(args.output).resolve(); out.mkdir(parents=True,exist_ok=False)
    require(args.source_only or (platform.system()=='Darwin' and shutil.which('xcrun')),'REQUIRED_NATIVE_UNAVAILABLE')
    actual=inventory(ROOT/'debs/DYYY'); stages=[]
    env=dict(os.environ,PYTHONDONTWRITEBYTECODE='1',GIT_NO_LAZY_FETCH='1',GIT_TERMINAL_PROMPT='0')
    env.pop('DYYY_CPU_SOURCE',None)
    def run(label,cmd,childenv=None,limit=120):
        result=subprocess.run(cmd,capture_output=True,env=childenv or env,timeout=limit)
        log=result.stdout+result.stderr; (out/(label+'.log')).write_bytes(log)
        stages.append({'label':label,'command':cmd,'exit':result.returncode,'log_sha256':hashlib.sha256(log).hexdigest()})
        (out/'STAGES.json').write_text(json.dumps(stages,indent=2)+'\n')
        print('STAGE',label,'exit',result.returncode,flush=True)
        if result.returncode!=0: print(log.decode(errors='replace')[-4000:],flush=True)
        require(result.returncode==0,label+' failed')
        return log
    run('exact-input-real-fixtures-9',[sys.executable,'-S',str(C/'test_inputs.py')],limit=180)
    with tempfile.TemporaryDirectory(prefix='dyyy-cpu-complete-') as temp:
        w=pathlib.Path(temp); archive(BASE,w/'before'); shutil.copytree(ROOT/'debs/DYYY',w/'source')
        shutil.copytree(C/'tests',w/'tests',ignore=shutil.ignore_patterns('generated','__pycache__'))
        (w/'evidence').mkdir(); shutil.copyfile(C/'baseline-delivered.json',w/'evidence/BASELINE-MANIFEST.json'); shutil.copyfile(C/'BASELINE.json',w/'AUTHORIZATION-AND-BASELINE.json')
        run('cpu-source-20',[sys.executable,'-S',str(w/'tests/test_cpu_source.py')])
        run('cpu-real-source-mutants-10',[sys.executable,'-S',str(w/'tests/run_cpu_mutations.py')],limit=180)
        native=w/'tests/native'
        run('cpu-native-prepare',[sys.executable,'-S',str(native/'driver.py'),'--prepare-only'])
        run('cpu-extractor-12',[sys.executable,'-S',str(native/'test_prepare_native.py')])
        run('cpu-native-driver-6',[sys.executable,'-S',str(native/'test_driver.py')])
        run('cpu-native-mutants-6-prepared' if args.source_only else 'cpu-native-real-mutants-6',[sys.executable,'-S',str(native/'run_mutations.py'),'--prepare-only' if args.source_only else '--require-native','--output',str(out/'native-mutants')],limit=1000)
        if not args.source_only: run('cpu-native-23',[sys.executable,'-S',str(native/'driver.py'),'--require-native'],limit=190)
        else: print('NATIVE_EXECUTION_NOT_REQUESTED_CPU_NATIVE0',flush=True)
        saved=out/'cpu-native'; saved.mkdir()
        for f in (native/'generated').iterdir():
            if f.suffix in ('.m','.json','.log'): shutil.copyfile(f,saved/f.name)
        spec=importlib.util.spec_from_file_location('cpu_contract',w/'tests/test_cpu_source.py'); module=importlib.util.module_from_spec(spec); spec.loader.exec_module(module)
        legacy=w/'legacy-project'; (legacy/'ci').mkdir(parents=True)
        for dirname in ('dyyy-regex-cache','dyyy-speed-label-sync'):
            shutil.copytree(ROOT/'ci'/dirname,legacy/'ci'/dirname)
        shutil.copytree(w/'source',legacy/'debs/DYYY')
        projected=legacy/'debs/DYYY'
        # Strict source contract above proves these are exactly the only CPU/version deltas.
        (projected/'DYYYFloatClearButton.xm').write_text(module.normalized_clear((w/'source/DYYYFloatClearButton.xm').read_text()))
        for filename in ('DYYYFloatClearButton.h','DYYYFloatingButtonCoordinator.m','DYYYConstants.h','control'):
            require((projected/filename).read_bytes()!=(w/'before'/filename).read_bytes(),'missing expected CPU delta')
            shutil.copyfile(w/'before'/filename,projected/filename)
        require(inventory(projected)==inventory(w/'before'),'legacy projection must be exact full baseline83')
        excerpt_names=('DYYY.xm','DYYYUtils.h','DYYYUtils.m','DYYYFloatSpeedButton.m')
        for name in excerpt_names:
            require((projected/name).read_bytes()==(w/'source'/name).read_bytes(),'actual regex/speed excerpt carrier changed')
        # Keep original legacy driver and tests byte-for-byte; Git is read-only against real history.
        gitdir=subprocess.check_output(['git','rev-parse','--absolute-git-dir'],cwd=ROOT,env=env,timeout=30).decode().strip()
        legacyenv=dict(env,GIT_DIR=gitdir,GIT_WORK_TREE=str(legacy))
        cmd=[sys.executable,'-S',str(legacy/'ci/dyyy-regex-cache/run_ci.py'),'--output',str(out/'legacy-regressions')]
        if args.source_only: cmd+=['--source-only']
        run('legacy-unchanged-all-required-gates',cmd,childenv=legacyenv,limit=600)
        require(inventory(w/'source')==actual and inventory(ROOT/'debs/DYYY')==actual,'candidate source changed during checks')
        result={'status':'SOURCE_CHECKED_NATIVE_PENDING' if args.source_only else 'SOURCE_AND_REQUIRED_NATIVE_PASS','parent':BASE,'product_files':83,'cpu_source_contracts':20,'cpu_real_source_mutants':10,'cpu_extractor_tests':12,'cpu_driver_tests':6,'cpu_native_cases_executed':0 if args.source_only else 23,'cpu_native_bad_variants_executed':0 if args.source_only else 6,'cpu_native_prepared_cases':23,'cpu_native_bad_variants_prepared':6,'legacy_driver_unchanged':sha(ROOT/'ci/dyyy-regex-cache/run_ci.py'),'legacy_projection':'Only CPU/version delta strictly inverted; all 83 files equal approved41.1.2. Legacy regex and speed native excerpt carrier files byte-identical to actual41.1.3 candidate. Not a full UIKit product run.','actual_excerpt_carriers':{n:sha(w/'source'/n) for n in excerpt_names},'native_required':not args.source_only,'stages':stages,'scope':'Source, extraction, controlled macOS Foundation fixture only. Not iOS hooks, device trust, real timer scheduling or CPU benefit.'}
        (out/'TEST-RESULT.json').write_text(json.dumps(result,indent=2)+'\n')
        print('COMPLETE_CPU_SOURCE_AND_REQUIRED_NATIVE_PASS' if not args.source_only else 'COMPLETE_CPU_SOURCE_PASS_NATIVE_NOT_RUN',flush=True)
    return 0
if __name__=='__main__':
    try: sys.exit(main())
    except (OSError,ValueError,subprocess.SubprocessError) as e:
        print('CPU_COMPLETE_GATES_FAIL: '+str(e),file=sys.stderr); sys.exit(1)
