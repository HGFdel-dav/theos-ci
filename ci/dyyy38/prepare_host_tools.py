"""Pinned host dpkg-deb only. No Homebrew mutation, compilation or iOS execution.
Production entry requires the exact GitHub Intel macOS context. Pure helpers also
support offline inspection/tests on Linux; that is never a Mac execution proof.
"""
import argparse,hashlib,io,json,os,pathlib,platform,re,shlex,stat,struct,subprocess
import sys,tarfile,tempfile,time,urllib.error,urllib.parse,urllib.request
HERE=pathlib.Path(__file__).resolve().parent
LOCK_SHA='ec7e985fb8af8acd28decc4facf730283f1316d3573affe1e414e900e0f2fbab'
FORMULA_COMMIT='44d2d53a83b639038c1806cc50f3b5cef2c5ac4a'
OUTPUTS={'dpkg':('1.23.7','libexec/bin/dpkg-deb','bin/dpkg-deb'),
         'libmd':('1.2.0','lib/libmd.0.dylib','lib/libmd.0.dylib'),
         'xz':('5.8.3','lib/liblzma.5.dylib','lib/liblzma.5.dylib'),
         'gettext':('1.0','lib/libintl.8.dylib','lib/libintl.8.dylib')}
DYLD_KEYS=('DYLD_LIBRARY_PATH','DYLD_FALLBACK_LIBRARY_PATH','DYLD_VERSIONED_LIBRARY_PATH',
           'DYLD_INSERT_LIBRARIES','DYLD_FRAMEWORK_PATH','DYLD_FALLBACK_FRAMEWORK_PATH',
           'DYLD_VERSIONED_FRAMEWORK_PATH','DYLD_ROOT_PATH','DYLD_IMAGE_SUFFIX')
class Refused(ValueError):pass
def need(ok,code):
    if not ok:raise Refused(code)
def sha(b):return hashlib.sha256(b).hexdigest()
def load_lock():
    raw=(HERE/'host-tools.lock.json').read_bytes()
    need(sha(raw)==LOCK_SHA,'lock-digest')
    data=json.loads(raw);validate_lock(data);return data

def validate_lock(lock):
    need(lock['schema']==1 and lock['formula_commit']==FORMULA_COMMIT,'lock-schema')
    need(lock['host']=='macos-15-intel' and lock['system_tar']=='/usr/local/opt/gnu-tar/bin/gtar' and lock['system_tar_version']=='1.35','lock-host')
    need([r['name'] for r in lock['bottles']]==list(OUTPUTS),'lock-inventory')
    for r in lock['bottles']:
        name=r['name'];ver,member,out=OUTPUTS[name]
        need(r['version']==ver and r['member']==name+'/'+ver+'/'+member and r['output']==out,'lock-member')
        need(r['target']=='sonoma-x86_64','lock-target')
        for key in ['sha256','member_sha256','formula_sha256']:
            need(re.fullmatch('[a-f0-9]{64}',r[key]) is not None,'lock-checksum')
        need(r['url']=='https://ghcr.io/v2/homebrew/core/'+name+'/blobs/sha256:'+r['sha256'],'lock-url')
        need(r['formula_url'].startswith('https://raw.githubusercontent.com/Homebrew/homebrew-core/'+FORMULA_COMMIT+'/Formula/'),'lock-provenance')
        need(type(r['bytes']) is int and 0<r['bytes']<=16*1024*1024,'lock-size')
        need(type(r['member_bytes']) is int and 0<r['member_bytes']<=8*1024*1024,'lock-member-size')

class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self,*args):return None

def redirect_allowed(url):
    p=urllib.parse.urlsplit(url)
    return (p.scheme=='https' and not p.username and not p.password and p.port in (None,443) and
            p.hostname is not None and (p.hostname=='ghcr.io' or p.hostname=='pkg-containers.githubusercontent.com' or
            p.hostname.endswith('.blob.core.windows.net') or p.hostname.endswith('.pkg-containers.githubusercontent.com')))

def public_response(url,token=None,opener=None):
    """Never forward credentials to a CDN or expose signed redirect URLs."""
    opener=opener or urllib.request.build_opener(NoRedirect)
    for hop in range(3):
        req=urllib.request.Request(url,headers={'User-Agent':'Minis-pinned-host-tools'})
        if token:
            need(urllib.parse.urlsplit(url).hostname=='ghcr.io','credential-host')
            req.add_unredirected_header('Authorization','Bearer '+token)
        try:return opener.open(req,timeout=35)
        except urllib.error.HTTPError as e:
            need(e.code in (301,302,303,307,308) and hop<2,'http-failed')
            url=e.headers.get('Location','');need(redirect_allowed(url),'redirect-host');token=None
        except OSError:raise Refused('network-failed') from None
    raise Refused('redirect-limit')

