#!/usr/bin/env python3
"""Create a sealed manifest for the thin dylib delivery directory."""
from pathlib import Path
import argparse,hashlib,json
from check_release import VERSION,IMAGE,check_source

def sha(p):
 h=hashlib.sha256()
 with Path(p).open('rb') as f:
  for b in iter(lambda:f.read(262144),b''):h.update(b)
 return h.hexdigest()
def build(root):
 root=Path(root).resolve();entries={}
 for p in sorted(root.rglob('*')):
  if p.is_symlink():raise ValueError('symlink refused: '+str(p))
  if p.is_file():
   n=p.relative_to(root).as_posix()
   if n=='SHA256SUMS':continue
   if p.suffix.lower()=='.deb':raise ValueError('DEB package forbidden in dylib-only delivery')
   entries[n]={'bytes':p.stat().st_size,'sha256':sha(p)}
 images=[n for n in entries if n.lower().endswith('.dylib')]
 if len(images)!=1:raise ValueError('expected exactly one dylib, found '+str(len(images)))
 image=images[0]
 if image!=IMAGE:raise ValueError('dylib filename must be '+IMAGE)
 if 'DYYY.plist' not in entries:raise ValueError('DYYY.plist required in delivery')
 if 'BUILD-INFO.txt' not in entries or 'SOURCE.json' not in entries:raise ValueError('build provenance missing')
 check_source(json.loads((root/'SOURCE.json').read_text()))
 b=root/'SHA256SUMS';b.write_text(''.join(v['sha256']+'  '+k+'\n' for k,v in sorted(entries.items())))
 reread=[]
 for line in b.read_text().splitlines():
  digest,name=line.split('  ',1);p=root/name
  if sha(p)!=digest:raise ValueError('readback mismatch '+name)
  reread.append(name)
 if len(reread)!=len(entries):raise ValueError('manifest count mismatch')
 return {'status':'THIN_DYLIB_DELIVERY_SEALED','files':entries,'manifest':'SHA256SUMS'}
if __name__=='__main__':
 p=argparse.ArgumentParser();p.add_argument('root');a=p.parse_args();print(json.dumps(build(a.root),indent=2))
