import argparse,json,hashlib,os,sys,shutil,subprocess,datetime
from pathlib import Path
HERE=Path(__file__).resolve().parent
ap=argparse.ArgumentParser();ap.add_argument('--source',type=Path,required=True);ap.add_argument('--output',type=Path,required=True);ap.add_argument('--require-native',action='store_true');a=ap.parse_args();source=a.source.resolve();out=a.output.resolve();out.mkdir(parents=True,exist_ok=False)
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
r={'status':'INCOMPLETE','native_executed':False,'source_before_after_exact':False,'steps':[],'device_used':False}
def save():(out/'RESULT.json').write_text(json.dumps(r,indent=2)+'\n')
save()
if not a.require_native or sys.platform!='darwin' or not shutil.which('xcrun'):
 r.update(status='NOTRUN_APPLE_REQUIRED',reason='This gate requires Darwin, xcrun and --require-native; no GNU pass promotion.');save();print(r['status']);sys.exit(3)
env={k:v for k,v in os.environ.items() if not k.startswith('GIT_')};env.update(PYTHONDONTWRITEBYTECODE='1',DYYY41_SOURCE_ROOT=str(source))
sys.path.insert(0,str(HERE.parent));import identity
before=identity.verify(source);r['source_before']=before;r['native_executed']=True;save()
def run(label,script,*args,want=0,timeout=1800,extra=None):
 cmd=[sys.executable,'-B','-S',str(script),*map(str,args)];e=dict(env);e.update(extra or {});log=out/(label+'.log')
 with log.open('wb') as f:p=subprocess.run(cmd,stdout=f,stderr=subprocess.STDOUT,env=e,timeout=timeout)
 r['steps'].append({'name':label,'exit':p.returncode,'expected':want,'command':cmd,'log_sha256':sha(log)});save()
 if p.returncode!=want:raise ValueError(label+' failed; see '+str(log))
try:
 run('settings-source',HERE/'settings/audit.py',extra={'DYYY41_AUDIT_OUTPUT':str(out/'settings/audit-result.json')})
 st=json.loads((out/'settings/audit-result.json').read_text());assert st['status']=='SOURCE_CONTRACT_PASS' and st['source_mutants_rejected']==13
 run('layout-native',HERE/'layout/run.py','--source',source/'debs/DYYY','--output',out/'layout','--mode','native','--suite',timeout=6600)
 lay=json.loads((out/'layout/RESULT.json').read_text());assert lay['all_expected'] and lay['baseline_passed']==1713 and lay['runtime_rejected']==21
 # Native title runner keeps real helper extraction; all four bad bodies must actually execute and be rejected.
 title_results=[]
 for name in ['baseline','cascade','same-write','no-clear','no-identity']:
  argv=['--source',source,'--output',out/('title-'+name),'--require-native']
  if name!='baseline':argv+=['--mutant',name]
  run('title-'+name,HERE/'resources/run.py',*argv,want=0 if name=='baseline' else 1)
  row=json.loads((out/('title-'+name)/'RESULT.json').read_text());assert row['compile_exit']==0 and row['run_exit']==(0 if name=='baseline' else 1)
  if name!='baseline':assert row['runtime_rejected']
  else:assert 'checks=25 failures=0' in row['output']
  title_results.append(row)
 run('resource-source',HERE/'resources/audit.py','--source',source,'--output',out/'resources')
 res=json.loads((out/'resources/AUDIT.json').read_text());assert res['status']=='PASS' and res['structural_mutants_rejected']==10
 run('release-native',HERE/'release/run.py','--output',out/'release','--require-native')
 release=json.loads((out/'release/RESULT.json').read_text());assert release['status']=='APPLE_RELEASE41_PASS' and release['native_executed']
 after=identity.verify(source);assert before==after
 r.update(status='APPLE_JOINT41_REQUIRED_PASS',source_before_after_exact=True,source_after=after,layout_assertions=1713,layout_runtime_mutants=21,title_assertions=25,title_runtime_mutants=4,settings_source_mutants=13,resource_source_mutants=10,release_passthrough_calls=10000,boundary='Apple Foundation/ARC/CoreGraphics deterministic fake UIKit and source gates, not iOS layout timing, installation or device CPU/memory acceptance.')
except BaseException as e:
 r.update(status='FAILED_OR_INTERRUPTED',reason=repr(e));save();raise
save();print(r['status'])