def fetch_bottle(row,downloads):
    path=downloads/(row['name']+'.tar.gz');partial=downloads/(row['name']+'.partial')
    need(not path.exists() and not partial.exists(),'download-exists')
    # This is an anonymous, short-lived public package read token, not a user secret.
    auth_url='https://ghcr.io/token?service=ghcr.io&scope=repository:homebrew/core/'+row['name']+':pull'
    with public_response(auth_url) as r:
        raw=r.read(32769);need(len(raw)<=32768,'auth-size');token=json.loads(raw).get('token')
    need(isinstance(token,str) and 0<len(token)<16000,'public-auth')
    h=hashlib.sha256();size=0;deadline=time.monotonic()+120
    try:
        with public_response(row['url'],token) as r,partial.open('xb') as f:
            while True:
                need(time.monotonic()<=deadline,'download-deadline')
                chunk=r.read(65536)
                if not chunk:break
                size+=len(chunk);need(size<=row['bytes'],'download-oversize');h.update(chunk);f.write(chunk)
        need(size==row['bytes'] and h.hexdigest()==row['sha256'],'download-digest')
        partial.rename(path)
    except BaseException:
        partial.unlink(missing_ok=True);raise
    return path

def bottle_member(path,row):
    b=path.read_bytes();need(len(b)==row['bytes'] and sha(b)==row['sha256'],'archive-digest')
    result=None;total=0;count=0
    with tarfile.open(fileobj=io.BytesIO(b),mode='r:gz') as tar:
        for item in tar:
            count+=1;total+=max(item.size,0)
            need(count<=30000 and total<=192*1024*1024,'archive-limit')
            n=pathlib.PurePosixPath(item.name)
            need(not n.is_absolute() and '..' not in n.parts and '\\' not in item.name,'archive-path')
            if item.name!=row['member']:continue
            need(result is None and item.isfile() and not item.islnk() and not item.issym(),'member-type')
            need(item.size==row['member_bytes'],'member-size');result=tar.extractfile(item).read()
    need(result is not None and sha(result)==row['member_sha256'],'member-digest')
    return result

def macho_info(b):
    need(len(b)>=32 and b[:4]==b'\xcf\xfa\xed\xfe','macho-header')
    _,cpu,sub,kind,count,length,flags,_=struct.unpack_from('<8I',b)
    need(cpu==0x1000007 and kind in (2,6) and 0<count<1000 and length<=len(b)-32,'macho-arch')
    # MH_SETUID_SAFE (0x80000) is not a loader restriction. Reject the actual
    # __RESTRICT segment instead; locked inputs are unsigned and never patched.
    out={'cpu':hex(cpu),'kind':kind,'libraries':[],'rpaths':[],'platform':[]};pos=32
    for _ in range(count):
        need(pos+8<=32+length,'macho-command')
        cmd,size=struct.unpack_from('<II',b,pos)
        need(size>=8 and size%4==0 and pos+size<=32+length,'macho-command')
        if cmd in (12,13,0x80000018,0x8000001f,0x80000023,0x8000001c):
            need(size>=12,'macho-string');offset=struct.unpack_from('<I',b,pos+8)[0]
            need(12<=offset<size and b'\0' in b[pos+offset:pos+size],'macho-string')
            value=b[pos+offset:pos+size].split(b'\0')[0].decode('ascii')
            if cmd==0x8000001c:out['rpaths'].append(value)
            else:out['libraries'].append([hex(cmd),value])
        if cmd in (0x24,0x32):
            need(size>=16,'macho-platform');out['platform'].append([hex(cmd),list(struct.unpack_from('<II',b,pos+8))])
        need(cmd!=0x1d,'unexpected-signature')
        if cmd==0x19:
            need(size>=72,'macho-segment')
            need(b[pos+8:pos+24].split(b'\0')[0]!=b'__RESTRICT','macho-restricted')
        pos+=size
    need(pos==32+length and out['platform']==[['0x32',[1,14<<16]]],'macho-platform')
    return out

def dependency_closure(lock,selected):
    names={pathlib.PurePosixPath(r['output']).name for r in lock['bottles'] if r['output'].startswith('lib/')}
    need(len(names)==3,'library-inventory')
    for row in lock['bottles']:
        b=selected[row['name']];need(sha(b)==row['member_sha256'],'extracted-digest')
        info=macho_info(b);need(info==row['macho'],'macho-lock')
        for cmd,name in info['libraries']:
            need(cmd in ('0xc','0xd'),'unexpected-dylib-command')
            if cmd=='0xd':continue
            if name.startswith(('/usr/lib/','/System/Library/Frameworks/')):continue
            need(name.startswith('@@HOMEBREW_PREFIX@@/opt/') and pathlib.PurePosixPath(name).name in names,'library-closure')
        need(not info['rpaths'],'unexpected-rpath')
    # dpkg-deb's external GNU tar path is fixed by its upstream formula.
    need(b'/usr/local/opt/gnu-tar/bin/gtar\0' in selected['dpkg'],'gtar-binding')

