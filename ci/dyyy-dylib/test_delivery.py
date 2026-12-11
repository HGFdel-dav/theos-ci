#!/usr/bin/env python3
"""Offline delivery manifest tests; no package, Mach-O creation or upload."""
from pathlib import Path
import tempfile,unittest,sys
HERE=Path(__file__).resolve().parent;sys.path.insert(0,str(HERE));import seal_delivery
class SealTests(unittest.TestCase):
 def setUp(self):self.t=tempfile.TemporaryDirectory(prefix='dyyy-dylib-seal-');self.r=Path(self.t.name)
 def tearDown(self):self.t.cleanup()
 def base(self):
  (self.r/'DYYY-2.3-1+niubi41.1.14-arm64e-thin.dylib').write_bytes(b'FAKE DUMMY')
  (self.r/'DYYY.plist').write_text('filter fixture')
  (self.r/'BUILD-INFO.txt').write_text('provenance')
  (self.r/'SOURCE.json').write_text('{}')
  (self.r/'verification').mkdir();(self.r/'verification/RESULT.json').write_text('{}')
 def test_01_positive_and_readback(self):
  self.base();x=seal_delivery.build(self.r);self.assertEqual(x['status'],'THIN_DYLIB_DELIVERY_SEALED');self.assertTrue((self.r/'SHA256SUMS').is_file())
 def test_02_missing_plist_refused(self):
  self.base();(self.r/'DYYY.plist').unlink()
  with self.assertRaisesRegex(ValueError,'plist'):seal_delivery.build(self.r)
 def test_03_deb_refused(self):
  self.base();(self.r/'bad.deb').write_bytes(b'not a package')
  with self.assertRaisesRegex(ValueError,'DEB package forbidden'):seal_delivery.build(self.r)
 def test_04_second_dylib_refused(self):
  self.base();(self.r/'other-arm64e-thin.dylib').write_bytes(b'wrong binary')
  with self.assertRaisesRegex(ValueError,'exactly one dylib'):seal_delivery.build(self.r)
 def test_05_symlink_refused(self):
  self.base();(self.r/'evil').symlink_to(self.r/'DYYY.plist')
  with self.assertRaisesRegex(ValueError,'symlink'):seal_delivery.build(self.r)
if __name__=='__main__':unittest.main(verbosity=2)
