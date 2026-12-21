"""Exact 41.1.43 config inventory and immutable source binding."""
import argparse,hashlib,json,os,pathlib,subprocess
HERE=pathlib.Path(__file__).resolve().parent;ROOT=HERE.parents[1];META=HERE/'CONFIG-INPUTS.json'
BRANCH='dyyy-deb-41.1.43-carrier-retention-20261221';PARENT='f5566538893d85399f72bf13dd0bad16fb559f14';SOURCE='f0f846a0b7594a1f86355d1a28f760effabe900a'
WF='.github/workflows/build-dyyy-joint43.yml'
INVENTORY=set(['.github/workflows/build-dyyy-joint43.yml', 'ci/dyyy43/BINDING.json', 'ci/dyyy43/CONFIG-INPUTS.json', 'ci/dyyy43/README.md', 'ci/dyyy43/SOURCE-INPUTS.json', 'ci/dyyy43/SOURCE-TREE.json', 'ci/dyyy43/build.sh', 'ci/dyyy43/carrier/host_python.py', 'ci/dyyy43/carrier/run.py', 'ci/dyyy43/carrier/test_runner.py', 'ci/dyyy43/check_config.py', 'ci/dyyy43/host-tools.lock.json', 'ci/dyyy43/identity.py', 'ci/dyyy43/joint/common.py', 'ci/dyyy43/joint/diagnostics/fixtures/failed42-make.log', 'ci/dyyy43/joint/diagnostics/run.py', 'ci/dyyy43/joint/diagnostics/test_runner.py', 'ci/dyyy43/joint/layout/guard_cases.m', 'ci/dyyy43/joint/layout/layout_cases.m', 'ci/dyyy43/joint/layout/native_extra.inc', 'ci/dyyy43/joint/layout/preview_cases.m', 'ci/dyyy43/joint/layout/run.py', 'ci/dyyy43/joint/release/run.py', 'ci/dyyy43/joint/resources/audit.py', 'ci/dyyy43/joint/resources/cases.m', 'ci/dyyy43/joint/resources/host-native.h', 'ci/dyyy43/joint/resources/host.h', 'ci/dyyy43/joint/resources/run.py', 'ci/dyyy43/joint/run.py', 'ci/dyyy43/joint/settings/audit.py', 'ci/dyyy43/joint/test_protocol.py', 'ci/dyyy43/prepare_dm.py', 'ci/dyyy43/prepare_host_tools.py', 'ci/dyyy43/resolve_xcrun_tools.sh', 'ci/dyyy43/select_dsym.py', 'ci/dyyy43/setup.sh', 'ci/dyyy43/test_dm.py', 'ci/dyyy43/test_host_tools.py', 'ci/dyyy43/test_identity.py', 'ci/dyyy43/test_pipeline.py', 'ci/dyyy43/test_verify_deb.py', 'ci/dyyy43/verify_deb.py', 'ci/dyyy43/verify_delivery.py', 'ci/dyyy43/verify_symbols.py'])
NEW=set(['.github/workflows/build-dyyy-joint43.yml', 'ci/dyyy43/BINDING.json', 'ci/dyyy43/CONFIG-INPUTS.json', 'ci/dyyy43/README.md', 'ci/dyyy43/SOURCE-INPUTS.json', 'ci/dyyy43/SOURCE-TREE.json', 'ci/dyyy43/build.sh', 'ci/dyyy43/carrier/host_python.py', 'ci/dyyy43/carrier/run.py', 'ci/dyyy43/carrier/test_runner.py', 'ci/dyyy43/check_config.py', 'ci/dyyy43/host-tools.lock.json', 'ci/dyyy43/identity.py', 'ci/dyyy43/joint/common.py', 'ci/dyyy43/joint/diagnostics/fixtures/failed42-make.log', 'ci/dyyy43/joint/diagnostics/run.py', 'ci/dyyy43/joint/diagnostics/test_runner.py', 'ci/dyyy43/joint/layout/guard_cases.m', 'ci/dyyy43/joint/layout/layout_cases.m', 'ci/dyyy43/joint/layout/native_extra.inc', 'ci/dyyy43/joint/layout/preview_cases.m', 'ci/dyyy43/joint/layout/run.py', 'ci/dyyy43/joint/release/run.py', 'ci/dyyy43/joint/resources/audit.py', 'ci/dyyy43/joint/resources/cases.m', 'ci/dyyy43/joint/resources/host-native.h', 'ci/dyyy43/joint/resources/host.h', 'ci/dyyy43/joint/resources/run.py', 'ci/dyyy43/joint/run.py', 'ci/dyyy43/joint/settings/audit.py', 'ci/dyyy43/joint/test_protocol.py', 'ci/dyyy43/prepare_dm.py', 'ci/dyyy43/prepare_host_tools.py', 'ci/dyyy43/resolve_xcrun_tools.sh', 'ci/dyyy43/select_dsym.py', 'ci/dyyy43/setup.sh', 'ci/dyyy43/test_dm.py', 'ci/dyyy43/test_host_tools.py', 'ci/dyyy43/test_identity.py', 'ci/dyyy43/test_pipeline.py', 'ci/dyyy43/test_verify_deb.py', 'ci/dyyy43/verify_deb.py', 'ci/dyyy43/verify_delivery.py', 'ci/dyyy43/verify_symbols.py'])
CHANGES=set(['.github/workflows/build-dyyy-joint43.yml', 'ci/dyyy43/BINDING.json', 'ci/dyyy43/CONFIG-INPUTS.json', 'ci/dyyy43/README.md', 'ci/dyyy43/SOURCE-INPUTS.json', 'ci/dyyy43/SOURCE-TREE.json', 'ci/dyyy43/build.sh', 'ci/dyyy43/carrier/host_python.py', 'ci/dyyy43/carrier/run.py', 'ci/dyyy43/carrier/test_runner.py', 'ci/dyyy43/check_config.py', 'ci/dyyy43/host-tools.lock.json', 'ci/dyyy43/identity.py', 'ci/dyyy43/joint/common.py', 'ci/dyyy43/joint/diagnostics/fixtures/failed42-make.log', 'ci/dyyy43/joint/diagnostics/run.py', 'ci/dyyy43/joint/diagnostics/test_runner.py', 'ci/dyyy43/joint/layout/guard_cases.m', 'ci/dyyy43/joint/layout/layout_cases.m', 'ci/dyyy43/joint/layout/native_extra.inc', 'ci/dyyy43/joint/layout/preview_cases.m', 'ci/dyyy43/joint/layout/run.py', 'ci/dyyy43/joint/release/run.py', 'ci/dyyy43/joint/resources/audit.py', 'ci/dyyy43/joint/resources/cases.m', 'ci/dyyy43/joint/resources/host-native.h', 'ci/dyyy43/joint/resources/host.h', 'ci/dyyy43/joint/resources/run.py', 'ci/dyyy43/joint/run.py', 'ci/dyyy43/joint/settings/audit.py', 'ci/dyyy43/joint/test_protocol.py', 'ci/dyyy43/prepare_dm.py', 'ci/dyyy43/prepare_host_tools.py', 'ci/dyyy43/resolve_xcrun_tools.sh', 'ci/dyyy43/select_dsym.py', 'ci/dyyy43/setup.sh', 'ci/dyyy43/test_dm.py', 'ci/dyyy43/test_host_tools.py', 'ci/dyyy43/test_identity.py', 'ci/dyyy43/test_pipeline.py', 'ci/dyyy43/test_verify_deb.py', 'ci/dyyy43/verify_deb.py', 'ci/dyyy43/verify_delivery.py', 'ci/dyyy43/verify_symbols.py'])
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
  need(job.count(checkout(SOURCE,'source43'))==1 and job.count('\n          ref: ')==count,'source43 checkout binding')
  need(job.splitlines().count('          test "$GITHUB_REF" = refs/heads/'+BRANCH)==1,'workflow ref binding')
 need(build.splitlines().count('[[ ${GITHUB_REF:-} == refs/heads/'+BRANCH+' ]]')==1,'build ref binding')
 for filename in ('SOURCE-INPUTS.json','SOURCE-TREE.json'):
  pin=json.loads((HERE/filename).read_bytes())
  need(pin['commit']==SOURCE and pin['tree']==b['source_tree'],'source manifest binding: '+filename)

def verify(local=False):
 m=json.loads(META.read_bytes());b=json.loads((HERE/'BINDING.json').read_bytes())
 need(m['branch']==BRANCH and m['config_parent']==PARENT and m['source_commit']==SOURCE,'configuration binding')
 need(b['config_branch']==BRANCH and b['config_parent']==PARENT and b['source_commit']==SOURCE,'BINDING mismatch')
 need(m['files']=={n:row(n) for n in sorted(m['files'])},'config input bytes/modes changed')
 names=set(m['files'])|{'ci/dyyy43/CONFIG-INPUTS.json'}
 need(len(m['files'])==43 and len(names)==44 and names==INVENTORY and CHANGES<=names,'exact config inventory required')
 check_refs(b)
 need(all(n.startswith('ci/dyyy43/') or n==WF for n in names),'config file outside 41.1.43 directory')
 need('ci/dyyy43/identity.py' in m['files'] and len(m['files'])>=25,'config inventory incomplete')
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
 return {'status':'EXACT_43_CONFIG_PASS','config_branch':BRANCH,'config_parent':PARENT,'source_commit':SOURCE,'input_files':len(m['files']),'manifest_sha256':sha(META.read_bytes())}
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
