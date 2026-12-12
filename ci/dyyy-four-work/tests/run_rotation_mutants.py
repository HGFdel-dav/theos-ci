#!/usr/bin/env python3
"""Mutation checks compile/run host excerpts; never execute an iOS image."""
from pathlib import Path
import argparse,json,os,shutil,subprocess,sys,tempfile
from run_rotation_host import method,digest
HERE=Path(__file__).resolve().parent
MUTANTS=[
 ('repeat-same-feed-write','DYYYFullscreenCoordinator.m','+ (void)layoutFeedTable:','fabs(target.size.height - current.size.height) <= 0.5','NO'),
 ('ignore-rotation','DYYYFullscreenCoordinator.m','+ (BOOL)shouldYieldNativeGeometryForView:',None,None),
 ('accept-old-parent-snapshot','DYYYFullscreenCoordinator.m','+ (BOOL)hasCurrentNativeHostForView:','CGRectEqualToRect(state.nativeHostParentBounds, view.superview.bounds) &&','YES &&'),
 ('skip-applying-finally','DYYYFullscreenCoordinator.m','+ (void)layoutFeedTable:','state.applying = NO;','/* lost finally release */'),
 ('old-comment-context','DYYYFullscreenCoordinator.m','+ (CGRect)frameForInteractionView:',None,None),
 ('accept-nan-snapshot','DYYYFullscreenGeometry.m','+ (BOOL)isFiniteLayoutRect:',None,None),
 ('drop-owner-host-check','DYYYFullscreenCoordinator.m','+ (BOOL)keepsMediaHostFullscreen:','return currentHost &&','return '),
 ('resume-without-proposal','DYYYFullscreenCoordinator.m','+ (void)layoutPlayerContainer:','if (state.mediaHostSuspended && (![self hasCurrentNativeHostForView:host state:state] || ![self view:host spansWidthOf:parent])) continue;','/* lost suspension gate */')]
def mutate(text,label,sig,a,b):
 original=method(text,sig)
 if label=='ignore-rotation':new=original[:original.index('{')]+'{ return NO; }'
 elif label=='accept-nan-snapshot':new=original[:original.index('{')]+'{ return YES; }'
 elif label=='old-comment-context':
  new=original.replace('state = [self state:view];','/* old associated snapshot used */',1)
  check=method(text,'+ (BOOL)hasCurrentClosedInteractionForView:')
  text=text.replace(check,check[:check.index('{')]+'{ return state.closedInteractionSize.height > 0 && state.normalWindow == view.window; }',1)
 else:
  assert original.count(a)==1,(label,a);new=original.replace(a,b,1)
 assert text.count(original)==1 and original!=new,label
 return text.replace(original,new,1)
def main():
 p=argparse.ArgumentParser();p.add_argument('--source',required=True);p.add_argument('--output',required=True);a=p.parse_args()
 source=Path(a.source).resolve();out=Path(a.output).resolve();out.mkdir(parents=True,exist_ok=False);rows=[]
 with tempfile.TemporaryDirectory(prefix='dyyy-rotation-mutants-') as temp:
  root=Path(temp)
  for label,name,sig,old,new in MUTANTS:
   candidate=root/label;shutil.copytree(source,candidate)
   f=candidate/name;before=f.read_text();after=mutate(before,label,sig,old,new);f.write_text(after)
   cmd=[sys.executable,'-S',str(HERE/'run_rotation_host.py'),'--source',str(candidate),'--output',str(out/label)]
   r=subprocess.run(cmd,env=dict(os.environ,PYTHONDONTWRITEBYTECODE='1'),capture_output=True,text=True,timeout=120)
   (out/(label+'.log')).write_text(r.stdout+r.stderr)
   result=json.loads((out/label/'RESULT.json').read_text())
   assert result['compile_exit']==0 and result['run_exit']==1,(label,result)
   assert 'FAIL ' in result['output'] and 'ROTATION_REPLAY' in result['output'],(label,result)
   rows.append({'mutant':label,'source':name,'original_sha256':digest(before.encode()),'mutated_sha256':digest(after.encode()),'compile_exit':0,'run_exit':1,'log_sha256':digest((out/(label+'.log')).read_bytes())})
   (out/'RESULT.json').write_text(json.dumps({'state':'INCOMPLETE','rows':rows},indent=2)+'\n');print(label,'compiled; rejected by behavior',flush=True)
 (out/'RESULT.json').write_text(json.dumps({'state':'HOST_BEHAVIOR_MUTANTS_REJECTED','rows':rows,'ios_native_executed':False},indent=2)+'\n')
if __name__=='__main__':main()
