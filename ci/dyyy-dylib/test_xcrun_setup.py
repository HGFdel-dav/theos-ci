#!/usr/bin/env python3
"""Offline tests for precise xcrun discovery diagnostics; no Xcode or network."""
from pathlib import Path
import tempfile,subprocess,os,unittest
HERE=Path(__file__).resolve().parent
class XcrunTests(unittest.TestCase):
 def setUp(self):
  self.tmp=tempfile.TemporaryDirectory(prefix='dyyy-xcrun-');self.root=Path(self.tmp.name);self.bin=self.root/'bin';self.bin.mkdir();self.evidence=self.root/'evidence';self.paths=self.root/'tool-paths';self.paths.mkdir()
  for tool in ('clang','dsymutil','nm','dyld_info'):
   p=self.paths/tool;p.write_text('tool fixture');p.chmod(0o755)
  x=self.bin/'xcrun';x.write_text('#!/bin/bash\nif [[ "$1" != --find ]]; then exit 91; fi\nt="$2"\necho "$t" >> "$CALL_LOG"\nif [[ "$t" == "$FAIL_TOOL" ]]; then echo missing-$t >&2; exit 42; fi\nprintf "%s\\n" "$TOOL_DIR/$t"\n');x.chmod(0o755)
  self.env=dict(os.environ,PATH=str(self.bin)+os.pathsep+os.environ['PATH'],CALL_LOG=str(self.root/'calls.log'),TOOL_DIR=str(self.paths),FAIL_TOOL='')
 def tearDown(self):self.tmp.cleanup()
 def runcheck(self,fail=''):
  e=dict(self.env,FAIL_TOOL=fail);return subprocess.run(['/bin/bash',str(HERE/'resolve_xcrun_tools.sh'),str(self.evidence),'clang','dsymutil','nm','dyld_info'],env=e,capture_output=True,text=True)
 def test_01_all_four_resolve_and_are_saved(self):
  p=self.runcheck();self.assertEqual(p.returncode,0,p.stderr);self.assertEqual((self.root/'calls.log').read_text().splitlines(),['clang','dsymutil','nm','dyld_info']);self.assertEqual((self.evidence/'xcrun-tools.log').read_text().count('XCRUN_TOOL_OK'),4)
 def test_02_first_missing_tool_is_named_and_stops(self):
  p=self.runcheck('dsymutil');self.assertEqual(p.returncode,10);self.assertIn('XCRUN_TOOL_FAILED name=dsymutil rc=42',p.stderr);self.assertIn('missing-dsymutil',p.stderr);self.assertEqual((self.root/'calls.log').read_text().splitlines(),['clang','dsymutil'])
 def test_03_nonexecutable_tool_is_refused(self):
  (self.paths/'nm').unlink();p=self.runcheck();self.assertEqual(p.returncode,11);self.assertIn('XCRUN_TOOL_NOT_EXECUTABLE name=nm',p.stderr);self.assertEqual((self.root/'calls.log').read_text().splitlines(),['clang','dsymutil','nm'])
if __name__=='__main__':unittest.main(verbosity=2)
