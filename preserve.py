from pathlib import Path
import hashlib, json, sys, os, plistlib
here=Path(__file__).resolve().parent

def need(flag,detail):
    if not flag: raise ValueError(detail)

def preserve(base, *, fixture=False):
    base=Path(base).resolve()
    need(base.is_dir() and base != Path('/') and base != here/'layout','stage')
    files=json.loads((here/'payload.json').read_text())
    need(len(files)==18 and not any('link' in m for m in files.values()),'manifest')
    for rel, m in files.items():
        need(rel.startswith('Library/') and '..' not in Path(rel).parts,rel)
        p=base/rel
        need(p.parent.resolve()==p.parent,rel)
        src=here/'layout'/rel
        need(not src.is_symlink() and hashlib.sha256(src.read_bytes()).hexdigest()==m['sha256'],rel)
        need(not p.is_symlink() and p.is_file() and p.stat().st_nlink==1,rel)
        if p.read_bytes()!=src.read_bytes():
            need(p.suffix=='.plist' and plistlib.loads(p.read_bytes())==plistlib.loads(src.read_bytes()),rel)
            p.write_bytes(src.read_bytes())
        p.chmod(m['mode'])
        need(hashlib.sha256(p.read_bytes()).hexdigest()==m['sha256'],rel)
    bundle='Library/PreferenceBundles/CLXISettings.bundle/'
    extra=set()
    for name in ['Info.plist','Root.plist','icon.png','icon@2x.png','icon@3x.png']:
        path=base/(bundle+name);ref=here/'Resources'/name
        need(not path.is_symlink() and path.is_file(),name)
        decode=plistlib.loads if name.endswith('.plist') else bytes
        need(decode(path.read_bytes())==decode(ref.read_bytes()),name)
        extra.add(bundle+name)
    if not fixture:
        path=base/(bundle+'CLXISettings');need(path.is_file() and not path.is_symlink() and os.access(path,os.X_OK),'missing bundle binary')
        extra.add(bundle+'CLXISettings')
    payload={str(p.relative_to(base)) for p in base.rglob('*') if p.is_symlink() or not p.is_dir()}
    need(payload==set(files)|extra,str(payload^(set(files)|extra)))
    return len(payload)
if __name__=='__main__':
    print('Verified integrated payload:',preserve(sys.argv[1]))
