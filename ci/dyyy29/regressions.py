"""29 Apple gate, exact unchanged 27 history, then permission to package."""
import argparse,json,os,pathlib,platform,shutil,subprocess,sys,tempfile,hashlib
sys.dont_write_bytecode=True
HERE=pathlib.Path(__file__).resolve().parent;sys.path.insert(0,str(HERE))
import identity as identity

def main():
 p=argparse.ArgumentParser();p.add_argument('--source',required=True);p.add_argument('--output',required=True);a=p.parse_args()
 source=pathlib.Path(a.source).resolve();out=pathlib.Path(a.output).resolve()
 identity.need(platform.system()=='Darwin' and shutil.which('xcrun'),'Apple host required; no GNU fallback')
 identity.need(not out.exists() and source!=out and source not in out.parents,'new external output required')
 out.mkdir(parents=True);result=dict(status='INCOMPLETE',binding=identity.BIND,stages=[],device_used=False,ios_compiled=False)
 def save():(out/'RESULT.json').write_text(json.dumps(result,indent=2)+'\n')
 def run(label,script,*args,cwd=source,timeout=600):
  cmd=[sys.executable,'-B','-S',str(script),*map(str,args)];log=out/(label+'.log')
  env={k:v for k,v in os.environ.items() if not k.startswith('GIT_') and k!='DYYY_FOUR_SOURCE'}
  env.update(PYTHONDONTWRITEBYTECODE='1',GIT_NO_LAZY_FETCH='1',GIT_TERMINAL_PROMPT='0')
  with log.open('wb') as f:r=subprocess.run(cmd,cwd=cwd,stdout=f,stderr=subprocess.STDOUT,env=env,timeout=timeout)
  result['stages'].append(dict(label=label,command=cmd,exit=r.returncode,log_sha256=identity.sha(log.read_bytes())))
  save();print(label,r.returncode,flush=True);identity.need(r.returncode==0,'stage failed: '+label)
 try:
  result['source_before']=identity.verify(source);save()
  with tempfile.TemporaryDirectory(prefix='dyyy29-exact27-') as temp:
   base=pathlib.Path(temp)/'source';result['baseline']=identity.materialize(source,base);save()
   run('target-moreview',HERE/'moreview.py','--source',source,'--baseline',base,'--output',out/'moreview','--mode','native',timeout=1800)
   target=json.loads((out/'moreview/RESULT.json').read_bytes())
   identity.need(target['status']=='APPLE_ARC_MOREVIEW_PASS' and target['normal_runs']==4 and target['mutants_killed']==6,'incomplete target')
   # The 29 change lives outside the historical extractor. Prove all extracted ordinary
   # paths stay identical; run that actual 29 source separately, not just its parent.
   run('candidate-ordinary',source/'ci/dyyy-rotation-fix/ui/run.py','--mode','native','--output',out/'candidate-ordinary')
   run('baseline-symbols',base/'ci/dyyy-four-work/test_symbols.py',cwd=base)
   # Invoke the original committed complete entry unchanged, including every storage,
   # mutant, native and nested legacy stage. Do not replace historical gates by sums.
   run('complete-history',base/'ci/dyyy-four-work/run_ci.py','--output',out/'complete-history',cwd=base,timeout=6600)
   full=json.loads((out/'complete-history/RESULT.json').read_bytes())
   identity.need(full['state']=='APPLE_HOST_AND_PRIOR_PASS' and not full['source_only'] and not full['local_candidate'],'history not fully passed')
   identity.need(full['layout_assertions']==462 and full['layout_mode']=='native','wrong baseline layout')
   identity.need(all(s['exit']==s['expected'] for s in full['stages']),'incomplete history stage')
   current=out/'candidate-ordinary';previous=out/'complete-history/layout'
   identity.need((current/'replay.m').read_bytes()==(previous/'replay.m').read_bytes(),'29 ordinary replay differs from fixed 27')
   cr=json.loads((current/'RESULT.json').read_bytes())
   identity.need(cr['compile_exit']==cr['run_exit']==0 and cr['mode']=='native' and cr['output']=='checks=462 failures=0\n','29 ordinary replay not passed')
   result['history_terminal']=full['state'];result['ordinary_generated_sha256']=identity.sha((current/'replay.m').read_bytes())
   result['full_history_sha256']=identity.sha((out/'complete-history/RESULT.json').read_bytes())
  identity.need(identity.verify(source)==result['source_before'],'source changed')
  result['status']='APPLE_29_TARGET_AND_EXACT_27_COMPLETE_PASS'
 except BaseException as e:
  result.update(status='FAILED_OR_INTERRUPTED',reason=repr(e));raise
 finally:save()
 print(result['status'],flush=True)
if __name__=='__main__':main()
