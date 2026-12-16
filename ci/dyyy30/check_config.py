"""Exact configuration inventory and immutable source binding for one 41.1.30 run."""
import argparse,hashlib,json,os,pathlib,subprocess,sys
HERE=pathlib.Path(__file__).resolve().parent;ROOT=HERE.parents[1];META=HERE/'CONFIG-INPUTS.json';BRANCH='dyyy-deb-41.1.30-host-runtime-20261217';PARENT='fee3e828f03ec7a7efbadb73c10bc1358395547b';SOURCE='664bfc6dc77a8f3b5cace48b39c12b6b1e1c8190'
CHANGED=set(['.github/workflows/build-dyyy-playbackdiag30.yml', 'ci/dyyy30/BINDING.json', 'ci/dyyy30/CONFIG-INPUTS.json', 'ci/dyyy30/build.sh', 'ci/dyyy30/check_config.py', 'ci/dyyy30/run_lifecycle.py', 'ci/dyyy30/test_pipeline.py'])
def need(x,m):
 if not x:raise ValueError(m)
def sha(b):return hashlib.sha256(b).hexdigest()
def git(*a):return subprocess.check_output(['git','--no-replace-objects','-c','protocol.allow=never','-c','core.hooksPath='+os.devnull,*a],cwd=ROOT,stderr=subprocess.PIPE,timeout=120)
def row(p):
 p=ROOT/p;need(p.is_file() and not p.is_symlink(),'bad config file '+str(p));b=p.read_bytes();return {'bytes':len(b),'sha256':sha(b),'mode':p.stat().st_mode&511}
def verify(local=False):
 m=json.loads(META.read_bytes());b=json.loads((HERE/'BINDING.json').read_bytes())
 need(m['branch']==BRANCH and m['config_parent']==PARENT and m['source_commit']==SOURCE,'configuration binding')
 need(b['config_branch']==BRANCH and b['config_parent']==PARENT and b['source_commit']==SOURCE,'BINDING mismatch')
 need(m['files']=={n:row(n) for n in sorted(m['files'])},'config input bytes/modes changed')
 names=set(m['files'])|{'ci/dyyy30/CONFIG-INPUTS.json'}
 need('.github/workflows/build-dyyy-playbackdiag30.yml' in names,'workflow absent')
 prior=json.loads(git('show',PARENT+':ci/dyyy30/CONFIG-INPUTS.json'))
 need(set(m['files'])==set(prior['files']) and len(m['files'])==28 and CHANGED<=names,'config scope/inventory changed')
 need({n for n in m['files'] if m['files'][n]!=prior['files'][n]}==CHANGED-{'ci/dyyy30/CONFIG-INPUTS.json'},'config manifest delta')
 if local:
  need(git('rev-parse','HEAD').decode().strip()==PARENT,'wrong local config base')
  changed=set(git('diff','--name-only','HEAD').decode().splitlines())
  untracked={x for x in git('ls-files','--others','--exclude-standard','-z').decode().split('\0') if x}
  need(changed|untracked==CHANGED,'local config paths mismatch')
  need(not git('diff','--cached','--name-only'),'config index must be empty')
 else:
  head=git('rev-parse','HEAD').decode().strip();need(head==os.environ.get('GITHUB_SHA',head),'not workflow event commit')
  parents=git('rev-list','--parents','-n','1','HEAD').decode().split();need(parents==[head,PARENT],'wrong config commit parent')
  changed=set(git('diff-tree','--no-commit-id','--name-only','-r',PARENT,head).decode().splitlines());need(changed==CHANGED,'committed config scope mismatch')
  need(not git('status','--porcelain','--untracked-files=all','--ignore-submodules=all'),'dirty config checkout')
 return {'status':'EXACT_30_CONFIG_PASS','config_branch':BRANCH,'config_parent':PARENT,'source_commit':SOURCE,'input_files':len(m['files']),'manifest_sha256':sha(META.read_bytes())}
def freeze():
 b=json.loads((HERE/'BINDING.json').read_bytes());files={}
 for p in sorted(HERE.rglob('*')):
  if p.is_symlink():raise ValueError('config symlink '+str(p))
  if p.is_file() and p!=META and '__pycache__' not in p.parts:
   n=p.relative_to(ROOT).as_posix();files[n]=row(n)
 workflow=ROOT/'.github/workflows/build-dyyy-playbackdiag30.yml'
 if workflow.is_symlink() or not workflow.is_file():raise ValueError('missing diagnostic workflow')
 n=workflow.relative_to(ROOT).as_posix();files[n]=row(n)
 (META).write_text(json.dumps({'branch':BRANCH,'config_parent':PARENT,'source_commit':SOURCE,'files':files},sort_keys=True,indent=2)+'\n')
 return {'frozen_files':len(files)}
if __name__=='__main__':
 p=argparse.ArgumentParser();p.add_argument('--freeze',action='store_true');p.add_argument('--local-candidate',action='store_true');a=p.parse_args();print(json.dumps(freeze() if a.freeze else verify(a.local_candidate),indent=2))
