"""Alpha474 original bytes + active packaging guards, not UIKit/runtime acceptance."""
import hashlib
import json
from pathlib import Path
import plistlib
import struct
import unittest

ROOT=Path(__file__).resolve().parents[1]
F=json.loads((ROOT/'tests/fixtures/alpha474-contract.json').read_text())
RAW=(ROOT/F['sample']).read_bytes()

class Image:
    def __init__(self, raw):
        self.raw=raw; self.segments=[]; self.sections={};p=32
        for _ in range(struct.unpack_from('<I',raw,16)[0]):
            c,n=struct.unpack_from('<II',raw,p)
            if c==0x19:
                self.segments.append(struct.unpack_from('<4Q',raw,p+24))
                for i in range(struct.unpack_from('<I',raw,p+64)[0]):
                    q=p+72+i*80; name=raw[q:q+16].split(b'\0')[0].decode()
                    self.sections[name]=struct.unpack_from('<QQI',raw,q+32)
            p+=n
    def off(self,a):
        for vm,vs,fo,fs in self.segments:
            if vm<=a<vm+fs:return a-vm+fo
        raise ValueError('non-file pointer')
    def u32(self,a):return struct.unpack_from('<I',self.raw,self.off(a))[0]
    def ptr(self,a):
        v=struct.unpack_from('<Q',self.raw,self.off(a))[0]
        return v & (0xffffffff if v&(1<<63) else (1<<43)-1)
    def rel(self,a):return a+struct.unpack_from('<i',self.raw,self.off(a))[0]
    def string(self,a):
        o=self.off(a);return self.raw[o:self.raw.index(b'\0',o)].decode()
    def class_ro(self,a):return self.ptr(a+32)&~7
    def class_name(self,a):return self.string(self.ptr(self.class_ro(a)+24))
    def branch(self,a):
        w=self.u32(a)
        if w>>26 not in (0b100101,0b000101):raise ValueError('not branch')
        d=w&0x3ffffff;return a+4*(d-(1<<26) if d&(1<<25) else d)

