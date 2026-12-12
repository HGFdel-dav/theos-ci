#!/usr/bin/env python3
"""Current exact diagnostic gate, followed by the unchanged db92c41 complete gate."""
import argparse, hashlib, json, os, pathlib, platform, shutil, subprocess, sys, tempfile
sys.dont_write_bytecode=True
from check_scope import ROOT, BASE, check, restore, fixture_git, require, sha
C=ROOT/'ci/dyyy-rotation-diagnostic';T=C/'tests'
def inventory():
    return {p.name:(sha(p.read_bytes()),p.stat().st_mode&0o777) for p in (ROOT/'debs/DYYY').iterdir() if p.is_file()}
def main():
    p=argparse.ArgumentParser();p.add_argument('--output',required=True);p.add_argument('--source-only',action='store_true');p.add_argument('--local-candidate',action='store_true');a=p.parse_args()
    out=pathlib.Path(a.output).resolve();out.mkdir(parents=True,exist_ok=False)
    result={'state':'INCOMPLETE','stages':[],'source_only':a.source_only,'local_candidate':a.local_candidate,'apple_foundation_executed':False,'ios_compiled':False,'ios_executed':False,'legacy_full_executed':False}
    env=dict(os.environ,PYTHONDONTWRITEBYTECODE='1',GIT_NO_LAZY_FETCH='1',GIT_TERMINAL_PROMPT='0');env.pop('DYYY_FOUR_SOURCE',None)
    before=inventory()
    def save(): (out/'RESULT.json').write_text(json.dumps(result,indent=2)+'\n')
    def run(label,command,limit=240,childenv=None,cwd=ROOT):
        log=out/(label+'.log')
        with log.open('wb') as f:
            try:
                r=subprocess.run(command,cwd=cwd,env=childenv or env,stdout=f,stderr=subprocess.STDOUT,timeout=limit)
                code=r.returncode
            except subprocess.TimeoutExpired:
                code=124
        result['stages'].append({'label':label,'command':command,'exit':code,'sha256':sha(log.read_bytes())});save()
        print('STAGE',label,'exit',code,flush=True);require(code==0,label+' failed; no retry')
    try:
        gate=[sys.executable,'-S',str(ROOT/'ci/dyyy-four-work/check_inputs.py')]
        if a.local_candidate:gate+=['--local-candidate']
        run('actual-current-exact-inputs',gate)
        run('actual-current-diagnostic-scope',[sys.executable,'-S',str(C/'check_scope.py')])
        run('diagnostic-scope-real-copies',[sys.executable,'-S',str(T/'test_scope.py')])
        run('diagnostic-inputs-readonly-fixtures',[sys.executable,'-S',str(T/'test_diagnostic_inputs.py')])
        if not a.source_only:
            require(platform.system()=='Darwin' and shutil.which('xcrun'),'REQUIRED_APPLE_HOST_UNAVAILABLE; use --source-only only for explicitly partial host checks')
        run('actual-trace-syntax-policy-mutants',[sys.executable,'-S',str(T/'run_local_checks.py'),'--output',str(out/'syntax-policy')])
        replay=T/('replay_driver.py' if a.source_only else 'native_driver.py')
        require(replay.is_file(),'REQUIRED_TRACE_REPLAY_DRIVER_UNAVAILABLE: '+replay.name)
        command=[sys.executable,'-S',str(replay),'--source',str(ROOT/'debs/DYYY'),'--output',str(out/'trace-replay')]
        if a.source_only:command+=['--mutants']
        run('actual-trace-apple-foundation' if not a.source_only else 'actual-trace-host-replay',command,limit=300)
        replay_result=json.loads((out/'trace-replay/RESULT.json').read_bytes())
        require(replay_result.get('ok') is True,'trace replay did not prove success')
        if not a.source_only:
            require(replay_result.get('apple_foundation_executed') is True,'native replay did not confirm actual Apple Foundation execution')
            result['apple_foundation_executed']=True
        run('actual-c-store-boundaries',[sys.executable,'-S',str(T/'run_store_tests.py'),'--report',str(out/'STORE.md')],limit=300)
        with tempfile.TemporaryDirectory(prefix='dyyy41121-exact-prior-') as temp:
            fixture=pathlib.Path(temp)/'source';result['projection']=restore(ROOT,fixture)
            oldenv=fixture_git(ROOT,fixture)
            run('restored-original160-exact-input-gate',[sys.executable,'-S',str(fixture/'ci/dyyy-four-work/check_inputs.py')],childenv=oldenv,cwd=fixture)
            # No local-candidate here: HEAD, all 160 inputs, original 9 fixtures, and both old full runners are exact db92c41.
            command=[sys.executable,'-S',str(fixture/'ci/dyyy-four-work/run_ci.py'),'--output',str(out/'prior-complete')]
            if a.source_only:command+=['--source-only']
            run('unchanged-original-rotation-and-full-regressions',command,limit=2400,childenv=oldenv,cwd=fixture)
            old=json.loads((out/'prior-complete/RESULT.json').read_bytes());result['prior_result']=old
            require(len(old['stages'])==6,'unchanged rotation gate must execute six stages')
            prior=old.get('prior_result',{});require(len(prior.get('stages',[]))==21,'unchanged full gate must execute twenty-one stages')
            result['legacy_full_executed']=True
        require(inventory()==before,'products changed during CI')
        result['state']='SOURCE_HOST_AND_EXACT_PRIOR_SOURCE_PASS_NATIVE_PENDING' if a.source_only else 'APPLE_DIAGNOSTIC_AND_EXACT_PRIOR_FULL_PASS'
        return 0
    except BaseException as error:
        result.update(state='FAILED_OR_INTERRUPTED',error_type=type(error).__name__,error=str(error));raise
    finally:
        result['products_unchanged']=inventory()==before;save()
if __name__=='__main__':
    try:sys.exit(main())
    except (OSError,ValueError,subprocess.SubprocessError) as error:print('DIAGNOSTIC_COMPLETE_CI_FAILED: '+str(error),file=sys.stderr);sys.exit(1)
