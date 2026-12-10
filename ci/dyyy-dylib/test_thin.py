#!/usr/bin/env python3
"""Offline signed-format fixtures; never compile, sign with a tool, or execute an image."""
import pathlib,sys,tempfile,hashlib,struct,unittest,subprocess
from unittest.mock import patch
sys.dont_write_bytecode=True
HERE=pathlib.Path(__file__).resolve().parent
sys.path.insert(0,str(HERE));import verify_thin as gate
NM='_DYYYNSLog\n_OBJC_CLASS_$_DYYYManager\n_malloc\n'
EX='fixture:\nExports trie:\n0x0010 _DYYYNSLog\n0x0020 _OBJC_CLASS_$_DYYYManager\n'
def fixture(cpu=0x100000c,sub=2,filetype=6,sdk=0x0f0500,minimum=0x0e0000,with_uuid=True):
 # Minimal non-executable Mach-O-format data with real SHA256 page hashes.
 build=struct.pack('<6I',0x32,24,2,minimum,sdk,0)
 uid=struct.pack('<2I',0x1b,24)+bytes(range(16)) if with_uuid else b''
 ident=b'synthetic-format-fixture\0';hoff=44+len(ident);clen=hoff+32;siglen=20+clen
 commands=build+uid+struct.pack('<4I',0x1d,16,4096,siglen)
 data=bytearray(struct.pack('<8I',0xfeedfacf,cpu,sub,filetype,2+bool(with_uuid),len(commands),0,0)+commands)
 data.extend(b'\0'*(4096-len(data)))
 cd=struct.pack('>9I4B',0xfade0c02,clen,0x20100,0,hoff,44,0,1,4096,32,2,0,12)+b'\0'*4+ident+hashlib.sha256(data).digest()
 return bytes(data)+struct.pack('>5I',0xfade0cc0,siglen,1,0,20)+cd
class ThinTests(unittest.TestCase):
 def setUp(self):
  self.tmp=tempfile.TemporaryDirectory(prefix='dyyy-thin-contract-');self.root=pathlib.Path(self.tmp.name)
  self.image=self.root/'fixture.dylib';self.image.write_bytes(fixture());self.calls=[]
 def tearDown(self):self.tmp.cleanup()
 def run_gate(self,nm=NM,ex=EX,kind='apple',error=None):
  def command(argv):
   self.calls.append(argv)
   if error:raise error
   return nm if 'nm' in pathlib.Path(argv[0]).name else ex
  with patch.object(gate.verify_symbols,'tools',return_value=(kind,['/fake/nm','/fake/exports'])),patch.object(gate.verify_symbols,'command',side_effect=command):
   return gate.verify(self.image,self.root/'out')
 def no_result(self):self.assertFalse((self.root/'out/RESULT.json').exists())
 def test_01_signed_format_positive(self):
  r=self.run_gate();self.assertEqual(r['architecture'],'arm64e');self.assertEqual(r['sdk'],'15.5.0')
  self.assertEqual(r['signature']['code_directories'][0]['code_pages'],1)
 def test_02_wrong_cpu(self):
  self.image.write_bytes(fixture(sub=0))
  with self.assertRaisesRegex(ValueError,'not arm64e'):self.run_gate()
  self.no_result()
 def test_03_fat_refused(self):
  self.image.write_bytes(b'\xca\xfe\xba\xbe'+b'\0'*80)
  with self.assertRaisesRegex(ValueError,'not thin'):self.run_gate()
  self.no_result()
 def test_04_corrupt_page(self):
  b=bytearray(fixture());b[500]^=1;self.image.write_bytes(b)
  with self.assertRaisesRegex(ValueError,'code-page hash mismatch'):self.run_gate()
  self.no_result()
 def test_05_wrong_sdk(self):
  self.image.write_bytes(fixture(sdk=0x100500))
  with self.assertRaisesRegex(ValueError,'iPhoneOS15.5'):self.run_gate()
  self.no_result()
 def test_06_wrong_filetype(self):
  self.image.write_bytes(fixture(filetype=2))
  with self.assertRaisesRegex(ValueError,'not arm64e'):self.run_gate()
 def test_07_bad_minimum(self):
  self.image.write_bytes(fixture(minimum=0x100000))
  with self.assertRaisesRegex(ValueError,'deployment'):self.run_gate()
 def test_08_uuid_required(self):
  self.image.write_bytes(fixture(with_uuid=False))
  with self.assertRaisesRegex(ValueError,'missing UUID'):self.run_gate()
  self.no_result()
 def test_09_symbol_gate(self):
  with self.assertRaisesRegex(ValueError,'forbidden'):self.run_gate(nm=NM+'_local_restoreState\n')
  self.no_result()
 def test_10_exports_gate(self):
  with self.assertRaisesRegex(ValueError,'forbidden'):self.run_gate(ex=EX+'0x0040 _applyTopBarTransparency\n')
  self.no_result()
 def test_11_empty_exports(self):
  with self.assertRaises(ValueError):self.run_gate(ex='')
 def test_12_tool_error_no_retry(self):
  with self.assertRaises(ValueError):self.run_gate(error=ValueError('tool failure'))
  self.assertEqual(len(self.calls),1);self.no_result()
 def test_13_timeout_no_retry(self):
  with self.assertRaises(subprocess.TimeoutExpired):self.run_gate(error=subprocess.TimeoutExpired('fake',90))
  self.assertEqual(len(self.calls),1);self.no_result()
 def test_14_cancel_no_retry(self):
  with self.assertRaises(KeyboardInterrupt):self.run_gate(error=KeyboardInterrupt())
  self.assertEqual(len(self.calls),1);self.no_result()
 def test_15_llvm_protocol(self):
  self.run_gate(kind='llvm');self.assertIn('--arch=arm64e',self.calls[0]);self.assertIn('--exports-trie',self.calls[1])
 def test_16_apple_protocol(self):
  self.run_gate();self.assertEqual(self.calls[0][1:4],['-arch','arm64e','-j'])
 def test_17_output_reuse_refused(self):
  self.run_gate()
  with self.assertRaises(FileExistsError):self.run_gate()
 def test_18_symlink_refused(self):
  target=self.root/'real';self.image.rename(target);self.image.symlink_to(target)
  with self.assertRaisesRegex(ValueError,'symlink'):self.run_gate()
 def test_19_parser_pinned(self):
  p=HERE.parent/'dyyy-regex-cache/macho_verify.py'
  self.assertEqual(hashlib.sha256(p.read_bytes()).hexdigest(),gate.EXPECTED_MACHO_VERIFY_SHA256)
if __name__=='__main__':unittest.main(verbosity=2)
