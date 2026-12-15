#!/usr/bin/env python3
"""Materialize verified, disposable 41.1.27 inputs without touching old worktrees."""
import json,pathlib,os,subprocess
from inputs28 import ROOT,PARENT,META,COORDINATOR,baseline,project_coordinator,row,require,git,parent_bytes,digest

def materialize(dest,root=ROOT):
 dest=pathlib.Path(dest).resolve();root=pathlib.Path(root).resolve()
 require(dest!=root and root not in dest.parents,'fixture must be outside candidate')
 require(not dest.exists(),'fixture already exists')
 old=baseline(root)['files'];coordinator=project_coordinator(root)
 names=list(sorted(old));blobids=[old[n]['git_blob'] for n in names]
 command=['git','--no-replace-objects','-c','protocol.allow=never','cat-file','--batch']
 p=subprocess.run(command,input=('\n'.join(blobids)+'\n').encode(),cwd=root,capture_output=True,timeout=180,env=dict(os.environ,GIT_NO_LAZY_FETCH='1'))
 require(p.returncode==0,'parent blob batch unavailable')
 data=p.stdout;offset=0;blobs={}
 for name,blobid in zip(names,blobids):
  end=data.index(b'\n',offset);h,kind,size=data[offset:end].decode().split();size=int(size)
  require(h==blobid and kind=='blob','wrong parent blob header')
  start=end+1;b=data[start:start+size];offset=start+size
  require(data[offset:offset+1]==b'\n','wrong parent blob framing');offset+=1
  require(digest(b)==old[name]['sha256'] and len(b)==old[name]['bytes'],'parent blob identity mismatch')
  blobs[name]=b
 require(offset==len(data),'trailing blob output')
 # Actual current production projection must match the immutable history blob.
 require(coordinator==blobs[COORDINATOR],'candidate projection differs from parent blob')
 blobs[COORDINATOR]=coordinator
 dest.mkdir(parents=True)
 for name,b in blobs.items():
  f=dest/name;f.parent.mkdir(parents=True,exist_ok=True);f.write_bytes(b);f.chmod(old[name]['mode'])
  require(row(dest,name)==old[name],'fixture mismatch: '+name)
 (dest/META).write_bytes(parent_bytes(root,META))
 db=dest/'.git';(db/'objects/info').mkdir(parents=True);(db/'refs').mkdir()
 (db/'HEAD').write_text(PARENT+'\n');(db/'config').write_text('[core]\n\tbare = false\n')
 objects=pathlib.Path(git(root,['rev-parse','--git-path','objects']).decode().strip())
 if not objects.is_absolute():objects=root/objects
 # Alternate chains remain read-only and local; no remote/lazy fetching.
 stores=[];seen=set()
 def add(path):
  path=path.resolve()
  if path in seen:return
  seen.add(path);alt=path/'info/alternates'
  if alt.is_file():
   for line in alt.read_text().splitlines():
    if line:add(path/line)
  stores.append(str(path))
 add(objects)
 (db/'objects/info/alternates').write_text(''.join(x+'\n' for x in stores))
 require(git(dest,['rev-parse','HEAD']).decode().strip()==PARENT,'fixture identity')
 return dict(parent=PARENT,files=len(blobs)+1,coordinator_projection_sha256=digest(coordinator),manifest_sha256=digest((dest/META).read_bytes()))
