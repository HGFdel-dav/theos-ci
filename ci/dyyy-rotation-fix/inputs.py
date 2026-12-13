#!/usr/bin/env python3
"""Exact 41.1.22 local/committed inputs; original 41.1.21 assets protected."""
import hashlib,json,pathlib,subprocess,sys,os
sys.dont_write_bytecode=True
ROOT=pathlib.Path(__file__).resolve().parents[2]
PARENT='cdd945c63155579b61a3db440713748c44b1c4ec';VERSION='41.1.22';META='ci/dyyy-four-work/INPUTS.json'
ADAPTERS={'ci/dyyy-four-work/check_inputs.py','ci/dyyy-four-work/run_ci.py'}
PRODUCT_EDITS={'debs/DYYY/'+n for n in ['DYYY.xm','DYYYFullscreenCoordinator.h','DYYYFullscreenCoordinator.m','DYYYConstants.h','control','DYYYRotationTrace.m','DYYYRotationTraceStore.c','DYYYRotationTraceStore.h']}
class Refused(ValueError):pass
def require(ok,msg):
    if not ok:raise Refused(msg)
def git(root,args):
    return subprocess.check_output(['git','-c','protocol.allow=never',*args],cwd=root,stderr=subprocess.PIPE,timeout=45,env=dict(os.environ,GIT_NO_LAZY_FETCH='1',GIT_TERMINAL_PROMPT='0'))
def safe_path(root,name):
    pure=pathlib.PurePosixPath(name)
    require(not pure.is_absolute() and pure.as_posix()==name and '..' not in pure.parts,'unsafe name')
    p=root
    for part in pure.parts:
        p=p/part;require(not p.is_symlink(),'symlink: '+name)
    require(p.is_file(),'missing: '+name);return p

def row(root,n):
    p=safe_path(root,n);b=p.read_bytes();return {'bytes':len(b),'sha256':hashlib.sha256(b).hexdigest(),'mode':p.stat().st_mode&511,'git_blob':hashlib.sha1(b'blob '+str(len(b)).encode()+b'\0'+b).hexdigest()}
def original(root):
    m=json.loads(git(root,['cat-file','blob',PARENT+':'+META]));require(len(m['files'])==179 and m['version']=='41.1.21','wrong original180');return m

def inventory(root):
    old=original(root)['files'];names=set(old)
    for p in (root/'ci').rglob('*'):
        if p.is_file() and '__pycache__' not in p.parts:names.add(str(p.relative_to(root)))
    names.discard(META)
    extra=names-set(old)
    expected={'ci/dyyy-rotation-fix/'+n for n in ('inputs.py','run_ci.py','diagnostic/run.py','store/run.py','store/test_home.c','ui/cases.m','ui/paging.inc','ui/run.py','ui/support.inc')}
    require(extra==expected,'extra or missing inputs: '+str(sorted(extra^expected)))
    require({str(p.relative_to(root)) for p in (root/'debs/DYYY').iterdir()}=={n for n in old if n.startswith('debs/DYYY/')},'product paths differ')
    require(len([n for n in old if n.startswith('debs/DYYY/')])==88,'not complete88')
    files={n:row(root,n) for n in sorted(names)}
    for n,r in old.items():
        if n not in ADAPTERS|PRODUCT_EDITS:require(files[n]==r,'protected original changed: '+n)
    require(all(v['mode'] in [420,493] for v in files.values()),'unsafe modes')
    return files

def candidate_bytes(root=ROOT):
    root=pathlib.Path(root).resolve()
    return (json.dumps({'files':inventory(root),'parent':PARENT,'version':VERSION},indent=2,sort_keys=True)+'\n').encode()

def validate(root=ROOT,local_candidate=False):
    root=pathlib.Path(root).resolve();require(git(root,['rev-parse','--show-toplevel']).decode().strip()==str(root),'root mismatch')
    m=json.loads((root/META).read_bytes());require(m.get('version')==VERSION and m.get('parent')==PARENT,'version/parent mismatch')
    head=git(root,['rev-parse','HEAD']).decode().strip()
    if local_candidate:require(head==PARENT,'local HEAD must remain exact approved parent')
    else:
        parents=git(root,['cat-file','commit','HEAD']).split(b'\n\n',1)[0].splitlines();parents=[p[7:].decode() for p in parents if p.startswith(b'parent ')]
        require(parents==[PARENT],'not approved single parent')
        require(git(root,['cat-file','blob','HEAD:'+META])==(root/META).read_bytes(),'not committed manifest')
    current=inventory(root);require(m.get('files')==current,'manifest does not match current bytes/modes/paths')
    if not local_candidate:
        entries={}
        for line in git(root,['ls-tree','-rz','HEAD']).split(b'\0'):
            if not line:continue
            attrs,n=line.split(b'\t',1);mode,kind,blob=attrs.decode().split();entries[n.decode()]=(mode,kind,blob)
        for n,r in current.items():require(entries.get(n)==('100%03o'%r['mode'],'blob',r['git_blob']),'uncommitted input: '+n)
        require({n for n in entries if n.startswith('ci/')}=={n for n in current if n.startswith('ci/')}|{META},'unlisted committed CI')
    require('Version: '+VERSION+'\n' in (root/'debs/DYYY/control').read_text(),'package version')
    require('#define DYYY_VERSION @"'+VERSION+'"' in (root/'debs/DYYY/DYYYConstants.h').read_text(),'runtime version')
    require('fullscreen-native-rotation-'+VERSION in (root/'debs/DYYY/DYYYFullscreenCoordinator.m').read_text(),'coordinator version')
    return {'status':'EXACT_LOCAL_CANDIDATE_INPUTS_PASS' if local_candidate else 'EXACT_COMMITTED_INPUTS_PASS','version':VERSION,'parent':PARENT,'files':len(current)+1,'source':88}
def main():
    require(sys.argv[1:] in [[],['--local-candidate']],'unknown arguments')
    print(json.dumps(validate(local_candidate=bool(sys.argv[1:])),sort_keys=True))
if __name__=='__main__':
    try:main()
    except (OSError,ValueError,subprocess.SubprocessError) as e:sys.exit('EXACT_INPUTS_REFUSED: '+str(e))
