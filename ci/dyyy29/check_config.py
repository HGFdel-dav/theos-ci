"""Exact new CI inputs; 29 product code remains pinned in another checkout."""
import argparse,hashlib,json,os,pathlib,subprocess,sys
sys.dont_write_bytecode=True
HERE=pathlib.Path(__file__).resolve().parent
ROOT=HERE.parents[1]
META=HERE/'CONFIG-INPUTS.json'
WF='.github/workflows/build-dyyy-collection29.yml'
BASE='6dfee13706ec27f9ebd7bea7b4e1a09424c89ab6'
SOURCE='9445a1a9826a795604b76e59169085e9cabc7e04'
CHANGES={WF,'ci/dyyy29/BINDING.json','ci/dyyy29/CONFIG-INPUTS.json',
         'ci/dyyy29/build.sh','ci/dyyy29/check_config.py','ci/dyyy29/identity.py',
         'ci/dyyy29/SOURCE-REPAIR.patch','ci/dyyy29/test_identity.py'}
def need(c,m):
 if not c:raise ValueError(m)
def git(*args):return subprocess.check_output(['git','--no-replace-objects','-c','protocol.allow=never',*args],cwd=ROOT,stderr=subprocess.PIPE,timeout=120)
def row(p):
 need(p.is_file() and not p.is_symlink(),'config input missing/linked')
 b=p.read_bytes();return dict(bytes=len(b),sha256=hashlib.sha256(b).hexdigest(),mode=p.stat().st_mode&511)
def actual():
 names={WF}
 for p in HERE.rglob('*'):
  need(not p.is_symlink(),'config symlink')
  if p.is_file() and p!=META and '__pycache__' not in p.parts:names.add(p.relative_to(ROOT).as_posix())
 return {n:row(ROOT/n) for n in sorted(names)}
def verify(local=False):
 m=json.loads(META.read_bytes())
 need(m['version']=='41.1.29' and m['source_commit']==SOURCE and m['config_parent']==BASE,'config binding')
 need(m['files']==actual(),'config bytes/modes/inventory mismatch')
 need(not git('diff','--cached','--name-only'),'real config index must be empty')
 expected=set(m['files'])|{META.relative_to(ROOT).as_posix()}
 if local:
  need(git('rev-parse','HEAD').decode().strip()==BASE,'wrong local config parent')
  changed=set(git('diff','--name-only','HEAD').decode().splitlines())
  untracked={p.decode() for p in git('ls-files','--others','--exclude-standard','-z').split(b'\0') if p}
  need(changed|untracked==CHANGES,'local config paths differ')
 else:
  parents=git('rev-list','--parents','-n','1','HEAD').decode().split()
  need(len(parents)==2 and parents[1]==BASE,'config parent changed')
  need(not git('diff','--name-only','HEAD'),'tracked config dirty')
  changed=set(git('diff-tree','--no-commit-id','--name-only','-r',BASE,'HEAD').decode().splitlines())
  need(changed==CHANGES,'committed config paths differ')
  if os.environ.get('GITHUB_SHA'):need(parents[0]==os.environ['GITHUB_SHA'],'checkout not event commit')
 return dict(status='EXACT_CONFIG29_LOCAL_PASS' if local else 'EXACT_CONFIG29_COMMITTED_PASS',files=len(expected),source_commit=SOURCE,config_parent=BASE,manifest_sha256=hashlib.sha256(META.read_bytes()).hexdigest())
if __name__=='__main__':
 p=argparse.ArgumentParser();p.add_argument('--local-candidate',action='store_true');p.add_argument('--freeze',action='store_true');a=p.parse_args()
 if a.freeze:
  need(not META.exists(),'config manifest already frozen')
  m=dict(version='41.1.29',source_commit=SOURCE,config_parent=BASE,files=actual())
  META.write_text(json.dumps(m,sort_keys=True,indent=2)+'\n');print('CONFIG_INPUTS_FROZEN',len(m['files'])+1)
 else:print(json.dumps(verify(a.local_candidate),indent=2))
