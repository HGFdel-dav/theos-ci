#!/usr/bin/env python3
"""GitHub macOS only. Fixed bottles; private relocation, no brew latest."""
import hashlib,io,json,os,pathlib,platform,shutil,subprocess,tarfile,urllib.request
assert os.environ.get('GITHUB_ACTIONS')=='true' and platform.system()=='Darwin'
r=pathlib.Path(os.environ['KEYBOARD_TOOLS']); bottle=r/'bottles';bottle.mkdir()
pins={
 'ldid':'b60a204f73db3794d0cba7d85ec6318bb29050e69cd705a4e9ac540ef395cac1',
 'libplist':'1ee2a67e37b9aa465a9ce313101ab32cd3bc4959c6613c6cf844d01ce078adc3',
 'openssl/3':'cdf6125ff77ed7709a44a0ad95918801a3cfaadedbb66c781db7ccf9ab4fae58'}
for name,digest in pins.items():
 with urllib.request.urlopen(f'https://ghcr.io/token?service=ghcr.io&scope=repository:homebrew/core/{name}:pull',timeout=60) as f:token=json.load(f)['token']
 req=urllib.request.Request(f'https://ghcr.io/v2/homebrew/core/{name}/blobs/sha256:{digest}',headers={'Authorization':'Bearer '+token})
 with urllib.request.urlopen(req,timeout=120) as f:data=f.read()
 assert hashlib.sha256(data).hexdigest()==digest,name
 with tarfile.open(fileobj=io.BytesIO(data),mode='r:gz') as t:t.extractall(bottle,filter='data')
 print('BOTTLE_VERIFIED',name,digest)
ldid=bottle/'ldid/2.1.5_1/bin/ldid'
raw=hashlib.sha256(ldid.read_bytes()).hexdigest()
assert raw=='f13362a54cd94df83af7429f205123e2c15b7f23a09d7d998035dede9f7ff421'
libs={p.name:p.resolve() for p in bottle.rglob('*.dylib')}
(r/'bin').mkdir();(r/'lib').mkdir()
shutil.copyfile(ldid,r/'bin/ldid');ldid=r/'bin/ldid';ldid.chmod(0o755)
for p in set(libs.values()):shutil.copyfile(p,r/'lib'/p.name)
# Short @loader_path links avoid growing Mach-O load commands.
# Relocate only runner-private host tools, never SDK or repository inputs.
images=[*sorted((r/'lib').glob('*.dylib')),ldid]
for p in images:
 p.chmod(p.stat().st_mode|0o200)
 deps=subprocess.check_output(['otool','-L',str(p)],text=True).splitlines()[1:]
 for row in deps:
  old=row.strip().split(' (',1)[0]; base=pathlib.Path(old).name
  if old.startswith(('/usr/lib/','/System/Library/')):continue
  assert base in libs,('unresolved pinned dependency',str(p),old)
  new='@loader_path/'+('../lib/' if p==ldid else '')+libs[base].name
  subprocess.run(['install_name_tool','-change',old,new,str(p)],check=True)
 if p.suffix=='.dylib':subprocess.run(['install_name_tool','-id','@loader_path/'+p.name,str(p)],check=True)
 subprocess.run(['codesign','--force','--sign','-',str(p)],check=True)
pathlib.Path('ci-out/LDID.json').write_text(json.dumps({'bottles':pins,'raw_sha256':raw,'relocated_sha256':hashlib.sha256(ldid.read_bytes()).hexdigest(),'boundary':'private Homebrew load-path relocation; not byte-identical to /usr/local Homebrew install'},indent=2)+'\n')
