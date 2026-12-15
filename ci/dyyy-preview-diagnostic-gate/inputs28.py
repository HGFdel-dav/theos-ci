#!/usr/bin/env python3
"""41.1.28 diagnostic-only inputs and byte-exact 41.1.27 product projection."""
import hashlib,json,os,pathlib,re,subprocess,sys
sys.dont_write_bytecode=True
ROOT=pathlib.Path(__file__).resolve().parents[2]
PARENT='a9f7fce36d56922dd85ae15aeecc7587307aeb23'
VERSION='41.1.28'
META='ci/dyyy-four-work/INPUTS.json'
HERE='ci/dyyy-preview-diagnostic-gate/'
PRODUCT='debs/DYYY/'
COORDINATOR=PRODUCT+'DYYYFullscreenCoordinator.m'
EDITABLE={COORDINATOR,PRODUCT+'DYYYConstants.h',PRODUCT+'control',
 'ci/dyyy-four-work/check_inputs.py','ci/dyyy-four-work/run_ci.py',
 'ci/dyyy-rotation-fix/ui/run.py'}
# Filled once after product + executor review, never derived from candidate
# metadata during validation. Reversible edits alone are NOT semantic proof.
REVIEWED_FILES = {
 'ci/dyyy-preview-diagnostic-gate/ADDITIONS.json':'7e3107a09bcbff6274cacd793cb2bbe9719928c5c672e7d795883c9c18c21da0',
 'ci/dyyy-preview-diagnostic-gate/PRODUCT-EDITS.json':'534c5f724e0aeae56ede286a0dc33d4c161ab1d4c1d64e3b807e2db7c9d59e68',
 'ci/dyyy-preview-diagnostic-gate/projection.py':'3280804c635c3b3ba6f11eb2b3a42600b3025894da354b05ac358286a9c94c2e',
 'ci/dyyy-preview-diagnostic-gate/run_ci28.py':'ec8af8c79a054b75ab6ecdc4ec196053bdf5b5730a5f0c9e230209d17a2c1ee9',
 'ci/dyyy-preview-diagnostic-gate/test_scope.py':'72da7ea81a6312f9b8ddd650fca25c071e7173dd00ced68b94b264f057c84d68',
 'ci/dyyy-preview-diagnostic/capture.inc':'20becfdf56f81f317c62760628fcb3072cf6cca34c70065a5c6f42fc00d8098f',
 'ci/dyyy-preview-diagnostic/cases.inc':'0b09bec9f32312724291f5885cd9af342e4e72fede338e7a78628c912cbbd82d',
 'ci/dyyy-preview-diagnostic/evidence.py':'e720bbec16616e8cc709561286312ec76b7361ff25aaf0768b20a0267eb7c80a',
 'ci/dyyy-preview-diagnostic/layout_trace.py':'bb2cf7bb38e7e27bf7fc8fb462a898aa53155b1ede01fe9138978157e4141282',
 'ci/dyyy-preview-diagnostic/render.py':'d54bd2c1c8144c71f7cb617e0d2c63b5c87b98f9b4c7475deba546759afb9a1d',
 'ci/dyyy-preview-diagnostic/run.py':'f9fbea33cbcb6bf17fe0c855602b8907eda1626ca178b6cfab0697762b8f089b',
 'ci/dyyy-preview-diagnostic/test_evidence.py':'44c627e5494b64d4dfb8a39f9cfe6946e07f9e7eae3d0b08fb8895228ac8f363',
 'ci/dyyy-rotation-fix/ui/run.py':'4982daaf4f058ef0fac9e30f294ef09e2ab06a9302e68471f2eb1a13413375cc',
 'debs/DYYY/DYYYFullscreenCoordinator.m':'ac839b24ae2ca3e8b1edf45ef7d37c071d94a7a5b3ac3632e7488bf94d83e7af',
 'debs/DYYY/DYYYPreviewDiagnostic.h':'2b529face9146925b03f63cad467177d422aa04985d18158beac3391b7d966ea',
 'debs/DYYY/DYYYPreviewDiagnosticCore.h':'2e9d163fe75d6d73ca534a15614b21b0b967caa322fa250cf95153d365d29c45',
}
def reviewed(root):
 require(bool(REVIEWED_FILES),'reviewed product/executor pins not finalized')
 for name,expected in REVIEWED_FILES.items():
  require(digest(safe_path(root,name).read_bytes())==expected,'reviewed bytes changed: '+name)

class Refused(ValueError):pass
def require(ok,msg):
 if not ok:raise Refused(msg)
