#!/usr/bin/env python3
"""Real HOST file store -> JSON pieces -> strict reader. Not ObjC/UIKit replay."""
from pathlib import Path
import unittest,tempfile,ctypes,subprocess,sys,json,os
import read_evidence as reader
from test_protocol import tree,enc
ROOT=Path(__file__).resolve().parents[2]
class DiskProtocol(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp=tempfile.TemporaryDirectory(prefix='dyyy-ce-integration-');cls.build=Path(cls.tmp.name)
        lib=cls.build/'libce.so';core=ROOT/'debs/DYYY/DYYYCarrierEvidenceStore.c'
        q=subprocess.run(['/usr/bin/clang','-std=c11','-Wall','-Wextra','-Werror','-pedantic','-shared','-fPIC',str(core),'-o',str(lib)],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=30)
        if q.returncode:raise AssertionError(q.stdout.decode())
        cls.lib=ctypes.CDLL(str(lib));cls.save=cls.lib.DYYYCarrierEvidenceStoreSave
        cls.save.argtypes=[ctypes.c_char_p,ctypes.c_char_p,ctypes.c_char_p,ctypes.c_size_t,ctypes.POINTER(ctypes.c_char_p),ctypes.POINTER(ctypes.c_int)];cls.save.restype=ctypes.c_bool
    @classmethod
    def tearDownClass(cls):cls.tmp.cleanup()
    def setUp(self):
        self.work=tempfile.TemporaryDirectory(prefix='home-',dir=self.build);self.home=Path(self.work.name);(self.home/'Library').mkdir();self.dir=self.home/'Library/DYYYCarrierEvidence'
    def tearDown(self):self.work.cleanup()
    def store(self,name,b):
        stage=ctypes.c_char_p();err=ctypes.c_int();ok=self.save(os.fsencode(self.home),name.encode(),b,len(b),ctypes.byref(stage),ctypes.byref(err))
        return ok,stage.value.decode(),err.value
    def put_tree(self,n=256):
        pieces=enc(tree(n))
        for i,b in enumerate(pieces):self.assertEqual(self.store(f'carrier-evidence-p123-500000-r1-p{i}.json',b),(True,'complete',0))
        return pieces
    def test_complete256_and_reopen_from_fresh_process(self):
        pieces=self.put_tree();self.assertEqual([p.read_bytes() for p in sorted(self.dir.glob('*.json'))],pieces)
        q=subprocess.run([sys.executable,'-B',str(Path(reader.__file__)),str(self.dir)],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=10)
        self.assertEqual(q.returncode,0,q.stdout.decode());self.assertEqual(json.loads(q.stdout)['complete_trees'],1)
    def test_missing_published_part_is_rejected(self):
        self.put_tree();next(self.dir.glob('*p1.json')).unlink()
        with self.assertRaises(reader.InvalidEvidence):reader.assemble([p.read_bytes() for p in self.dir.glob('*.json')])
    def test_original_evidence_never_overwritten(self):
        pieces=self.put_tree(1);name='carrier-evidence-p123-500000-r1-p0.json'
        result=self.store(name,b'changed');self.assertFalse(result[0]);self.assertEqual(result[1],'existing-final');self.assertEqual((self.dir/name).read_bytes(),pieces[0])
    def test_tmp_cache_cleanup_does_not_remove_evidence(self):
        self.put_tree(65);tmp=self.home/'tmp';tmp.mkdir();(tmp/'throwaway').write_bytes(b'x');(tmp/'throwaway').unlink();tmp.rmdir()
        self.assertTrue(reader.assemble([p.read_bytes() for p in self.dir.glob('*.json')])[0]['tree_complete'])
    def test_directory_replaced_by_symlink_refused(self):
        self.put_tree(1);retained=self.home/'preserved';self.dir.rename(retained);self.dir.symlink_to(retained,target_is_directory=True)
        self.assertFalse(self.store('carrier-evidence-extra.json',b'{}')[0]);self.assertEqual(len(list(retained.glob('*.json'))),1)
if __name__=='__main__':unittest.main(verbosity=2)
