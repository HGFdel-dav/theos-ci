"""Recheck this run's Apple artifacts on Linux; no signing/install or pass promotion."""
import argparse,hashlib,json,pathlib,stat,struct,sys,zipfile
sys.dont_write_bytecode=True
HERE=pathlib.Path(__file__).resolve().parent;sys.path.insert(0,str(HERE))
import identity
import verify_deb as v

def debug_pairs(b):
 need=v.require
 if b[:4] in (b'\xca\xfe\xba\xbe',b'\xca\xfe\xba\xbf'):
  wide=b[:4]==b'\xca\xfe\xba\xbf';step=32 if wide else 20
  need(len(b)>=8,'short dwarf fat');n=struct.unpack_from('>I',b,4)[0];need(n==2 and 8+n*step<=len(b),'dwarf slice count')
  pairs=set();ranges=[]
  for i in range(n):
   cpu,sub,off,size,*_=struct.unpack_from('>IIQQII' if wide else '>5I',b,8+i*step)
   need(off>=8+n*step and size>=32 and off+size<=len(b),'dwarf slice bounds')
   need(all(off+size<=a or off>=z for a,z in ranges),'dwarf overlap');ranges.append((off,off+size))
   p=debug_pairs(b[off:off+size]);need(len(p)==1,'nested dwarf')
   arch='arm64e' if sub&0xffffff==2 else 'arm64' if sub&0xffffff==0 else None
   need(cpu==0x100000c and next(iter(p))[0]==arch,'dwarf outer arch');pairs|=p
  need(len(pairs)==2,'duplicate dwarf slice');return pairs
 need(len(b)>=32 and b[:4]==b'\xcf\xfa\xed\xfe','not Mach-O dwarf')
 _,cpu,sub,kind,n,size,_,_=struct.unpack_from('<8I',b)
 arch='arm64e' if sub&0xffffff==2 else 'arm64' if sub&0xffffff==0 else None
 need(kind==10 and cpu==0x100000c and arch and n<=10000 and 32+size<=len(b),'dwarf kind/arch/commands')
 pos=32;uuid=None
 for i in range(n):
  need(pos+8<=32+size,'dwarf truncated command');cmd,k=struct.unpack_from('<II',b,pos)
  need(k>=8 and k%4==0 and pos+k<=32+size,'dwarf command size')
  if cmd==0x1b:need(k==24 and uuid is None,'dwarf UUID');uuid=b[pos+8:pos+24].hex()
  pos+=k
 need(pos==32+size and uuid is not None,'dwarf missing UUID');return {(arch,uuid)}

def dsym_zip(path,expected):
 need=v.require;total=0;names=set();dwarf=[]
 with zipfile.ZipFile(path) as z:
  need(len(z.infolist())<=4096,'dSYM member count')
  for i in z.infolist():
   name=v.safe_name(i.filename);need(name==i.filename and name not in names,'unsafe/duplicate dSYM zip');names.add(name)
   need(name.startswith('DYYY.dylib.dSYM/Contents/'),'unexpected dSYM root')
   mode=i.external_attr>>16;need(not stat.S_ISLNK(mode),'dSYM zip link')
   total+=i.file_size;need(total<=512*1024*1024 and not i.flag_bits&1,'oversize/encrypted dSYM')
   if name.endswith('/Resources/DWARF/DYYY.dylib'):dwarf.append(z.read(i))
  need(len(dwarf)==1 and 'DYYY.dylib.dSYM/Contents/Info.plist' in names,'dSYM structure')
  need(z.testzip() is None,'dSYM ZIP CRC')
  actual=debug_pairs(dwarf[0]);need(actual==expected,'dSYM DWARF UUID/arch mismatch')
 return dict(status='RAW_DWARF_UUID_ARCH_MATCH_CRC_PASS',pairs=sorted(actual),zip_sha256=v.sha(path.read_bytes()))

def hashes(root):
 lines=(root/'SHA256SUMS').read_text().splitlines();rows={}
 for line in lines:
  h,n=line.split('  ',1);v.require(len(h)==64 and n==pathlib.PurePosixPath(n).name and n not in rows,'unsafe checksum name')
  p=root/n;v.require(p.is_file() and not p.is_symlink() and v.sha(p.read_bytes())==h,'artifact checksum mismatch');rows[n]=h
 v.require(set(rows)=={p.name for p in root.iterdir()}-{'SHA256SUMS'} and len(rows)==5,'artifact inventory/checksum set')
 return rows

def main():
 ap=argparse.ArgumentParser();ap.add_argument('--source',required=True);ap.add_argument('--artifacts',required=True);ap.add_argument('--output',required=True);a=ap.parse_args()
 source=pathlib.Path(a.source).resolve();art=pathlib.Path(a.artifacts).resolve();out=pathlib.Path(a.output).resolve()
 identity.need(not out.exists(),'fresh final output required');out.mkdir(parents=True)
 result=dict(status='INCOMPLETE',source=identity.verify(source),schemes={},not_installed=True)
 try:
  v.require({x.name for x in art.iterdir()}=={'roothide','rootless'},'both scheme artifacts required')
  for scheme in ('roothide','rootless'):
   root=art/scheme;checks=hashes(root);debs=list(root.glob('*.deb'));v.require(len(debs)==1,'one DEB required')
   report,image,filtering=v.verify(debs[0],scheme,source/'debs/DYYY',root/'DYYY.dylib')
   apple=json.loads((root/'PACKAGE-VERIFY.json').read_bytes())
   for k in ('deb_sha256','deb_bytes','package','image','payload_files','source_sha256','source_manifest'):
    v.require(report[k]==apple[k],'Apple/Linux discrepancy '+k)
   v.require(apple['dsym_state']=='EXACT_UUID_ARCH_MATCH_ZIPPED' and apple['numeric_owner_warning']==[],'Apple dsym/owner gate incomplete')
   v.require((root/'DYYY.plist').read_bytes()==filtering,'filter artifact mismatch')
   symbols=dsym_zip(root/'DYYY.dylib.dSYM.zip',{(i['arch'],i['uuid']) for i in report['image']['slices']})
   v.write_output(out/scheme,source/'debs/DYYY',debs[0],report,image,filtering)
   result['schemes'][scheme]=dict(status='INDEPENDENT_DEB_AND_DSYM_PASS',deb_sha256=report['deb_sha256'],image_sha256=v.sha(image),checksums=checks,dsym=symbols)
  v.require(identity.verify(source)==result['source'],'source changed during independent check')
  result['status']='BOTH_43_DEBS_INDEPENDENTLY_VERIFIED'
 except BaseException as e:
  result.update(status='FAILED_OR_INTERRUPTED',reason=repr(e));raise
 finally:(out/'RESULT.json').write_text(json.dumps(result,indent=2)+'\n')
 print(result['status'])
if __name__=='__main__':main()
