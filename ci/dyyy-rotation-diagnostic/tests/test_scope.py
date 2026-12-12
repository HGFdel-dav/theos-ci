#!/usr/bin/env python3
"""Real product copies; immutable original regressions are never adapted here."""
import json, pathlib, shutil, sys, tempfile, unittest
sys.dont_write_bytecode=True
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parents[1]))
import check_scope as gate

class ScopeTests(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory(prefix='dyyy-trace-scope-');self.root=pathlib.Path(self.tmp.name)/'candidate';self.root.mkdir()
        shutil.copytree(gate.ROOT/'debs/DYYY',self.root/'debs/DYYY')
        p=self.root/gate.REGISTRY;p.parent.mkdir(parents=True);shutil.copyfile(gate.ROOT/gate.REGISTRY,p)
        gate.fixture_git(gate.ROOT,self.root)
    def tearDown(self):self.tmp.cleanup()
    def change(self,name,before,after):
        p=self.root/'debs/DYYY'/name;text=p.read_text();self.assertEqual(text.count(before),1);p.write_text(text.replace(before,after,1))
    def test_01_candidate_and_exact_baseline160_restore(self):
        result=gate.check(self.root);self.assertEqual(len(result['added']),5)
        target=self.root.parent/'prior';restored=gate.restore(self.root,target)
        self.assertEqual(restored['files'],160);self.assertEqual(restored['product_files'],83)
        for name,r in result['baseline_inputs'].items():
            p=target/name;self.assertEqual(gate.row(p.read_bytes(),p.stat().st_mode&0o777),r)
        self.assertEqual((target/'ci/dyyy-four-work/test_inputs.py').read_bytes(),gate.git(self.root,'show',gate.BASE+':ci/dyyy-four-work/test_inputs.py'))
    def test_02_added_missing(self):
        (self.root/'debs/DYYY/DYYYRotationTrace.h').unlink()
        with self.assertRaisesRegex(gate.Refused,'exact88'):gate.check(self.root)
    def test_03_extra_unregistered_product(self):
        (self.root/'debs/DYYY/ExtraGeometry.m').write_text('// actual extra file\n')
        with self.assertRaisesRegex(gate.Refused,'exact88'):gate.check(self.root)
    def test_04_protected_product_offset(self):
        p=self.root/'debs/DYYY/DYYYFullscreenCoordinator.h';p.write_bytes(p.read_bytes()+b'\n')
        with self.assertRaisesRegex(gate.Refused,'protected product changed'):gate.check(self.root,require_registry=False)
    def test_05_extra_geometry_write_in_existing_product(self):
        self.change('DYYYFullscreenCoordinator.m','+ (CGRect)boundsForMediaHost:(UIView *)view proposed:(CGRect)bounds {','+ (CGRect)boundsForMediaHost:(UIView *)view proposed:(CGRect)bounds {\n    view.frame=CGRectZero;')
        with self.assertRaisesRegex(gate.Refused,'ordinary logic did not invert exactly'):gate.check(self.root,require_registry=False)
    def test_06_new_observer_geometry_write_cannot_be_registered(self):
        p=self.root/'debs/DYYY/DYYYRotationTrace.m';p.write_bytes(p.read_bytes()+b'\nstatic void bad(UIView *v) { v.bounds=CGRectZero; }\n')
        with self.assertRaisesRegex(gate.Refused,'geometry write'):gate.check(self.root,require_registry=False)
    def test_07_registry_hunk_drift(self):
        p=self.root/gate.REGISTRY;data=json.loads(p.read_bytes());data['modified']['DYYY.xm']['hunks'][0]['new']+='\n';p.write_text(json.dumps(data))
        with self.assertRaisesRegex(gate.Refused,'registry hunk'):gate.check(self.root)
    def test_08_duplicate_observation(self):
        self.change('DYYY.xm','DYYYRotationTraceForward(self,@"bounds",outgoing,@"orig-call");','DYYYRotationTraceForward(self,@"bounds",outgoing,@"orig-call");\n    DYYYRotationTraceForward(self,@"bounds",outgoing,@"orig-call");')
        with self.assertRaises(gate.Refused):gate.check(self.root,require_registry=False)
    def test_09_missing_original(self):
        self.change('DYYY.xm','@try { %orig(frame); returned=YES; }','@try { returned=YES; }')
        with self.assertRaisesRegex(gate.Refused,'observation marker'):gate.check(self.root,require_registry=False)
    def test_10_descendant_scan_cannot_be_registered(self):
        p=self.root/'debs/DYYY/DYYYRotationTrace.m';p.write_bytes(p.read_bytes()+b'\nstatic void bad(UIView *v) { for (UIView *s in v.subviews) (void)s; }\n')
        with self.assertRaisesRegex(gate.Refused,'traversal'):gate.check(self.root,require_registry=False)
    def test_11_new_product_hash_drift(self):
        p=self.root/'debs/DYYY/DYYYRotationTrace.h';p.write_bytes(p.read_bytes()+b'\n')
        with self.assertRaisesRegex(gate.Refused,'registry hunk'):gate.check(self.root)
    def test_12_outgoing_value_mutation(self):
        self.change('DYYYRotationTrace.m','DYYYTraceChoice(view,operation,outgoing,reason,NO);return outgoing;','DYYYTraceChoice(view,operation,outgoing,reason,NO);outgoing=CGRectZero;return outgoing;')
        with self.assertRaisesRegex(gate.Refused,'changes outgoing'):gate.check(self.root,require_registry=False)
if __name__=='__main__':unittest.main(verbosity=2)
