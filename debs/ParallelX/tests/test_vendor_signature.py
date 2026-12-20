"""Alpha511 pinned originals; staged signature outputs are synthetic test data."""
import ast,hashlib,json,plistlib,shutil,stat,struct,subprocess,tempfile,unittest
from pathlib import Path
from unittest.mock import patch
ROOT=Path(__file__).resolve().parents[1]
import sys
sys.path.insert(0,str(ROOT/'tools'))
import prepare_vendor_signer as P
import vendor_signature as V
import stage_vendor_main as ST
import verify_repair_package as PKG

def blobs(raw,image):
 so=V.structure(raw,image)[0][1];s=raw[so:];return {struct.unpack_from('>I',s,12+8*i)[0]:so+struct.unpack_from('>I',s,16+8*i)[0] for i in range(struct.unpack_from('>I',s,8)[0])}
def rehash(raw,image):
 x=bytearray(raw);so=V.structure(raw,image)[0][1]
 for slot,o in blobs(raw,image).items():
  if slot not in (0,4096):continue
  ho=struct.unpack_from('>I',x,o+16)[0];hs,ht=x[o+36],x[o+37];count=struct.unpack_from('>I',x,o+28)[0];dig=hashlib.sha1 if ht==1 else hashlib.sha256
  for i in range(count):x[o+ho+i*hs:o+ho+(i+1)*hs]=dig(x[i*4096:min((i+1)*4096,so)]).digest()[:hs]
 return bytes(x)
def apply(raw,edits):
 x=bytearray(raw)
 for offset,val in edits:x[offset:offset+len(val)]=val
 return bytes(x)

