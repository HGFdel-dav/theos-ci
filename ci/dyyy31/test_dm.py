"""Test the actual pinned Perl serializer with synthetic text only, no iOS code."""
import hashlib,io,json,os,pathlib,subprocess,sys,tarfile,tempfile
sys.dont_write_bytecode=True
HERE=pathlib.Path(__file__).resolve().parent;sys.path.insert(0,str(HERE))
from prepare_dm import prepare

def run(source,output):
 with tempfile.TemporaryDirectory(prefix='dyyy29-dm-fixture-') as temp:
  root=pathlib.Path(temp);stage=root/'stage';(stage/'DEBIAN').mkdir(parents=True)
  (stage/'DEBIAN/control').write_text('Package: dyyy29-owner-fixture\nVersion: 1.0\nArchitecture: iphoneos-arm64e\nDescription: synthetic owner probe\n')
  (stage/'Library').mkdir();(stage/'Library/file.txt').write_text('text only\n')
  for p in [stage,*stage.rglob('*')]:p.chmod(0o755 if p.is_dir() else 0o644)
  fixed=root/'fixed-dm.pl';patch=prepare(source,fixed);pre=None
  if os.geteuid()==0:
   for p in [root,*root.rglob('*')]:os.chown(p,65534,65534)
   def pre():os.setgid(65534);os.setuid(65534)
  def package(dm,name):
   deb=root/name
   p=subprocess.run(['perl',str(dm),'-Zgzip','-z9','-b',str(stage),str(deb)],capture_output=True,text=True,timeout=45,preexec_fn=pre)
   if p.returncode:raise ValueError('synthetic dm failed: '+p.stdout+p.stderr)
   result={}
   for flag in ('--ctrl-tarfile','--fsys-tarfile'):
    raw=subprocess.check_output(['dpkg-deb',flag,str(deb)],stderr=subprocess.PIPE,timeout=45)
    with tarfile.open(fileobj=io.BytesIO(raw)) as t:result[flag]=sorted({(m.uid,m.gid) for m in t})
   return result
  before=package(source,'before.deb');after=package(fixed,'after.deb')
  if not any(pair!=(0,0) for pairs in before.values() for pair in pairs):raise ValueError('original serializer did not reproduce non-root owner')
  if any(pair!=(0,0) for pairs in after.values() for pair in pairs):raise ValueError('patched serializer nonzero owner')
  result=dict(status='ACTUAL_SERIALIZER_ROOT_OWNER_PASS',original=before,adapted=after,patch=patch,boundary='Perl serialization of synthetic text; no product DEB/compiled code')
  pathlib.Path(output).write_text(json.dumps(result,indent=2)+'\n');print(json.dumps(result,sort_keys=True))
if __name__=='__main__':run(pathlib.Path(sys.argv[1]),sys.argv[2])
