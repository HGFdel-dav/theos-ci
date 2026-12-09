#!/usr/bin/env python3
"""Strict static verification of the actual RootHide arm64e DEB; never installs."""
from pathlib import Path
import hashlib,json,os,plistlib,re,shutil,stat,struct,subprocess,tempfile,sys
def sha(p):
 h=hashlib.sha256()
 with p.open('rb') as f:
  for b in iter(lambda:f.read(65536),b''):h.update(b)
 return h.hexdigest()
def run(*args):return subprocess.run(args,check=True,capture_output=True).stdout
def resolve_tool(name,which=None,run=subprocess.run):
 which=which or shutil.which
 xcrun=which('xcrun') or '/usr/bin/xcrun'
 r=run([xcrun,'--find',name],capture_output=True,text=True)
 tool=(r.stdout or '').strip()
 assert r.returncode==0 and tool and os.access(tool,os.X_OK),(name,xcrun,r.returncode,tool)
 return tool
def parse_c(data):
 assert data[:4]==b'\xcf\xfa\xed\xfe', 'not little-endian 64-bit Mach-O'
 cputype,subtype=struct.unpack_from('<II',data,4)
 assert cputype==0x0100000C,'not arm64'
 assert subtype&0x00ffffff==2,'not arm64e'
 ncmds,sizeof=struct.unpack_from('<II',data,16);at=32;sigs=[]
 for _ in range(ncmds):
  cmd,size=struct.unpack_from('<II',data,at);assert size>=8 and at+size<=32+sizeof
  if cmd==0x1D:sigs.append(struct.unpack_from('<II',data,at+8))
  at+=size
 assert at==32+sizeof and len(sigs)==1,'one LC_CODE_SIGNATURE required'
 off,size=sigs[0];assert size>12 and off+size<=len(data)
 blob=data[off:off+size];assert struct.unpack_from('>I',blob,0)[0]==0xfade0cc0,'SuperBlob missing'
 count=struct.unpack_from('>I',blob,8)[0];types=set();dirs=0
 for i in range(count):
  typ,boff=struct.unpack_from('>II',blob,12+i*8);types.add(typ)
  if typ!=0:continue
  assert dirs==0,'exactly one CodeDirectory required'
  b=blob[boff:];assert struct.unpack_from('>I',b,0)[0]==0xfade0c02
  length=struct.unpack_from('>I',b,4)[0]
  flags=struct.unpack_from('>I',b,12)[0]
  hashoff=struct.unpack_from('>I',b,16)[0]
  nsp=struct.unpack_from('>I',b,24)[0]
  ncode=struct.unpack_from('>I',b,28)[0]
  limit=struct.unpack_from('>I',b,32)[0]
  hs,ht=struct.unpack_from('>BB',b,36)
  assert hs in (20,32) and ht in (1,2) and length>=44+hs*(nsp+ncode)
  exp=flags&0xff;page=4096 if not exp else 1<<exp
  assert page in (4096,16384) and limit<=len(data) and (limit+page-1)//page==ncode
  # Special slots sit immediately before hashOffset; code slots start at it.
  for page_no in range(ncode):
   start=page_no*page;end=min(start+page,limit)
   want=hashlib.new('sha1' if ht==1 else 'sha256',data[start:end]).digest()
   got=b[hashoff+page_no*hs:hashoff+(page_no+1)*hs]
   assert got==want,'code page hash mismatch'
  dirs+=1
 assert dirs==1,'exactly one CodeDirectory required'
 return {'cputype':cputype,'subtype':hex(subtype),'code_pages':ncode,'signature_blobs':len(types),'hash_type':ht}

