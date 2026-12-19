"""Exact configuration inventory and immutable source binding for one 41.1.37 run."""
import argparse,hashlib,json,os,pathlib,subprocess
HERE=pathlib.Path(__file__).resolve().parent;ROOT=HERE.parents[1];META=HERE/'CONFIG-INPUTS.json'
BRANCH='dyyy-deb-41.1.37-live-diag-20261219';PARENT='65a8e6aef6876d047b5b6709baacbae30dde4882';SOURCE='56fc007dc0bd5c257e935f35c09c77db065d39ed'
WF='.github/workflows/build-dyyy-joint37.yml'
NEW={'ci/dyyy37/test_identity.py', 'ci/dyyy37/CONFIG-INPUTS.json', 'ci/dyyy37/prepare_host_tools.py', 'ci/dyyy37/select_dsym.py', 'ci/dyyy37/host-tools.lock.json', '.github/workflows/build-dyyy-joint37.yml', 'ci/dyyy37/check_config.py', 'ci/dyyy37/joint/layout/guard_cases.m', 'ci/dyyy37/joint/release/run.py', 'ci/dyyy37/README.md', 'ci/dyyy37/joint/settings/audit.py', 'ci/dyyy37/joint/common.py', 'ci/dyyy37/verify_symbols.py', 'ci/dyyy37/setup.sh', 'ci/dyyy37/joint/resources/host.h', 'ci/dyyy37/SOURCE-INPUTS.json', 'ci/dyyy37/joint/resources/run.py', 'ci/dyyy37/joint/layout/preview_cases.m', 'ci/dyyy37/SOURCE-TREE.json', 'ci/dyyy37/test_verify_deb.py', 'ci/dyyy37/test_host_tools.py', 'ci/dyyy37/identity.py', 'ci/dyyy37/joint/test_protocol.py', 'ci/dyyy37/joint/resources/host-native.h', 'ci/dyyy37/joint/run.py', 'ci/dyyy37/prepare_dm.py', 'ci/dyyy37/test_pipeline.py', 'ci/dyyy37/build.sh', 'ci/dyyy37/joint/layout/layout_cases.m', 'ci/dyyy37/joint/layout/run.py', 'ci/dyyy37/joint/resources/audit.py', 'ci/dyyy37/test_dm.py', 'ci/dyyy37/BINDING.json', 'ci/dyyy37/verify_deb.py', 'ci/dyyy37/verify_delivery.py', 'ci/dyyy37/resolve_xcrun_tools.sh', 'ci/dyyy37/joint/layout/native_extra.inc', 'ci/dyyy37/joint/resources/cases.m'}
CHANGES={'ci/dyyy37/test_identity.py', 'ci/dyyy37/CONFIG-INPUTS.json', 'ci/dyyy37/prepare_host_tools.py', 'ci/dyyy37/select_dsym.py', 'ci/dyyy37/host-tools.lock.json', '.github/workflows/build-dyyy-joint37.yml', 'ci/dyyy37/check_config.py', 'ci/dyyy37/joint/layout/guard_cases.m', 'ci/dyyy37/joint/release/run.py', 'ci/dyyy37/README.md', 'ci/dyyy37/joint/settings/audit.py', 'ci/dyyy37/joint/common.py', 'ci/dyyy37/verify_symbols.py', 'ci/dyyy37/setup.sh', 'ci/dyyy37/joint/resources/host.h', 'ci/dyyy37/SOURCE-INPUTS.json', 'ci/dyyy37/joint/resources/run.py', 'ci/dyyy37/joint/layout/preview_cases.m', 'ci/dyyy37/SOURCE-TREE.json', 'ci/dyyy37/test_verify_deb.py', 'ci/dyyy37/test_host_tools.py', 'ci/dyyy37/identity.py', 'ci/dyyy37/joint/test_protocol.py', 'ci/dyyy37/joint/resources/host-native.h', 'ci/dyyy37/joint/run.py', 'ci/dyyy37/prepare_dm.py', 'ci/dyyy37/test_pipeline.py', 'ci/dyyy37/build.sh', 'ci/dyyy37/joint/layout/layout_cases.m', 'ci/dyyy37/joint/layout/run.py', 'ci/dyyy37/joint/resources/audit.py', 'ci/dyyy37/test_dm.py', 'ci/dyyy37/BINDING.json', 'ci/dyyy37/verify_deb.py', 'ci/dyyy37/verify_delivery.py', 'ci/dyyy37/resolve_xcrun_tools.sh', 'ci/dyyy37/joint/layout/native_extra.inc', 'ci/dyyy37/joint/resources/cases.m'}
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
 names=set(m['files'])|{'ci/dyyy37/CONFIG-INPUTS.json'}
 need(len(names)==38 and CHANGES<=names,'exact config inventory required')
 need(all(n.startswith('ci/dyyy37/') or n==WF for n in names),'config file outside 41.1.37 directory')
 need('ci/dyyy37/identity.py' in m['files'] and len(m['files'])>=25,'config inventory incomplete')
 if local:
  need(git('rev-parse','HEAD').decode().strip()==PARENT,'wrong local config base')
  changed=set(git('diff','--name-only','HEAD').decode().splitlines())
  untracked={x for x in git('ls-files','--others','--exclude-standard','-z').decode().split('\0') if x}
  need(changed==CHANGES-NEW and untracked==NEW,'local configuration dependency scope mismatch')
  need(not git('diff','--cached','--name-only'),'config index must be empty')
 else:
  head=git('rev-parse','HEAD').decode().strip();need(head==os.environ.get('GITHUB_SHA',head),'not workflow event commit')
  parents=git('rev-list','--parents','-n','1','HEAD').decode().split();need(parents==[head,PARENT],'wrong config commit parent')
  changed=set(git('diff-tree','--no-commit-id','--name-only','-r',PARENT,head).decode().splitlines());need(changed==CHANGES,'committed configuration dependency scope mismatch')
  need(not git('status','--porcelain','--untracked-files=all','--ignore-submodules=all'),'dirty config checkout')
 return {'status':'EXACT_37_CONFIG_PASS','config_branch':BRANCH,'config_parent':PARENT,'source_commit':SOURCE,'input_files':len(m['files']),'manifest_sha256':sha(META.read_bytes())}
def freeze():
 b=json.loads((HERE/'BINDING.json').read_bytes());files={}
 for p in sorted(HERE.rglob('*')):
  if p.is_symlink():raise ValueError('config symlink '+str(p))
  if p.is_file() and p!=META and '__pycache__' not in p.parts:
   n=p.relative_to(ROOT).as_posix();files[n]=row(n)
 workflow=ROOT/WF
 if workflow.is_symlink() or not workflow.is_file():raise ValueError('missing diagnostic workflow')
 n=workflow.relative_to(ROOT).as_posix();files[n]=row(n)
 META.write_text(json.dumps({'branch':BRANCH,'config_parent':PARENT,'source_commit':SOURCE,'files':files},sort_keys=True,indent=2)+'\n')
 return {'frozen_files':len(files)}
if __name__=='__main__':
 p=argparse.ArgumentParser();p.add_argument('--freeze',action='store_true');p.add_argument('--local-candidate',action='store_true');a=p.parse_args();print(json.dumps(freeze() if a.freeze else verify(a.local_candidate),indent=2))
