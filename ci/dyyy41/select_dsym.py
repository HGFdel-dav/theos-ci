"""Find exactly one complete architecture/UUID matching dSYM; no build/signing."""
import argparse,hashlib,json,pathlib,plistlib,re,shutil,subprocess,sys
sys.dont_write_bytecode=True
HERE=pathlib.Path(__file__).resolve().parent;sys.path.insert(0,str(HERE))
from verify_deb import uuid_pairs,verify_source,require

def pairs(text):
 p=[]
 for line in text.splitlines():
  if not line.strip():continue
  m=re.fullmatch(r'UUID:\s+([0-9A-Fa-f-]{36})\s+\((arm64e?)\)\s+.+',line.strip())
  require(m is not None,'malformed dSYM UUID output');p.append((m[2],m[1].replace('-','').lower()))
 require(1<=len(p)<=2 and len(set(p))==len(p),'invalid dSYM architecture/UUID records')
 return set(p)

def choose(root,expected,query):
 root=pathlib.Path(root);require(root.is_dir() and not root.is_symlink(),'missing dSYM search root')
 found=[];seen=[]
 for p in sorted(root.rglob('DYYY.dylib.dSYM')):
  require(p.is_dir() and not p.is_symlink(),'linked or non-directory dSYM')
  actual=pairs(query(p));require(actual<=expected,'foreign dSYM in fresh build root')
  seen.append(dict(path=str(p),pairs=sorted(actual)))
  found.append((p,actual))
 dual=[p for p,s in found if s==expected]
 if dual:
  require(len(dual)==1,'ambiguous complete dSYM');return dual[0],seen,None
 require(len(found)==2 and all(len(s)==1 for p,s in found) and set.union(*(s for p,s in found))==expected and found[0][1].isdisjoint(found[1][1]),'need unique single-arch dSYM for each slice')
 return None,seen,[p for p,s in found]

def merge_thin(roots,dest,expected,query):
 # Theos invokes dsymutil per-arch before stripping, not after the fat merge.
 # Merge only DWARF debug files; product dylib/signature bytes are never edited.
 require(not dest.exists(),'dSYM merge destination exists');inputs=[]
 for root in roots:
  p=root/'Contents/Resources/DWARF/DYYY.dylib';info=root/'Contents/Info.plist'
  require(p.is_file() and not p.is_symlink() and info.is_file() and not info.is_symlink(),'dSYM layout')
  require(not any(x.is_symlink() for x in root.rglob('*')),'dSYM links')
  inputs.append((p,hashlib.sha256(p.read_bytes()).hexdigest()))
 out=dest/'Contents/Resources/DWARF/DYYY.dylib';out.parent.mkdir(parents=True)
 shutil.copy2(roots[0]/'Contents/Info.plist',dest/'Contents/Info.plist')
 subprocess.run(['xcrun','lipo','-create',*[str(p) for p,h in inputs],'-output',str(out)],check=True,timeout=120)
 require(uuid_pairs(query(dest))==expected,'merged DWARF architecture/UUID mismatch')
 require(all(hashlib.sha256(p.read_bytes()).hexdigest()==h for p,h in inputs),'input dSYM changed')
 return [dict(path=str(p),sha256=h) for p,h in inputs]

def main():
 ap=argparse.ArgumentParser();ap.add_argument('--root',required=True);ap.add_argument('--image',required=True);ap.add_argument('--source',required=True);ap.add_argument('--output',required=True);a=ap.parse_args()
 _,legacy=verify_source(pathlib.Path(a.source));data=pathlib.Path(a.image).read_bytes();image=legacy.verify_dual(data)
 expected={(x['arch'],x['uuid']) for x in image['slices']}
 def query(p):return subprocess.check_output(['xcrun','dwarfdump','--uuid',str(p)],stderr=subprocess.PIPE,timeout=90).decode()
 out=pathlib.Path(a.output);require(not out.exists(),'dSYM receipt exists')
 path,seen,thin=choose(a.root,expected,query);merged=None
 if thin:
  path=out.with_suffix('')/'DYYY.dylib.dSYM';merged=merge_thin(thin,path,expected,query)
 result=dict(status='UNIQUE_COMPLETE_DSYM_FOUND',path=str(path.resolve()),image_sha256=hashlib.sha256(data).hexdigest(),pairs=sorted(expected),searched=seen,merged_original_dwarf_inputs=merged)
 out.parent.mkdir(parents=True,exist_ok=True);out.write_text(json.dumps(result,indent=2)+'\n');print(result['status'])
if __name__=='__main__':main()
