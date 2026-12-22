"""One run, two hosts: build only the extension; combine it with a byte-pinned baseline."""
from pathlib import Path
import json, os, re, shutil, subprocess, sys, platform
import gate as g
from gate import require, sha
from macho import verify_addon

SDK_PIN='8063c529f5b6b538df50d48e18d23b3fb38215e1d7313fa4a997d323313f68f6'
BASE_URL='https://tlzypjy.github.io/jb-repo/debs/com.wkk.copylogx_1.2-3_iphoneos-arm64e.deb'

def write_json(f,data):f.write_text(json.dumps(data,sort_keys=True,indent=2)+'\n')
def project_files():
    return {f:v for f,v in g.check_inputs().items() if f in ('control','Makefile') or f.startswith(('source/','Resources/'))}

def validate_sdk(sdk):
    blob=(sdk/'SDKSettings.plist').read_bytes()
    require(sha(blob)==SDK_PIN,'SDK mismatch: settings digest')
    info=g.pl(blob)
    require((info['Version'],info['CanonicalName'])==('15.5','iphoneos15.5'),'SDK mismatch: version')

def panel_content(f):
    # The original after-stage audit requires the base binaries. Defer that
    # step to the Linux package job; no change to compiler or source inputs.
    data=g.read(f)
    if f=='Makefile':
        before, marker, after=data.partition(b'after-stage::')
        require(marker and after.strip()==b'@python3 -B preserve.py "$(THEOS_STAGING_DIR)"','stage rule')
        return before
    return data

def stage_project(panel):
    inputs=project_files(); require(len(inputs)==15,'panel input count')
    panel.mkdir()
    for f in inputs:
        dest=panel/f;dest.parent.mkdir(parents=True,exist_ok=True);dest.write_bytes(panel_content(f))
    check_project(panel)

def check_project(panel):
    for f,d in project_files().items():
        path=panel/f
        require(path.resolve()==path and path.read_bytes()==panel_content(f),f+' changed')
    require(not (panel/'layout').exists(),'unexpected product files')

def check_stage(stage):
    entries={str(p.relative_to(stage)) for p in stage.rglob('*') if not p.is_dir() or p.is_symlink()}
    names={g.BUNDLE+n for n in g.RES+[g.APP]}
    require(entries==names,'unexpected stage: '+str(entries-names)+' missing '+str(names-entries))
    for n in names:
        f=stage/n;require(f.resolve()==f and f.is_file(),'bad stage path')
    for n in g.RES:
        data=(stage/g.BUNDLE/n).read_bytes();original=g.read('Resources/'+n)
        require(g.same(g.pl(data),g.pl(original)) if n.endswith('.plist') else data==original,'stage '+n)
    return stage/g.BUNDLE/g.APP

def toolchain(tmp):
    theos=tmp/'theos';validate_sdk(theos/'sdks/iPhoneOS15.5.sdk')
    refs={name:g.out('git','-C',tmp/name,'rev-parse','HEAD').decode().strip() for name in ('theos','iossdks')}
    require(all(re.fullmatch('[0-9a-f]{40}',v) for v in refs.values()),'toolchain versions')
    return dict(refs=refs,sdk_settings_sha256=SDK_PIN,xcode=g.out('xcodebuild','-version').decode().strip())

def handoff(tmp,identity):
    panel=tmp/'panel';check_project(panel)
    exe=check_stage(panel/'.theos/_');data=exe.read_bytes();signed=verify_addon(data)
    subprocess.run(['xcrun','otool','-L',exe],check=True)
    out=tmp/'handoff';out.mkdir();(out/g.APP).write_bytes(data)
    receipt=dict(identity=identity,code=signed,toolchain=toolchain(tmp))
    sym=[f for f in (panel/'.theos').rglob('*.dSYM') if (f/'Contents/Resources/DWARF'/g.APP).is_file()]
    if sym:
        def uuid(p):return g.out('xcrun','dwarfdump','--uuid',p).decode().split()[1]
        uid=uuid(exe);matched=next(f for f in sym if uuid(f)==uid)
        require(not any(f.is_symlink() for f in matched.rglob('*')),'symbol path')
        archive=Path(shutil.make_archive(str(out/'symbols'),'zip',matched.parent,matched.name))
        receipt['symbols']=dict(uuid=uid,sha256=sha(archive.read_bytes()))
    write_json(out/'apple.json',receipt)
    print('Apple stage verified',signed['sha256'],receipt['toolchain'],'dSYM',bool(sym))
    with open(os.environ['GITHUB_OUTPUT'],'a') as f:print('receipt='+sha((out/'apple.json').read_bytes()),file=f)

