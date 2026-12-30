"""Production source-event C policy; adapters/real UIKit are separate lanes."""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest
ROOT=Path(__file__).resolve().parents[1]
HEADER=ROOT/'Common/PXWindowSourceLayout.h'
HARNESS=ROOT/'tests/window_source_layout_harness.c'

class WindowSourceLayout(unittest.TestCase):
    def execute(self, header=None):
        cc=shutil.which('cc')
        self.assertTrue(cc,'existing host C compiler required; not an iOS plugin build')
        with tempfile.TemporaryDirectory(prefix='px-source-policy-') as d:
            p=Path(d)
            (p/'PXWindowSourceLayout.h').write_text(header if header is not None else HEADER.read_text())
            exe=p/'policy'
            build=subprocess.run([cc,'-std=c11','-Wall','-Wextra','-Werror','-I'+d,str(HARNESS),'-lm','-o',str(exe)],capture_output=True,text=True)
            self.assertEqual(build.returncode,0,build.stdout+build.stderr)
            return subprocess.run([str(exe)],capture_output=True,text=True)
    def test_production_policy(self):
        r=self.execute(); self.assertEqual(r.returncode,0,r.stdout+r.stderr)
        self.assertRegex(r.stdout,r'SOURCE_LAYOUT_PASS checks=[1-9][0-9]*')
    def test_runtime_mutants_rejected(self):
        s=HEADER.read_text()
        mutants=(
            ('one_shot','if (state->known==valid && (!valid ||','if (state->known || (!valid ||'),
            ('aba_ticket','if (++state->version==0) ++state->version;','state->version=1;'),
            ('busy_guard',' || state->busy || state->queued',' || state->queued'),
            ('stale_retire','if (state->version==ticket) state->pending=false;','state->pending=false;'),
            ('missing_nested','state->followups--;','state->followups=0; return false;'),
            ('unbounded_nested','else if (!state->busy) state->followups=1;','else state->followups=1;'),
            ('finite_source','return isfinite(width) && isfinite(height) && width > 0 && height > 0;','return width > 0 && height > 0;'),
        )
        for name,old,new in mutants:
            with self.subTest(mutant=name):
                self.assertEqual(s.count(old),1)
                r=self.execute(s.replace(old,new,1))
                self.assertNotEqual(r.returncode,0,name+' was not rejected by executable checks')
    def test_adapter_wiring_not_behavioral_proof(self):
        s=(ROOT/'Common/PXWindowMemory.m').read_text()
        for name in ('PXWMSourceLayoutOwns','PXWMNoteSourceLayout','PXWMQueueSourceLayout'):
            self.assertRegex(s,r'static\s+(?:BOOL|void)\s+'+name+r'\(')
        self.assertIn('PXWMQueueSourceLayout(context);',s)
        self.assertNotIn('context.resolved = NO; // source',s)

if __name__=='__main__': unittest.main(verbosity=2)
