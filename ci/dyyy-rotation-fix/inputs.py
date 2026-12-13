#!/usr/bin/env python3
"""Exact 41.1.25 inputs, with separate 24, 23, 22 and 21 history fixtures."""
import hashlib,json,pathlib,subprocess,sys,os,re
sys.dont_write_bytecode=True
ROOT=pathlib.Path(__file__).resolve().parents[2]
PARENT='272bfe8193db4ae20fdb2e3d9ea79ec78f524962'
PRIOR23='4e871448711786835dd6b450b2ebcaf793df9cee'
PRIOR22='9679751c857722c8e02df45dd01b0dfa5d60a8e7'
HISTORY='cdd945c63155579b61a3db440713748c44b1c4ec'
VERSION='41.1.25';META='ci/dyyy-four-work/INPUTS.json'
CI_EDITS={'ci/dyyy-rotation-fix/'+n for n in ('inputs.py','run_ci.py','ui/support.inc','ui/paging.inc','ui/cases.m','ui/run.py')}
PRODUCT_EDITS={'debs/DYYY/'+n for n in ('DYYYFullscreenCoordinator.m','DYYYConstants.h','control','DYYY.xm')}
EDITABLE=CI_EDITS|PRODUCT_EDITS
class Refused(ValueError):pass
def require(ok,msg):
    if not ok:raise Refused(msg)
def git(root,args):
    return subprocess.check_output(['git','--no-replace-objects','-c','protocol.allow=never',*args],cwd=root,stderr=subprocess.PIPE,timeout=45,env=dict(os.environ,GIT_NO_LAZY_FETCH='1',GIT_TERMINAL_PROMPT='0'))
def safe_path(root,name):
    pure=pathlib.PurePosixPath(name)
    require(not pure.is_absolute() and pure.as_posix()==name and '..' not in pure.parts,'unsafe name')
    p=root
    for part in pure.parts:
        p=p/part;require(not p.is_symlink(),'symlink: '+name)
    require(p.is_file(),'missing: '+name);return p

def row(root,n):
    p=safe_path(root,n);b=p.read_bytes();return {'bytes':len(b),'sha256':hashlib.sha256(b).hexdigest(),'mode':p.stat().st_mode&511,'git_blob':hashlib.sha1(b'blob '+str(len(b)).encode()+b'\0'+b).hexdigest()}
def original(root,commit=PARENT):
    require(commit in (PARENT,PRIOR23,PRIOR22,HISTORY),'unapproved baseline')
    m=json.loads(git(root,['cat-file','blob',commit+':'+META]))
    if commit==PARENT:
        require(m['version']=='41.1.24' and m['parent']==PRIOR23 and len(m['files'])==188,'wrong 41.1.24 inputs')
    elif commit==PRIOR23:
        require(m['version']=='41.1.23' and m['parent']==PRIOR22 and len(m['files'])==188,'wrong 41.1.23 inputs')
    elif commit==PRIOR22:
        require(m['version']=='41.1.22' and m['parent']==HISTORY and len(m['files'])==188,'wrong 41.1.22 inputs')
    else:
        require(m['version']=='41.1.21' and len(m['files'])==179,'wrong original180')
    return m

def check_xm(current,parent):
    # Only the second interaction hook contains viewDidLayoutSubviews.
    marker='%hook AWEPlayInteractionViewController\n'
    require(parent.count(marker)==2,'unexpected interaction hook baseline')
    start=parent.rindex(marker)+len(marker);end=parent.index('%end',start)
    prefix,suffix=parent[:start],parent[end:]
    require(current.startswith(prefix) and current.endswith(suffix),'unapproved hook or global path changes')
    before,after=parent[start:end],current[start:-len(suffix)]
    require('- (void)viewDidLayoutSubviews {' in before and after.endswith('\n'),'wrong interaction hook boundary')
    def methods(body):
        code=re.sub(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\])*"', ' ',body,flags=re.S)
        require(not re.search(r'%(?:hook\w*|end|subclass|group|ctor|init)\b',code),'unexpected hook directive')
        parts=re.split(r'(?m)(?:^|(?<=\}))[ \t]*([+-]\s*\([^)]*\)[^{;]+\{)',code)
        return parts[1::2],[re.findall(r'%(?:orig|new)\b',part) for part in parts[::2]]
    require(methods(before)==methods(after),'hook signatures, %new or native forwarding changed')
    return len(re.findall(r'(?m)^%hook [^\n]+',parent))

def scope(root=ROOT):
    xm='debs/DYYY/DYYY.xm'
    return check_xm(safe_path(root,xm).read_bytes().decode(),git(root,['cat-file','blob',PARENT+':'+xm]).decode())

def inventory(root):
    old=original(root)['files']
    scope(root)
    ci=set()
    for p in (root/'ci').rglob('*'):
        require(not p.is_symlink(),'symlink: '+str(p))
        if p.is_file() and '__pycache__' not in p.parts:ci.add(str(p.relative_to(root)))
    expected={n for n in old if n.startswith('ci/')}|{META}
    require(ci==expected,'extra or missing CI inputs: '+str(sorted(ci^expected)))
    product={n for n in old if n.startswith('debs/DYYY/')}
    require(len(product)==88 and {str(p.relative_to(root)) for p in (root/'debs/DYYY').iterdir()}==product,'product paths differ from complete88')
    files={n:row(root,n) for n in sorted(old)}
    for n,r in old.items():
        require(files[n]['mode']==r['mode'] in (420,493),'input mode changed: '+n)
        if n not in EDITABLE:require(files[n]==r,'protected parent input changed: '+n)
    return files

def candidate_bytes(root=ROOT):
    root=pathlib.Path(root).resolve()
    return (json.dumps({'files':inventory(root),'parent':PARENT,'version':VERSION},indent=2,sort_keys=True)+'\n').encode()

def validate(root=ROOT,local_candidate=False):
    root=pathlib.Path(root).resolve();require(git(root,['rev-parse','--show-toplevel']).decode().strip()==str(root),'root mismatch')
    meta=safe_path(root,META);require(meta.stat().st_mode&511==420,'manifest mode')
    raw=meta.read_bytes();m=json.loads(raw);require(m.get('version')==VERSION and m.get('parent')==PARENT,'version/parent mismatch')
    head=git(root,['rev-parse','HEAD']).decode().strip()
    if local_candidate:require(head==PARENT,'local HEAD must remain exact approved parent')
    else:
        parents=git(root,['cat-file','commit','HEAD']).split(b'\n\n',1)[0].splitlines();parents=[p[7:].decode() for p in parents if p.startswith(b'parent ')]
        require(parents==[PARENT],'not approved single parent')
        require(git(root,['cat-file','blob','HEAD:'+META])==raw,'not committed manifest')
        changes=git(root,['diff-tree','--no-renames','--no-commit-id','--name-only','-r','-z',PARENT,head])
        unexpected={n.decode() for n in changes.split(b'\0') if n}-EDITABLE-{META}
        require(not unexpected,'unapproved committed paths: '+str(sorted(unexpected)))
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
