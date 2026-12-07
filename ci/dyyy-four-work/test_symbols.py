#!/usr/bin/env python3
"""Synthetic tool-protocol tests, not an Apple linker or new-product pass."""
import json,pathlib,subprocess,sys,tempfile,unittest
from unittest.mock import patch
sys.dont_write_bytecode=True
import verify_symbols as gate
NM='_DYYYNSLog\n_OBJC_CLASS_$_DYYYManager\n_malloc\n'
EX='fixture:\n\nExports trie:\n0x0010 _DYYYNSLog\n0x0020 _OBJC_CLASS_$_DYYYManager\n'
APPLE='fixture [arm64]:\n    -exports:\n        offset      symbol\n        0x00000010 _DYYYNSLog\n        0x00000020 _OBJC_CLASS_$_DYYYManager\n'
class SymbolTests(unittest.TestCase):
 def setUp(self):
  self.tmp=tempfile.TemporaryDirectory(prefix='dyyy-symbol-unit-');self.root=pathlib.Path(self.tmp.name);self.image=self.root/'synthetic.bin';self.image.write_bytes(b'SYNTHETIC NOT MACHO');self.calls=[]
 def tearDown(self):self.tmp.cleanup()
 def execute(self,nm=NM,ex=EX,kind='llvm',failure=None):
  def cmd(argv):
   self.calls.append(argv)
   if failure:raise failure
   return nm if 'nm' in pathlib.Path(argv[0]).name else ex
  with patch.object(gate,'verify_dual',return_value={'SYNTHETIC_NOT_LINK_OR_SIGNATURE_PROOF':True}),patch.object(gate,'tools',return_value=(kind,['/fake/nm','/fake/exports'])),patch.object(gate,'command',side_effect=cmd):return gate.verify(self.image,self.root/'out')
 def no_pass(self):self.assertFalse((self.root/'out/RESULT.json').exists())
 def test_01_normal_both_slices(self):
  r=self.execute();self.assertEqual([x['arch'] for x in r['slices']],['arm64','arm64e']);self.assertEqual(len(self.calls),4);self.assertEqual(json.loads((self.root/'out/RESULT.json').read_text())['image_bytes'],len(b'SYNTHETIC NOT MACHO'))
 def test_02_local_nm_name_refused(self):
  with self.assertRaisesRegex(gate.Refused,'forbidden'):self.execute(nm=NM+'_local_restoreState\n')
  self.no_pass()
 def test_03_exports_refused_when_nm_clean(self):
  with self.assertRaisesRegex(gate.Refused,'forbidden'):self.execute(ex=EX+'0x0040 _applyTopBarTransparency\n')
  self.no_pass()
 def test_04_empty_nm_refused(self):
  with self.assertRaisesRegex(gate.Refused,'empty/malformed'):self.execute(nm='')
  self.no_pass()
 def test_05_malformed_nm_refused(self):
  with self.assertRaisesRegex(gate.Refused,'empty/malformed'):self.execute(nm='00000 T _name\n')
  self.no_pass()
 def test_06_nm_anchor_required(self):
  with self.assertRaisesRegex(gate.Refused,'anchor'):self.execute(nm='_wrongImage\n_malloc\n')
  self.no_pass()
 def test_07_empty_or_unmarked_exports_refused(self):
  for text in ['', '0x0010 _DYYYNSLog\n0x0020 _other\n','Exports trie:\n']:
   with self.assertRaisesRegex(gate.Refused,'exports'):gate.export_names(text)
 def test_08_malformed_export_row_refused(self):
  with self.assertRaisesRegex(gate.Refused,'malformed export'):self.execute(ex=EX+'tool error message\n')
  self.no_pass()
 def test_09_apple_format_and_arch_commands(self):
  r=self.execute(ex=APPLE,kind='apple');self.assertEqual(r['tool_kind'],'apple');self.assertEqual([x[1:3] for x in self.calls],[['-arch','arm64'],['-arch','arm64'],['-arch','arm64e'],['-arch','arm64e']])
 def test_10_tool_failure_no_pass(self):
  with self.assertRaises(gate.Refused):self.execute(failure=gate.Refused('tool failed'))
  self.assertEqual(len(self.calls),1);self.no_pass()
 def test_11_timeout_no_retry_no_pass(self):
  with self.assertRaises(subprocess.TimeoutExpired):self.execute(failure=subprocess.TimeoutExpired('fake',90))
  self.assertEqual(len(self.calls),1);self.no_pass()
 def test_12_cancel_no_retry_no_pass(self):
  with self.assertRaises(KeyboardInterrupt):self.execute(failure=KeyboardInterrupt())
  self.assertEqual(len(self.calls),1);self.no_pass()
 def test_13_native_command_return_and_stderr_guard(self):
  for code,err in [(1,b'failed'),(0,b'warning')]:
   with patch.object(gate.subprocess,'run',return_value=subprocess.CompletedProcess(['fake'],code,b'data',err)) as proc:
    with self.assertRaises(gate.Refused):gate.command(['/fake'])
    self.assertEqual(proc.call_count,1)
 def test_14_unavailable_tools_refused(self):
  with patch.object(gate.platform,'system',return_value='Linux'),patch.object(gate.shutil,'which',return_value=None):
   with self.assertRaisesRegex(gate.Refused,'unavailable'):gate.tools()
 def test_15_output_cannot_reuse(self):
  self.execute()
  with self.assertRaises(FileExistsError):self.execute()
 def test_16_real_image_validator_failure_not_bypassed(self):
  with self.assertRaises(ValueError):gate.verify(self.image,self.root/'out')
  self.no_pass()
 def test_17_reexports_are_checked(self):
  names=gate.export_names(APPLE+'        [re-export] _applyTopBarTransparency (from libOther)\n');self.assertIn(gate.TARGET,names)
 def test_18_cancel_after_first_slice_no_success(self):
  with patch.object(gate,'verify_dual',return_value={}),patch.object(gate,'tools',return_value=('llvm',['/fake/nm','/fake/exports'])),patch.object(gate,'command',side_effect=[NM,EX,KeyboardInterrupt()]) as cmd:
   with self.assertRaises(KeyboardInterrupt):gate.verify(self.image,self.root/'out')
   self.assertEqual(cmd.call_count,3)
  self.no_pass();self.assertTrue((self.root/'out/arm64-exports.log').exists())
 def test_19_image_changed_during_checks_no_success(self):
  def changed(argv):
   self.image.write_bytes(b'CHANGED_SYNTHETIC');return NM if 'nm' in argv[0] else EX
  with patch.object(gate,'verify_dual',return_value={}),patch.object(gate,'tools',return_value=('llvm',['/fake/nm','/fake/exports'])),patch.object(gate,'command',side_effect=changed):
   with self.assertRaisesRegex(gate.Refused,'image changed'):gate.verify(self.image,self.root/'out')
  self.no_pass()
if __name__=='__main__':unittest.main(verbosity=2)
