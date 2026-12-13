#!/usr/bin/env python3
"""Offline static evidence only; resolved LIEF relocations, never low-bit masks."""
from pathlib import Path
import lief,capstone,hashlib,json,struct,sys
sample=Path('/var/minis/workspace/mobile-reverse/keyboard-unify-20261212/HelloKeyboardPort-1.1.0-iphoneos-arm64e_1/payload')
out=Path(sys.argv[1]);out.mkdir(parents=True,exist_ok=True)
def load(path):
 f=lief.MachO.parse(str(path));b=next(x for x in f if x.header.cpu_subtype&0xffffff==2)
 sections=list(b.sections);content={s.virtual_address:bytes(s.content) for s in sections}
 ptr={x.address:x.target for x in b.relocations if isinstance(x,lief.MachO.RelocationFixup)}
 def raw(a,n):
  for s in sections:
   if s.offset and s.virtual_address<=a and a+n<=s.virtual_address+s.size:return content[s.virtual_address][a-s.virtual_address:a-s.virtual_address+n]
  raise ValueError(hex(a))
 def text(a):
  for s in sections:
   if s.virtual_address<=a<s.virtual_address+s.size:return content[s.virtual_address][a-s.virtual_address:].split(b'\0')[0].decode('utf8','replace')
  return '?'
 return b,ptr,raw,text
p=sample/'Library/MobileSubstrate/DynamicLibraries/HelloKeyboardPort.dylib'
b,ptr,raw,text=load(p)
def methods(a):
 if not a:return []
 flags,count=struct.unpack('<II',raw(a,8));entries=[]
 if flags&0x80000000:
  for i in range(count):
   e=a+8+i*(flags&0xffff);n,t,imp=struct.unpack('<iii',raw(e,12));ref=e+n
   name=text(ref if flags&0x40000000 else ptr.get(ref,0));entries.append(dict(name=name,encoding=text(e+4+t),imp=hex(e+8+imp)))
 else:
  for i in range(count):
   e=a+8+i*(flags&0xffff);entries.append(dict(name=text(ptr.get(e,0)),encoding=text(ptr.get(e+8,0)),imp=hex(ptr.get(e+16,0))))
 return entries
protocols=[]
s=b.get_section('__objc_protolist')
for a in range(s.virtual_address,s.virtual_address+s.size,8):
 q=ptr[a];rec={'address':hex(q),'name':text(ptr[q+8]),'required_instance':methods(ptr.get(q+24,0)),'optional_instance':methods(ptr.get(q+40,0))};protocols.append(rec)
(out/'protocol-metadata.json').write_text(json.dumps({'sampleSHA256':hashlib.sha256(p.read_bytes()).hexdigest(),'protocols':protocols},ensure_ascii=False,indent=2))
p=sample/'Library/Application Support/HelloKeyboardPort/bin/HKPLexiconBuilder'
b,ptr,raw,text=load(p);cs=capstone.Cs(capstone.CS_ARCH_ARM64,capstone.CS_MODE_ARM);cs.detail=True
symbols={x.value:x.name for x in b.symbols if x.value};starts=sorted(x.address for x in b.functions)
selected=[('readSyllables',0x10000e948),('writeDictionary',0x100020140),('readTrie',0x100021f00),('Dictionary_read',0x100022d18)]
rows=[]
for name,a in selected:
 end=next(x for x in starts if x>a);lines=[];regs={}
 for i in cs.disasm(raw(a,end-a),a):
  o=i.operands;comment=''
  if i.mnemonic in ('adrp','adr'):regs[i.reg_name(o[0].reg)]=o[1].imm
  elif i.mnemonic=='add' and o[2].type==2:
   base=regs.get(i.reg_name(o[1].reg))
   if base is not None:
    v=base+o[2].imm;regs[i.reg_name(o[0].reg)]=v
    try:
     t=text(v)
     if t!='?' and t.isprintable() and len(t)<200:comment=repr(t)
    except ValueError:pass
  elif i.mnemonic in ('bl','b') and o[0].type==2:comment=symbols.get(o[0].imm,'')
  lines.append(f'{i.address:016x}: {i.mnemonic:9} {i.op_str}'+(' ; '+comment if comment else ''))
 (out/(name+'.txt')).write_text('\n'.join(lines));rows.append(dict(name=name,start=hex(a),end=hex(end),instructions=len(lines)))
(out/'builder-evidence.json').write_text(json.dumps({'sampleSHA256':hashlib.sha256(p.read_bytes()).hexdigest(),'cpu_subtype':b.header.cpu_subtype,'functions':rows},indent=2))
print('Offline protocol metadata and four native dictionary functions extracted; sample not executed')
