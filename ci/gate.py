"""Read-only original comparison and final package verification for CopylogX."""
from pathlib import Path, PurePosixPath
import hashlib,io,json,os,plistlib,re,subprocess,tarfile,tempfile,sys,shutil
P=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(P))
import author as m
from macho import verify_addon, verify_diag
BASE=m.BASE
EXES={'CLXPlainPrefs.dylib':m.L+'.dylib', **{x+'.dylib':m.DIAG_DIR+x+'.dylib' for x in m.DIAG}}
FILTERS={x+'.plist':m.DIAG_DIR+x+'.plist' for x in m.DIAG}
import preserve
VER='1.2-6+diag.2'
DEB=f'com.wkk.copylogx_{VER}_iphoneos-arm64e.deb'
BR='copylogx-126-diag1-only-01';WF='.github/workflows/copylogx-plain1-only.yml'
TRIGGER_BASE='a8a192d3c5354b35021b6565e289404423fe0ac2'
def require(ok,why):
    if not ok: raise ValueError(why)

def sha(data): return hashlib.sha256(data).hexdigest()
def read(f): return (P/f).read_bytes()
def pl(data): return plistlib.loads(data)
def same(a,b): return plistlib.dumps(a)==plistlib.dumps(b)
def out(*args): return subprocess.check_output(args,cwd=P)

def event_check(env,event):
    require(env.get('GITHUB_ACTIONS')=='true' and env.get('GITHUB_REPOSITORY')=='HGFdel-dav/theos-ci' and env.get('GITHUB_REPOSITORY_ID')=='1438973524','repo')
    require(env.get('GITHUB_EVENT_NAME')=='push' and env.get('GITHUB_REF')=='refs/heads/'+BR and env.get('GITHUB_RUN_ATTEMPT')=='1','event')
    require(event.get('created') is False and event.get('before')==TRIGGER_BASE and event.get('after')==env['GITHUB_SHA'] and event['ref']==env['GITHUB_REF'],'single authorized trigger push')
    require(re.fullmatch('[0-9a-f]{40}',env['GITHUB_SHA']) and env['GITHUB_RUN_ID'].isdigit(),'run id')

def identity():
    event_check(os.environ,json.loads(Path(os.environ['GITHUB_EVENT_PATH']).read_bytes()))
    head=os.environ['GITHUB_SHA']
    require(out('git','rev-parse','HEAD').decode().strip()==head,'checkout')
    header=out('git','cat-file','commit',head).split(b'\n\n',1)[0]
    parents=[line[7:].decode() for line in header.splitlines() if line.startswith(b'parent ')]
    require(parents==[TRIGGER_BASE],'unexpected trigger parent')
    changed=set(out('git','diff-tree','--no-commit-id','--name-only','-r','HEAD').decode().splitlines())
    require(changed=={'ci/gate.py','ci/inputs.json','control','.github/workflows/copylogx-plain1-only.yml'},'trigger commit may change only version metadata and one-shot guard')
    pins=check_inputs()
    files=set(pins)|{WF,'ci/inputs.json','ci/macho.py','ci/gate.py','ci/pipeline.py','ci/apple.sh','ci/checkout_pinned_submodules.py','ci/preserve.py','ci/format-test.m','ci/diag-test.py','ci/diag-local-test.py','ci/filter-test.py'}
    require(set(out('git','ls-files','-z').decode().split('\0')[:-1])==files and not out('git','status','--porcelain','--untracked-files=all'),'unclean tree or extra projects')
    require(all((P/f).resolve()==P/f and (P/f).is_file() for f in files),'file type')
    return dict(commit=head,run=os.environ['GITHUB_RUN_ID'],branch=BR,attempt=1,tree=out('git','rev-parse','HEAD^{tree}').decode().strip(),inputs={f:sha(read(f)) for f in sorted(files)})

def directories(paths):
    return {str(d) for p in paths for d in PurePosixPath(p).parents}

