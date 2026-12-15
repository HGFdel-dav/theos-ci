#!/usr/bin/env python3
"""Execute actual preview diagnostics, not just source-string presence checks."""
import argparse,contextlib,hashlib,importlib.util,json,os,pathlib,re,shutil,subprocess,sys,tempfile
sys.dont_write_bytecode=True
HERE=pathlib.Path(__file__).resolve().parent;ROOT=HERE.parents[1];PRODUCT=ROOT/'debs/DYYY'
PARENT='a9f7fce36d56922dd85ae15aeecc7587307aeb23'
sys.path.insert(0,str(HERE))
from layout_trace import parse_layout

def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def require(ok,why):
 if not ok:raise ValueError(why)
def load(p):return json.loads(p.read_bytes())
def main():
 ap=argparse.ArgumentParser();ap.add_argument('--mode',choices=['gnu-host','native'],default='native');ap.add_argument('--output',type=pathlib.Path,required=True);a=ap.parse_args()
 out=a.output.resolve();require(ROOT!=out and ROOT not in out.parents,'output outside source required');out.mkdir(parents=True,exist_ok=False)
 r=dict(state='INCOMPLETE',**{'pass':False},mode=a.mode,actual_diagnostic_executed=False,ios_compiled=False,device_used=False,replays=[],core=[])
 def save():(out/'RESULT.json').write_text(json.dumps(r,indent=2)+'\n')
 save()
 if a.mode=='native' and (sys.platform!='darwin' or not shutil.which('xcrun')):
  r.update(state='BLOCKED_NATIVE_APPLE_REQUIRED',reason='NOT_RUN: no Apple Foundation/ARC host; GNU does not substitute for it.');save();return 3
 from render import transform_for
 spec=importlib.util.spec_from_file_location('d28_ui',ROOT/'ci/dyyy-rotation-fix/ui/run.py');ui=importlib.util.module_from_spec(spec);spec.loader.exec_module(ui)
 source_paths=[PRODUCT/'DYYYFullscreenCoordinator.m',PRODUCT/'DYYYFullscreenGeometry.m',*sorted(PRODUCT.glob('DYYYPreview*.h'))]
 sources={p.name:sha(p) for p in source_paths};r['source_sha256']=sources
 def replay(label,mode,source=PRODUCT,mutant=None):
  d=out/label
  with (out/(label+'.driver.log')).open('w') as log,contextlib.redirect_stdout(log):
   code=ui.run(d,source=source,mode=a.mode,render_transform=transform_for(mode,mutant=mutant))
  result=load(d/'RESULT.json');inputs=load(d/'INPUTS.json')
  require(result['compile_exit']==0,'not a behavior result: '+label)
  require(inputs['generated_sha256']==sha(d/'replay.m'),'replay source changed')
  require(result['run_exit']==code,'exit mismatch')
  rec=dict(label=label,exit=code,compile_exit=0,result_sha256=sha(d/'RESULT.json'),inputs_sha256=sha(d/'INPUTS.json'),generated_sha256=sha(d/'replay.m'),run_sha256=sha(d/'run.log'),binary_sha256=sha(d/'replay'))
  r['replays'].append(rec);save();return result
 try:
  with tempfile.TemporaryDirectory(prefix='dyyy28-baseline-layout-') as td:
   prior=pathlib.Path(td)
   for name in ('DYYYFullscreenCoordinator.m','DYYYFullscreenGeometry.m'):
    b=subprocess.check_output(['git','--no-replace-objects','-c','protocol.allow=never','cat-file','blob',PARENT+':debs/DYYY/'+name],cwd=ROOT,timeout=90,env=dict(os.environ,GIT_NO_LAZY_FETCH='1'))
    (prior/name).write_bytes(b)
   baseline=replay('baseline27','baseline',prior)
  off=replay('layout-off','off');on=replay('layout-on','on')
  comparisons=[]
  for item in (baseline,off,on):
   require(item['run_exit']==0 and re.search(r'^checks=462 failures=0$',item['output'],re.M),'full old assertions were not executed')
   x=parse_layout(item['output']);require(x['assertions']==462 and x['events']>0,'incomplete observation');comparisons.append(x)
  require(comparisons[0]==comparisons[1]==comparisons[2],'diagnostics changed old layout events/assertions')
  r.update(layout_checks_off=462,layout_checks_on=462,layout_comparison=comparisons[0])
  targeted=replay('diagnostic-cases','cases')
  require(targeted['run_exit']==0,'targeted diagnostic behavior failed')
  # Exact requirements are checked against captured production records by the
  # compiled cases; the summary must itself come from executing that binary.
  m=re.search(r'^D28_DIAGNOSTIC cases=(\d+) records=(\d+) failures=0$',targeted['output'],re.M)
  require(m and int(m[1])>=16 and int(m[2])>0,'diagnostic cases/records did not execute')
  r['diagnostic_cases']=int(m[1]);r['diagnostic_records']=int(m[2])
  for name in ('drop-reason','ignore-disabled','unlimited-budget'):
   bad=replay('mutant-'+name,'cases',mutant=name)
   require(bad['run_exit']==1 and 'FAIL D28 ' in bad['output'],'mutant not rejected by compiled behavior: '+name)
  r['mutants_killed']=3
  require(sources=={p.name:sha(p) for p in source_paths},'production changed during checks')
  r.update(state='DIAGNOSTIC_HOST_PASS',**{'pass':True},actual_diagnostic_executed=True)
  save()
  from evidence import verify
  r['evidence']=verify(out)
 except BaseException as e:r.update(state='FAILED_OR_INTERRUPTED',reason=repr(e),**{'pass':False},actual_diagnostic_executed=False);raise
 finally:save()
 print(json.dumps({k:v for k,v in r.items() if k not in ('replays','source_sha256')},indent=2));return 0
if __name__=='__main__':
 try:sys.exit(main())
 except Exception as e:print('DIAGNOSTIC_TEST_FAILED:',e,file=sys.stderr);sys.exit(2)
