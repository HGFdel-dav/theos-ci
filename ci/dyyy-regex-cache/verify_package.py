#!/usr/bin/env python3
"""Static actual-DEB check only; never install, sign, launch or modify a package."""
import argparse, hashlib, io, json, os, pathlib, platform, re, shutil, subprocess, tarfile, zipfile
from macho_verify import verify_dual, require

def sha(data): return hashlib.sha256(data).hexdigest()
def command(args):
    p=subprocess.run(args,stdout=subprocess.PIPE,stderr=subprocess.PIPE,timeout=90)
    require(p.returncode==0,'command failed: '+args[0]+' '+p.stderr.decode(errors='replace')[-500:])
    return p.stdout

def fields(data):
    out={}
    for line in data.decode().splitlines():
        require(':' in line and not line[:1].isspace(),'unsupported control field')
        key,value=line.split(':',1); require(key not in out,'duplicate control field'); out[key]=value.strip()
    return out

def tar_members(raw):
    result={}
    with tarfile.open(fileobj=io.BytesIO(raw)) as tar:
        for member in tar:
            path=pathlib.PurePosixPath(member.name)
            require(not path.is_absolute() and '..' not in path.parts,'unsafe tar path')
            name=str(path)
            require(name not in result,'duplicate tar path')
            require(member.isdir() or member.isfile(),'unexpected link/device in package')
            result[name]={'mode':member.mode&0o777,'uid':member.uid,'gid':member.gid,'uname':member.uname,'gname':member.gname,'directory':member.isdir(),'data':tar.extractfile(member).read() if member.isfile() else b''}
    return result


def verify(deb,scheme,source,version,built=None):
    architecture='iphoneos-arm64e' if scheme=='roothide' else 'iphoneos-arm64'
    require(deb.is_file() and deb.stat().st_size<=16*1024*1024,'invalid DEB path/size')
    meta=fields(command(['dpkg-deb','-f',str(deb)])); expected=fields((source/'control').read_bytes())
    require(meta['Package']=='com.huami.dyyy' and meta['Version']==version and meta['Architecture']==architecture,'wrong package/version/architecture')
    for key,value in expected.items():
        if key not in ('Version','Architecture'): require(meta.get(key)==value,'source control differs: '+key)
    require(set(meta)==set(expected)|{'Installed-Size'},'unexpected package metadata')
    control=tar_members(command(['dpkg-deb','--ctrl-tarfile',str(deb)]))
    controls={k:v for k,v in control.items() if not v['directory']}
    require(set(controls)=={'control'},'unexpected maintainer script/metadata; no source maintainer contract')
    require(controls['control']['mode']==0o644,'wrong control mode')
    payload=tar_members(command(['dpkg-deb','--fsys-tarfile',str(deb)]))
    prefix='var/jb/' if scheme=='rootless' else ''
    stem=prefix+'Library/MobileSubstrate/DynamicLibraries/'
    expected_files={stem+'DYYY.dylib',stem+'DYYY.plist'}
    files={k:v for k,v in payload.items() if not v['directory']}
    require(set(files)==expected_files,'unexpected package payload')
    allowed_dirs={'.'}
    for name in expected_files:
        p=pathlib.PurePosixPath(name)
        allowed_dirs.update(str(parent) for parent in p.parents)
    require({k for k,v in payload.items() if v['directory']}==allowed_dirs,'unexpected package directories')
    require(all(v['mode']==0o755 for v in payload.values() if v['directory']),'directory modes not 0755')
    library=files[stem+'DYYY.dylib']; filtering=files[stem+'DYYY.plist']
    require(library['mode']==0o755 and filtering['mode']==0o644,'wrong dylib/filter modes')
    # Theos converts this exact legacy OpenStep source into bplist; compare its anchored meaning.
    import plistlib
    require(sha((source/'DYYY.plist').read_bytes())=='87307ef833b4039be90b49f9198e8d2e93b417f6a5f315a8ac8d4689cc26c2b6','filter source differs from approved fixed input')
    require(plistlib.loads(filtering['data'])=={'Filter':{'Bundles':['com.ss.iphone.ugc.Aweme','com.ss.iphone.ugc.aweme.lite']}},'filter meaning not source-identical')
    image=verify_dual(library['data'])
    install='@loader_path/.jbroot/Library/MobileSubstrate/DynamicLibraries/DYYY.dylib' if scheme=='roothide' else '@rpath/DYYY.dylib'
    for item in image['slices']:
        require(item['install_name']==install,'wrong scheme-specific install name')
        require(item['minimum_os']=='14.0.0','deployment minimum changed from approved source')
        require(item['signature']['xml_entitlements'] is None,'unexpected entitlements')
        require(all(x.startswith('/System/Library/') or x in ('/usr/lib/libobjc.A.dylib','/usr/lib/libc++.1.dylib','/usr/lib/libSystem.B.dylib') for x in item['load_targets']),'unexpected dependency target')
    if built is not None: require(built.read_bytes()==library['data'],'built-dylib != DEB payload')
    owner_warning=[k for k,v in payload.items() if (v['uid'],v['gid'])!=(0,0)]
    source_files=sorted(p for p in source.iterdir() if p.is_file()); require(len(source_files)==83,'complete83 source required')
    result={'status':'PASS','scheme':scheme,'package':meta,'deb_sha256':sha(deb.read_bytes()),'deb_bytes':deb.stat().st_size,'payload_files':{k:{'sha256':sha(v['data']),'bytes':len(v['data']),'mode':v['mode'],'uid':v['uid'],'gid':v['gid'],'uname':v['uname'],'gname':v['gname']} for k,v in files.items()},'maintainer_scripts':[],'control_files':['control'],'image':image,'source_files':83,'source_sha256':{p.name:sha(p.read_bytes()) for p in source_files},'numeric_owner_warning':owner_warning,'not_verified':['Apple trust/special slots/resources','RootHide/TrollFools loading','feature operation','power/temperature'],'product_files_modified':False}
    return result,library['data']


