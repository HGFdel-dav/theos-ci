#!/usr/bin/env python3
"""Exact candidate inputs, one approved parent, fixed version; no network or build."""
import hashlib, json, os, pathlib, subprocess, sys
ROOT=pathlib.Path(__file__).resolve().parents[2]
META='ci/dyyy-four-work/INPUTS.json'
PARENT='db92c41a123921bbd6ec9dbcf7462fa66e98dfa4'
VERSION='41.1.21'
ADDED={'debs/DYYY/'+n for n in ('DYYYRotationTrace.h','DYYYRotationTrace.m','DYYYRotationTracePolicy.h','DYYYRotationTraceStore.h','DYYYRotationTraceStore.c')}
class Refused(ValueError): pass
def require(ok,msg):
    if not ok: raise Refused(msg)
def git(root,args):
    try: return subprocess.check_output(['git',*args],cwd=root,stderr=subprocess.PIPE,timeout=40)
    except subprocess.SubprocessError as e: raise Refused('local Git evidence unavailable: '+str(e)) from e
def safe_path(root,name):
    pure=pathlib.PurePosixPath(name)
    require(not pure.is_absolute() and pure.as_posix()==name and '..' not in pure.parts and bool(pure.parts),'unsafe input path')
    p=root
    for part in pure.parts:
        p=p/part; require(not p.is_symlink(),'symlink input refused: '+name)
    require(p.is_file(),'input absent: '+name)
    return p
def validate(root=ROOT,local_candidate=False):
    root=pathlib.Path(root).resolve(); meta=(root/META).read_bytes(); m=json.loads(meta)
    require(isinstance(m,dict),'manifest must be an object')
    require(m.get('parent')==PARENT and m.get('version')==VERSION,'wrong approved parent/version in manifest')
    require(git(root,['rev-parse','--show-toplevel']).decode().strip()==str(root),'wrong source root')
    commit=git(root,['cat-file','commit','HEAD']).split(b'\n\n',1)[0]
    parents=[x[7:].decode() for x in commit.splitlines() if x.startswith(b'parent ')]
    if local_candidate:
        require(git(root,['rev-parse','HEAD']).decode().strip()==PARENT,'local candidate HEAD must be approved parent')
    else:
        require(parents==[PARENT],'HEAD must have exactly approved single parent')
        require(git(root,['cat-file','blob','HEAD:'+META])==meta,'manifest not exact committed blob')
    entries={}
    for line in git(root,['ls-tree','-rz','HEAD']).split(b'\0'):
        if not line: continue
        attrs,name=line.split(b'\t',1); mode,kind,oid=attrs.split(); entries[name.decode()]=(mode.decode(),kind.decode(),oid.decode())
    files=m.get('files'); require(isinstance(files,dict) and META not in files,'bad input list')
    ci_inputs={str(p.relative_to(root)) for p in (root/'ci').rglob('*') if p.is_file() and '__pycache__' not in p.parts}
    require(ci_inputs-{META}=={n for n in files if n.startswith('ci/')},'unlisted CI input or stale listed CI input')
    original=json.loads(git(root,['show',PARENT+':'+META]))
    require(len(original['files'])+1==160,'baseline160 manifest differs')
    old_products={n for n in original['files'] if n.startswith('debs/DYYY/')}
    require(len(old_products)==83 and not (old_products&ADDED),'baseline83 product paths differ')
    products={n for n in files if n.startswith('debs/DYYY/')}
    require(products==old_products|ADDED and len(products)==88,'complete88 source paths differ')
    committed={n for n in entries if n.startswith('debs/DYYY/')}
    require(committed==(old_products if local_candidate else products),'committed product paths differ')
    require({str(p.relative_to(root)) for p in (root/'debs/DYYY').iterdir()}==products,'extra/missing product filesystem entries')
    required=(set(original['files'])-{META})|ADDED|ci_inputs
    required.discard(META)
    require(set(files)==required,'input paths differ from original160 plus exact diagnostic CI/products')
    adapters={'ci/dyyy-four-work/check_inputs.py','ci/dyyy-four-work/run_ci.py'}
    for name,before in original['files'].items():
        if not name.startswith('debs/DYYY/') and name not in adapters:
            require(files.get(name)==before,'protected prior CI/input manifest differs: '+name)
    if not local_candidate:
        require({n for n in entries if n.startswith('ci/')}==ci_inputs,'committed CI paths differ')
    for name,row in files.items():
        require(isinstance(row,dict) and set(row)=={'bytes','sha256','mode','git_blob'},'malformed input row: '+name)
        require(type(row['bytes']) is int and row['bytes']>=0 and type(row['mode']) is int and row['mode'] in (420,493),'unsafe input mode/size: '+name)
        p=safe_path(root,name); data=p.read_bytes()
        require(len(data)==row['bytes'] and hashlib.sha256(data).hexdigest()==row['sha256'],'input bytes differ: '+name)
        require(p.stat().st_mode&511==row['mode'],'input mode differs: '+name)
        blob=hashlib.sha1(b'blob '+str(len(data)).encode()+b'\0'+data).hexdigest()
        require(blob==row['git_blob'],'manifest blob differs: '+name)
        if not local_candidate:
            require(entries.get(name)==('100%03o'%row['mode'],'blob',blob),'not exact committed input: '+name)
    require(('Version: '+VERSION+'\n') in (root/'debs/DYYY/control').read_text(),'package version differs')
    require(('#define DYYY_VERSION @"'+VERSION+'"') in (root/'debs/DYYY/DYYYConstants.h').read_text(),'runtime version differs')
    return {'status':'EXACT_LOCAL_CANDIDATE_INPUTS_PASS' if local_candidate else 'EXACT_COMMITTED_INPUTS_PASS','files':len(files)+1,'source':88,'parent':PARENT,'version':VERSION}
if __name__=='__main__':
    try:
        require(sys.argv[1:] in ([],['--local-candidate']),'unknown arguments')
        print(json.dumps(validate(local_candidate=bool(sys.argv[1:])),sort_keys=True),flush=True)
    except (OSError,ValueError) as e:
        print('EXACT_INPUTS_REFUSED: '+str(e),file=sys.stderr); sys.exit(1)
