#!/usr/bin/env python3
"""Bind the simplified delivery name to source/runtime version; no signing or execution."""
from pathlib import Path
import argparse,json,re,struct
VERSION='41.1.19'
IMAGE='DYYY-'+VERSION+'.dylib'
def check_image(data,version=VERSION):
 if data[:4]!=bytes.fromhex('cffaedfe'):raise ValueError('release version needs thin Mach-O')
 n,size=struct.unpack_from('<II',data,16);o=32;strings=[]
 if 32+size>len(data):raise ValueError('truncated commands')
 for _ in range(n):
  cmd,sz=struct.unpack_from('<II',data,o)
  if sz<8 or o+sz>32+size:raise ValueError('invalid command')
  if cmd==0x19:
   count=struct.unpack_from('<I',data,o+64)[0]
   if 72+80*count>sz:raise ValueError('invalid section table')
   for j in range(count):
    p=o+72+80*j;name=data[p:p+16].rstrip(b'\0');length=struct.unpack_from('<Q',data,p+40)[0];off=struct.unpack_from('<I',data,p+48)[0]
    if name in [b'__cstring',b'__ustring']:
     if off+length>len(data):raise ValueError('truncated string section')
     b=data[off:off+length]
     strings.extend(b.split(b'\0') if name==b'__cstring' else [s.encode() for s in b.decode('utf-16-le').split('\0')])
  o+=sz
 if o!=32+size:raise ValueError('load command count differs')
 if version.encode() not in strings:raise ValueError('runtime release version missing: '+version)
 if any(re.fullmatch(rb'2\.3-1\+niubi41\.[0-9]+\.[0-9]+',s) for s in strings):raise ValueError('stale internal release version remains')
 return {'version':version,'image':'DYYY-'+version+'.dylib'}
def check_source(meta):
 if meta.get('version')!=VERSION or meta.get('exact_inputs',{}).get('version')!=VERSION:raise ValueError('release/source version differs')
 return True
if __name__=='__main__':
 p=argparse.ArgumentParser();p.add_argument('--image',required=True);p.add_argument('--source',required=True);a=p.parse_args()
 check_source(json.loads(Path(a.source).read_text()));r=check_image(Path(a.image).read_bytes());print(json.dumps(r))