def git(root,args):
 env=dict(os.environ,GIT_NO_LAZY_FETCH='1',GIT_TERMINAL_PROMPT='0')
 return subprocess.check_output(['git','--no-replace-objects','-c','protocol.allow=never',*args],cwd=root,stderr=subprocess.PIPE,timeout=90,env=env)
def digest(b):return hashlib.sha256(b).hexdigest()
def safe_path(root,name):
 rel=pathlib.PurePosixPath(name)
 require(not rel.is_absolute() and rel.as_posix()==name and '..' not in rel.parts,'unsafe path')
 p=pathlib.Path(root)
 for part in rel.parts:
  p=p/part;require(not p.is_symlink(),'symlink: '+name)
 require(p.is_file(),'missing: '+name);return p
def row(root,name):
 p=safe_path(root,name);b=p.read_bytes()
 return dict(bytes=len(b),sha256=digest(b),mode=p.stat().st_mode&511,git_blob=hashlib.sha1(b'blob '+str(len(b)).encode()+b'\0'+b).hexdigest())
def baseline(root=ROOT):
 raw=git(root,['cat-file','blob',PARENT+':'+META]);m=json.loads(raw)
 require(m['version']=='41.1.27' and len(m['files'])==188,'wrong parent inputs')
 return m
def parent_bytes(root,name):return git(root,['cat-file','blob',PARENT+':'+name])
def new_paths(root):
 d=json.loads(safe_path(root,HERE+'ADDITIONS.json').read_bytes())
 require(d['parent']==PARENT and d['version']==VERSION,'wrong additions identity')
 names=d['paths'];require(isinstance(names,list) and names==sorted(set(names)),'invalid additions')
 for n in names:
  require(n.startswith((HERE,'ci/dyyy-preview-diagnostic/','debs/DYYY/DYYYPreview')) or n=='ci/dyyy-rotation-fix/ui/diagnostic.inc','new path outside diagnostic scope: '+n)
 require(HERE+'ADDITIONS.json' in names and HERE+'PRODUCT-EDITS.json' in names,'incomplete additions')
 return set(names)
def project_coordinator(root=ROOT):
 data=safe_path(root,COORDINATOR).read_text()
 # The version tag is independent of all diagnostic instrumentation.
 require(data.count('fullscreen-native-rotation-'+VERSION)==1,'wrong coordinator version')
 data=data.replace('fullscreen-native-rotation-'+VERSION,'fullscreen-native-rotation-41.1.27')
 mapping=json.loads(safe_path(root,HERE+'PRODUCT-EDITS.json').read_bytes())
 require(mapping['path']==COORDINATOR and mapping['parent']==PARENT,'wrong diagnostic edit identity')
 edits=mapping['replacements'];require(isinstance(edits,list) and edits,'empty diagnostic map')
 for item in reversed(edits):
  old,new=item['old'],item['new']
  require(isinstance(old,str) and isinstance(new,str) and old!=new and new,'invalid diagnostic edit')
  require(data.count(new)==1,'non-unique inverse diagnostic edit')
  data=data.replace(new,old,1)
 expected=parent_bytes(root,COORDINATOR)
 require(data.encode()==expected,'diagnostic projection changes pre-existing layout bytes')
 return expected
def scope(root=ROOT):
 n=PRODUCT+'DYYY.xm';b=safe_path(root,n).read_bytes()
 require(b==parent_bytes(root,n),'hooks changed')
 count=len(re.findall(rb'(?m)^%hook [^\n]+',b));require(count==321,'hook inventory changed')
 project_coordinator(root)
 return count