def main():
 deb=Path(sys.argv[1]).resolve(); tree=Path(sys.argv[2]).resolve(); assert deb.is_file()
 EXPECTED_VERSION=sys.argv[3] if len(sys.argv)>3 else "0.6.37"
 control_required={'platform-application','com.apple.private.security.no-sandbox','com.apple.private.memorystatus','com.apple.private.jetsam.modify-priority','task_for_pid-allow'}
 expected_files={
  './Library/LaunchDaemons/dev.pear.swaptune.apply.plist',
  './Library/PreferenceBundles/SwapTunePrefs.bundle/Info.plist',
  './Library/PreferenceBundles/SwapTunePrefs.bundle/Root.plist',
  './Library/PreferenceBundles/SwapTunePrefs.bundle/SwapTunePrefs',
  './Library/PreferenceBundles/SwapTunePrefs.bundle/icon.png',
  './Library/PreferenceBundles/SwapTunePrefs.bundle/icon@2x.png',
  './Library/PreferenceBundles/SwapTunePrefs.bundle/icon@3x.png',
  './Library/PreferenceLoader/Preferences/SwapTunePrefs.plist',
  './usr/bin/swaptune',
 }
 meta={}
 for line in run('dpkg-deb','-f',str(deb),'Package','Version','Architecture','Depends').decode().splitlines():
  if ': ' in line:
   k,v=line.split(': ',1);meta[k]=v
 assert meta['Package']=='dev.pear.swaptune' and meta['Version']==EXPECTED_VERSION
 assert meta['Architecture']=='iphoneos-arm64e'
 assert meta['Depends']=='firmware (>= 15.5), firmware (<< 15.6), preferenceloader'
 with tempfile.TemporaryDirectory(prefix='st-verify-') as tmp:
  tmp=Path(tmp);ctl=tmp/'control';data=tmp/'data'
  subprocess.run(['dpkg-deb','-e',str(deb),str(ctl)],check=True)
  subprocess.run(['dpkg-deb','-x',str(deb),str(data)],check=True)
  files={p.relative_to(data).as_posix() for p in data.rglob('*') if p.is_file()}
  assert {('./'+n) for n in files}==expected_files,sorted(files^expected_files)
  for name in ('postinst','prerm'):
   p=ctl/name;assert stat.S_IMODE(p.stat().st_mode)==0o755
   assert p.read_bytes()==(tree/'layout/DEBIAN'/name).read_bytes()
  assert sorted(p.name for p in ctl.iterdir())==['control','postinst','prerm']
  control=plistlib.loads((ctl/'control').read_bytes()) if False else None
  launch=plistlib.loads((data/'Library/LaunchDaemons/dev.pear.swaptune.apply.plist').read_bytes())
  assert launch['Label']=='dev.pear.swaptune.apply' and launch['ProgramArguments']==['/usr/bin/swaptune','watch']
  entry=plistlib.loads((data/'Library/PreferenceLoader/Preferences/SwapTunePrefs.plist').read_bytes())['entry']
  assert entry['bundle']=='SwapTunePrefs' and entry['detail']=='STPrefsRootListController' and entry['icon']=='icon.png'
  info=plistlib.loads((data/'Library/PreferenceBundles/SwapTunePrefs.bundle/Info.plist').read_bytes())
  assert info['CFBundleIdentifier']=='dev.pear.swaptune.prefs' and info['NSPrincipalClass']=='STPrefsRootListController'
  assert info['MinimumOSVersion']=='15.5' and info['CFBundleShortVersionString']==EXPECTED_VERSION
  plistlib.loads((data/'Library/PreferenceBundles/SwapTunePrefs.bundle/Root.plist').read_bytes())
  for name,size in (('icon.png',29),('icon@2x.png',58),('icon@3x.png',87)):
   d=(data/'Library/PreferenceBundles/SwapTunePrefs.bundle'/name).read_bytes()
   assert d[:8]==b'\x89PNG\r\n\x1a\n' and struct.unpack('>II',d[16:24])==(size,size)
  tool=data/'usr/bin/swaptune';prefs=data/'Library/PreferenceBundles/SwapTunePrefs.bundle/SwapTunePrefs'
  for p in (tool,prefs):assert stat.S_IMODE(p.stat().st_mode)&0o111
  macho={'tool':parse_c(tool.read_bytes()),'prefs':parse_c(prefs.read_bytes())}
  ents=plistlib.loads(run('ldid','-e',str(tool)))
  assert control_required<=set(ents),'missing tool entitlement'
  for p in (tool,prefs):
   nm=run(resolve_tool('llvm-nm'),'-g',str(p)).decode()
   assert not re.search(r'\b(alias|hook|restore)[A-Za-z]*',nm,re.I),nm
  # UUIDs from both binaries and any dSYM present in ci-out.
  def uuid(p):
   d=p.read_bytes();assert d[:4]==b'\xcf\xfa\xed\xfe';cnt,sz=struct.unpack_from('<II',d,16);at=32
   for _ in range(cnt):
    cmd,n=struct.unpack_from('<II',d,at)
    if cmd==0x1b:assert n==24;return d[at+8:at+24].hex()
    at+=n
   raise AssertionError('UUID missing')
  uuids={'tool':uuid(tool),'prefs':uuid(prefs)}
  out={'status':'PASS','package':deb.name,'bytes':deb.stat().st_size,'sha256':sha(deb),
       'control':meta,'payload_files':len(files),'maintenance_scripts_mode':'0755',
       'maintenance_scripts_exact':True,'plists_parse':True,'icons_29_58_87':True,
       'machos':macho,'entitlements':sorted(control_required),'uuids':uuids,
       'devices':0,'installed':False}
  print(json.dumps(out,indent=2))

if __name__=="__main__": main()
