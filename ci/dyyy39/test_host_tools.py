"""Offline unit tests. Never executes downloaded Mac tools or any compiler."""
import ast,contextlib,copy,io,json,os,pathlib,struct,sys,tarfile,tempfile,unittest
import urllib.error,urllib.request,subprocess
from unittest.mock import patch
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parent))
import prepare_host_tools as m
HERE=pathlib.Path(__file__).resolve().parent
class HostTools(unittest.TestCase):
    def test_lock_is_exact(self):
        lock=m.load_lock();self.assertEqual(len(lock['bottles']),4)
        self.assertEqual([r['name'] for r in lock['bottles']],list(m.OUTPUTS))
        self.assertEqual(lock['system_tar_version'],'1.35')
    def test_changed_lock_is_refused(self):
        lock=m.load_lock()
        for key,value in [('host','linux'),('schema',2),('system_tar','/tmp/tar')]:
            bad=copy.deepcopy(lock);bad[key]=value
            with self.subTest(key=key),self.assertRaises(m.Refused):m.validate_lock(bad)
        for key,value in [('url','https://example.invalid/dpkg.tar.gz'),('member','../dpkg-deb'),('output','../../bin/tool'),('sha256','a'*63),('bytes',True)]:
            bad=copy.deepcopy(lock);bad['bottles'][0][key]=value
            with self.subTest(key=key),self.assertRaises(m.Refused):m.validate_lock(bad)
    def test_redirect_hosts(self):
        for u in ['https://pkg-containers.githubusercontent.com/blob','https://abc.blob.core.windows.net/a','https://ghcr.io/a']:
            self.assertTrue(m.redirect_allowed(u))
        for u in ['http://ghcr.io/a','https://ghcr.io.evil/a','https://user:pw@ghcr.io/a','https://evil.invalid/a','https://ghcr.io:444/a','file:///tmp/a']:
            self.assertFalse(m.redirect_allowed(u),u)
    def test_redirect_strips_auth(self):
        seen=[]
        class Opener:
            def open(self,req,timeout):
                seen.append(req)
                if len(seen)==1:raise urllib.error.HTTPError(req.full_url,302,'redirect',{'Location':'https://pkg-containers.githubusercontent.com/b'},None)
                return io.BytesIO(b'ok')
        with m.public_response('https://ghcr.io/blob','fake-test-token',Opener()) as r:self.assertEqual(r.read(),b'ok')
        self.assertEqual(seen[0].get_header('Authorization'),'Bearer fake-test-token')
        self.assertIsNone(seen[1].get_header('Authorization'))
    def test_forbidden_redirect_never_followed(self):
        class Opener:
            calls=0
            def open(self,req,timeout):
                self.calls+=1
                raise urllib.error.HTTPError(req.full_url,302,'redirect',{'Location':'https://attacker.invalid/b'},None)
        obj=Opener()
        with self.assertRaisesRegex(m.Refused,'redirect-host'):m.public_response('https://ghcr.io/a','fake',obj)
        self.assertEqual(obj.calls,1)
    def test_archive_members_are_not_extracted(self):
        def archive(name,link=False,twice=False):
            b=io.BytesIO()
            with tarfile.open(fileobj=b,mode='w:gz') as t:
                for _ in range(2 if twice else 1):
                    a=tarfile.TarInfo(name);a.size=3;a.mode=0o755
                    if link:a.type=tarfile.SYMTYPE;a.linkname='/tmp/outside';a.size=0
                    t.addfile(a,None if link else io.BytesIO(b'abc'))
            return b.getvalue()
        with tempfile.TemporaryDirectory() as td:
            p=pathlib.Path(td)/'a.tar.gz'
            for name,link,twice,ok in [('pkg/bin/tool',False,False,True),('../tool',False,False,False),('pkg/bin/tool',True,False,False),('pkg/bin/tool',False,True,False)]:
                raw=archive(name,link,twice);p.write_bytes(raw)
                row={'bytes':len(raw),'sha256':m.sha(raw),'member':'pkg/bin/tool','member_bytes':3,'member_sha256':m.sha(b'abc')}
                if ok:self.assertEqual(m.bottle_member(p,row),b'abc')
                else:
                    with self.assertRaises(m.Refused):m.bottle_member(p,row)
                self.assertEqual(sorted(x.name for x in p.parent.iterdir()),['a.tar.gz'])
            p.write_bytes(b'changed')
            with self.assertRaisesRegex(m.Refused,'archive-digest'):m.bottle_member(p,row)
    def test_non_mac_refuses_before_network_or_write(self):
        with patch.object(m.sys,'platform','linux'),patch.object(m,'public_response') as net,patch.object(m.pathlib.Path,'mkdir') as mkdir:
            with self.assertRaisesRegex(m.Refused,'requires-intel-macos'):m.install()
            net.assert_not_called();mkdir.assert_not_called()
    def test_restricted_or_wrong_arch_image_refused(self):
        # Header-only invalid images must not be accepted as a locked Mac binary.
        for b in [b'',b'\x7fELF'+b'\0'*60,struct.pack('<8I',0xfeedfacf,0x100000c,0,2,1,8,0,0)+struct.pack('<2I',1,8),struct.pack('<8I',0xfeedfacf,0x1000007,0,2,1,8,0x80000,0)+struct.pack('<2I',1,8)]:
            with self.assertRaises(m.Refused):m.macho_info(b)
    def test_launcher_preserves_arguments_and_scopes_libraries(self):
        base=pathlib.Path('/tmp/minis tool-test')
        code=m.launcher(base).decode().split('\n',1)[1]
        for audit in [None,'1']:
            env={'KEEP':'test-value','DYLD_INSERT_LIBRARIES':'/untrusted.dylib','DYLD_FRAMEWORK_PATH':'/untrusted'}
            if audit:env['DYYY_HOST_TOOLS_AUDIT']=audit
            with patch.dict(os.environ,env,clear=True),patch.object(sys,'argv',['wrapper','-f','a file.deb','Package']),patch.object(os,'execve') as run:
                before=dict(os.environ);exec(compile(code,'launcher','exec'),{})
                self.assertEqual(dict(os.environ),before)
                exe,argv,e=run.call_args.args
                self.assertEqual(exe,str(base/'bin/dpkg-deb'));self.assertEqual(argv,[exe,'-f','a file.deb','Package'])
                self.assertEqual(e['DYLD_LIBRARY_PATH'],str(base/'lib'))
                self.assertNotIn('DYLD_INSERT_LIBRARIES',e);self.assertNotIn('DYLD_FRAMEWORK_PATH',e)
                self.assertEqual(e.get('DYLD_PRINT_LIBRARIES'),'1' if audit else None)
                self.assertNotIn('DYYY_HOST_TOOLS_AUDIT',e)
    def test_loader_audit_requires_all_local_libraries(self):
        root=pathlib.Path('/tmp/toolset');leaves=['liblzma.5.dylib','libmd.0.dylib','libintl.8.dylib']
        good=''.join('dyld[123]: <UUID> '+str(root/'lib'/n)+'\n' for n in leaves)
        for text,ok in [(good,True),(good.replace(str(root),'/usr/local/lib'),False),(good.splitlines()[0],False),(good+good.splitlines()[0]+'\n',False)]:
            fake=subprocess.CompletedProcess([],0,b'version',text.encode())
            with patch.object(m.subprocess,'run',return_value=fake):
                if ok:self.assertEqual(set(m.audit_loaded(root/'wrapper',root)),set(leaves))
                else:
                    with self.assertRaises(m.Refused):m.audit_loaded(root/'wrapper',root)
    def test_no_silent_tool_failure(self):
        with patch.object(m.subprocess,'run',return_value=subprocess.CompletedProcess([],1,b'',b'failure')):
            with self.assertRaises(m.Refused):m.command(['/not-used'])
        with patch.object(m.subprocess,'run',side_effect=subprocess.TimeoutExpired('test',1)):
            with self.assertRaises(m.Refused):m.command(['/not-used'])
    def test_download_integrity_and_partial_cleanup(self):
        for data,expect in [(b'abc',True),(b'ab',False),(b'abcd',False),(b'xyz',False)]:
            with self.subTest(data=data),tempfile.TemporaryDirectory() as td:
                root=pathlib.Path(td);row={'name':'dpkg','url':'https://ghcr.io/blob','bytes':3,'sha256':m.sha(b'abc')}
                with patch.object(m,'public_response',side_effect=[io.BytesIO(b'{"token":"fake-public-test"}'),io.BytesIO(data)]):
                    if expect:
                        self.assertEqual(m.fetch_bottle(row,root).read_bytes(),b'abc')
                    else:
                        with self.assertRaises(m.Refused):m.fetch_bottle(row,root)
                        self.assertEqual(list(root.iterdir()),[])
    def test_install_failure_never_reaches_path_publication(self):
        for fail in ['system_tar','fetch_bottle','bottle_member','dependency_closure','audit_loaded','synthetic_probe',None]:
            with self.subTest(fail=fail),tempfile.TemporaryDirectory() as td,contextlib.ExitStack() as stack:
                root=pathlib.Path(td);out=root/'tools';ev=root/'evidence';path=root/'path';path.write_text('existing\n')
                stack.enter_context(patch.object(m,'runtime_context',return_value=(out,ev,path)))
                funcs={'system_tar':{'version':'test-only'},'fetch_bottle':root/'unused','bottle_member':b'test-only-not-executable',
                       'dependency_closure':None,'audit_loaded':{'mock':'not-Mac'},'synthetic_probe':{'status':'MOCK_NOT_MAC'}}
                for name,value in funcs.items():
                    stack.enter_context(patch.object(m,name,side_effect=m.Refused('test-'+name) if name==fail else None,return_value=value))
                if fail:
                    with self.assertRaisesRegex(m.Refused,'test-'+fail):m.install()
                    self.assertEqual(path.read_text(),'existing\n')
                    self.assertEqual(json.loads((ev/'RESULT.json').read_text())['status'],'FAILED_STOP')
                else:
                    with patch('builtins.print'):m.install()
                    self.assertEqual(path.read_text(),'existing\n'+str(out/'wrappers')+'\n')
                    self.assertEqual(json.loads((ev/'RESULT.json').read_text())['status'],'PINNED_MACOS_HOST_DPKG_READY')
    def test_macho_restriction_is_a_segment_not_setuid_flag(self):
        build=struct.pack('<6I',0x32,24,1,14<<16,15<<16,0)
        header=lambda count,size,flags:struct.pack('<8I',0xfeedfacf,0x1000007,0,2,count,size,flags,0)
        self.assertEqual(m.macho_info(header(1,24,0x80000)+build)['platform'],[['0x32',[1,14<<16]]])
        segment=struct.pack('<II16s4Q4I',0x19,72,b'__RESTRICT',0,0,0,0,0,0,0,0)
        with self.assertRaisesRegex(m.Refused,'macho-restricted'):m.macho_info(header(2,96,0)+segment+build)
    def test_real_macos_context_rejects_wrong_run_or_stale_paths(self):
        with tempfile.TemporaryDirectory() as td:
            root=pathlib.Path(td);workspace=HERE.parents[1].resolve();path=root/'path';path.touch();python=root/'python3';python.touch()
            bind=json.loads((HERE/'BINDING.json').read_bytes())
            env={'GITHUB_ACTIONS':'true','GITHUB_REPOSITORY':'HGFdel-dav/theos-ci','GITHUB_EVENT_NAME':'push','GITHUB_RUN_ATTEMPT':'1',
                 'GITHUB_REF':'refs/heads/'+bind['config_branch'],'GITHUB_WORKSPACE':str(workspace),'RUNNER_TEMP':td,'GITHUB_PATH':str(path)}
            with patch.object(m.sys,'platform','darwin'),patch.object(m.platform,'machine',return_value='x86_64'),patch.object(m.sys,'executable',str(python)),patch.dict(os.environ,env,clear=True):
                # Do not require a real repository test-evidence directory in this isolated mock.
                evidence=workspace/'test-evidence/host-tools'
                self.assertFalse(evidence.exists())
                self.assertEqual(m.runtime_context()[0],root.resolve()/'dyyy39-host-tools')
                for key,value in [('GITHUB_RUN_ATTEMPT','2'),('GITHUB_EVENT_NAME','workflow_dispatch'),('GITHUB_REF','refs/heads/main'),('GITHUB_REPOSITORY','other/repo')]:
                    with patch.dict(os.environ,{key:value}),self.assertRaises(m.Refused):m.runtime_context()
                (root/'dyyy39-host-tools').mkdir()
                with self.assertRaisesRegex(m.Refused,'stale-output'):m.runtime_context()
    def test_temp_directory_alias_runs_exact_context_and_stale_checks(self):
        # Reproduce macOS /var -> /private/var without depending on host aliases.
        # Run the previously failing test unchanged except for its temp-directory spelling.
        with tempfile.TemporaryDirectory(prefix='host-tools-path-alias-') as td:
            root=pathlib.Path(td).resolve();real=root/'real';real.mkdir()
            alias=root/'alias';alias.symlink_to(real,target_is_directory=True)
            two_hop=root/'two-hop';two_hop.symlink_to(alias,target_is_directory=True)
            for spelling in (alias,two_hop):
                with self.subTest(alias=spelling.name):
                    self.assertTrue(spelling.is_symlink())
                    self.assertNotEqual(spelling,real)
                    self.assertTrue(spelling.samefile(real))
                    self.assertEqual(spelling.resolve(),real)
                    with patch.object(tempfile,'TemporaryDirectory',return_value=contextlib.nullcontext(str(spelling))):
                        self.test_real_macos_context_rejects_wrong_run_or_stale_paths()
                    # The reused test also creates the stale directory and requires its rejection.
                    stale=real/'dyyy39-host-tools'
                    self.assertTrue(stale.is_dir());stale.rmdir()
    def test_modules_parse_without_compiler(self):
        for name in ['prepare_host_tools.py','test_host_tools.py']:ast.parse((HERE/name).read_text())
if __name__=='__main__':unittest.main(verbosity=2)