def members(buf,strict):
    # Do not extract paths, follow links or interpret any maintainer logic.
    files={}; dirs=set()
    with tarfile.open(mode='r:',fileobj=io.BytesIO(buf)) as tar:
        for m in tar:
            n=m.name[2:] if m.name.startswith('./') else m.name
            require(n and str(PurePosixPath(n))==n and not n.startswith('/') and '..' not in PurePosixPath(n).parts and '\\' not in n and not any(ord(c)<32 for c in n),'path')
            require(n not in files and n not in dirs and (n!='.' or m.isdir()),'duplicate/path type')
            if strict:
                expected_owner=preserve.NEW if n in preserve.ADDED else preserve.OLD
                require(preserve.owner(m)==expected_owner,'owner '+n)
                require(m.isdir() or m.type==tarfile.REGTYPE,'no link or special file')
            if m.isdir():
                require(not strict or m.mode==0o755,'directory mode'); dirs.add(n)
            elif m.issym():
                require(m.size==0,'link size');files[n]=(m.mode,m.linkname)
            else:
                require(m.isfile() and not m.issparse() and 0<=m.size<=10_000_000,'file type or size')
                files[n]=(m.mode,tar.extractfile(m).read())
        require(not any(buf[tar.offset:]),'hidden tar content')
    require(dirs==directories(files),'directory set')
    return files


def check_inputs():
    pins=json.loads(read('ci/inputs.json'))
    require(len(pins)==23 and not any(k.startswith('layout') for k in pins),'input count')
    for k,h in pins.items():require((P/k).resolve()==P/k and sha(read(k))==h,'pin '+k)
    require('TARGET = iphone:clang:15.5:15.0' in read('Makefile').decode(),'target')
    require('Version: '+VER in read('control').decode().splitlines(),'version')
    return pins

def metadata(files):
    size=sum((len(blob)+1023)//1024 for mode,blob in files.values())+len(directories(files))
    return read('control').rstrip()+f'\nInstalled-Size: {size}\n'.encode()

def plan(base):
    files=m.plan(base)
    doc=pl(files[m.R][1])
    require(len(files)==23 and doc['items'][10]==m.ROW and len(doc['items'])==13,'menu row')
    require(sum(k.startswith('Library/PreferenceLoader/') and k.endswith('.plist') for k in files)==1,'one entry')
    return files

def verify_binary(key,data):
    return verify_addon(data) if key=='CLXPlainPrefs.dylib' else verify_diag(data,key)

def verify_deb(deb,base,expected):
    data=Path(deb).read_bytes();preserve.ar_parts(data)
    payload=out('dpkg-deb','--fsys-tarfile',deb);control=out('dpkg-deb','--ctrl-tarfile',deb)
    files=members(payload,True);ctrl=members(control,True)
    preserve.verify_records(base,control,payload,metadata(files))
    require(ctrl=={'control':(0o644,metadata(files))},'controls, permissions or scripts')
    m.verify(files,base);orig=m.original(base);signed={};want=plan(base)
    expected_filters = {
      'CLXPlainPrefs':{'Filter':{'Bundles':['com.apple.Preferences']}},
      'CLXDiagPrefs':{'Filter':{'Bundles':['com.apple.Preferences'],'Executables':['Preferences']}},
      'CLXDiagSpringBoard':{'Filter':{'Bundles':['com.apple.springboard']}},
      'CLXDiagUIKit':{'Filter':{'Bundles':['com.apple.UIKit']}},
      'CLXDiagPaste':{'Filter':{'Executables':['druid','pasted']}}}
    if any(plistlib.loads((P/(name+'.plist')).read_bytes()) != expected_filters[name] for name in expected_filters):
        raise ValueError('source target filter policy changed')
    require('LOCAL_INSTALL_PATH = /Library/MobileSubstrate/DynamicLibraries' in read('Makefile').decode(),'rootless or wrong dylib directory')
    for key,path in EXES.items():
        exe=files[path][1]
        require(key in expected and exe==expected[key],'build output changed '+key)
        signed[key]=verify_binary(key,exe);want[path]=(0o755,exe)
    require(set(expected)==set(EXES),'executable handoff set')
    require(files==want and len(files)==28 and [k for k,v in orig.items() if files[k]!=v]==[m.R],'package delta')
    for key in m.DIAG:
        filterpath=m.DIAG_DIR+key+'.plist'
        require(pl(files[filterpath][1])==pl(read(key+'.plist')),'filter '+key)
    return dict(deb_sha256=sha(data),size=len(data),original_sha256=BASE,signature=signed,version=VER,
                members={k:sha(b) for k,(mode,b) in files.items()},unchanged=len(orig)-1,modified=[m.R],added=sorted(set(files)-set(orig)),device_tested=False)
