#!/usr/bin/env python3
"""Static dual-slice symbol gate; real native tools, not execution/signing of image."""
import argparse,hashlib,json,pathlib,platform,re,shutil,subprocess,sys
sys.dont_write_bytecode=True
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parent))
from identity import BIND
import os
sys.path.insert(0,str(pathlib.Path(os.environ['DYYY43_SOURCE_ROOT'])/'ci/dyyy-regex-cache'))
from macho_verify import verify_dual
BAD=re.compile(r'alias|apply|hook|restore');TARGET='_applyTopBarTransparency';ANCHOR='_DYYYNSLog'
class Refused(ValueError):pass
def require(ok,why):
 if not ok:raise Refused(why)
def nm_names(text):
 lines=[x.strip() for x in text.splitlines() if x.strip()]
 require(all(re.fullmatch(r'[A-Za-z_.$][^\s:]*',x) for x in lines),'malformed nm names')
 # Hidden/stripped release symbols need not retain the old logging anchor.
 return lines
def export_names(text):
 names=[];begun=False
 for raw in text.splitlines():
  line=raw.strip()
  if not line:continue
  if line in ('Exports trie:','-exports:'):
   require(not begun,'duplicate export section');begun=True;continue
  if not begun:continue
  if line=='offset      symbol' or line.split()==['offset','symbol']:continue
  m=re.fullmatch(r'(?:0x[0-9A-Fa-f]+|\[re-export\])\s+(\S+)(?:\s+.*)?',line)
  require(m is not None,'malformed export row');names.append(m.group(1))
 require(begun,'unrecognized exports header')
 return names
def command(argv):
 r=subprocess.run(argv,capture_output=True,timeout=90)
 require(r.returncode==0,'symbol tool failed: '+pathlib.Path(argv[0]).name)
 require(not r.stderr.strip(),'symbol tool stderr refused')
 require(len(r.stdout)<=4*1024*1024,'symbol output too large')
 return r.stdout.decode('utf-8',errors='strict')
def tools():
 if platform.system()=='Darwin':
  x=shutil.which('xcrun');require(x is not None,'xcrun absent')
  paths=[command([x,'--find',n]).strip() for n in ('nm','dyld_info')]
  require(all(pathlib.Path(p).is_absolute() and pathlib.Path(p).is_file() for p in paths),'native tool path unavailable')
  return 'apple',paths
 paths=[shutil.which(n) for n in ('llvm-nm','llvm-objdump')];require(all(paths),'LLVM static tools unavailable');return 'llvm',paths
def verify(image,out):
 image=pathlib.Path(image).resolve();out=pathlib.Path(out);require(image.is_file() and image.stat().st_size<=32*1024*1024,'invalid image size/path')
 out.mkdir(parents=True,exist_ok=False)
 data=image.read_bytes();digest=hashlib.sha256(data).hexdigest();meta=verify_dual(data);kind,paths=tools();results=[]
 for arch in ('arm64','arm64e'):
  nm=[paths[0],'-arch',arch,'-j',str(image)] if kind=='apple' else [paths[0],'--arch='+arch,'--just-symbol-name',str(image)]
  ex=[paths[1],'-arch',arch,'-exports',str(image)] if kind=='apple' else [paths[1],'--macho','--arch='+arch,'--exports-trie',str(image)]
  nt=command(nm);et=command(ex);(out/(arch+'-nm.log')).write_text(nt);(out/(arch+'-exports.log')).write_text(et)
  names=nm_names(nt);exports=export_names(et);hits=[x for x in names if BAD.search(x)];export_hit=TARGET in exports or any(x.startswith('_DYYY') for x in exports)
  results.append({'arch':arch,'nm_count':len(names),'export_count':len(exports),'zero_pattern_hits':hits,'target_exported':export_hit,'commands':[nm,ex],'nm_sha256':hashlib.sha256(nt.encode()).hexdigest(),'exports_sha256':hashlib.sha256(et.encode()).hexdigest()})
 require(hashlib.sha256(image.read_bytes()).hexdigest()==digest,'image changed during checks')
 require(not any(x['zero_pattern_hits'] or x['target_exported'] for x in results),'forbidden symbol name/export remains')
 result={'status':'DUAL_SLICE_HIDDEN_RELEASE_SYMBOLS_PASS','image_sha256':digest,'image_bytes':len(data),'tool_kind':kind,'tool_paths':paths,'slices':results,'signature_and_architecture':meta,'not_verified':['Apple trust','internal call execution','UIKit/CPU/device']}
 (out/'RESULT.json').write_text(json.dumps(result,indent=2)+'\n');return result
if __name__=='__main__':
 p=argparse.ArgumentParser();p.add_argument('--image',required=True);p.add_argument('--output',required=True);a=p.parse_args()
 try:
  r=verify(a.image,a.output);print(r['status'],r['image_sha256'])
 except (ValueError,OSError,subprocess.SubprocessError) as e:print('SYMBOL_GATE_REFUSED: '+str(e),file=sys.stderr);raise SystemExit(1)