def launcher(output):
    binary=str(output/'bin/dpkg-deb');lib=str(output/'lib')
    # Set the dyld search path in a non-SIP Python process immediately before exec.
    # Only these three known libraries are visible; nothing is exported globally.
    return ('#!'+sys.executable+'\n'
            'import os,sys\n'
            'e={k:v for k,v in os.environ.items() if not k.startswith("DYLD_")}\n'
            'e["DYLD_LIBRARY_PATH"]='+repr(lib)+'\n'
            'if e.pop("DYYY_HOST_TOOLS_AUDIT",None)=="1": e["DYLD_PRINT_LIBRARIES"]="1"\n'
            'e["LC_ALL"]="C"\n'
            'e["DPKG_COLORS"]="never"\n'
            'os.execve('+repr(binary)+',['+repr(binary)+',*sys.argv[1:]],e)\n').encode()

def command(args,**kwargs):
    try:r=subprocess.run([str(a) for a in args],stdout=subprocess.PIPE,stderr=subprocess.PIPE,timeout=35,**kwargs)
    except (OSError,subprocess.TimeoutExpired):raise Refused('tool-not-executable') from None
    need(r.returncode==0,'tool-command-failed')
    need(len(r.stdout)<=4*1024*1024 and len(r.stderr)<=65536,'tool-output-limit')
    return r.stdout

def synthetic_probe(executable):
    """Real dpkg-deb checks on a tiny host fixture, not an iOS build or install."""
    control=b'Package: minis-host-tools-probe\nVersion: 1.0\nArchitecture: all\nMaintainer: CI\nDescription: fixed host unpacking fixture\n\n'
    payload=b'minis-host-dpkg-probe\n'
    def tar_bytes(name,data):
        out=io.BytesIO()
        with tarfile.open(fileobj=out,mode='w') as tar:
            info=tarfile.TarInfo(name);info.size=len(data);info.mode=0o644;info.uid=0;info.gid=0;info.mtime=0
            tar.addfile(info,io.BytesIO(data))
        return out.getvalue()
    def ar(parts):
        result=b'!<arch>\n'
        for name,data in parts:
            result+=(name+'/').ljust(16).encode()+b'0'.ljust(12)+b'0'.ljust(6)+b'0'.ljust(6)+b'100644'.ljust(8)+str(len(data)).ljust(10).encode()+b'`\n'+data
            if len(data)%2:result+=b'\n'
        return result
    import gzip
    with tempfile.TemporaryDirectory(prefix='dpkg-probe-') as tmp:
        root=pathlib.Path(tmp);deb=root/'probe.deb';ctar=tar_bytes('control',control);ptar=tar_bytes('probe.txt',payload)
        deb.write_bytes(ar([('debian-binary',b'2.0\n'),('control.tar.gz',gzip.compress(ctar,mtime=0)),('data.tar.gz',gzip.compress(ptar,mtime=0))]))
        need(command([executable,'--version']).startswith(b'Debian') and b'1.23.7' in command([executable,'--version']),'dpkg-version')
        need(command([executable,'-f',deb,'Package']).strip()==b'minis-host-tools-probe','probe-field')
        need(command([executable,'--ctrl-tarfile',deb])==ctar,'probe-control')
        need(command([executable,'--fsys-tarfile',deb])==ptar,'probe-payload')
        command([executable,'-I',deb]);command([executable,'-c',deb])
        extracted=root/'control';command([executable,'-e',deb,extracted])
        need((extracted/'control').read_bytes()==control,'probe-extract')
    return {'status':'REAL_DPKG_DEB_HOST_PROBE_PASS','checks':['version','field','control-tar','payload-tar','info','contents','control-extract']}

