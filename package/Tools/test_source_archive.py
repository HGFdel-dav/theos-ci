#!/usr/bin/env python3
"""Real temporary Git/ZIP regression; no product commits, network or iOS build."""
import contextlib
import io
import json
import os
from pathlib import Path
import shutil
import stat
import subprocess
import tempfile
import unittest
import zipfile
from unittest.mock import patch
import st_source_archive as a


class SourceArchiveTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='st-source-test-')
        self.base = Path(self.temp.name)
        self.repo = self.base/'repo'; self.repo.mkdir()
        self.git('init','-q')
        self.project = self.repo/'package'; self.project.mkdir()
        for name,data in {'Makefile':b'# fixture\n','control':('Version: '+a.VERSION+'\n').encode(),
                          'Sources/STPaths.h':b'/* fixture, not product */\n',
                          'Tools/run.sh':b'#!/bin/sh\nexit 0\n',
                          'Resources/space \u4e2d\u6587.txt':b'fixture resource\n'}.items():
            p=self.project/name; p.parent.mkdir(parents=True,exist_ok=True); p.write_bytes(data)
        (self.project/'Tools/run.sh').chmod(0o755)
        (self.repo/'outside.txt').write_text('must not ship')
        self.commit()
        self.output = self.base/'Source.zip'

    def tearDown(self):
        self.temp.cleanup()

    def git(self,*args,**kwargs):
        return a.git(self.repo,*args,**kwargs)

    def commit(self):
        # Throwaway fixture history only, without invoking hooks or signing.
        self.git('add','-A')
        tree=self.git('write-tree').decode().strip()
        commit=self.git('-c','user.name=Local fixture','-c','user.email=fixture@invalid',
                        'commit-tree',tree,data=b'archive test fixture\n').decode().strip()
        self.git('update-ref','HEAD',commit)
        return commit

    def test_nested_real_archive_and_explicit_modes(self):
        result=a.create_archive(self.project,self.output)
        self.assertEqual(result['files'],5)
        self.assertEqual(result['commit'],self.git('rev-parse','HEAD').decode().strip())
        self.assertEqual(a.verify_archive(self.output,a.snapshot(self.project)),5)
        with zipfile.ZipFile(self.output) as z:
            self.assertNotIn(a.PREFIX+'outside.txt',z.namelist())
            self.assertEqual(z.getinfo(a.PREFIX+'Tools/run.sh').external_attr>>16,stat.S_IFREG|0o755)
            self.assertEqual(z.getinfo(a.PREFIX+'Makefile').external_attr>>16,stat.S_IFREG|0o644)

    def test_repository_root_project(self):
        for p in list(self.project.iterdir()):shutil.move(str(p),self.repo/p.name)
        self.project.rmdir();self.project=self.repo
        self.commit()
        result=a.create_archive(self.project,self.output)
        self.assertEqual(result['files'],6)
        self.assertEqual(a.verify_archive(self.output,a.snapshot(self.project)),6)

    def test_old_subdirectory_command_reproduces_empty_and_is_rejected(self):
        a.git(self.project,'archive','--format=zip','--prefix='+a.PREFIX,
              '--output='+str(self.output),'HEAD:package')
        with zipfile.ZipFile(self.output) as z:
            self.assertEqual([i.filename for i in z.infolist() if not i.is_dir()],[])
        with self.assertRaisesRegex(ValueError,'empty/missing'):
            a.verify_archive(self.output,a.snapshot(self.project))
        self.output.unlink()
        self.assertEqual(a.create_archive(self.project,self.output)['files'],5)

    def test_zip_corruptions_missing_extra_and_modes_are_rejected(self):
        a.create_archive(self.project,self.output); snap=a.snapshot(self.project)
        with zipfile.ZipFile(self.output) as z:original=[(i,z.read(i)) for i in z.infolist()]
        variants=['empty','directory-only','missing','extra','duplicate','wrong-prefix',
                  'content','size','mode','symlink','traversal','backslash','crc']
        for variant in variants:
            with self.subTest(variant=variant):
                dest=self.base/(variant+'.zip')
                import copy,warnings
                items=copy.deepcopy(original)
                if variant in ('empty','directory-only'):items=[]
                elif variant=='missing':items.pop()
                elif variant=='duplicate':items.append(copy.deepcopy(items[0]))
                elif variant=='extra':
                    i=zipfile.ZipInfo(a.PREFIX+'extra.txt');i.external_attr=(stat.S_IFREG|0o644)<<16;items.append((i,b'extra'))
                else:
                    i,data=items[0]
                    if variant=='wrong-prefix':i.filename='Wrong/'+i.filename
                    elif variant=='content':data=b'X'+data[1:]
                    elif variant=='size':data+=b'x'
                    elif variant=='mode':i.external_attr=(stat.S_IFREG|0o755)<<16
                    elif variant=='symlink':i.external_attr=(stat.S_IFLNK|0o777)<<16
                    elif variant=='traversal':i.filename=a.PREFIX+'../escape'
                    elif variant=='backslash':i.filename=a.PREFIX+'Sources\\bad'
                    items[0]=(i,data)
                with warnings.catch_warnings():
                    warnings.simplefilter('ignore',UserWarning)
                    with zipfile.ZipFile(dest,'w',compression=zipfile.ZIP_STORED) as z:
                        if variant=='directory-only':z.writestr(a.PREFIX,b'')
                        for i,data in items:z.writestr(i,data)
                if variant=='crc':
                    raw=bytearray(dest.read_bytes());at=raw.index(b'PK\x01\x02');raw[at+16]^=1;dest.write_bytes(raw)
                with self.assertRaises((ValueError,zipfile.BadZipFile)):
                    a.verify_archive(dest,snap)

    def test_export_ignore_fails_without_final_output(self):
        (self.project/'.gitattributes').write_text('Sources/STPaths.h export-ignore\n');self.commit()
        with self.assertRaisesRegex(ValueError,'empty/missing'):
            a.create_archive(self.project,self.output)
        self.assertFalse(self.output.exists())
        self.assertEqual(list(self.base.glob('.st-source-*')),[])

    def test_dirty_worktree_and_index_rejected(self):
        path=self.project/'Sources/STPaths.h';old=path.read_bytes()
        path.write_bytes(b'X'+old[1:])
        with self.assertRaises(ValueError):a.create_archive(self.project,self.output)
        self.git('add','package/Sources/STPaths.h')
        path.write_bytes(old)
        with self.assertRaises(ValueError):a.create_archive(self.project,self.output)
        self.assertFalse(self.output.exists())

    def test_deleted_mode_and_symlink_checkout_rejected(self):
        path=self.project/'Tools/run.sh';old=path.read_bytes()
        path.chmod(0o644)
        with self.assertRaises(ValueError):a.snapshot(self.project)
        path.unlink()
        with self.assertRaises((ValueError,FileNotFoundError)):a.snapshot(self.project)
        outside=self.base/'outside';outside.write_bytes(old);outside.chmod(0o755);path.symlink_to(outside)
        with self.assertRaises(ValueError):a.snapshot(self.project)

    def test_untracked_source_refused_build_outputs_excluded(self):
        extra=self.project/'Sources/new.m';extra.write_text('untracked')
        with self.assertRaisesRegex(ValueError,'untracked'):a.snapshot(self.project)
        extra.unlink()
        for name in ['.theos','packages','ci-out']:
            p=self.project/name;p.mkdir();(p/'ignored.bin').write_bytes(b'build output')
        self.assertEqual(a.create_archive(self.project,self.output)['files'],5)

    def test_tracked_forbidden_files_and_nonregular_objects_refused(self):
        for name in ['packages/old.deb','.env','keys/private.pem']:
            with self.subTest(name=name):
                p=self.project/name;p.parent.mkdir(parents=True,exist_ok=True);p.write_text('fixture not secret');self.commit()
                with self.assertRaisesRegex(ValueError,'generated/credential'):a.snapshot(self.project)
                p.unlink();self.commit()
        p=self.project/'link';p.symlink_to('Makefile');self.commit()
        with self.assertRaisesRegex(ValueError,'symlink/submodule'):a.snapshot(self.project)
        p.unlink();self.commit()
        oid=self.git('rev-parse','HEAD').decode().strip()
        self.git('update-index','--add','--cacheinfo','160000,'+oid+',package/submodule')
        tree=self.git('write-tree').decode().strip()
        commit=self.git('-c','user.name=Local fixture','-c','user.email=fixture@invalid',
                        'commit-tree',tree,data=b'submodule fixture\n').decode().strip()
        self.git('update-ref','HEAD',commit)
        with self.assertRaisesRegex(ValueError,'symlink/submodule'):a.snapshot(self.project)

    def test_empty_expected_list_rejected(self):
        with self.assertRaisesRegex(ValueError,'empty expected'):a.verify_archive(self.output,{'entries':{}})

    def test_existing_output_preserved(self):
        self.output.write_bytes(b'old delivery, do not overwrite')
        before=self.output.read_bytes()
        with self.assertRaisesRegex(ValueError,'existing archive'):a.create_archive(self.project,self.output)
        self.assertEqual(self.output.read_bytes(),before)

    def test_archive_failure_timeout_cancel_cleanup_and_no_final(self):
        real=a.git
        for problem in [ValueError('fixture git failure'),subprocess.TimeoutExpired('git',90),KeyboardInterrupt()]:
            with self.subTest(problem=type(problem).__name__):
                def fail(cwd,*args,**kwargs):
                    if args[0]=='archive':raise problem
                    return real(cwd,*args,**kwargs)
                with patch.object(a,'git',side_effect=fail),self.assertRaises(type(problem)):
                    a.create_archive(self.project,self.output)
                self.assertFalse(self.output.exists())
                self.assertEqual(list(self.base.glob('.st-source-*')),[])

    def test_head_or_source_changed_before_publish_refused(self):
        real=a.verify_archive
        for change in ['source','head']:
            with self.subTest(change=change):
                def verify(path,snap,strict_modes=True):
                    count=real(path,snap,strict_modes)
                    if strict_modes:
                        if change=='source':(self.project/'Makefile').write_text('changed')
                        else:
                            (self.repo/'outside.txt').write_text('changed HEAD fixture')
                            self.commit()
                    return count
                with patch.object(a,'verify_archive',side_effect=verify),self.assertRaises(ValueError):
                    a.create_archive(self.project,self.output)
                self.assertFalse(self.output.exists())
                self.git('checkout','--','package/Makefile')

    def test_cli_writes_exact_report_without_parent_cwd_dependency(self):
        script=Path(a.__file__).resolve()
        run=subprocess.run([os.sys.executable,str(script),'--project',str(self.project),
                            '--output',str(self.output)],cwd=self.project/'Sources',
                           capture_output=True,timeout=90,env=dict(os.environ,PYTHONDONTWRITEBYTECODE='1'))
        self.assertEqual(run.returncode,0,run.stderr.decode())
        report=json.loads(run.stdout);self.assertEqual(report['files'],5)
        self.assertEqual(report['status'],'SOURCE_ARCHIVE_EXACT_COMMIT_VERIFIED')
        self.assertFalse(run.stderr)

    def test_ci_archive_gate_before_hashes_and_success(self):
        ci=(Path(a.__file__).parents[1]/'Tools/st_ci_build.sh').read_text()
        test='logged SOURCE-ARCHIVE-TESTS.log python3 Tools/test_source_archive.py'
        archive='logged SOURCE-ARCHIVE.json python3 Tools/st_source_archive.py --output "ci-out/SwapTune-'+a.VERSION+'-Source.zip"'
        self.assertIn('set -eu',ci);self.assertIn(test,ci);self.assertIn(archive,ci)
        self.assertLess(ci.index(test),ci.index('logged CLEAN.log'))
        self.assertLess(ci.index(archive),ci.index('>ci-out/SHA256SUMS'))
        self.assertIn('"SOURCE-ARCHIVE.json"',ci)
        self.assertNotIn('git archive --format=zip',ci)


if __name__ == '__main__':
    unittest.main(verbosity=2)
