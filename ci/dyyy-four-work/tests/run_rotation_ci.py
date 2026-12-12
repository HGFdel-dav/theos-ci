#!/usr/bin/env python3
"""Verify the current candidate, then execute the unchanged prior complete gate."""
from pathlib import Path
import argparse,hashlib,json,os,platform,shutil,subprocess,sys,tempfile
from rotation_projection import BASE,project_products,sha
C=Path(__file__).resolve().parents[1];ROOT=C.parents[1]
def git(*args):return subprocess.check_output(['git','-C',str(ROOT),*args],stderr=subprocess.PIPE,timeout=60)
def inventory(p):return {x.name:(sha(x.read_bytes()),x.stat().st_mode&511) for x in p.iterdir()}
def main():
 p=argparse.ArgumentParser();p.add_argument('--output',required=True);p.add_argument('--source-only',action='store_true');p.add_argument('--local-candidate',action='store_true');a=p.parse_args()
 if not a.source_only and platform.system()!='Darwin':raise SystemExit('REQUIRED_APPLE_HOST_UNAVAILABLE')
 out=Path(a.output).resolve();out.mkdir(parents=True,exist_ok=False)
 result={'state':'INCOMPLETE','stages':[],'apple_host_executed':False,'ios_executed':False};before=inventory(ROOT/'debs/DYYY')
 env=dict(os.environ,PYTHONDONTWRITEBYTECODE='1',GIT_NO_LAZY_FETCH='1',GIT_TERMINAL_PROMPT='0')
 def run(label,cmd,limit=240):
  log=out/(label+'.log')
  with log.open('wb') as f:r=subprocess.run(cmd,cwd=ROOT,env=env,stdout=f,stderr=subprocess.STDOUT,timeout=limit)
  result['stages'].append({'label':label,'command':cmd,'exit':r.returncode,'sha256':sha(log.read_bytes())});(out/'RESULT.json').write_text(json.dumps(result,indent=2)+'\n');print('STAGE',label,'exit',r.returncode,flush=True)
  if r.returncode:raise ValueError(label+' failed; no retry')
 try:
  gate=[sys.executable,'-S',str(C/'check_inputs.py')]
  if a.local_candidate:gate+=['--local-candidate']
  run('current-inputs',gate)
  run('committed-input-fixtures',[sys.executable,'-S',str(C/'test_inputs.py')])
  if a.local_candidate:run('local-input-fixtures',[sys.executable,'-S',str(C/'test_inputs_local.py')])
  run('rotation-projection-tests',[sys.executable,'-S',str(C/'tests/test_rotation_projection.py')])
  run('actual-production-rotation-replay',[sys.executable,'-S',str(C/'tests/run_rotation_host.py'),'--source',str(ROOT/'debs/DYYY'),'--output',str(out/'rotation-replay')])
  run('actual-production-mutants',[sys.executable,'-S',str(C/'tests/run_rotation_mutants.py'),'--source',str(ROOT/'debs/DYYY'),'--output',str(out/'rotation-mutants')])
  with tempfile.TemporaryDirectory(prefix='dyyy-prior-complete-') as temp:
   fixture=Path(temp)/'source';fixture.mkdir()
   result['projection']=project_products(ROOT/'debs/DYYY',fixture/'debs/DYYY')
   rel='ci/dyyy-four-work/INPUTS.json';manifest=git('show',BASE+':'+rel);m=json.loads(manifest)
   assert len(m['files'])+1==150
   # Restore exact prior CI/test bytes and prove all projected product bytes match its manifest.
   for name,row in m['files'].items():
    data=git('show',BASE+':'+name);assert sha(data)==row['sha256'] and len(data)==row['bytes']
    dest=fixture/name
    if name.startswith('debs/DYYY/'):assert dest.read_bytes()==data and dest.stat().st_mode&511==row['mode']
    else:dest.parent.mkdir(parents=True,exist_ok=True);dest.write_bytes(data);dest.chmod(row['mode'])
   (fixture/rel).write_bytes(manifest)
   subprocess.run(['git','init','-q',str(fixture)],check=True,env=env,timeout=30)
   common=Path(git('rev-parse','--git-common-dir').decode().strip())
   if not common.is_absolute():common=ROOT/common
   (fixture/'.git/objects/info/alternates').write_text(str(common.resolve()/'objects')+'\n')
   if (common/'shallow').exists():shutil.copyfile(common/'shallow',fixture/'.git/shallow')
   subprocess.run(['git','-C',str(fixture),'update-ref','HEAD',BASE],check=True,env=env,timeout=30)
   driver=fixture/'ci/dyyy-four-work/run_ci.py'
   assert driver.read_bytes()==git('show',BASE+':ci/dyyy-four-work/run_ci.py')
   result['prior_driver_sha256']=sha(driver.read_bytes());result['prior_driver_unchanged']=True
   cmd=[sys.executable,'-S',str(driver),'--output',str(out/'prior-full-regressions')]
   if a.source_only:cmd+=['--source-only']
   run('prior-full-regressions',cmd,limit=1800)
   result['prior_result']=json.loads((out/'prior-full-regressions/RESULT.json').read_text())
   assert len(result['prior_result']['stages'])==21
  assert inventory(ROOT/'debs/DYYY')==before
  result['state']='LOCAL_ROTATION_AND_PRIOR_FULL_SOURCE_PASS' if a.source_only else 'APPLE_ROTATION_AND_PRIOR_NATIVE_PASS'
  result['apple_host_executed']=platform.system()=='Darwin'
 except BaseException as e:
  result.update(state='FAILED_OR_INTERRUPTED',error_type=type(e).__name__,error=str(e));raise
 finally:
  (out/'RESULT.json').write_text(json.dumps(result,indent=2)+'\n')
 return 0
if __name__=='__main__':raise SystemExit(main())
