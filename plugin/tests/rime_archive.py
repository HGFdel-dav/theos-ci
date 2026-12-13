#!/usr/bin/env python3
from pathlib import Path
import hashlib, json, subprocess, sys, zipfile
# Arguments are the CLI fixture built from the real C parser and a locally supplied
# pinned upstream zip. Do not extract arbitrary paths or include the zip in product.
manifest=json.loads(Path(__file__).with_name('rime_pins.json').read_text())
archive=Path(sys.argv[2]); assert archive.stat().st_size==16050491
data=archive.read_bytes()
assert hashlib.sha256(data).hexdigest()==manifest['archive_sha256']=='675d23b070be00e1b800f9a6db033ef98f4493cd5b568ed8aa3b3541769c46ac'
expected={'8105':(8610,0,8610),'base':(542853,0,542853),'ext':(339327,0,339327),
          'tencent':(981936,981936,981936),'others':(883,272,1),'41448':(46014,0,0)}
assert len(data)==16050491
allow={'rime_ice.dict.yaml','cn_dicts/base.dict.yaml','cn_dicts/ext.dict.yaml','cn_dicts/tencent.dict.yaml','cn_dicts/others.dict.yaml','cn_dicts/8105.dict.yaml','cn_dicts/41448.dict.yaml','LICENSE'}
with zipfile.ZipFile(archive) as z:
 assert z.testzip() is None
 assert set(manifest['files'])==allow and all(z.namelist().count(n)==1 for n in allow)
 for name,digest in manifest['files'].items():
  raw=z.read(name)
  assert hashlib.sha256(raw).hexdigest()==digest,name
  if name.startswith('cn_dicts/'):
   dictname=Path(name).name.removesuffix('.dict.yaml')
   p=subprocess.run([sys.argv[1],dictname],input=raw,stdout=subprocess.PIPE,stderr=subprocess.PIPE,timeout=45)
   assert p.returncode==0,(name,p.returncode,p.stderr[-1000:],p.stdout[-1000:])
   parts=p.stdout.decode().split();assert len(parts)==5,(name,p.stdout[-300:])
   line_count,row_count,unresolved,weighted,total=map(int,parts)
   assert (row_count,unresolved,weighted)==expected[dictname],(dictname,parts,expected[dictname])
   assert total==len(raw) and line_count==raw.count(b'\n'),(name,parts)
   print(f'{name}: lines={line_count} rows={row_count} unresolved={unresolved} weighted={weighted} bytes={total}')
print('PASS locked RimeFiles assets and every supported dictionary; no native dictionary output generated')