def consume(directory,expected,identity):
    raw=(directory/'apple.json').read_bytes(); require(sha(raw)==expected,'Apple receipt digest')
    a=json.loads(raw);require(a['identity']==identity and a['toolchain']['sdk_settings_sha256']==SDK_PIN,'cross-run handoff')
    allowed={g.APP,'apple.json'}
    if 'symbols' in a:
        allowed.add('symbols.zip');require(sha((directory/'symbols.zip').read_bytes())==a['symbols']['sha256'],'symbols')
    require({f.name for f in directory.iterdir()}==allowed and all(f.is_file() and not f.is_symlink() for f in directory.iterdir()),'artifact set')
    data=(directory/g.APP).read_bytes();require(verify_addon(data)==a['code'],'Apple executable')
    return data,a

def assemble(tmp,identity):
    require(platform.system()=='Linux' and os.environ['RUNNER_OS']=='Linux','Linux CI only')
    directory=tmp/'handoff';data,a=consume(directory,os.environ['APPLE_RECEIPT'],identity)
    base=tmp/'base.deb'
    subprocess.run(['curl','--proto','=https','--fail','--silent','--show-error','--retry','2','--max-time','60','--max-filesize','8000000','-o',base,BASE_URL],check=True)
    original=g.baseline(base);files=g.plan(original);files[g.BUNDLE+g.APP]=(0o755,data)
    root=tmp/'copylogx-package';root.mkdir();root.chmod(0o755)
    for d in g.directories(files)-{'.'}:
        path=root/d;path.mkdir(parents=True,exist_ok=True);path.chmod(0o755)
    for f,(mode,blob) in files.items():
        if isinstance(blob,bytes):
            dest=root/f;dest.write_bytes(blob);dest.chmod(mode)
    for f,(_,blob) in files.items():
        if isinstance(blob,str):(root/f).symlink_to(blob)
    g.check_preservation(root,base,tmp)
    meta=root/'DEBIAN';meta.mkdir();meta.chmod(0o755)
    (meta/'control').write_bytes(g.metadata(files));(meta/'control').chmod(0o644)
    deb=tmp/g.DEB
    subprocess.run(['dpkg-deb','--root-owner-group','--uniform-compression','-Zgzip','--build',root,deb],check=True)
    report=g.verify_deb(deb,base,sha(data))
    require(g.identity()==identity and report['signature']==a['code'],'final readback')
    out=tmp/'checked';out.mkdir();shutil.copyfile(deb,out/g.DEB)
    require(sha((out/g.DEB).read_bytes())==report['deb_sha256'],'output copy')
    write_json(out/'result.json',dict(apple=a,verification=report))
    (out/'SHA256SUMS').write_text(''.join(sha((out/f).read_bytes())+'  '+f+'\n' for f in (g.DEB,'result.json')))
    print('Verified package only; no install or runtime verdict:',report['deb_sha256'])

def main():
    require(os.environ.get('GITHUB_ACTIONS')=='true','GitHub runner required')
    identity=g.identity();tmp=Path(os.environ['RUNNER_TEMP']).resolve(strict=True)
    action=sys.argv[1];print(action,identity['commit'],identity['run'],flush=True)
    if action=='assemble':return assemble(tmp,identity)
    require(platform.system()=='Darwin' and os.environ['RUNNER_OS']=='macOS','Mac CI only')
    if action=='check':return
    if action=='project':
        print(toolchain(tmp));return stage_project(tmp/'panel')
    if action=='handoff':return handoff(tmp,identity)
    raise ValueError('unknown action')

if __name__=='__main__':main()
