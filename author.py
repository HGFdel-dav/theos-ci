"""Materialize the author distribution, not a patched Resources directory. No network."""
import hashlib,io,os,sys,tarfile,plistlib,stat
from pathlib import Path as P
BASE='a065e673bc600f07837af2dd7175c37ee5fbe0235fe89e80b9e735b647ff6ac5'
URL='https://wkkyy00.github.io/debs/com.wkk.copylogx_1.2-3_iphoneos-arm64e.deb'
B='Library/PreferenceBundles/CopylogXPreferences.bundle/'
E='Library/PreferenceLoader/Preferences/CopylogXPreferences/Root.plist'
C='Library/PreferenceBundles/CLXISettings.bundle/'
L='Library/MobileSubstrate/DynamicLibraries/CLXMenu'
HERE=P(__file__).resolve().parent

def require(b,k):
    if not b: raise ValueError(k)

def original(deb):
    b=P(deb).read_bytes()
    require(len(b)==260812 and hashlib.sha256(b).hexdigest()==BASE,'wrong distribution')
    files={};at=8
    while at<len(b):
        name=b[at:at+16].strip();n=int(b[at+48:at+58]);raw=b[at+60:at+60+n];at+=60+n+(n%2)
        if name!=b'data.tar.lzma': continue
        with tarfile.open(fileobj=io.BytesIO(raw)) as t:
            for f in t:
                if f.isdir(): continue
                k=str(P(f.name))
                require(f.isfile() and k not in files and '..' not in P(k).parts and k.startswith('Library/'),k)
                files[k]=(f.mode,t.extractfile(f).read())
    require(len(files)==18 and plistlib.loads(files[E][1])['entry']['detail']=='CopylogXRootListController','baseline')
    return files

def plan(deb):
    files=original(deb)
    for k in ['Info.plist','Root.plist']:
        files[C+k]=(0o644,(HERE/'Resources'/k).read_bytes())
    files[L+'.plist']=(0o644,(HERE/'CLXMenu.plist').read_bytes())
    return files

def prepare(deb):
    files=original(deb);layout=HERE/'layout';layout.mkdir()
    for k,(m,b) in files.items():
        p=layout/k;p.parent.mkdir(parents=True,exist_ok=True)
        with p.open('xb') as w:w.write(b)
        p.chmod(m)

def read_stage(root):
    root=P(root);files={};require(root.is_dir() and not root.is_symlink(),'stage missing')
    for p in root.rglob('*'):
        require(not p.is_symlink(),'link')
        if p.is_dir():continue
        k=str(p.relative_to(root));require(p.is_file() and p.stat().st_nlink==1,k)
        files[k]=(stat.S_IMODE(p.stat().st_mode),p.read_bytes())
    return files

def verify(files,deb):
    expected=plan(deb)
    for exe in [C+'CLXISettings',L+'.dylib']:
        require(exe in files,exe)
        mode,b=files[exe];require(mode==0o755 and len(b)>512 and b[:4] in (b'\xcf\xfa\xed\xfe',b'\xca\xfe\xba\xbe'),'not a Mach-O: '+exe)
        expected[exe]=(mode,b)
    require(len(files)==23 and expected==files,'payload missing, changed or unexpected')
    # This only checks membership; release needs independent slice/signature verification.

if __name__=='__main__':
    if len(sys.argv)==3 and sys.argv[1]=='prepare': prepare(sys.argv[2])
    elif len(sys.argv)==4 and sys.argv[1]=='audit': verify(read_stage(sys.argv[2]),sys.argv[3])
    else: raise SystemExit('prepare AUTHOR_DEB | audit STAGE AUTHOR_DEB')
