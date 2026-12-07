#!/usr/bin/env python3
"""Real temporary Git fixtures only; no product refs, network, CI or build."""
import hashlib, json, os, pathlib, shutil, subprocess, sys, tempfile, unittest
sys.dont_write_bytecode=True
HERE=pathlib.Path(__file__).resolve().parent
sys.path.insert(0,str(HERE))
import check_inputs as gate

class InputTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp=tempfile.TemporaryDirectory(prefix='dyyy4114-input-fixture-'); cls.top=pathlib.Path(cls.tmp.name); cls.root=cls.top/'repo'; cls.root.mkdir()
        (cls.top/'empty.config').write_text('')
        cls.env={k:v for k,v in os.environ.items() if not k.startswith('GIT_')}
        cls.env.update(GIT_CONFIG_NOSYSTEM='1',GIT_CONFIG_GLOBAL=str(cls.top/'empty.config'),GIT_TERMINAL_PROMPT='0',GIT_NO_LAZY_FETCH='1',GIT_AUTHOR_NAME='Local Input Fixture',GIT_AUTHOR_EMAIL='fixture@example.invalid',GIT_COMMITTER_NAME='Local Input Fixture',GIT_COMMITTER_EMAIL='fixture@example.invalid')
        rawmeta=(gate.ROOT/gate.META).read_bytes(); m=json.loads(rawmeta)
        for name in [*m['files'],gate.META]:
            p=cls.root/name; p.parent.mkdir(parents=True,exist_ok=True); src=gate.ROOT/name; shutil.copyfile(src,p); os.chmod(p,src.stat().st_mode&511)
        def run(*args,data=None): return subprocess.check_output(['git','-c','protocol.allow=never',*args],cwd=cls.root,env=cls.env,input=data,stderr=subprocess.PIPE,timeout=60)
        cls.run_git=staticmethod(run); run('init','-q')
        parent=subprocess.check_output(['git','cat-file','commit',gate.PARENT],cwd=gate.ROOT,stderr=subprocess.PIPE,timeout=40)
        cls.asserted_parent=run('hash-object','-t','commit','-w','--stdin',data=parent).decode().strip(); assert cls.asserted_parent==gate.PARENT
        run('add','--all'); cls.tree=run('write-tree').decode().strip()
        cls.head=run('commit-tree',cls.tree,'-p',gate.PARENT,data=b'LOCAL TEST FIXTURE ONLY - never a product submission\n').decode().strip(); run('update-ref','HEAD',cls.head)
    @classmethod
    def tearDownClass(cls): cls.tmp.cleanup()
    def check(self):
        from unittest.mock import patch
        with patch.dict(os.environ,self.env,clear=True): return gate.validate(self.root)
    def test_01_exact_real_committed_candidate(self):
        result=self.check(); self.assertEqual(result['status'],'EXACT_COMMITTED_INPUTS_PASS'); self.assertEqual(result['source'],83)
    def test_02_wrong_parent_refused(self):
        bad=self.run_git('commit-tree',self.tree,data=b'Wrong parent fixture\n').decode().strip(); self.run_git('update-ref','HEAD',bad)
        try:
            with self.assertRaisesRegex(gate.Refused,'approved single parent'): self.check()
        finally: self.run_git('update-ref','HEAD',self.head)
    def test_03_dirty_source_refused(self):
        p=self.root/'debs/DYYY/control'; raw=p.read_bytes(); p.write_bytes(raw+b'\n')
        try:
            with self.assertRaisesRegex(gate.Refused,'input bytes differ'): self.check()
        finally: p.write_bytes(raw)
    def test_04_mode_change_refused(self):
        p=self.root/'debs/DYYY/control'; mode=p.stat().st_mode&511; os.chmod(p,0o755)
        try:
            with self.assertRaisesRegex(gate.Refused,'input mode differs'): self.check()
        finally: os.chmod(p,mode)
    def test_05_extra_product_file_refused(self):
        p=self.root/'debs/DYYY/UNAPPROVED.m'; p.write_text('// fixture\n')
        try:
            with self.assertRaisesRegex(gate.Refused,'product filesystem'): self.check()
        finally: p.unlink()
    def test_06_manifest_even_whitespace_must_be_committed(self):
        p=self.root/gate.META; raw=p.read_bytes(); p.write_bytes(raw+b' ')
        try:
            with self.assertRaisesRegex(gate.Refused,'manifest not exact committed'): self.check()
        finally: p.write_bytes(raw)
    def test_07_path_escape_and_symlink_refused(self):
        for name in ('../x','/tmp/x','debs//DYYY/control'):
            with self.assertRaises(gate.Refused): gate.safe_path(self.root,name)
        p=self.top/'outside'; p.write_text('fixture'); link=self.root/'ESCAPE'; link.symlink_to(p)
        try:
            with self.assertRaisesRegex(gate.Refused,'symlink'): gate.safe_path(self.root,'ESCAPE')
        finally: link.unlink()
    def test_08_cli_runs_exact_gate_not_mock(self):
        r=subprocess.run([sys.executable,'-S',str(self.root/'ci/dyyy-four-work/check_inputs.py')],cwd=self.root,env=self.env,capture_output=True,timeout=60)
        self.assertEqual(r.returncode,0,r.stderr); self.assertEqual(json.loads(r.stdout)['status'],'EXACT_COMMITTED_INPUTS_PASS')
    def test_09_cancel_is_not_success_or_retry(self):
        from unittest.mock import patch
        with patch.object(gate.subprocess,'check_output',side_effect=KeyboardInterrupt) as run:
            with self.assertRaises(KeyboardInterrupt): gate.git(self.root,['rev-parse','HEAD'])
            self.assertEqual(run.call_count,1)
if __name__=='__main__': unittest.main(verbosity=2)
