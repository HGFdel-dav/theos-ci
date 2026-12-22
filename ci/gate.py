"""SystemX backup.3: compare the exact input/DEB boundary without executing package code."""
from pathlib import Path, PurePosixPath
import hashlib, io, json, os, plistlib, re, subprocess, tarfile, tempfile

P=Path(__file__).resolve().parents[1]
BASE='7871b6d41e86f0bda7464d5a9656a2335026a99a8ed4d2ed11e240bf026caccb'
VER='1.4-7.8+backup.3'
DEB=f'com.wkk.systembox_{VER}_iphoneos-arm64e.deb'
APP='SystemBoxBackupPrefs'
BUNDLE='Library/PreferenceBundles/'+APP+'.bundle/'
ROOT='Library/PreferenceBundles/SystemBoxPrefs.bundle/Root.plist'
REG='Library/PreferenceLoader/Preferences/SystemBoxPrefs.plist'
ICONS=['icon.png','icon@2x.png','icon@3x.png']
RES=['Info.plist']+ICONS
BR='systembox-backup3-only-20261223-01'
WF='.github/workflows/systembox-only.yml'

def require(ok,why):
    if not ok: raise ValueError(why)

def sha(data): return hashlib.sha256(data).hexdigest()
def read(f): return (P/f).read_bytes()
def pl(data): return plistlib.loads(data)
def same(a,b): return plistlib.dumps(a)==plistlib.dumps(b)
def out(*args): return subprocess.check_output(args,cwd=P)

def check_inputs():
    pins=json.loads(read('ci/inputs.json'))
    require(len(pins)==19 and 'ci/store_native.m' in pins and {ROOT,REG}=={p[7:] for p in pins if p.startswith('layout/')},'input set')
    for f,digest in pins.items():
        file=P/f
        require(file.resolve()==file and file.is_file() and sha(read(f))==digest,'input: '+f)
    for f in ('FINALPACKAGE = 1','THEOS_PACKAGE_SCHEME = roothide','ARCHS = arm64e','TARGET = iphone:clang:15.5:15.5','BUNDLE_NAME = '+APP,APP+'_RESOURCE_DIRS = Resources'):
        require(f in read('Makefile').decode().splitlines(),'build: '+f)
    old=read('reference/control/control').decode().splitlines()
    ctl='\n'.join(s for s in old if not s.startswith('Installed-Size: '))+'\n'
    require(ctl.replace('Version: 1.4-7.8\n','Version: '+VER+'\n').encode()==read('control'),'control')
    info=pl(read('Resources/Info.plist'))
    require((info['CFBundleIdentifier'],info['CFBundleExecutable'],info['NSPrincipalClass'])==('com.wkk.systembox.backupprefs',APP,'SXBEntryController'),'principal')
    return pins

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

def ar_check(data,base):
    require(data[:8]==b'!<arch>\n','ar')
    pos=8
    names=['debian-binary','control.tar.zst','data.tar.zst'] if base else ['debian-binary','control.tar.gz','data.tar.gz']
    for name in names:
        h=data[pos:pos+60];pos+=60
        require(h[:16].rstrip().rstrip(b'/')==name.encode() and h[-2:]==b'`\n','ar components')
        n=int(h[48:58]);require(0<n<=len(data)-pos,'ar length')
        if name=='debian-binary': require(data[pos:pos+n]==b'2.0\n','format')
        pos+=n+n%2
    require(pos==len(data),'extra member')

def package_parts(path,base):
    path=Path(path).absolute();require(path.is_file() and not path.is_symlink() and path.stat().st_size<8_000_000,'deb file')
    data=path.read_bytes()
    if base:require(sha(data)==BASE,'wrong baseline deb')
    ar_check(data,base)
    ctl=members(out('dpkg-deb','--ctrl-tarfile',path),not base)
    require(set(ctl)=={'control'} and ctl['control'][0]==0o644 and isinstance(ctl['control'][1],bytes),'maintainer files')
    payload=members(out('dpkg-deb','--fsys-tarfile',path),not base)
    with tempfile.TemporaryDirectory() as td:
        dest=Path(td)/'meta';out('dpkg-deb','-e',path,dest)
        require(list(dest.iterdir())==[dest/'control'] and (dest/'control').read_bytes()==ctl['control'][1],'control extraction')
    listing=out('dpkg-deb','-c',path)
    require(len(listing.splitlines())==len(payload)+len(directories(payload)),'dpkg listing')
    require(sha(path.read_bytes())==sha(data),'changed during audit')
    return ctl['control'][1],payload

def baseline(path):
    check_inputs()
    ctrl,files=package_parts(path,True)
    require(ctrl==read('reference/control/control'),'base control')
    inv=json.loads(read('reference/original-payload.json'))
    require(len(inv)==len(files)==48 and {x['path'] for x in inv}==set(files),'base inventory')
    for r in inv:
        rel=r['path'];mode,data=files[rel]
        require(mode==int(r['mode'],8),rel+' mode')
        if r.get('kind')=='symlink': require(data==r['link'],rel+' target')
        else: require(isinstance(data,bytes) and sha(data)==r['sha256'],rel)
    require(sum(isinstance(x[1],str) for x in files.values())==3,'links')
    for icon in ICONS:
        require(read('Resources/'+icon)==files[ROOT.rsplit('/',1)[0]+'/'+icon][1],'icon')
    old=pl(files[ROOT][1]);idx=old['items'].index({'cell':'PSGroupCell','label':'插件开发者'})
    old['items'][idx:idx]=[{'cell':'PSGroupCell'},{'cell':'PSLinkCell','label':'备份与恢复','detail':'SXBBackupController'}]
    require(same(old,pl(read('layout/'+ROOT))),'root changes')
    reg=pl(files[REG][1]);reg['entry'].update(bundle=APP,detail='SXBEntryController')
    require(same(reg,pl(read('layout/'+REG))),'registration changes')
    return files

def plan(original):
    result=dict(original)
    for rel in (ROOT,REG):result[rel]=(original[rel][0],read('layout/'+rel))
    for name in RES:result[BUNDLE+name]=(0o644,read('Resources/'+name))
    require(len(result)==52 and sum(original[f]==result[f] for f in original)==46,'payload delta')
    return result

def metadata(files):
    size=len(directories(files))+sum((len(x)+1023)//1024 for _,x in files.values())
    return read('control')+f'Installed-Size: {size}\n'.encode()

def match(original,actual,digest):
    expected=plan(original);binary=BUNDLE+APP
    require(set(actual)==set(expected)|{binary},'unexpected/missing file or injection')
    for f in expected:require(actual[f]==expected[f],f+' content or mode')
    mode,blob=actual[binary]
    require(mode==0o755 and isinstance(blob,bytes) and sha(blob)==digest,'staged code mismatch')
    return blob

def verify_deb(deb,base,digest):
    from macho import verify_addon
    original=baseline(base)
    ctl,actual=package_parts(deb,False)
    require(ctl==metadata(actual),'candidate control')
    code=match(original,actual,digest)
    return dict(version=VER,deb_sha256=sha(Path(deb).read_bytes()),base_sha256=BASE,addon_sha256=digest,files=len(actual),original_regular_exact=43,original_links=3,registration_changes=[REG,ROOT],maintainer_scripts=[],new_injection=False,signature=verify_addon(code),device_tested=False)
