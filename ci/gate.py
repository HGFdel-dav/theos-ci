"""Read-only original comparison and final package verification for CopylogX."""
from pathlib import Path, PurePosixPath
import hashlib,io,json,os,plistlib,re,subprocess,tarfile,tempfile,sys,shutil
P=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(P))
import materialize as m
from macho import verify_addon
BASE='ecbe2e9b470a7f7c4f2d064d283cf556666dc43a99757ddb12b13811fedc4c45'
VER='1.2-3+backup.1'
DEB=f'com.wkk.copylogx_{VER}_iphoneos-arm64e.deb'
APP='CLXISettings'; BUNDLE='Library/PreferenceBundles/'+APP+'.bundle/'
RES=['Info.plist','Root.plist']
BR='copylogx-123-backup1-only-01';WF='.github/workflows/copylogx-only.yml'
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
    require(event.get('created') is True and event.get('before')=='0'*40 and event.get('after')==env['GITHUB_SHA'] and event['ref']==env['GITHUB_REF'],'branch creation only')
    require(re.fullmatch('[0-9a-f]{40}',env['GITHUB_SHA']) and env['GITHUB_RUN_ID'].isdigit(),'run id')

def identity():
    event_check(os.environ,json.loads(Path(os.environ['GITHUB_EVENT_PATH']).read_bytes()))
    head=os.environ['GITHUB_SHA']
    require(out('git','rev-parse','HEAD').decode().strip()==head,'checkout')
    header=out('git','cat-file','commit',head).split(b'\n\n',1)[0]
    require(b'\nparent ' not in header,'must be a standalone root')
    pins=check_inputs()
    files=set(pins)|{WF,'ci/inputs.json','ci/macho.py','ci/gate.py','ci/pipeline.py','ci/apple.sh'}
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
            if strict: require(m.uid==m.gid==0,'owner')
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
    require(len(pins)==18 and not any(k.startswith('layout') for k in pins),'input count')
    for k,h in pins.items():require((P/k).resolve()==P/k and sha(read(k))==h,'pin '+k)
    require('TARGET = iphone:clang:15.5:15.0' in read('Makefile').decode(),'target')
    require('Version: '+VER in read('control').decode().splitlines(),'version')
    return pins

def baseline(deb):
    require(sha(Path(deb).read_bytes())==BASE,'wrong original')
    files=members(out('dpkg-deb','--fsys-tarfile',deb),False)
    require(len(files)==18 and all(isinstance(d,bytes) for mode,d in files.values()),'original contents')
    return files

def plan(orig):
    manifest=json.loads(read('payload.json'));require(set(orig)==set(manifest),'file set')
    files={}
    for k,(mode,data) in orig.items():
        new=m.overlay(k,data)
        require(manifest[k]==dict(mode=mode,original=sha(data),sha256=sha(new)),'payload pin: '+k)
        files[k]=(mode,new)
    require({n for n in orig if orig[n]!=files[n]}=={m.M,m.E},'original delta')
    for name in RES:files[BUNDLE+name]=(0o644,read('Resources/'+name))
    for i in ('Icon.png','Icon@2x.png','Icon@3x.png'):files[BUNDLE+i.lower()]=(0o644,orig[m.B+i][1])
    require(len(files)==23,'resource count')
    reg=pl(files[m.E][1])['entry'];info=pl(files[BUNDLE+'Info.plist'][1]);row=pl(files[m.M][1])['items']
    require(reg['bundle']==info['CFBundleExecutable']==APP and reg['detail']==info['NSPrincipalClass']=='CLXIEntryController' and reg['icon']=='icon.png','entry')
    require(row[9]['label']=='激活方式' and row[11]['detail']=='CLXIBackupController' and row[12]['label']=='插件开发者','backup location')
    return files

def metadata(files):
    size=sum((len(blob)+1023)//1024 for mode,blob in files.values())+len(directories(files))
    return read('control').rstrip()+f'\nInstalled-Size: {size}\n'.encode()

def check_preservation(root,base,tmp):
    copy=tmp/'audit-original';copy.mkdir()
    for key in ['payload.json','materialize.py','preserve.py','Resources/Root.plist','Resources/Info.plist']:
        f=copy/key;f.parent.mkdir(parents=True,exist_ok=True);f.write_bytes(read(key))
    subprocess.run([sys.executable,'-B',copy/'materialize.py',base],check=True)
    subprocess.run([sys.executable,'-B',copy/'preserve.py',root],check=True)

def verify_deb(deb,base,expected):
    data=Path(deb).read_bytes();files=members(out('dpkg-deb','--fsys-tarfile',deb),True)
    ctrl=members(out('dpkg-deb','--ctrl-tarfile',deb),True)
    require(len(files)==24 and ctrl=={'control':(0o644,metadata(files))},'controls, permissions or scripts')
    exe=files[BUNDLE+APP][1];require(sha(exe)==expected,'panel changed')
    signed=verify_addon(exe);orig=baseline(base);want=plan(orig);want[BUNDLE+APP]=(0o755,exe)
    require(files==want,'different from planned package')
    return dict(deb_sha256=sha(data),size=len(data),original_sha256=BASE,signature=signed,version=VER,
                members={k:sha(b) for k,(mode,b) in files.items()},unchanged=sum(files[n]==orig[n] for n in orig),device_tested=False)
