"""One run, two hosts: build only the extension; combine it with a byte-pinned baseline."""
from pathlib import Path
import json, os, re, shutil, subprocess, sys, platform
import gate as g
from gate import require, sha
from macho import verify_addon

SDK_PIN='8063c529f5b6b538df50d48e18d23b3fb38215e1d7313fa4a997d323313f68f6'
BASE_URL=g.m.URL

def write_json(f,data):f.write_text(json.dumps(data,sort_keys=True,indent=2)+'\n')
def project_files():
    return g.check_inputs()

def validate_sdk(sdk):
    blob=(sdk/'SDKSettings.plist').read_bytes()
    require(sha(blob)==SDK_PIN,'SDK mismatch: settings digest')
    info=g.pl(blob)
    require((info['Version'],info['CanonicalName'])==('15.5','iphoneos15.5'),'SDK mismatch: version')

def panel_content(f): return g.read(f)

def stage_project(panel):
    inputs=project_files(); require(len(inputs)==18,'panel input count')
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
    names=set(g.ALL_EXES.values())|{g.m.L+'.plist',
           'Library/MobileSubstrate/DynamicLibraries/CLXRuntimeUIKit.plist',
           'Library/MobileSubstrate/DynamicLibraries/CLXRuntimePaste.plist'}
    require(entries==names,'unexpected stage: '+str(entries-names)+' missing '+str(names-entries))
    for n in names:
        f=stage/n;require(f.resolve()==f and f.is_file(),'bad stage path')
    filters={g.m.L+'.plist':'CLXPlainPrefs.plist',
             'Library/MobileSubstrate/DynamicLibraries/CLXRuntimeUIKit.plist':'CLXRuntimeUIKit.plist',
             'Library/MobileSubstrate/DynamicLibraries/CLXRuntimePaste.plist':'CLXRuntimePaste.plist'}
    for staged,source in filters.items():
        require(g.same(g.pl((stage/staged).read_bytes()),g.pl(g.read(source))), 'stage filter '+staged)
    return {k:stage/path for k,path in g.ALL_EXES.items()}

def toolchain(tmp):
    theos=tmp/'theos';validate_sdk(theos/'sdks/iPhoneOS15.5.sdk')
    refs={name:g.out('git','-C',tmp/name,'rev-parse','HEAD').decode().strip() for name in ('theos','iossdks')}
    require(all(re.fullmatch('[0-9a-f]{40}',v) for v in refs.values()),'toolchain versions')
    return dict(refs=refs,sdk_settings_sha256=SDK_PIN,xcode=g.out('xcodebuild','-version').decode().strip())

def handoff(tmp,identity):
    panel=tmp/'panel';check_project(panel)
    binaries=check_stage(panel/'.theos/_')
    out=tmp/'handoff';out.mkdir();receipt=dict(identity=identity,code={},symbols={},toolchain=toolchain(tmp))
    def uuid(p):return g.out('xcrun','dwarfdump','--uuid',p).decode().split()[1]
    for k,exe in binaries.items():
        data=exe.read_bytes()
        subprocess.run(['xcrun','otool','-L',exe],check=True)
        receipt['code'][k]=g.macho_verify(k,data);(out/k).write_bytes(data)
        sym=[f for f in (panel/'.theos').rglob('*.dSYM') if (f/'Contents/Resources/DWARF'/k).is_file()]
        if sym:
            uid=uuid(exe);matched=next(f for f in sym if uuid(f)==uid)
            require(not any(f.is_symlink() for f in matched.rglob('*')),'symbol path')
            archive=Path(shutil.make_archive(str(out/(k+'-symbols')),'zip',matched.parent,matched.name))
            receipt['symbols'][k]=dict(uuid=uid,sha256=sha(archive.read_bytes()))
        print('Apple stage verified',k,receipt['code'][k]['sha256'],'dSYM',bool(sym))
    require(set(receipt['symbols'])==set(g.ALL_EXES),'missing symbols')
    write_json(out/'apple.json',receipt)
    with open(os.environ['GITHUB_OUTPUT'],'a') as f:print('receipt='+sha((out/'apple.json').read_bytes()),file=f)

def consume(directory,expected,identity):
    raw=(directory/'apple.json').read_bytes(); require(sha(raw)==expected,'Apple receipt digest')
    a=json.loads(raw);require(a['identity']==identity and a['toolchain']['sdk_settings_sha256']==SDK_PIN,'cross-run handoff')
    allowed=set(g.ALL_EXES)|{'apple.json'}
    for k,v in a['symbols'].items():
        require(k in g.ALL_EXES,'symbols target');name=k+'-symbols.zip';allowed.add(name)
        require(sha((directory/name).read_bytes())==v['sha256'],'symbols hash')
    require({f.name for f in directory.iterdir()}==allowed and all(f.is_file() and not f.is_symlink() for f in directory.iterdir()),'artifact set')
    data={k:(directory/k).read_bytes() for k in g.ALL_EXES}
    require({k:g.macho_verify(k,b) for k,b in data.items()}==a['code'],'Apple executable')
    return data,a

def assemble(tmp,identity):
    require(platform.system()=='Linux' and os.environ['RUNNER_OS']=='Linux','Linux CI only')
    directory=tmp/'handoff';data,a=consume(directory,os.environ['APPLE_RECEIPT'],identity)
    base=tmp/'base.deb'
    subprocess.run(['curl','--proto','=https','--fail','--silent','--show-error','--retry','2','--max-time','60','--max-filesize','8000000','-o',base,BASE_URL],check=True)
    files=g.plan(base)
    for k,b in data.items():files[g.ALL_EXES[k]]=(0o755,b)
    g.m.verify(files,base)
    deb=tmp/g.DEB
    g.preserve.build(base,deb,files,g.metadata(files),int(g.out('git','log','-1','--format=%ct')))
    subprocess.run(['dpkg-deb','-c',deb],check=True)
    meta=tmp/'inspect-control'
    subprocess.run(['dpkg-deb','-e',deb,meta],check=True)
    require([p.name for p in meta.iterdir()]==['control'] and not (meta/'control').is_symlink() and
            (meta/'control').read_bytes()==g.metadata(files),'unexpected package control or scripts')
    report=g.verify_deb(deb,base,data)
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
