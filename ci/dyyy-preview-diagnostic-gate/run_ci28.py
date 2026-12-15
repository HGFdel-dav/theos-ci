#!/usr/bin/env python3
"""Run real 28 diagnostic tests, then the entire unmodified 27 regression gate."""
import argparse,hashlib,json,os,pathlib,platform,shutil,subprocess,sys,tempfile
sys.dont_write_bytecode=True
from inputs28 import ROOT,META,PARENT,VERSION,validate,require,scope,digest
from projection import materialize
HERE=pathlib.Path(__file__).resolve().parent

def audit_old(out,source_only):
 r=json.loads((out/'RESULT.json').read_bytes())
 require(r['state']==('LOCAL_HOST_AND_PRIOR_SOURCE_PASS_NATIVE_PENDING' if source_only else 'APPLE_HOST_AND_PRIOR_PASS'),'parent whole gate not complete')
 require(r['version']=='41.1.27' and not r['local_candidate'] and r['source_only']==source_only,'parent fixture identity')
 require(r['layout_assertions']==462 and r['added_layout_assertions']==96,'old layout checks missing')
 require(len(r['stages'])==28,'old whole stage count changed')
 for stage in r['stages']:
  require(stage['exit']==stage['expected'] and digest((out/(stage['label']+'.log')).read_bytes())==stage['sha256'],'invalid old stage '+stage['label'])
 path=out/'original-180';record=json.loads((path/'RESULT.json').read_bytes())
 for count,sub in ((9,'prior-complete'),(6,'prior-full-regressions'),(21,None)):
  require(len(record['stages'])==count,'history stage count mismatch')
  for stage in record['stages']:
   require(stage['exit']==0 and digest((path/(stage['label']+'.log')).read_bytes())==stage['sha256'],'invalid history log')
  if sub:path/=sub;record=record['prior_result']
 return dict(state=r['state'],stages=28,layout_assertions=462,history_stages=[9,6,21])

def main():
 ap=argparse.ArgumentParser();ap.add_argument('--output',type=pathlib.Path,required=True);ap.add_argument('--local-candidate',action='store_true');ap.add_argument('--source-only',action='store_true');a=ap.parse_args()
 out=a.output.resolve();require(ROOT!=out and ROOT not in out.parents,'output must be outside source');out.mkdir(parents=True,exist_ok=False)
 r=dict(state='INCOMPLETE',version=VERSION,parent=PARENT,local_candidate=a.local_candidate,source_only=a.source_only,ios_compiled=False,device_used=False,stages=[])
 def save():(out/'RESULT.json').write_text(json.dumps(r,indent=2)+'\n')
 def run(label,script,*argv,timeout=1200,cwd=ROOT):
  cmd=[sys.executable,'-B','-S',str(script),*map(str,argv)];log=out/(label+'.log')
  env={k:v for k,v in os.environ.items() if not k.startswith('GIT_')};env.update(GIT_NO_LAZY_FETCH='1',GIT_TERMINAL_PROMPT='0',PYTHONDONTWRITEBYTECODE='1')
  with log.open('wb') as f:p=subprocess.run(cmd,cwd=cwd,stdout=f,stderr=subprocess.STDOUT,timeout=timeout,env=env)
  r['stages'].append(dict(label=label,command=cmd,exit=p.returncode,sha256=digest(log.read_bytes())));save()
  print(label,p.returncode,flush=True);require(p.returncode==0,'failed stage '+label)
 try:
  r['inputs']=validate(local_candidate=a.local_candidate);r['manifest']=digest((ROOT/META).read_bytes());r['hook_count']=scope();save()
  native=platform.system()=='Darwin' and bool(shutil.which('xcrun'))
  if not a.source_only and not native:
   r.update(state='NOT_RUN_APPLE_REQUIRED',reason='strict full gate needs Apple Foundation/ARC host; not executed');return 3
  run('scope-negative',HERE/'test_scope.py',timeout=600)
  # The diagnostics runner must exercise the real instrumentation, not hide it
  # behind an iOS-only macro or count a compile failure as a killed mutant.
  run('preview-diagnostic',ROOT/'ci/dyyy-preview-diagnostic/run.py','--mode','native' if native else 'gnu-host','--output',out/'preview-diagnostic',timeout=2400)
  diagnostic=json.loads((out/'preview-diagnostic/RESULT.json').read_bytes())
  require(diagnostic.get('pass') is True and diagnostic.get('actual_diagnostic_executed') is True,'diagnostic execution not proven')
  require(diagnostic.get('mode')==('native' if native else 'gnu-host'),'diagnostic host identity')
  require(diagnostic.get('layout_checks_off')==462 and diagnostic.get('layout_checks_on')==462,'layout on/off comparison missing')
  sys.path.insert(0,str(ROOT/'ci/dyyy-preview-diagnostic'))
  from evidence import verify
  r['diagnostic_execution']=verify(out/'preview-diagnostic',ROOT)
  run('receipt-negatives',ROOT/'ci/dyyy-preview-diagnostic/test_evidence.py','--evidence',out/'preview-diagnostic','--output',out/'RECEIPT-NEGATIVES.json',timeout=900)
  receipt_tests=json.loads((out/'RECEIPT-NEGATIVES.json').read_bytes())
  require(receipt_tests['status']=='RECEIPT_NEGATIVES_PASS' and len(receipt_tests['tests'])==8 and all(x['rejected'] for x in receipt_tests['tests']),'receipt negatives incomplete')
  require(r['diagnostic_execution'].get('layout_orders')==24 and r['diagnostic_execution'].get('layout_runs')==72,'layout order coverage incomplete')
  bad=receipt_tests['layout_tests']
  require(len(bad)==8 and all(t['rejected'] for t in bad) and {t['label'] for t in bad}=={'wrong-x','wrong-y','wrong-restore','missing-write','extra-write','swapped-writes','wrong-view-same-class','wrong-input'},'layout negatives incomplete')
  r['diagnostic']=diagnostic
  with tempfile.TemporaryDirectory(prefix='dyyy28-parent27-') as td:
   fixture=pathlib.Path(td)/'source';r['projection']=materialize(fixture);save()
   run('parent27-complete',fixture/'ci/dyyy-four-work/run_ci.py','--output',out/'parent27-complete',*(['--source-only'] if a.source_only else []),cwd=fixture,timeout=5400)
   r['parent27']=audit_old(out/'parent27-complete',a.source_only)
  require(r['inputs']==validate(local_candidate=a.local_candidate) and r['manifest']==digest((ROOT/META).read_bytes()),'source changed during complete run')
  r['state']='LOCAL_DIAGNOSTIC_AND_EXACT27_PASS_APPLE_PENDING' if a.source_only else 'APPLE_DIAGNOSTIC_AND_EXACT27_PASS'
 except BaseException as e:r.update(state='FAILED_OR_INTERRUPTED',reason=repr(e));raise
 finally:save()
 print(r['state'],flush=True)
if __name__=='__main__':sys.exit(main())