def inventory(root=ROOT):
 root=pathlib.Path(root).resolve();reviewed(root);old=baseline(root)['files'];new=new_paths(root)
 require(not(new & set(old)),'addition already exists in parent')
 require(len([n for n in new if n.startswith(PRODUCT)])<=2,'too many new product files')
 scope(root)
 for name,before,after in [(PRODUCT+'control',b'Version: 41.1.27\n',b'Version: 41.1.28\n'),
  (PRODUCT+'DYYYConstants.h',b'#define DYYY_VERSION @"41.1.27"',b'#define DYYY_VERSION @"41.1.28"')]:
  b=parent_bytes(root,name);require(b.count(before)==1 and safe_path(root,name).read_bytes()==b.replace(before,after),'non-version metadata change: '+name)
 paths=set(old)|new
 for dirname in ('ci',PRODUCT.rstrip('/')):
  actual=set()
  for p in (root/dirname).rglob('*'):
   require(not p.is_symlink(),'symlink in inventory')
   if p.is_file() and '__pycache__' not in p.parts:actual.add(p.relative_to(root).as_posix())
  expected={n for n in paths|{META} if n.startswith(dirname+'/')}
  require(actual==expected,'extra/missing files in '+dirname+': '+str(sorted(actual^expected)))
 current={n:row(root,n) for n in sorted(paths)}
 for n,r in current.items():
  require(r['mode'] in (420,493),'invalid file mode: '+n)
  if n in old:
   require(r['mode']==old[n]['mode'],'changed mode: '+n)
   if n not in EDITABLE:require(r==old[n],'protected parent input changed: '+n)
  elif n.startswith(PRODUCT):require(n.endswith('.h'),'new product must be header-only')
 # Test changes cannot silently delete or alter any pre-existing CHECK expression.
 n='ci/dyyy-rotation-fix/ui/cases.m'
 from collections import Counter
 checks=lambda b:Counter(re.findall(rb'\bCHECK\([^;]+?\);',b))
 require(not(checks(parent_bytes(root,n))-checks(safe_path(root,n).read_bytes())),'old layout assertions changed')
 return current
def candidate_bytes(root=ROOT):
 return (json.dumps(dict(version=VERSION,parent=PARENT,files=inventory(root)),indent=2,sort_keys=True)+'\n').encode()
def validate(root=ROOT,local_candidate=False):
 root=pathlib.Path(root).resolve()
 require(git(root,['rev-parse','--show-toplevel']).decode().strip()==str(root),'root mismatch')
 raw=safe_path(root,META).read_bytes();m=json.loads(raw)
 require(m.get('version')==VERSION and m.get('parent')==PARENT,'version/parent mismatch')
 head=git(root,['rev-parse','HEAD']).decode().strip()
 require(not git(root,['diff','--cached','--name-only']),'real index must be empty')
 if local_candidate:require(head==PARENT,'local HEAD is not fixed parent')
 else:
  c=git(root,['cat-file','commit','HEAD']).split(b'\n\n',1)[0].splitlines()
  require([p[7:].decode() for p in c if p.startswith(b'parent ')]==[PARENT],'not single approved parent')
  require(git(root,['cat-file','blob','HEAD:'+META])==raw,'manifest not committed')
  paths={p.decode() for p in git(root,['diff-tree','--no-renames','--no-commit-id','--name-only','-r','-z',PARENT,head]).split(b'\0') if p}
  require(not(paths-EDITABLE-new_paths(root)-{META}),'committed paths outside scope')
 current=inventory(root);require(m.get('files')==current,'manifest/current bytes mismatch')
 # Nothing outside the explicit input scope may be dirty or untracked.
 dirty={p.decode() for p in git(root,['diff','--name-only','-z','HEAD']).split(b'\0') if p}
 untracked={p.decode() for p in git(root,['ls-files','--others','--exclude-standard','-z']).split(b'\0') if p}
 require(not ((dirty|untracked)-EDITABLE-new_paths(root)-{META}),'dirty paths outside scope')
 if not local_candidate:
  require(not dirty and not untracked,'committed gate requires clean tree')
  entries={}
  for line in git(root,['ls-tree','-rz','HEAD']).split(b'\0'):
   if not line:continue
   attrs,n=line.split(b'\t',1);mode,kind,blob=attrs.decode().split();entries[n.decode()]=(mode,kind,blob)
  for n,r in current.items():require(entries.get(n)==('100%03o'%r['mode'],'blob',r['git_blob']),'uncommitted input: '+n)
  require({n for n in entries if n.startswith('ci/')}=={n for n in current if n.startswith('ci/')}|{META},'unlisted CI input')
 return dict(status='EXACT_LOCAL_CANDIDATE_INPUTS_PASS' if local_candidate else 'EXACT_COMMITTED_INPUTS_PASS',version=VERSION,parent=PARENT,files=len(current)+1,source=sum(n.startswith(PRODUCT) for n in current),layout_projection_sha256=digest(project_coordinator(root)))
def main():
 require(sys.argv[1:] in ([],['--local-candidate']),'unknown arguments')
 print(json.dumps(validate(local_candidate=bool(sys.argv[1:])),sort_keys=True))
if __name__=='__main__':
 try:main()
 except (OSError,ValueError,subprocess.SubprocessError) as e:sys.exit('EXACT_INPUTS_REFUSED: '+str(e))
