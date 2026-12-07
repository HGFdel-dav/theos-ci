"""Tests use synthesized signature bytes only; actual ldid runs exclusively in CI."""
import hashlib
import json
from pathlib import Path
import stat
import struct
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'tools'))
import vendor_signature_alpha474 as V
import stage_vendor_main_alpha474 as ST
import prepare_vendor_signer as P
RAW=V.SOURCE.read_bytes()

def blobs(raw):
    so=V.structure(raw)[0][1];s=raw[so:];out={}
    for i in range(struct.unpack_from('>I',s,8)[0]):
        slot,off=struct.unpack_from('>II',s,12+8*i);out[slot]=so+off
    return out

def rehash(raw):
    """Synthetic positive/control only. Never used by the product signing path."""
    x=bytearray(raw);so=V.structure(raw)[0][1]
    for slot,o in blobs(raw).items():
        if slot not in (0,4096):continue
        ho=struct.unpack_from('>I',x,o+16)[0];hs=x[o+36];digest=hashlib.sha1 if slot==0 else hashlib.sha256
        for page in range(182):
            x[o+ho+page*hs:o+ho+(page+1)*hs]=digest(x[page*4096:min((page+1)*4096,so)]).digest()
    return bytes(x)

class VendorSignature(unittest.TestCase):
    def test_original_anomaly_is_explicit_not_accepted_as_signed(self):
        pages,_=V.original(RAW);self.assertEqual(pages[0]['bad_pages'],[0]);self.assertEqual(pages[1]['bad_pages'],[])
        with self.assertRaisesRegex(ValueError,'invalid code pages'):V.verify(RAW,RAW)
    def test_synthetic_valid_signature_control(self):
        x=rehash(RAW);result=V.verify(RAW,x)
        self.assertTrue(result['signature_only']);self.assertFalse(result['runtime_verified'])
        self.assertEqual([d['bad_pages'] for d in result['directories']],[[],[]])
        self.assertEqual(RAW[:745264],x[:745264])
    def test_bad_signature_structure_algorithms_and_identity(self):
        good=rehash(RAW);bs=blobs(good);so=V.structure(good)[0][1]
        changes=[('hashSize0',bs[0]+36,b'\0'),('hashType',bs[4096]+37,b'\1'),
          ('hideSHA1',bs[0],b'\0'*4),('missingSHA1',so+8,struct.pack('>I',2)),
          ('duplicateSlot',so+28,b'\0'*4),('outOfBounds',so+16,struct.pack('>I',100000)),
          ('overlap',so+24,struct.pack('>I',bs[0]-so)),('identifier',bs[0]+88,b'X'),
          ('privilegeFlag',bs[0]+15,b'\2'),('addCMS',so+20,struct.pack('>I',0x10000)),
          ('entitlementSlot',so+20,struct.pack('>I',5)),('requirements',bs[2]+20,b'\xff'),
          ('externalSpecial',bs[0]+struct.unpack_from('>I',good,bs[0]+16)[0]-20,b'\1'),
          ('shortCD',bs[0]+4,struct.pack('>I',80)),('zeroPages',bs[0]+28,b'\0'*4),
          ('codeLimit',bs[0]+32,b'\0'*4),('directoryVersion',bs[0]+8,b'\0'*4)]
        for name,o,v in changes:
            with self.subTest(name=name):
                x=bytearray(good);x[o:o+len(v)]=v
                with self.assertRaises((ValueError,struct.error)):V.verify(RAW,bytes(x))
        with self.assertRaises(ValueError):V.verify(RAW,good[:-16])
    def test_each_algorithm_first_middle_last_page_hash_is_required(self):
        good=rehash(RAW)
        for slot,o in blobs(good).items():
            if slot not in (0,4096):continue
            ho=struct.unpack_from('>I',good,o+16)[0];hs=good[o+36]
            for page in (0,91,181):
                with self.subTest(slot=slot,page=page):
                    x=bytearray(good);x[o+ho+page*hs]^=1
                    with self.assertRaisesRegex(ValueError,'invalid code pages'):V.verify(RAW,bytes(x))
    def test_resigning_changed_code_data_loads_cannot_pass_fidelity_gate(self):
        for o in (16384,350000,603000,645000,670000,700000,4440,4328):
            with self.subTest(offset=o):
                x=bytearray(rehash(RAW));x[o]^=1;x=rehash(x)
                V.directories(x) # pages now valid: fidelity must still reject
                with self.assertRaisesRegex(ValueError,'non-signature bytes'):V.verify(RAW,x)
    def test_wrong_source_and_header_size_equations_refused(self):
        good=rehash(RAW)
        with self.assertRaisesRegex(ValueError,'exact alpha474'):V.verify(good,good)
        x=bytearray(good);x[4008+32]^=1;x=rehash(x)
        with self.assertRaisesRegex(ValueError,'linkedit size'):V.verify(RAW,x)
    def test_staging_success_is_atomic_and_uses_precise_command(self):
        with tempfile.TemporaryDirectory() as t:
            d=Path(t);s=d/'source';out=d/'stage';s.write_bytes(RAW);out.write_bytes(RAW)
            def fake(cmd,**kw):
                self.assertEqual(cmd[:4],['/fake/ldid','-Hsha1','-Hsha256','-s'])
                self.assertEqual(Path(cmd[4][2:]).read_bytes(),V.original(RAW)[1])
                self.assertEqual(kw,{'check':True,'timeout':90})
                Path(cmd[-1]).write_bytes(rehash(RAW))
            with patch.object(ST.subprocess,'run',side_effect=fake) as run:
                ST.stage(s,out,Path('/fake/ldid'));self.assertEqual(run.call_count,1)
            self.assertEqual(s.read_bytes(),RAW);self.assertEqual(out.read_bytes(),rehash(RAW))
            self.assertEqual(stat.S_IMODE(out.stat().st_mode),0o755)
            self.assertEqual(sorted(p.name for p in d.iterdir()),['source','stage'])
    def test_failure_timeout_and_cancel_do_not_publish_or_retry(self):
        errors=[subprocess.CalledProcessError(7,['fake']),subprocess.TimeoutExpired(['fake'],90),KeyboardInterrupt()]
        for error in errors:
            with self.subTest(error=type(error).__name__),tempfile.TemporaryDirectory() as t:
                d=Path(t);s=d/'source';out=d/'stage';s.write_bytes(RAW);out.write_bytes(RAW)
                with patch.object(ST.subprocess,'run',side_effect=error) as run:
                    with self.assertRaises(type(error)):ST.stage(s,out,Path('/fake/ldid'))
                    self.assertEqual(run.call_count,1)
                self.assertEqual(s.read_bytes(),RAW);self.assertEqual(out.read_bytes(),RAW)
                self.assertEqual(sorted(p.name for p in d.iterdir()),['source','stage'])
    def test_unchanged_bad_output_and_aliases_are_rejected(self):
        with tempfile.TemporaryDirectory() as t:
            d=Path(t);s=d/'source';out=d/'stage';s.write_bytes(RAW);out.write_bytes(RAW)
            with patch.object(ST.subprocess,'run'):
                with self.assertRaisesRegex(ValueError,'invalid code pages'):ST.stage(s,out,Path('/fake'))
            self.assertEqual(out.read_bytes(),RAW)
            with patch.object(ST.subprocess,'run') as run:
                with self.assertRaises(ValueError):ST.stage(s,s,Path('/fake'))
                link=d/'link';link.symlink_to(s)
                with self.assertRaises(ValueError):ST.stage(s,link,Path('/fake'))
                self.assertEqual(run.call_count,0)
    def test_cli_is_refused_off_github_macos_before_any_write(self):
        for platform,env in [('linux',{'GITHUB_ACTIONS':'true'}),('darwin',{})]:
            with patch.object(P.sys,'platform',platform),patch.dict(P.os.environ,env,clear=True):
                with self.assertRaisesRegex(ValueError,'GitHub macOS'):P.ci_only()
    def test_fixed_signer_sources_and_wiring_not_generic_exception(self):
        self.assertEqual(P.COMMIT,'18255c55405ab1702d8677bf42018eadc76e0b87')
        self.assertEqual(set(P.FILES),{'ldid.cpp','ldid.hpp','machine.h','Makefile','COPYING'})
        src=(ROOT/'tools/verify_repair_package_alpha474.py').read_text()
        self.assertIn('verify_vendor_signature(original.read_bytes(), installed.read_bytes())',src)
        self.assertIn('changed vendor payload:',src)
        self.assertIn('signed_pages(installed)',src)

    def test_actual_deb_vendor_loop_accepts_only_signature_change(self):
        import ast, plistlib, shutil
        import verify_repair_package_alpha474 as pkg
        tree=ast.parse((ROOT/'tools/verify_repair_package_alpha474.py').read_text())
        main=next(n for n in tree.body if isinstance(n,ast.FunctionDef) and n.name=='main')
        loop=next(n for n in ast.walk(main) if isinstance(n,ast.For) and isinstance(n.target,ast.Name) and n.target.id=='original')
        code=compile(ast.Module(body=[loop],type_ignores=[]),'<actual-vendor-package-loop>','exec')
        with tempfile.TemporaryDirectory() as tmp:
            d=Path(tmp);shutil.copytree(ROOT/'vendor/alpha474',d/'payload');prefix=d/'payload'
            root='Library/PreferenceBundles/ParallelXPrefs.bundle/Root.plist'
            shutil.copyfile(ROOT/'layout'/root,prefix/root)
            target=prefix/V.REL;target.write_bytes(rehash(RAW));target.chmod(0o755)
            def run():
                scope={'ROOT':ROOT,'prefix':prefix,'report':{'images':{}},'plistlib':plistlib,'signed_pages':pkg.signed_pages,'stat':stat}
                exec(code,scope);return scope['report']
            report=run();self.assertTrue(report['vendor_signature_adaptation']['signature_only'])
            self.assertEqual(set(report['images']),{'ParallelX','ParallelXCameraSupport.dylib','ParallelXPrefs'})
            for mode in (0o600,0o644,0o777,0o4755):
                with self.subTest(packaged_mode=oct(mode)):
                    target.chmod(mode)
                    with self.assertRaisesRegex(ValueError,'packaged main mode'):run()
            target.chmod(0o755);run()
            target.write_bytes(RAW)
            with self.assertRaisesRegex(ValueError,'invalid code pages'):run()
            target.write_bytes(rehash(RAW))
            for relative in ('Library/MobileSubstrate/DynamicLibraries/ParallelXCameraSupport.dylib',
                             'Library/PreferenceBundles/ParallelXPrefs.bundle/SettingsHelp.plist'):
                p=prefix/relative;raw=p.read_bytes();p.write_bytes(raw+b'changed')
                with self.assertRaisesRegex(ValueError,'changed vendor payload'):run()
                p.write_bytes(raw)
            p=prefix/root;raw=p.read_bytes();doc=plistlib.loads(raw);doc['items'].append({'label':'unexpected setting'})
            p.write_bytes(plistlib.dumps(doc))
            with self.assertRaisesRegex(ValueError,'settings rows changed'):run()
            p.write_bytes(raw);run()
    def test_staging_output_fidelity_and_changed_destination_refused(self):
        for change in ('code','destination','source'):
            with self.subTest(change=change),tempfile.TemporaryDirectory() as tmp:
                d=Path(tmp);s=d/'source';out=d/'stage';s.write_bytes(RAW);out.write_bytes(RAW)
                def fake(cmd,**kwargs):
                    good=rehash(RAW)
                    if change=='code':
                        x=bytearray(good);x[16384]^=1;good=rehash(x)
                    elif change=='destination':out.write_bytes(RAW+b'x')
                    else:s.write_bytes(RAW+b'x')
                    Path(cmd[-1]).write_bytes(good)
                with patch.object(ST.subprocess,'run',side_effect=fake) as run:
                    with self.assertRaises(ValueError):ST.stage(s,out,Path('/fake'))
                    self.assertEqual(run.call_count,1)
                self.assertEqual(out.read_bytes(),RAW+b'x' if change=='destination' else RAW)

    def test_staging_signed_mode_change_does_not_publish_or_retry(self):
        for mode in (0o600,0o644,0o777,0o4755):
            with self.subTest(mode=oct(mode)),tempfile.TemporaryDirectory() as tmp:
                d=Path(tmp);s=d/'source';out=d/'stage';s.write_bytes(RAW);out.write_bytes(RAW);out.chmod(0o755)
                def fake(cmd,**kwargs):
                    image=Path(cmd[-1]);image.write_bytes(rehash(RAW));image.chmod(mode)
                with patch.object(ST.subprocess,'run',side_effect=fake) as run:
                    with self.assertRaisesRegex(ValueError,'signed main mode'):ST.stage(s,out,Path('/fake'))
                    self.assertEqual(run.call_count,1)
                self.assertEqual(out.read_bytes(),RAW);self.assertEqual(s.read_bytes(),RAW)
                self.assertEqual(stat.S_IMODE(out.stat().st_mode),0o755)
                self.assertEqual(sorted(p.name for p in d.iterdir()),['source','stage'])
    def test_generic_signatures_keep_valid_sha1_sha256_and_truncated_sha256(self):
        import verify_repair_package_alpha474 as pkg
        good=rehash(RAW);truncated=bytearray(good);o=blobs(good)[0]
        truncated[o+37]=3;ho=struct.unpack_from('>I',good,o+16)[0];limit=V.structure(good)[0][1]
        for page in range(182):
            digest=hashlib.sha256(good[page*4096:min((page+1)*4096,limit)]).digest()[:20]
            truncated[o+ho+page*20:o+ho+(page+1)*20]=digest
        with tempfile.TemporaryDirectory() as tmp:
            p=Path(tmp)/'image'
            for raw,types in ((good,[1,2]),(truncated,[3,2])):
                p.write_bytes(raw);self.assertEqual([d['hash_type'] for d in pkg.signed_pages(p)],types)
            for version in ('455','474'):
                for rel in ('Library/MobileSubstrate/DynamicLibraries/ParallelXCameraSupport.dylib',
                            'Library/PreferenceBundles/ParallelXPrefs.bundle/ParallelXPrefs'):
                    self.assertTrue(pkg.signed_pages(ROOT/('vendor/alpha'+version)/rel))
    def test_generic_signature_rejects_zero_wrong_size_and_outside_tables(self):
        import verify_repair_package_alpha474 as pkg
        good=rehash(RAW);bs=blobs(good);so=V.structure(good)[0][1];o=bs[0]
        cdlen=struct.unpack_from('>I',good,o+4)[0]
        changes=[]
        for slot,ht,valid in ((0,1,20),(4096,2,32),(0,3,20)):
            for size in (0,1,19,21,31,33):
                if size!=valid:changes.append((f'algorithm-{ht}-size-{size}',[(bs[slot]+36,bytes((size,ht)))],'hash size'))
        changes.extend([
            ('index_count',[(so+8,struct.pack('>I',0xffffffff))],'superblob'),
            ('index_before_table',[(so+16,struct.pack('>I',12))],'directory offset'),
            ('index_past_end',[(so+16,struct.pack('>I',len(good)))],'directory offset'),
            ('directory_past_end',[(o+4,struct.pack('>I',len(good)))],'directory length'),
            ('short_header',[(o+4,struct.pack('>I',80))],'CodeDirectory header'),
            ('table_inside_header',[(o+16,struct.pack('>I',80))],'hash table bounds'),
            ('special_table_before_header',[(o+24,struct.pack('>I',999))],'hash table bounds'),
            ('table_one_byte_outside',[(o+16,struct.pack('>I',cdlen-182*20+1))],'hash table bounds'),
            ('directory_cut_table',[(o+4,struct.pack('>I',cdlen-1))],'hash table bounds')])
        with tempfile.TemporaryDirectory() as tmp:
            p=Path(tmp)/'image'
            for name,edits,error in changes:
                with self.subTest(case=name):
                    raw=bytearray(good)
                    for offset,value in edits:raw[offset:offset+len(value)]=value
                    p.write_bytes(raw)
                    with self.assertRaisesRegex(ValueError,error):pkg.signed_pages(p)
            for offset in (0,91*4096,181*4096):
                with self.subTest(bad_page=offset//4096):
                    raw=bytearray(good);raw[offset+400]^=1;p.write_bytes(raw)
                    with self.assertRaisesRegex(ValueError,'invalid signature page'):pkg.signed_pages(p)

if __name__=='__main__':unittest.main()
