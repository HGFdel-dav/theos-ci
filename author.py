"""Source integration of the plain page with a pinned upstream menu.
The only modified resource is the inner menu. There is no new top-level entry.
"""
import hashlib,io,tarfile,plistlib,struct
from pathlib import Path as P
BASE='a065e673bc600f07837af2dd7175c37ee5fbe0235fe89e80b9e735b647ff6ac5'
URL='https://wkkyy00.github.io/debs/com.wkk.copylogx_1.2-3_iphoneos-arm64e.deb'
B='Library/PreferenceBundles/CopylogXPreferences.bundle/'
E='Library/PreferenceLoader/Preferences/CopylogXPreferences/Root.plist'
R=B+'Root.plist'
L='Library/MobileSubstrate/DynamicLibraries/CLXPlainPrefs'
DIAG=('CLXDiagPrefs','CLXDiagSpringBoard','CLXDiagUIKit','CLXDiagPaste')
DIAG_DIR='Library/MobileSubstrate/DynamicLibraries/'
ADDED=(L+'.dylib',L+'.plist')+tuple(DIAG_DIR+x+'.dylib' for x in DIAG)+tuple(DIAG_DIR+x+'.plist' for x in DIAG)
HERE=P(__file__).resolve().parent
ROW={'cell':'PSLinkCell','label':'备份与恢复','detail':'CLXIBackupController'}

def require(x,reason):
    if not x: raise ValueError(reason)

def original(deb):
    b=P(deb).read_bytes()
    require(len(b)==260812 and hashlib.sha256(b).hexdigest()==BASE,'wrong distribution')
    files={};at=8
    while at<len(b):
        name=b[at:at+16].strip();n=int(b[at+48:at+58]);raw=b[at+60:at+60+n];at+=60+n+(n%2)
        if name!=b'data.tar.lzma':continue
        with tarfile.open(fileobj=io.BytesIO(raw)) as t:
            for f in t:
                if f.isdir():continue
                k=str(P(f.name))
                require(f.isfile() and k not in files and '..' not in P(k).parts and k.startswith('Library/'),k)
                files[k]=(f.mode,t.extractfile(f).read())
    require(len(files)==18,'baseline size')
    entry=plistlib.loads(files[E][1])['entry']; info=plistlib.loads(files[B+'Info.plist'][1])
    require(entry['bundle']=='CopylogXPreferences' and entry['isController'] is True and
        entry['detail']==info['NSPrincipalClass']=='CopylogXRootListController' and entry['icon']=='Icon.png','original entry')
    for parent in (B,E[:-10]):
        for suf,d in zip(('','@2x','@3x'),(29,58,87)):
            data=files[parent+'Icon'+suf+'.png'][1]
            require(data.startswith(b'\x89PNG\r\n\x1a\n') and struct.unpack_from('>IIBB',data,16)==(d,d,8,6),'original icon')
    return files

def inner_menu(blob,row):
    require(row==ROW,'unexpected destination or action')
    doc=plistlib.loads(blob);items=doc['items']
    require(len(items)==12 and items[9].get('detail')=='CopylogXActivationMethodsController' and
        items[10].get('label')=='插件开发者' and items[11].get('developerProfile') is True,'menu changed')
    require(not any(i.get('label')==row['label'] or i.get('detail')==row['detail'] for i in items),'duplicate')
    items.insert(10,row)
    result=plistlib.dumps(doc,fmt=plistlib.FMT_BINARY,sort_keys=False)
    check=plistlib.loads(result)
    require(check['items'].pop(10)==ROW and plistlib.dumps(check)==plistlib.dumps(plistlib.loads(blob)),'old menu changed')
    return result

def plan(deb):
    files=original(deb)
    row=plistlib.loads((HERE/'BackupRow.plist').read_bytes())
    f=(HERE/'CLXPlainPrefs.plist').read_bytes()
    require(plistlib.loads(f)=={'Filter':{'Bundles':['com.apple.Preferences']}},'wrong scope')
    mode,old=files[R];files[R]=(mode,inner_menu(old,row));files[L+'.plist']=(0o644,f)
    for name in DIAG:
        p=(HERE/(name+'.plist')).read_bytes()
        require(plistlib.loads(p).get('Filter'),'missing diagnostic filter')
        files[DIAG_DIR+name+'.plist']=(0o644,p)
    return files

def verify(files,deb):
    expected=plan(deb); binaries=set(ADDED)-set(expected)
    require(binaries.issubset(files),'missing binary targets')
    require(all(files[x][0]==0o755 for x in binaries),'binary mode')
    require(set(files)==set(expected)|binaries and all(files[k]==v for k,v in expected.items()),'unexpected payload')
    # Structural verifier only; release gate additionally verifies linked classes and signatures.