def runtime_context():
    need(sys.platform=='darwin' and platform.machine()=='x86_64','requires-intel-macos')
    binding=json.loads((HERE/'BINDING.json').read_bytes())
    for key,value in [('GITHUB_ACTIONS','true'),('GITHUB_REPOSITORY','HGFdel-dav/theos-ci'),
                      ('GITHUB_EVENT_NAME','push'),('GITHUB_RUN_ATTEMPT','1'),
                      ('GITHUB_REF','refs/heads/'+binding['config_branch'])]:
        need(os.environ.get(key)==value,'context-'+key)
    workspace=pathlib.Path(os.environ.get('GITHUB_WORKSPACE',''))
    temp=pathlib.Path(os.environ.get('RUNNER_TEMP',''))
    github_path=pathlib.Path(os.environ.get('GITHUB_PATH',''))
    need(workspace.is_absolute() and workspace.resolve()==HERE.parents[1].resolve(),'workspace')
    need(temp.is_absolute() and temp.is_dir() and '\n' not in str(temp) and '\r' not in str(temp),'runner-temp')
    need(github_path.is_absolute() and github_path.is_file() and not github_path.is_symlink(),'github-path')
    python=pathlib.Path(sys.executable)
    need(python.is_absolute() and python.is_file() and len(sys.executable.encode())<=120 and
         not any(c.isspace() for c in sys.executable) and
         not str(python.resolve()).startswith(('/usr/bin/','/System/','/Library/Apple/')),'non-system-python')
    output=temp.resolve()/'dyyy38-host-tools'
    evidence=workspace/'test-evidence/host-tools'
    need(not output.exists() and not output.is_symlink() and not evidence.exists() and not evidence.is_symlink(),'stale-output')
    return output,evidence,github_path

def audit_loaded(executable,output):
    env={k:v for k,v in os.environ.items() if not k.startswith('DYLD_')}
    env['DYYY_HOST_TOOLS_AUDIT']='1'
    try:r=subprocess.run([str(executable),'--version'],env=env,stdout=subprocess.PIPE,stderr=subprocess.PIPE,timeout=25)
    except (OSError,subprocess.TimeoutExpired):raise Refused('loader-audit-failed') from None
    need(r.returncode==0 and len(r.stderr)<=131072,'loader-audit-failed')
    text=r.stderr.decode('utf-8',errors='strict');loaded={}
    for leaf in ['liblzma.5.dylib','libmd.0.dylib','libintl.8.dylib']:
        lines=[l for l in text.splitlines() if l.endswith('/'+leaf)]
        expected=str(output/'lib'/leaf)
        need(len(lines)==1 and lines[0].endswith(' '+expected),'loader-closure')
        loaded[leaf]=expected
    return loaded

def system_tar(lock):
    tar=pathlib.Path(lock['system_tar'])
    need(tar.is_file() and os.access(tar,os.X_OK),'missing-system-gnu-tar')
    tar_real=tar.resolve();need(str(tar_real).startswith('/usr/local/Cellar/gnu-tar/'),'gnu-tar-origin')
    version=command([tar,'--version']).decode('utf-8')
    need(version.splitlines()[0]=='tar (GNU tar) '+lock['system_tar_version'],'gnu-tar-version')
    return {'path':str(tar_real),'version':version.splitlines()[0],'sha256':sha(tar_real.read_bytes())}

def install():
    output,evidence,github_path=runtime_context();lock=load_lock()
    evidence.mkdir(parents=True,exist_ok=False)
    record={'status':'INCOMPLETE','lock_sha256':LOCK_SHA,'bottles':[],'installed_in_runner_temp':True,
            'homebrew_modified':False,'compiled':False,'ios_executed':False}
    def report():
        (evidence/'RESULT.json').write_text(json.dumps(record,sort_keys=True,indent=2)+'\n')
    report()
    try:
        record['system_tar']=system_tar(lock)
        output.mkdir(exist_ok=False);downloads=output/'downloads';downloads.mkdir()
        for n in ['bin','lib','wrappers']:(output/n).mkdir()
        selected={}
        for row in lock['bottles']:
            archive=fetch_bottle(row,downloads);selected[row['name']]=bottle_member(archive,row)
            record['bottles'].append({k:row[k] for k in ['name','version','sha256','member_sha256']});report()
        dependency_closure(lock,selected)
        for row in lock['bottles']:
            p=output/row['output'];p.write_bytes(selected[row['name']]);p.chmod(0o755)
        executable=output/'wrappers/dpkg-deb';executable.write_bytes(launcher(output));executable.chmod(0o755)
        record['loaded_libraries']=audit_loaded(executable,output)
        record['probe']=synthetic_probe(executable)
        # Finish evidence first; publish PATH as the last potentially failing action.
        # It becomes active only for subsequent GitHub steps, never for this run block.
        record.update(status='PINNED_MACOS_HOST_DPKG_READY',stage='publish-path');report()
        print(record['status'],flush=True)
        with github_path.open('a') as f:f.write(str(executable.parent)+'\n')
    except Exception as e:
        record.update(status='FAILED_STOP',reason=str(e) if isinstance(e,Refused) else type(e).__name__)
        report();raise Refused(record['reason']) from None

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.parse_args()
    try:install()
    except Exception as e:
        print('HOST_TOOLS_FAILED '+(str(e) if isinstance(e,Refused) else type(e).__name__),file=sys.stderr)
        return 1
    return 0
if __name__=='__main__':sys.exit(main())
