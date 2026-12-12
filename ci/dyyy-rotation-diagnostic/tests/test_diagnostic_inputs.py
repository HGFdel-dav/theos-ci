#!/usr/bin/env python3
"""Actual dirty candidate copies + read-only baseline objects; no commits or refs."""
import importlib.util, json, os, pathlib, shutil, subprocess, sys, tempfile, unittest
sys.dont_write_bytecode=True
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parents[1]))
import check_scope as scope
spec=importlib.util.spec_from_file_location('current_diagnostic_inputs',scope.ROOT/'ci/dyyy-four-work/check_inputs.py');gate=importlib.util.module_from_spec(spec);spec.loader.exec_module(gate)
class DiagnosticInputs(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp=tempfile.TemporaryDirectory(prefix='dyyy41121-inputs-');cls.root=pathlib.Path(cls.tmp.name)/'candidate';cls.root.mkdir()
        m=json.loads((scope.ROOT/gate.META).read_bytes())
        for name in [*m['files'],gate.META]:
            p=cls.root/name;p.parent.mkdir(parents=True,exist_ok=True);src=scope.ROOT/name;shutil.copyfile(src,p);p.chmod(src.stat().st_mode&0o777)
        scope.fixture_git(scope.ROOT,cls.root)
    @classmethod
    def tearDownClass(cls):cls.tmp.cleanup()
    def check(self,local=True):return gate.validate(self.root,local_candidate=local)
    def test_01_current_parent_and_five_uncommitted_products(self):
        r=self.check();self.assertEqual(r['source'],88);self.assertEqual(r['parent'],scope.BASE);self.assertEqual(r['status'],'EXACT_LOCAL_CANDIDATE_INPUTS_PASS')
    def test_02_cloud_rejects_uncommitted_parent(self):
        with self.assertRaisesRegex(gate.Refused,'approved single parent'):self.check(local=False)
    def test_03_actual_source_bytes_changed(self):
        p=self.root/'debs/DYYY/control';raw=p.read_bytes();p.write_bytes(raw+b'\n')
        try:
            with self.assertRaisesRegex(gate.Refused,'input bytes differ'):self.check()
        finally:p.write_bytes(raw)
    def test_04_mode_changed(self):
        p=self.root/'debs/DYYY/control';mode=p.stat().st_mode&0o777;p.chmod(0o755)
        try:
            with self.assertRaisesRegex(gate.Refused,'input mode differs'):self.check()
        finally:p.chmod(mode)
    def test_05_new_product_missing(self):
        p=self.root/'debs/DYYY/DYYYRotationTrace.h';raw=p.read_bytes();p.unlink()
        try:
            with self.assertRaisesRegex(gate.Refused,'product filesystem'):self.check()
        finally:p.write_bytes(raw);p.chmod(0o644)
    def test_06_extra_product(self):
        p=self.root/'debs/DYYY/Unapproved.m';p.write_text('// extra\n')
        try:
            with self.assertRaisesRegex(gate.Refused,'product filesystem'):self.check()
        finally:p.unlink()
    def test_07_unlisted_actual_ci_input(self):
        p=self.root/'ci/dyyy-rotation-diagnostic/tests/unlisted.py';p.write_text('# extra\n')
        try:
            with self.assertRaisesRegex(gate.Refused,'unlisted CI'):self.check()
        finally:p.unlink()
    def rewrite_manifest(self,mutate,pattern):
        p=self.root/gate.META;raw=p.read_bytes();m=json.loads(raw);mutate(m);p.write_text(json.dumps(m))
        try:
            with self.assertRaisesRegex(gate.Refused,pattern):self.check()
        finally:p.write_bytes(raw)
    def test_08_wrong_parent(self):self.rewrite_manifest(lambda m:m.update(parent='0'*40),'approved parent/version')
    def test_09_new_product_unlisted(self):self.rewrite_manifest(lambda m:m['files'].pop('debs/DYYY/DYYYRotationTrace.h'),'complete88')
    def test_10_blob_mismatch(self):self.rewrite_manifest(lambda m:m['files']['debs/DYYY/control'].update(git_blob='0'*40),'manifest blob differs')
    def test_11_sha_mismatch(self):self.rewrite_manifest(lambda m:m['files']['debs/DYYY/control'].update(sha256='0'*64),'input bytes differ')
    def test_12_bytes_mismatch(self):self.rewrite_manifest(lambda m:m['files']['debs/DYYY/control'].update(bytes=1),'input bytes differ')
    def test_13_unsafe_path_and_symlink(self):
        for name in ['../escape','/absolute','debs//DYYY/control']:
            with self.assertRaises(gate.Refused):gate.safe_path(self.root,name)
        p=self.root/'debs/DYYY/DYYYRotationTrace.h';raw=p.read_bytes();outside=self.root.parent/'outside';outside.write_bytes(raw);p.unlink();p.symlink_to(outside)
        try:
            with self.assertRaisesRegex(gate.Refused,'symlink'):self.check()
        finally:p.unlink();p.write_bytes(raw);p.chmod(0o644)
    def test_14_cli_actual_local_gate(self):
        r=subprocess.run([sys.executable,'-S',str(self.root/'ci/dyyy-four-work/check_inputs.py'),'--local-candidate'],cwd=self.root,capture_output=True,text=True,timeout=60)
        self.assertEqual(r.returncode,0,r.stderr);self.assertEqual(json.loads(r.stdout)['source'],88)
    def test_15_cli_default_enforces_committed_candidate(self):
        r=subprocess.run([sys.executable,'-S',str(self.root/'ci/dyyy-four-work/check_inputs.py')],cwd=self.root,capture_output=True,text=True,timeout=60)
        self.assertNotEqual(r.returncode,0);self.assertIn('approved single parent',r.stderr)
if __name__=='__main__':unittest.main(verbosity=2)
