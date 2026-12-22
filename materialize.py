"""Create a 1.2-3 layout from the verified distribution only. No mounted device data."""
from pathlib import Path as P
import hashlib, io, plistlib, subprocess, tarfile, json, sys
here=P(__file__).resolve().parent
H=lambda b:hashlib.sha256(b).hexdigest()
B='Library/PreferenceBundles/CopylogXPreferences.bundle/'
E='Library/PreferenceLoader/Preferences/CopylogXPreferences/Root.plist'
M=B+'Root.plist'
def overlay(k,data):
 if k not in (M,E):return data
 v=plistlib.loads(data)
 if k==M:
  a=v['items'];assert len(a)==12 and a[9]['detail']=='CopylogXActivationMethodsController' and a[10]['label']=='插件开发者' and a[11]['developerProfile'] is True
  a[10:10]=[dict(cell='PSGroupCell'),dict(cell='PSLinkCell',label='备份与恢复',id='CLXIBackup',detail='CLXIBackupController')]
 else:
  z=v['entry'];assert z['detail']=='CopylogXRootListController' and z['bundle']=='CopylogXPreferences'
  z.update(bundle='CLXISettings',detail='CLXIEntryController',icon='icon.png')
 return plistlib.dumps(v,sort_keys=False)
def materialize(deb):
 if H(P(deb).read_bytes())!='ecbe2e9b470a7f7c4f2d064d283cf556666dc43a99757ddb12b13811fedc4c45':raise ValueError('expected original arm64e 1.2-3')
 if (here/'layout').exists():raise ValueError('requires clean layout')
 entries={};manifest={}
 with tarfile.open(fileobj=io.BytesIO(subprocess.check_output(['dpkg-deb','--fsys-tarfile',deb]))) as t:
  for f in t:
   if f.isdir():continue
   k=str(P(f.name));assert k.startswith('Library/') and '..' not in P(k).parts and f.isfile() and k not in entries
   data=t.extractfile(f).read();out=overlay(k,data);entries[k]=out
   manifest[k]=dict(original=H(data),mode=f.mode,sha256=H(out))
 assert len(entries)==18 and len([v for v in manifest.values() if v['original']!=v['sha256']])==2
 pin=here/'payload.json'
 if manifest!=json.loads(pin.read_text()):raise ValueError('wrong payload')
 for k,out in entries.items():
  p=here/'layout'/k;p.parent.mkdir(exist_ok=True,parents=True);p.write_bytes(out);p.chmod(manifest[k]['mode'])
 for name in ['Icon.png','Icon@2x.png','Icon@3x.png']:
  file=here/'Resources'/name.lower();assert not file.is_symlink();file.write_bytes(entries[B+name])
 print('1.2-3 original 18; original binaries preserved; changed only',M,E)
if __name__=='__main__':materialize(sys.argv[1])