class Vendor474(unittest.TestCase):
    def setUp(self):
        self.assertEqual(hashlib.sha256(RAW).hexdigest(),F['sample_sha256']);self.i=Image(RAW)
    def test_exact_owner_kind_method_abi(self):
        i=self.i; ca,n,_=i.sections['__objc_classlist'];classes={i.ptr(x) for x in range(ca,ca+n,8)}
        for m in F['methods']:
            with self.subTest(method=(m['owner'],m['name'])):
                a=m['class_address'];self.assertIn(a,classes);self.assertEqual(i.class_name(a),m['owner'])
                if m['kind']=='class_methods':a=i.ptr(a)
                table=i.ptr(i.class_ro(a)+32);flags=i.u32(table);count=i.u32(table+4)
                self.assertEqual(flags&0xfffffffc,0x8000000c)
                entry=m['entry'];self.assertIn(entry,range(table+8,table+8+count*12,12))
                self.assertEqual(i.string(i.ptr(i.rel(entry))),m['name'])
                self.assertEqual(i.string(i.rel(entry+4)),m['types'])
                self.assertEqual(i.rel(entry+8),m['imp'])
                if m['previous_types']:self.assertEqual(m['types'],m['previous_types'])
    def test_required_current_fields_and_swift_names(self):
        i=self.i; ca,n,_=i.sections['__objc_classlist'];classes={i.class_name(i.ptr(x)):i.ptr(x) for x in range(ca,ca+n,8)}
        for v in F['ivars']:
            table=i.ptr(i.class_ro(classes[v['owner']])+48);stride,count=i.u32(table),i.u32(table+4)
            matches=[p for p in range(table+8,table+8+stride*count,stride) if i.string(i.ptr(p+8))==v['name']]
            self.assertEqual(len(matches),1);p=matches[0]
            self.assertEqual(i.ptr(p),v['offset_address']);self.assertEqual(i.u32(i.ptr(p)),v['offset'])
            self.assertEqual(i.string(i.ptr(p+16)),v['type']);self.assertEqual(i.u32(p+28),v['size'])
        for v in F['swift_reflection']:
            p=v['address'];kind,stride,count=struct.unpack_from('<HHI',RAW,i.off(p)+8)
            self.assertEqual((kind,stride,count),(v['kind'],12,len(v['fields'])))
            self.assertEqual([i.string(i.rel(p+16+x*12+8)) for x in range(count)],v['fields'])
        src=(ROOT/'Common/PXQuitInventory.swift').read_text()
        self.assertIn('Mirror(reflecting: o)',src);self.assertNotIn('UnsafeRawPointer',src)
        self.assertIn('same(dock,"bridge",bridge)',src)
    def test_real_open_closes_old_then_binds_new_surface(self):
        i=self.i;previous=0
        for call in F['open_calls']:
            a,stub,ref=(call[k] for k in ('at','stub','selref'))
            self.assertGreater(a,previous);self.assertEqual(i.u32(a)>>26,0b100101);self.assertEqual(i.branch(a),stub)
            adrp,ldr=i.u32(stub),i.u32(stub+4)
            self.assertEqual(adrp&0x9f00001f,0x90000001);self.assertEqual(ldr&0xffc003ff,0xf9400021)
            d=((adrp>>5)&0x7ffff)*4+((adrp>>29)&3);d=d-(1<<21) if d&(1<<20) else d
            self.assertEqual((stub&~4095)+(d<<12)+((ldr>>10)&0xfff)*8,ref)
            self.assertEqual(i.string(i.ptr(ref)),call['selector']);previous=a
        self.assertEqual([x['selector'] for x in F['open_calls']],['close','setCanvas:','setKeyboardOverlay:','setBundleID:'])
    def test_new_keyboard_and_back_gesture_stay_vendor_owned(self):
        source='\n'.join(p.read_text() for p in [ROOT/'Tweak.xm',*(ROOT/'Common').glob('*.m'),*(ROOT/'Common').glob('*.inc')])
        self.assertNotIn('relocatedKeyboardFrame',source)
        self.assertNotIn('splitEdgeBackBundleIDAt:',source)
        self.assertNotIn('hostEdgeBackZone',source)
        self.assertIn('PXWMBool(context.bridge, @"isHostedKeyboardVisible")',source)
    def test_active_payload_and_exact_original_settings(self):
        baseline=json.loads((ROOT/'tools/baseline-alpha474.json').read_text());vendor=ROOT/baseline['vendor_root']
        self.assertEqual({p.relative_to(vendor).as_posix():hashlib.sha256(p.read_bytes()).hexdigest() for p in vendor.rglob('*') if p.is_file()},baseline['payload_sha256'])
        original=plistlib.loads((vendor/'Library/PreferenceBundles/ParallelXPrefs.bundle/Root.plist').read_bytes())
        merged=plistlib.loads((ROOT/'layout/Library/PreferenceBundles/ParallelXPrefs.bundle/Root.plist').read_bytes())
        own=('PXCloneAccountsController','PXWindowMemoryController')
        self.assertEqual({**merged,'items':[r for r in merged['items'] if r.get('detail') not in own]},original)
        for cls in own:
            rows=[r for r in merged['items'] if r.get('detail')==cls]
            self.assertEqual(len(rows),1);self.assertTrue(rows[0]['isController']);self.assertNotIn('bundle',rows[0])
        make=(ROOT/'Makefile').read_text();self.assertIn('vendor/alpha481/',make);self.assertNotIn('vendor/alpha455/',make)
        self.assertIn('tools/stage_vendor_main.py --image main --destination',make);self.assertIn('tools/stage_vendor_main.py --image prefs --destination',make)
        self.assertIn('TARGET = iphone:15.5:15.0',make);self.assertIn('FINALPACKAGE = 1',make)
        self.assertEqual((ROOT/'control').read_text().split('Version: ')[1].splitlines()[0],'0.1.0~alpha481+clone0.126')
        for conflict in ('com.m4fn3.myrtle','com.moxuan.myrtleswitcherfix','com.moxuan.moxuansplit','com.moxuan.swipeback'):
            self.assertIn(conflict,(ROOT/'control.in').read_text())

    def test_layout_uses_actual_source_size_after_new_keyboard_changes(self):
        i=self.i
        self.assertEqual(i.branch(0x6c988),0x81100)
        tail=next(m['imp'] for m in F['methods'] if m['name']=='hostedSourceSize')
        self.assertEqual(i.branch(tail),0x81100)
        self.assertEqual(i.string(i.ptr(0x9f110)),'sourceSize')
        a,l=i.u32(0x81100),i.u32(0x81104)
        self.assertEqual(a&0x9f00001f,0x90000001);self.assertEqual(l&0xffc003ff,0xf9400021)
        d=((a>>5)&0x7ffff)*4+((a>>29)&3);d=d-(1<<21) if d&(1<<20) else d
        self.assertEqual((0x81100&~4095)+(d<<12)+((l>>10)&0xfff)*8,0x9f110)
    def test_dock_restore_still_sets_frame_before_content_layout(self):
        i=self.i
        self.assertEqual(i.branch(0x4de3c),0x4dcac)
        self.assertEqual(i.branch(0x4ddc4),0x4a9e4)
        self.assertEqual(i.u32(0x55d50),0xf9400a80) # captured exact existing dock
        self.assertEqual(i.branch(0x55d5c),0x50dd0)
        self.assertEqual(i.u32(0x50e00),0xf9400c14) # card at dock+24
        self.assertEqual(i.u32(0x50e58),0xf9401660) # bridge at dock+40
        for a,call,ref,sel in [(0x50e08,0x50e24,0x9f0b8,'setTransform:'),
            (0x50e2c,0x50e44,0x9ef98,'setFrame:'),(0x50e4c,0x50e54,0x9ed30,'layoutIfNeeded'),
            (0x50e60,0x50e64,0x9ed28,'layoutHost')]:
            adrp,ldr=i.u32(a-4),i.u32(a)
            self.assertEqual(adrp&0x9f00001f,0x90000008);self.assertEqual(ldr&0xffc003ff,0xf9400101)
            d=((adrp>>5)&0x7ffff)*4+((adrp>>29)&3);d=d-(1<<21) if d&(1<<20) else d
            self.assertEqual(((a-4)&~4095)+(d<<12)+((ldr>>10)&0xfff)*8,ref)
            self.assertEqual(i.branch(call),0x7ed7c);self.assertEqual(i.string(i.ptr(ref)),sel)
    def test_expanded_close_retains_app_and_window_identity_gate(self):
        i=self.i
        self.assertEqual(i.branch(0x2b2b0),0x312f0)
        # Main-thread/lock/missing-id/unequal-id reject; then nonnil exact window.
        expected={0x31328:0x340003e0,0x31350:0x370002a8,0x31364:0xb4000201,
                  0x3136c:0xeb15001f,0x31370:0xfa540020,0x31388:0x360000e0,
                  0x31398:0xf100011f,0x3139c:0xfa531100,0x313a0:0x540000a0,
                  0x313b0:0xd65f0fff}
        for a,w in expected.items():self.assertEqual(i.u32(a),w)
        self.assertEqual(i.branch(0x313d0),0x56158)
        fields={v['name']:v for v in F['ivars'] if v['owner']=='PXPanelEntry'}
        self.assertEqual(fields['hostedBundleID']['offset'],216)
        self.assertEqual(fields['hostWindow']['offset'],72)

    def test_native_reflection_accepts_shifted_alpha474_fixture(self):
        import os, shutil, subprocess, sys, tempfile
        if sys.platform != 'darwin':
            if os.environ.get('PXWM_REQUIRE_NATIVE') == '1':self.fail('alpha474 native required: missing macOS')
            self.skipTest('requires macOS Swift/Objective-C runtime; not locally executed')
        self.assertTrue(shutil.which('xcrun'))
        with tempfile.TemporaryDirectory() as tmp:
            exe=Path(tmp)/'alpha474-inventory'
            result=subprocess.run(['xcrun','--sdk','macosx','swiftc','-parse-as-library',
                ROOT/'Common/PXQuitInventory.swift',ROOT/'tests/alpha474_inventory.swift','-o',exe],
                cwd=tmp,capture_output=True,text=True,timeout=120)
            self.assertEqual(result.returncode,0,result.stdout+result.stderr)
            run=subprocess.run([exe],capture_output=True,text=True,timeout=15)
            self.assertEqual(run.returncode,0,run.stdout+run.stderr)
            self.assertIn('PASS alpha474_inventory 16',run.stdout)

if __name__=='__main__':unittest.main()