class Alpha511Signature(unittest.TestCase):
 def test_exact_inventory_and_source_pages_are_pinned(self):
  self.assertEqual(set(V.IMAGES),{'main','prefs'})
  for name,cfg in V.IMAGES.items():
   p=ROOT/'vendor/alpha511'/cfg['rel'];raw=p.read_bytes()
   self.assertEqual(hashlib.sha256(raw).hexdigest(),cfg['sha256'])
   self.assertEqual(V.original(raw,name)[0][0]['bad_pages'],[])
   self.assertEqual(V.original(raw,name)[0][1]['bad_pages'],[])
   self.assertEqual(struct.unpack_from('<II',raw,16),(cfg['commands'][0],cfg['commands'][1]))
 def test_synthetic_signature_only_outputs_for_each_image(self):
  for image,cfg in V.IMAGES.items():
   with self.subTest(image=image):
    raw=(ROOT/'vendor/alpha511'/cfg['rel']).read_bytes();signed=rehash(raw,image);result=V.verify(raw,signed,image)
    self.assertTrue(result['signature_only']);self.assertFalse(result['runtime_verified'])
    self.assertEqual([x['bad_pages'] for x in result['directories']],[[],[]])
    sig=V.structure(raw,image)[0][1];self.assertEqual(raw[:sig],signed[:sig])
 def test_wrong_source_cross_image_and_signature_size_are_refused(self):
  main=(ROOT/'vendor/alpha511'/V.IMAGES['main']['rel']).read_bytes();prefs=(ROOT/'vendor/alpha511'/V.IMAGES['prefs']['rel']).read_bytes()
  with self.assertRaisesRegex(ValueError,'exact alpha511'):V.original(prefs,'main')
  with self.assertRaisesRegex(ValueError,'exact alpha511'):V.original(main,'prefs')
  for image,cfg in V.IMAGES.items():
   raw=(ROOT/'vendor/alpha511'/cfg['rel']).read_bytes();good=rehash(raw,image);so=V.structure(good,image)[0][1]
   for altered in (good[:-16],apply(good,[(so+36,b'\0')])):
    with self.subTest(image=image,size=len(altered)):
     with self.assertRaises((ValueError,struct.error)):V.verify(raw,altered,image)
 def test_page_hash_and_fidelity_failures_each_image(self):
  for image,cfg in V.IMAGES.items():
   raw=(ROOT/'vendor/alpha511'/cfg['rel']).read_bytes();good=rehash(raw,image);bs=blobs(good,image)
   for slot in (0,4096):
    o=bs[slot];ho=struct.unpack_from('>I',good,o+16)[0];hs=good[o+36]
    for page in (0,V.IMAGES[image]['pages']//2,V.IMAGES[image]['pages']-1):
     bad=bytearray(good);bad[o+ho+page*hs]^=1
     with self.subTest(image=image,slot=slot,page=page):
      with self.assertRaisesRegex(ValueError,'invalid code pages'):V.verify(raw,bytes(bad),image)
   for offset in (16384,30000,100000):
    bad=bytearray(good);bad[offset]^=1;bad=rehash(bytes(bad),image)
    with self.subTest(image=image,offset=offset):
     with self.assertRaisesRegex(ValueError,'non-signature bytes'):V.verify(raw,bad,image)
 def test_stage_uses_exact_image_requirement_and_is_single_atomic_sign_attempt(self):
  for image,cfg in V.IMAGES.items():
   with self.subTest(image=image),tempfile.TemporaryDirectory() as td:
    d=Path(td);source=d/'source';dest=d/Path(cfg['rel']).name;raw=(ROOT/'vendor/alpha511'/cfg['rel']).read_bytes();source.write_bytes(raw);dest.write_bytes(raw)
    def fake(cmd,**kw):
     self.assertEqual(cmd[1:4],['-Hsha1','-Hsha256','-s']);self.assertEqual(Path(cmd[4][2:]).read_bytes(),V.original(raw,image)[1]);self.assertEqual(kw,{'check':True,'timeout':90});out=Path(cmd[-1]);out.write_bytes(rehash(raw,image));out.chmod(0o755)
    with patch.object(ST.subprocess,'run',side_effect=fake) as run:ST.stage(source,dest,Path('/fake/ldid'),image);self.assertEqual(run.call_count,1)
    self.assertEqual(source.read_bytes(),raw);self.assertEqual(dest.read_bytes(),rehash(raw,image));self.assertEqual(stat.S_IMODE(dest.stat().st_mode),0o755);        self.assertEqual(sorted(p.name for p in d.iterdir()),sorted(['source',dest.name]))
 def test_stage_failure_timeout_cancel_and_wrong_modes_never_publish_or_retry(self):
  errors=[subprocess.CalledProcessError(7,['fake']),subprocess.TimeoutExpired(['fake'],90),KeyboardInterrupt()]
  for image,cfg in V.IMAGES.items():
   raw=(ROOT/'vendor/alpha511'/cfg['rel']).read_bytes()
   for err in errors:
    with self.subTest(image=image,error=type(err).__name__),tempfile.TemporaryDirectory() as td:
     d=Path(td);source=d/'source';dest=d/Path(cfg['rel']).name;source.write_bytes(raw);dest.write_bytes(raw)
     with patch.object(ST.subprocess,'run',side_effect=err) as run:
      with self.assertRaises(type(err)):ST.stage(source,dest,Path('/fake'),image)
      self.assertEqual(run.call_count,1)
     self.assertEqual(source.read_bytes(),raw);self.assertEqual(dest.read_bytes(),raw);        self.assertEqual(sorted(p.name for p in d.iterdir()),sorted(['source',dest.name]))
   for mode in (0o600,0o644,0o777,0o4755):
    with self.subTest(image=image,mode=oct(mode)),tempfile.TemporaryDirectory() as td:
     d=Path(td);source=d/'source';dest=d/Path(cfg['rel']).name;source.write_bytes(raw);dest.write_bytes(raw)
     def fake(cmd,**kw):Path(cmd[-1]).write_bytes(rehash(raw,image));Path(cmd[-1]).chmod(mode)
     with patch.object(ST.subprocess,'run',side_effect=fake) as run:
      with self.assertRaisesRegex(ValueError,'signed vendor mode'):ST.stage(source,dest,Path('/fake'),image)
      self.assertEqual(run.call_count,1)
     self.assertEqual(dest.read_bytes(),raw);self.assertEqual(source.read_bytes(),raw)
 def test_active_package_loop_requires_both_signed_images_and_exact_others(self):
  tree=ast.parse((ROOT/'tools/verify_repair_package.py').read_text());main=next(x for x in tree.body if isinstance(x,ast.FunctionDef) and x.name=='main')
  loop=next(x for x in ast.walk(main) if isinstance(x,ast.For) and isinstance(x.target,ast.Name) and x.target.id=='original');code=compile(ast.Module(body=[loop],type_ignores=[]),'<actual-alpha511-package-loop>','exec')
  with tempfile.TemporaryDirectory() as td:
   d=Path(td);payload=d/'payload';shutil.copytree(ROOT/'vendor/alpha511',payload);root='Library/PreferenceBundles/ParallelXPrefs.bundle/Root.plist';shutil.copyfile(ROOT/'layout'/root,payload/root)
   for image,cfg in V.IMAGES.items():p=payload/cfg['rel'];p.write_bytes(rehash(p.read_bytes(),image));p.chmod(0o755)
   def run():
    report={'images':{}};exec(code,{'ROOT':ROOT,'prefix':payload,'report':report,'plistlib':plistlib,'signed_pages':PKG.signed_pages,'stat':stat});return report
   good=run();self.assertEqual(set(good['vendor_signature_adaptations']),{'main','prefs'});self.assertEqual(set(good['images']),{'ParallelX','ParallelXPrefs','ParallelXCameraSupport.dylib'})
   for image,cfg in V.IMAGES.items():
    p=payload/cfg['rel'];before=p.read_bytes();mode=stat.S_IMODE(p.stat().st_mode)
    p.write_bytes((ROOT/'vendor/alpha511'/cfg['rel']).read_bytes())
    # alpha511's supplied originals have valid page hashes, so replacing a
    # staged image with the original is not an invalid-page mutation. Corrupt
    # one stored page hash instead to exercise the package-loop gate.
    bad=bytearray(before);o=blobs(before,image)[0];ho=struct.unpack_from('>I',bad,o+16)[0]
    bad[o+ho]^=1;p.write_bytes(bytes(bad))
    with self.subTest(image=image):
     with self.assertRaisesRegex(ValueError,'invalid code pages'):run()
    p.write_bytes(before);p.chmod(0o600)
    with self.assertRaisesRegex(ValueError,'packaged vendor mode'):run()
    p.write_bytes(before);p.chmod(mode)
    changed=bytearray(before);changed[16384]^=1;p.write_bytes(rehash(bytes(changed),image))
    with self.subTest(valid_hashes_but_changed_code=image):
     with self.assertRaisesRegex(ValueError,'non-signature bytes'):run()
    p.write_bytes(before);p.chmod(mode)
   p=payload/'Library/MobileSubstrate/DynamicLibraries/ParallelXCameraSupport.dylib';before=p.read_bytes();p.write_bytes(before+b'X')
   with self.assertRaisesRegex(ValueError,'changed vendor payload'):run()
   p.write_bytes(before);self.assertEqual(set(run()['vendor_signature_adaptations']),{'main','prefs'})
 def test_stage_rejects_changed_code_source_destination_and_aliases(self):
  for image,cfg in V.IMAGES.items():
   raw=(ROOT/'vendor/alpha511'/cfg['rel']).read_bytes()
   for change in ('code','source','destination'):
    with self.subTest(image=image,change=change),tempfile.TemporaryDirectory() as td:
     d=Path(td);source=d/'source';dest=d/Path(cfg['rel']).name;source.write_bytes(raw);dest.write_bytes(raw)
     def fake(cmd,**kw):
      good=rehash(raw,image)
      if change=='code':
       bad=bytearray(good);bad[16384]^=1;good=rehash(bytes(bad),image)
      elif change=='source':source.write_bytes(raw+b'X')
      else:dest.write_bytes(raw+b'X')
      Path(cmd[-1]).write_bytes(good);Path(cmd[-1]).chmod(0o755)
     with patch.object(ST.subprocess,'run',side_effect=fake) as called:
      with self.assertRaises(ValueError):ST.stage(source,dest,Path('/fake'),image)
      self.assertEqual(called.call_count,1)
     self.assertEqual(dest.read_bytes(),raw+b'X' if change=='destination' else raw)
   with tempfile.TemporaryDirectory() as td:
    source=Path(td)/'source';source.write_bytes(raw);link=Path(td)/'link';link.symlink_to(source)
    with patch.object(ST.subprocess,'run') as called:
     with self.assertRaises(ValueError):ST.stage(source,source,Path('/fake'),image)
     with self.assertRaises(ValueError):ST.stage(source,link,Path('/fake'),image)
     self.assertEqual(called.call_count,0)
 def test_each_alpha511_directory_rejects_identity_algorithm_and_layout_tampering(self):
  for image,cfg in V.IMAGES.items():
   raw=(ROOT/'vendor/alpha511'/cfg['rel']).read_bytes();good=rehash(raw,image);bs=blobs(good,image);sig,link=V.structure(good,image);so=sig[1]
   edits=[(bs[0]+36,b'\0'),(bs[4096]+37,b'\1'),(bs[0]+88,b'X'),(bs[0]+15,b'\2'),(so+20,struct.pack('>I',5)),(bs[2]+20,b'\xff'),(bs[0]+28,b'\0'*4),(bs[0]+32,b'\0'*4),(bs[0]+8,b'\0'*4),(sig[0]+8,struct.pack('<I',so+16)),(so+28,b'\0'*4)]
   for offset,val in edits:
    with self.subTest(image=image,offset=offset):
     with self.assertRaises((ValueError,struct.error)):V.verify(raw,apply(good,[(offset,val)]),image)
   changed=bytearray(good);changed[link[0]+32]^=1;changed=rehash(bytes(changed),image)
   with self.assertRaisesRegex(ValueError,'linkedit size'):V.verify(raw,changed,image)
 def test_active_original_contracts_and_vpn_preserved(self):
  c=json.loads((ROOT/'tests/fixtures/alpha481-contract.json').read_text());meta=json.loads((ROOT/'tools/baseline-alpha481.json').read_text());self.assertEqual(len(c['methods']),34);self.assertEqual(len(c['ivars']),14);self.assertEqual(len(c['swift_reflection']),3);self.assertEqual(meta['baseline']['version'],'0.1.0~alpha481')
  raw=(ROOT/'vendor/alpha511/Library/MobileSubstrate/DynamicLibraries/ParallelX.dylib').read_bytes();
  for marker in (b'px.action.vpn',b'ne_session_start',b'ne_session_stop',b'NEConfigurationManager'):self.assertIn(marker,raw)
 def test_offline_cli_refusal_precedes_any_signer_or_replace(self):
  for platform,env in [('linux',{'GITHUB_ACTIONS':'true'}),('darwin',{})]:
   with self.subTest(platform=platform),patch.object(P.sys,'platform',platform),patch.dict(P.os.environ,env,clear=True):
    with self.assertRaisesRegex(ValueError,'GitHub macOS'):P.ci_only()

if __name__=='__main__':unittest.main()