def collect_symbols(source,out,result):
    roots=sorted(p for p in (source/'.theos').rglob('DYYY.dylib.dSYM') if p.is_dir())
    found=[]
    for index,root in enumerate(roots):
        text=command(['xcrun','dwarfdump','--uuid',str(root)]).decode()
        uuids={re.sub('-','',x).lower() for x in re.findall(r'UUID: ([0-9A-Fa-f-]+)',text)}
        expected={x['uuid'] for x in result['image']['slices']}
        require(uuids and uuids<=expected,'dSYM UUID not candidate dylib')
        name='DYYY-symbols-'+str(index)+'.zip'
        with zipfile.ZipFile(out/name,'w',zipfile.ZIP_DEFLATED) as z:
            for p in sorted(root.rglob('*')):
                if p.is_file(): z.write(p,str(p.relative_to(root.parent)))
        found.append({'file':name,'sha256':sha((out/name).read_bytes()),'uuids':sorted(uuids)})
    result['dsym']=found
    result['dsym_state']='COLLECTED_UUID_MATCHED' if found else 'NOT_GENERATED_OR_NOT_FOUND_NO_DSYM_CLAIM'

if __name__=='__main__':
    p=argparse.ArgumentParser(); p.add_argument('--deb',required=True); p.add_argument('--scheme',required=True,choices=('rootless','roothide')); p.add_argument('--source',required=True); p.add_argument('--version',default='2.3-1+niubi41.1.2'); p.add_argument('--built-dylib'); p.add_argument('--output',required=True); p.add_argument('--collect',action='store_true'); args=p.parse_args()
    try:
        source=pathlib.Path(args.source); deb=pathlib.Path(args.deb); out=pathlib.Path(args.output); out.mkdir(parents=True,exist_ok=True)
        result,library=verify(deb,args.scheme,source,args.version,pathlib.Path(args.built_dylib) if args.built_dylib else None)
        (out/'PACKAGE-VERIFY.json').write_text(json.dumps(result,indent=2)+'\n')
        if args.collect:
            (out/'DYYY.dylib').write_bytes(library); os.chmod(out/'DYYY.dylib',0o755); shutil.copy2(deb,out/deb.name)
            collect_symbols(source,out,result)
            (out/'PACKAGE-VERIFY.json').write_text(json.dumps(result,indent=2)+'\n')
            names=sorted(p.name for p in out.iterdir() if p.is_file() and p.name!='SHA256SUMS')
            (out/'SHA256SUMS').write_text(''.join(sha((out/name).read_bytes())+'  '+name+'\n' for name in names))
        print('PACKAGE_STATIC_PASS',args.scheme,result['deb_sha256'],flush=True)
    except ValueError as error:
        print('PACKAGE_VERIFY_FAIL: '+str(error),file=os.sys.stderr); raise SystemExit(1)
