#!/usr/bin/env python3
"""Compare dSYM UUIDs with package verifier UUIDs; absence is reported, not claimed."""
from pathlib import Path
import hashlib,json,struct,sys
root=Path(sys.argv[1]);listfile=Path(sys.argv[2])
expected=json.loads((root/'VERIFY.json').read_text())['uuids']
def uuid(p):
 d=p.read_bytes();assert d[:4]==b'\xcf\xfa\xed\xfe';cnt,sz=struct.unpack_from('<II',d,16);at=32
 for _ in range(cnt):
  cmd,n=struct.unpack_from('<II',d,at)
  if cmd==0x1b:assert n==24;return d[at+8:at+24].hex()
  at+=n
 raise AssertionError('UUID missing '+str(p))
rows=[]
for dsym in sorted(root.rglob('*.dSYM')):
 dwarf=next((p for p in dsym.rglob('*') if p.is_file() and p.parent.name=='DWARF'),None)
 assert dwarf is not None,dsym
 name=dwarf.name;assert name in expected,name
 b=uuid(dwarf);assert b==expected[name],(name,expected[name],b)
 rows.append({'name':name,'uuid':b,'dsym_sha256':hashlib.sha256(dwarf.read_bytes()).hexdigest()})
# Both product binaries are expected to have a dSYM on this Theos line.
assert {r['name'] for r in rows}==set(expected),({r['name'] for r in rows},set(expected))
print(json.dumps({'status':'PASS','dsyms':rows},indent=2))
