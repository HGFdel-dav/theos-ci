#!/usr/bin/env python3
"""Release identity tests use string-section fixtures, not executable binaries."""
import struct,unittest
import check_release as gate
def fixture(value='41.1.27',wide=False):
 section=b'__ustring' if wide else b'__cstring';payload=(value+'\0').encode('utf-16-le' if wide else 'utf-8')
 cmd=bytearray(72+80);struct.pack_into('<II',cmd,0,0x19,len(cmd));cmd[8:14]=b'__TEXT';struct.pack_into('<I',cmd,64,1)
 cmd[72:72+len(section)]=section;cmd[88:94]=b'__TEXT';struct.pack_into('<QQI',cmd,104,0,len(payload),32+len(cmd))
 return struct.pack('<8I',0xfeedfacf,0x100000c,2,6,1,len(cmd),0,0)+cmd+payload
class ReleaseTests(unittest.TestCase):
 def test_correct_binary_cstring(self):self.assertEqual(gate.check_image(fixture())['image'],'DYYY-41.1.27.dylib')
 def test_correct_binary_utf16(self):self.assertEqual(gate.check_image(fixture(wide=True))['version'],'41.1.27')
 def test_missing_runtime_version(self):
  with self.assertRaisesRegex(ValueError,'version missing'):gate.check_image(fixture('41.1.18'))
 def test_old_package_version(self):
  with self.assertRaisesRegex(ValueError,'stale internal'):gate.check_image(fixture('41.1.27\0'+'2.3-1+niubi41.1.14'))
 def test_filename_only_does_not_count(self):
  with self.assertRaisesRegex(ValueError,'version missing'):gate.check_image(fixture('DYYY-41.1.27.dylib'))
 def test_truncated_string_section(self):
  with self.assertRaisesRegex(ValueError,'truncated string'):gate.check_image(fixture()[:-1])
 def test_wrong_source_version(self):
  with self.assertRaisesRegex(ValueError,'source version'):gate.check_source({'version':'41.1.14','exact_inputs':{'version':'41.1.27'}})
 def test_wrong_input_version(self):
  with self.assertRaisesRegex(ValueError,'source version'):gate.check_source({'version':'41.1.27','exact_inputs':{'version':'41.1.14'}})
 def test_source_versions_match(self):self.assertTrue(gate.check_source({'version':'41.1.27','exact_inputs':{'version':'41.1.27'}}))
if __name__=='__main__':unittest.main(verbosity=2)
