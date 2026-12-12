#!/usr/bin/env python3
"""Real Git reads against an isolated dirty fixture; never writes objects/refs."""
import json, os, pathlib, shutil, subprocess, sys, tempfile, unittest
sys.dont_write_bytecode = True
HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import check_inputs as gate
from unittest.mock import patch

class InputTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory(prefix='dyyy41120-input-fixture-')
        cls.top = pathlib.Path(cls.tmp.name); cls.root = cls.top / 'repo'; cls.root.mkdir()
        cls.env = {k:v for k,v in os.environ.items() if not k.startswith('GIT_')}
        gitdir = subprocess.check_output(['git', '-C', str(gate.ROOT), 'rev-parse', '--absolute-git-dir'], timeout=40).decode().strip()
        cls.env.update(GIT_DIR=gitdir, GIT_WORK_TREE=str(cls.root), GIT_TERMINAL_PROMPT='0', GIT_NO_LAZY_FETCH='1', PYTHONDONTWRITEBYTECODE='1')
        m = json.loads((gate.ROOT/gate.META).read_bytes())
        for name in [*m['files'], gate.META]:
            p = cls.root/name; p.parent.mkdir(parents=True, exist_ok=True)
            src = gate.ROOT/name; shutil.copyfile(src,p); os.chmod(p,src.stat().st_mode & 511)
    @classmethod
    def tearDownClass(cls): cls.tmp.cleanup()
    def check(self, local=True):
        with patch.dict(os.environ,self.env,clear=True): return gate.validate(self.root,local_candidate=local)
    def test_01_exact_real_uncommitted_candidate(self):
        result=self.check(); self.assertEqual(result['status'],'EXACT_LOCAL_CANDIDATE_INPUTS_PASS'); self.assertEqual(result['source'],83)
    def test_02_committed_gate_does_not_accept_dirty_parent(self):
        with self.assertRaisesRegex(gate.Refused,'approved single parent'): self.check(local=False)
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
    def test_06_wrong_manifest_parent_refused(self):
        p=self.root/gate.META; raw=p.read_bytes(); m=json.loads(raw); m['parent']='0'*40; p.write_text(json.dumps(m))
        try:
            with self.assertRaisesRegex(gate.Refused,'approved parent/version'): self.check()
        finally: p.write_bytes(raw)
    def test_07_path_escape_and_symlink_refused(self):
        for name in ('../x','/tmp/x','debs//DYYY/control'):
            with self.assertRaises(gate.Refused): gate.safe_path(self.root,name)
        p=self.top/'outside'; p.write_text('fixture'); link=self.root/'ESCAPE'; link.symlink_to(p)
        try:
            with self.assertRaisesRegex(gate.Refused,'symlink'): gate.safe_path(self.root,'ESCAPE')
        finally: link.unlink()
    def test_08_cli_runs_exact_local_gate_not_mock(self):
        r=subprocess.run([sys.executable,'-S',str(self.root/'ci/dyyy-four-work/check_inputs.py'),'--local-candidate'],cwd=self.root,env=self.env,capture_output=True,timeout=60)
        self.assertEqual(r.returncode,0,r.stderr); self.assertEqual(json.loads(r.stdout)['status'],'EXACT_LOCAL_CANDIDATE_INPUTS_PASS')
    def test_09_cancel_is_not_success_or_retry(self):
        with patch.object(gate.subprocess,'check_output',side_effect=KeyboardInterrupt) as run:
            with self.assertRaises(KeyboardInterrupt): gate.git(self.root,['rev-parse','HEAD'])
            self.assertEqual(run.call_count,1)
    def test_10_wrong_blob_metadata_refused(self):
        p=self.root/gate.META; raw=p.read_bytes(); m=json.loads(raw); m['files']['debs/DYYY/control']['git_blob']='0'*40; p.write_text(json.dumps(m))
        try:
            with self.assertRaisesRegex(gate.Refused,'manifest blob differs'): self.check()
        finally: p.write_bytes(raw)
    def test_11_extra_ci_input_refused(self):
        p=self.root/'ci/dyyy-four-work/tests/unlisted.py'; p.write_text('# fixture\n')
        try:
            with self.assertRaisesRegex(gate.Refused,'unlisted CI input'): self.check()
        finally: p.unlink()
if __name__=='__main__': unittest.main(verbosity=2)
