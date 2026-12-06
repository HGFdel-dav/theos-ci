#!/usr/bin/env python3
"""Verify exact committed source/test/workflow inputs; refuse wrong parent or dirty tracked files."""
import hashlib, json, pathlib, subprocess
ROOT=pathlib.Path(__file__).resolve().parents[2]
META=pathlib.Path(__file__).with_name('INPUTS.json')

def run(args): return subprocess.check_output(['git',*args],cwd=ROOT).decode().strip()

m=json.loads(META.read_text())
assert run(['rev-parse','HEAD^'])==m['parent'],'wrong approved parent'
assert run(['rev-parse','--show-toplevel'])==str(ROOT),'wrong source root'
for name,record in m['files'].items():
    path=ROOT/name; data=path.read_bytes()
    assert len(data)==record['bytes'] and hashlib.sha256(data).hexdigest()==record['sha256'],name+' bytes mismatch'
    assert path.stat().st_mode&0o777==record['mode'],name+' mode mismatch'
    blob=hashlib.sha1(b'blob '+str(len(data)).encode()+b'\0'+data).hexdigest()
    assert run(['rev-parse','HEAD:'+name])==blob,name+' not exact committed blob'
assert len([n for n in m['files'] if n.startswith('debs/DYYY/')])==83,'complete source missing'
assert run(['diff','--name-only','HEAD','--',*m['files']])=='','tracked build inputs changed'
assert run(['show','HEAD:ci/dyyy-regex-cache/INPUTS.json'])==META.read_text().strip(),'manifest not exact committed input'
print('EXACT_COMMITTED_INPUTS_PASS',len(m['files'])+1,'source83 parent='+m['parent'],flush=True)
