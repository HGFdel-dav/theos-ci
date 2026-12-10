#!/usr/bin/env python3
"""Thin arm64e Mach-O/signature/symbol gate; not Apple trust or device validation."""
import argparse,hashlib,json,pathlib,re,subprocess,sys
HERE=pathlib.Path(__file__).resolve().parent
sys.path.insert(0,str(HERE.parent/'dyyy-regex-cache'))
sys.path.insert(0,str(HERE.parent/'dyyy-four-work'))
import macho_verify,verify_symbols
EXPECTED_MACHO_VERIFY_SHA256='98f9c3b9324e48f7241db9d94bb2d5328dd4449373c43d75a2ac3c722a2aec79'
BAD=re.compile(r'alias|apply|hook|restore')
TARGET='_applyTopBarTransparency'
ANCHOR='_DYYYNSLog'
def require(ok,msg):
 if not ok:raise ValueError(msg)
def uuid(data):
 _,_,_,_,ncmds,cmdsize,_,_=__import__('struct').unpack_from('<8I',data,0)
 pos=32;end=32+cmdsize;found=None
 for _ in range(ncmds):
  require(pos+8<=end,'truncated load command')
  cmd,size=__import__('struct').unpack_from('<2I',data,pos)
  require(size>=8 and pos+size<=end,'bad load command')
  if cmd==0x1b:
   require(size==24 and found is None,'bad/duplicate UUID')
   found=data[pos+8:pos+24].hex()
  pos+=size
 require(pos==end and found is not None,'missing UUID or load-command size mismatch')
 return found
def verify(image,out):
 image=pathlib.Path(image);out=pathlib.Path(out)
 require(not image.is_symlink(),'symlink image refused')
 image=image.resolve()
 require(image.is_file() and image.stat().st_size<=32*1024*1024,'bad image size')
 helper=HERE.parent/'dyyy-regex-cache/macho_verify.py'
 require(hashlib.sha256(helper.read_bytes()).hexdigest()==EXPECTED_MACHO_VERIFY_SHA256,'Mach-O verifier source hash changed')
 data=image.read_bytes()
 require(len(data)>=32 and data[:4]==b'\xcf\xfa\xed\xfe','not thin little-endian Mach-O')
 _,cpu,sub,filetype,_,_,_,_=__import__('struct').unpack_from('<8I',data,0)
 require(cpu==0x100000c and sub&0xffffff==2 and filetype==6,'not arm64e dylib')
 rows=macho_verify.images(data)
 require(len(rows)==1,'image must have exactly one thin slice')
 row=rows[0]
 require(row['arch']=='arm64e' and row['filetype']==6,'image is not a thin arm64e dylib')
 require(row['platform']==2 and row['sdk']=='15.5.0','image is not built for iPhoneOS15.5 SDK')
 minimum=tuple(int(x) for x in row['minimum_os'].split('.'))
 require((14,0,0)<=minimum<=(15,5,0),'unexpected deployment target')
 kind,tools=verify_symbols.tools()
 if kind=='apple':
  nm=[tools[0],'-arch','arm64e','-j',str(image)]
  exports=[tools[1],'-arch','arm64e','-exports',str(image)]
 else:
  nm=[tools[0],'--arch=arm64e','--just-symbol-name',str(image)]
  exports=[tools[1],'--macho','--arch=arm64e','--exports-trie',str(image)]
 nmtext=verify_symbols.command(nm);exporttext=verify_symbols.command(exports)
 names=verify_symbols.nm_names(nmtext);export_names=verify_symbols.export_names(exporttext)
 hits=[x for x in names if BAD.search(x)];export_hit=TARGET in export_names
 require(not hits and not export_hit,'forbidden symbol/export remains')
 digest=hashlib.sha256(data).hexdigest();require(hashlib.sha256(image.read_bytes()).hexdigest()==digest,'image changed during validation')
 out.mkdir(parents=True,exist_ok=False)
 (out/'arm64e-nm.log').write_text(nmtext);(out/'arm64e-exports.log').write_text(exporttext)
 result={'status':'DYYY_THIN_ARM64E_STATIC_PASS','sha256':digest,'bytes':len(data),'architecture':'arm64e','uuid':uuid(data),'minimum_os':row['minimum_os'],'sdk':row['sdk'],'platform':row['platform'],'signature':row['signature'],'symbol_tool_kind':kind,'symbol_commands':[nm,exports],'nm_count':len(names),'export_count':len(export_names),'forbidden_hits':hits,'target_exported':export_hit,'not_verified':['Apple trust','UIKit runtime','device injection']}
 (out/'RESULT.json').write_text(json.dumps(result,indent=2)+'\n');return result
if __name__=='__main__':
 p=argparse.ArgumentParser();p.add_argument('--image',required=True);p.add_argument('--output',required=True);a=p.parse_args()
 try:
  r=verify(a.image,a.output);print(r['status'],r['sha256'])
 except (OSError,ValueError,subprocess.SubprocessError) as e:print('THIN_VERIFY_REFUSED: '+str(e),file=sys.stderr);raise SystemExit(1)
