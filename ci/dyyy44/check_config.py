"""Exact 41.1.44 config inventory and immutable source binding."""
import argparse,hashlib,json,os,pathlib,subprocess
HERE=pathlib.Path(__file__).resolve().parent;ROOT=HERE.parents[1];META=HERE/'CONFIG-INPUTS.json'
BRANCH='dyyy-deb-41.1.44-zero-ancestor-20261222';PARENT='d6ea0cda1ba487c86ae0233b195f7be01ae44257';SOURCE='470c120c2a97096c11964477dbfe3d6549de376a'
WF='.github/workflows/build-dyyy-joint44.yml'
INVENTORY=set(['.github/workflows/build-dyyy-joint44.yml', 'ci/dyyy44/BINDING.json', 'ci/dyyy44/CONFIG-INPUTS.json', 'ci/dyyy44/README.md', 'ci/dyyy44/SOURCE-INPUTS.json', 'ci/dyyy44/SOURCE-TREE.json', 'ci/dyyy44/build.sh', 'ci/dyyy44/carrier/host_python.py', 'ci/dyyy44/carrier/run.py', 'ci/dyyy44/carrier/test_runner.py', 'ci/dyyy44/check_config.py', 'ci/dyyy44/host-tools.lock.json', 'ci/dyyy44/identity.py', 'ci/dyyy44/joint/common.py', 'ci/dyyy44/joint/diagnostics/fixtures/failed42-make.log', 'ci/dyyy44/joint/diagnostics/run.py', 'ci/dyyy44/joint/diagnostics/test_runner.py', 'ci/dyyy44/joint/layout/guard_cases.m', 'ci/dyyy44/joint/layout/layout_cases.m', 'ci/dyyy44/joint/layout/native_extra.inc', 'ci/dyyy44/joint/layout/preview_cases.m', 'ci/dyyy44/joint/layout/run.py', 'ci/dyyy44/joint/release/run.py', 'ci/dyyy44/joint/resources/audit.py', 'ci/dyyy44/joint/resources/cases.m', 'ci/dyyy44/joint/resources/host-native.h', 'ci/dyyy44/joint/resources/host.h', 'ci/dyyy44/joint/resources/run.py', 'ci/dyyy44/joint/run.py', 'ci/dyyy44/joint/settings/audit.py', 'ci/dyyy44/joint/test_protocol.py', 'ci/dyyy44/prepare_dm.py', 'ci/dyyy44/prepare_host_tools.py', 'ci/dyyy44/resolve_xcrun_tools.sh', 'ci/dyyy44/select_dsym.py', 'ci/dyyy44/setup.sh', 'ci/dyyy44/test_dm.py', 'ci/dyyy44/test_host_tools.py', 'ci/dyyy44/test_identity.py', 'ci/dyyy44/test_pipeline.py', 'ci/dyyy44/test_verify_deb.py', 'ci/dyyy44/verify_deb.py', 'ci/dyyy44/verify_delivery.py', 'ci/dyyy44/verify_symbols.py'])
NEW=set(INVENTORY)
CHANGES=INVENTORY
def need(x,m):
 if not x:raise ValueError(m)
def sha(b):return hashlib.sha256(b).hexdigest()
def git(*a):return subprocess.check_output(['git','--no-replace-objects','-c','protocol.allow=never','-c','core.hooksPath='+os.devnull,*a],cwd=ROOT,stderr=subprocess.PIPE,timeout=120)
def row(p):
 p=ROOT/p;need(p.is_file() and not p.is_symlink(),'bad config file '+str(p));b=p.read_bytes();return {'bytes':len(b),'sha256':sha(b),'mode':p.stat().st_mode&511}
def check_refs(b):
 # Validate the actual checkout blocks, not just two matching SHA strings.
 w=(ROOT/WF).read_text(); build=(HERE/'build.sh').read_text()
 need(w.splitlines()[1:4]==['on:', '  push:', '    branches: ['+BRANCH+']'],'push branch binding')
 need(w.count('\n  verify:\n')==1,'expected one verification job')
 apple,linux=w.split('\n  verify:\n')
 def checkout(commit,path):
  return ('        uses: actions/checkout@v4\n        with:\n          repository: '+b['repository']+
          '\n          ref: '+commit+'\n          fetch-depth: 0\n          persist-credentials: false\n          path: '+path+'\n')
 need(apple.count(checkout(b['reviewed_29'],'source'))==1,'historical source binding')
 for job,count in ((apple,2),(linux,1)):
  need(job.count(checkout(SOURCE,'source44'))==1 and job.count('\n          ref: ')==count,'source44 checkout binding')
  need(job.splitlines().count('          test "$GITHUB_REF" = refs/heads/'+BRANCH)==1,'workflow ref binding')
 need(build.splitlines().count('[[ ${GITHUB_REF:-} == refs/heads/'+BRANCH+' ]]')==1,'build ref binding')
 need(build.count('--source-commit ')==1 and sum(line.endswith(' --source-commit '+SOURCE) for line in build.splitlines())==1,'build source receipt binding')
 for filename in ('SOURCE-INPUTS.json','SOURCE-TREE.json'):
  pin=json.loads((HERE/filename).read_bytes())
  need(pin['commit']==SOURCE and pin['tree']==b['source_tree'],'source manifest binding: '+filename)

def verify(local=False):
 m=json.loads(META.read_bytes());b=json.loads((HERE/'BINDING.json').read_bytes())
 need(m['branch']==BRANCH and m['config_parent']==PARENT and m['source_commit']==SOURCE,'configuration binding')
 need(b['config_branch']==BRANCH and b['config_parent']==PARENT and b['source_commit']==SOURCE,'BINDING mismatch')
 need(m['files']=={n:row(n) for n in sorted(m['files'])},'config input bytes/modes changed')
 names=set(m['files'])|{'ci/dyyy44/CONFIG-INPUTS.json'}
 need(len(m['files'])==43 and len(names)==44 and names==INVENTORY and CHANGES<=names,'exact config inventory required')
 check_refs(b)
 need(all(n.startswith('ci/dyyy44/') or n==WF for n in names),'config file outside 41.1.44 directory')
 need('ci/dyyy44/identity.py' in m['files'] and len(m['files'])>=25,'config inventory incomplete')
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
 return {'status':'EXACT_44_CONFIG_PASS','config_branch':BRANCH,'config_parent':PARENT,'source_commit':SOURCE,'input_files':len(m['files']),'manifest_sha256':sha(META.read_bytes())}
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
