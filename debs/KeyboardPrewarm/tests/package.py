from pathlib import Path as P
import sys,subprocess as sp,io,tarfile,plistlib,struct

p=sys.argv[1]
def deb(option,*args):return sp.check_output(['dpkg-deb',option,p,*args])
for field,value in [('Package','com.stobhk.keyboardprewarm'),('Version','2.0.7'),('Architecture','iphoneos-arm64e')]:
    assert deb('-f',field).decode().strip()==value,field

def payload(part):
    result={}
    with tarfile.open(mode='r:',fileobj=io.BytesIO(deb(part))) as ar:
        for it in ar:
            if it.isdir():continue
            path=it.name[2:] if it.name.startswith('./') else it.name
            assert not path.startswith('/') and '..' not in P(path).parts and it.isfile() and path not in result,path
            result[path]=(ar.extractfile(it).read(),it.mode)
    return result
control=payload('--ctrl-tarfile');assert set(control)<={'control','md5sums'} and 'control' in control
m=payload('--fsys-tarfile');lib='Library/MobileSubstrate/DynamicLibraries/KeyboardPrewarm';dir='Library/PreferenceBundles/KeyboardPrewarmPrefs.bundle/'
entry='Library/PreferenceLoader/Preferences/KeyboardPrewarmPrefs.plist'
code={lib+'.dylib',dir+'KeyboardPrewarmPrefs','usr/bin/kpw-diagnose','Library/MobileSubstrate/DynamicLibraries/KeyboardPrewarmKeyboardTrace.dylib','Library/MobileSubstrate/DynamicLibraries/KeyboardPrewarmHost.dylib'}
trace='Library/MobileSubstrate/DynamicLibraries/KeyboardPrewarmKeyboardTrace'
host='Library/MobileSubstrate/DynamicLibraries/KeyboardPrewarmHost'
license='usr/share/doc/com.stobhk.keyboardprewarm/HostPreload-LICENSE'
required=code|{entry,lib+'.plist',trace+'.plist',host+'.plist',license}|{dir+s for s in ['icon.png','icon@2x.png','icon@3x.png','Info.plist','Root.plist']}
assert m[license][0]==P('layout/'+license).read_bytes(), 'Reference license bytes differ'
assert required<=m.keys() and (m.keys()-required)<={dir+'KeyboardPrewarmRoot.plist'},(m.keys()-required,required-m.keys())
for path in code:
    data,mode=m[path];magic,arch,sub=struct.unpack_from('<III',data)
    assert mode&0o111 and magic==0xfeedfacf and arch==0x100000c and sub&0xffffff==2,path
    commands=struct.unpack_from('<I',data,16)[0];off=32;signed=False
    for _ in range(commands):
        cmd,size=struct.unpack_from('<II',data,off);assert size>=8 and off+size<=len(data)
        if cmd==0x1d:
            start,n=struct.unpack_from('<II',data,off+8);signed=(start>0 and n>0 and start+n<=len(data))
        off+=size
    assert signed,path
get=lambda f:plistlib.loads(m[f][0]);info=get(dir+'Info.plist');row=get(entry)['entry']
assert get(lib+'.plist')=={'Filter':{'Bundles':['com.apple.springboard']}}
assert get(trace+'.plist')=={'Filter':{'Bundles':['com.tencent.wetype.keyboard']}}
assert get(host+'.plist')=={'Filter':{'Bundles':['com.openminis.app']}}
assert row['icon']=='icon.png' and row['detail']==info['NSPrincipalClass']=='KeyboardPrewarmRootListController'
assert info['CFBundleShortVersionString']==info['CFBundleVersion']=='2.0.7'
assert get(dir+'Root.plist')==plistlib.loads(P('KeyboardPrewarmPrefs/Resources/Root.plist').read_bytes())
print('Expected RootHide files, versions, binary slices and signature ranges verified (page audit separate)')
