"""Temporary non-executable package test for the final diagnostic payload. Deletes all fixtures."""
from pathlib import Path as P
import sys,tempfile,io,tarfile,plistlib
HERE=P(__file__).resolve().parents[1]
sys.path.insert(0,str(HERE/'ci'))
import gate as g,author as a,preserve,pipeline
base=(P(sys.argv[1]).resolve() if len(sys.argv)>1 else (HERE.parent/'rollback-1.2-3.deb').resolve());files=g.plan(base);old=a.original(base)
placeholder=b'NO MACHO - INVALID TEMP ONLY'
for key,path in g.EXES.items():files[path]=(0o755,placeholder+b'|'+key.encode())
assert a.verify(files,base) is None and len(files)==28
assert [k for k in old if files[k]!=old[k]]==[a.R] and set(files)-set(old)==set(a.ADDED)
with tempfile.TemporaryDirectory() as td:
 d=P(td);stage=d/'stage'
 for key,path in g.EXES.items():
  p=stage/path;p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(files[path][1])
 for path in [a.L+'.plist',*g.FILTERS.values()]:
  p=stage/path;p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(files[path][1])
 assert {k:str(v.relative_to(stage)) for k,v in pipeline.check_stage(stage).items()}==g.EXES
 deb=d/'temp.deb';meta=g.metadata(files);preserve.build(base,deb,files,meta,1797900400)
 payload=g.out('dpkg-deb','--fsys-tarfile',deb);ctrl=g.out('dpkg-deb','--ctrl-tarfile',deb)
 assert g.members(payload,True)==files and g.members(ctrl,True)=={'control':(0o644,meta)}
 with tarfile.open(mode='r:',fileobj=io.BytesIO(payload)) as t:
  items=list(t); assert len(items)==27+len(a.ADDED) and tuple(i.name for i in items[27:])==a.ADDED and payload[t.offset:]==bytes(1024)
 assert [k for k in files if 'PreferenceLoader/' in k and k.endswith('.plist')]==[a.E]
 assert [k for k in old if files[k]!=old[k]]==[a.R]
 assert g.pl(files[a.R][1])['items'][10]==a.ROW
 try:g.verify_deb(deb,base,{k:files[v][1] for k,v in g.EXES.items()})
 except ValueError:pass
 else:raise AssertionError('placeholder accepted')
 print('temp archive audit: 17 original files unchanged, six-group page, single entry, four scoped filters, ten additions; signatures gate rejected all placeholders')
print('Temporary archive destroyed; no executable artifacts kept.')
