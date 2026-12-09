#!/usr/bin/env python3
"""Verify the source archive against the exact checked-out Git blobs."""
from pathlib import Path
import hashlib,json,subprocess,sys,zipfile
archive=Path(sys.argv[1]).resolve();tree=Path(sys.argv[2]).resolve();prefix='SwapTune-0.6.34-Source/'
public=[x for x in (tree/'PUBLIC-FILES.txt').read_text().splitlines() if x]
assert len(public)==45 and len(public)==len(set(public))
with zipfile.ZipFile(archive) as z:
 assert z.testzip() is None
 members=[n for n in z.namelist() if not n.endswith('/')]
 assert members==[prefix+x for x in public],(len(members),len(public))
 for name in public:
  blob=subprocess.run(['git','-C',str(tree),'cat-file','blob','HEAD:'+name],check=True,capture_output=True).stdout
  data=z.read(prefix+name)
  assert data==blob,name
  assert hashlib.sha256(data).hexdigest()==hashlib.sha256(blob).hexdigest(),name
print(json.dumps({'status':'PASS','files':len(members),'commit':subprocess.run(['git','-C',str(tree),'rev-parse','HEAD'],check=True,capture_output=True,text=True).stdout.strip(),'archive_sha256':hashlib.sha256(archive.read_bytes()).hexdigest()},indent=2))
