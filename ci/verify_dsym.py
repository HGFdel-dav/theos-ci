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
DWARF_TO_TARGET={'swaptune':'tool','SwapTunePrefs':'prefs'}
def validate_rows(expected, rows):
 assert set(expected)==set(DWARF_TO_TARGET.values()),(set(expected),DWARF_TO_TARGET)
 names=[r['name'] for r in rows]
 assert len(names)==len(set(names)),'duplicate dSYM basename'
 assert set(names)==set(DWARF_TO_TARGET),(set(names),set(DWARF_TO_TARGET))
 for row in rows:
  name=row['name'];key=DWARF_TO_TARGET[name]
  assert row['uuid']==expected[key],(name,key,expected[key],row['uuid'])
 return [{'name':r['name'],'key':DWARF_TO_TARGET[r['name']],'uuid':r['uuid']} for r in rows]
def main():
 rows=[]
 for dsym in sorted(root.rglob('*.dSYM')):
  dwarf=next((p for p in dsym.rglob('*') if p.is_file() and p.parent.name=='DWARF'),None)
  assert dwarf is not None,dsym
  rows.append({'name':dwarf.name,'uuid':uuid(dwarf),'dsym_sha256':hashlib.sha256(dwarf.read_bytes()).hexdigest()})
 mapped=validate_rows(expected,rows)
 print(json.dumps({'status':'PASS','dsyms':mapped},indent=2))
if __name__=='__main__':main()
