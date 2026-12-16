"""Bounded pipeline tests. Synthetic debug headers contain no executable code."""
import ast,hashlib,importlib.util,json,pathlib,struct,subprocess,sys,tempfile,unittest,zipfile
sys.dont_write_bytecode=True
HERE=pathlib.Path(__file__).resolve().parent;sys.path.insert(0,str(HERE))
import identity,moreview,select_dsym,verify_delivery
from unittest.mock import patch
ROOT=HERE.parents[1]
SOURCE=ROOT/'source' if (ROOT/'source').is_dir() else ROOT.parent/'source'
A=('arm64','11'*16);E=('arm64e','22'*16);EXPECTED={A,E}
def uuid_line(arch,h):
 u=f'{h[:8]}-{h[8:12]}-{h[12:16]}-{h[16:20]}-{h[20:]}'
 return 'UUID: '+u+' ('+arch+') /test/DYYY.dylib\n'
def dwarf(arch,h):
 sub=0 if arch=='arm64' else 2
 return struct.pack('<8I',0xfeedfacf,0x100000c,sub,10,1,24,0,0)+struct.pack('<II',0x1b,24)+bytes.fromhex(h)
def dual(first=dwarf(*A),second=dwarf(*E)):
 return b'\xca\xfe\xba\xbe'+struct.pack('>I',2)+struct.pack('>5I',0x100000c,0,48,len(first),0)+struct.pack('>5I',0x100000c,2,48+len(first),len(second),0)+first+second
class Pipeline(unittest.TestCase):
 def test_debug_header_and_exact_dual(self):
  self.assertEqual(verify_delivery.debug_pairs(dwarf(*A)),{A});self.assertEqual(verify_delivery.debug_pairs(dual()),EXPECTED)
 def test_debug_bad_bounds_and_arch(self):
  good=dual()
  variants=[b'',good[:12],good[:52],good.replace(b'\xca\xfe\xba\xbe',b'bad!',1),dual(second=dwarf(*A))]
  b=bytearray(good);struct.pack_into('>I',b,36,48);variants.append(bytes(b))
  b=bytearray(dwarf(*A));struct.pack_into('<I',b,12,6);variants.append(bytes(b))
  for v in variants:
   with self.subTest(length=len(v)),self.assertRaises((ValueError,struct.error)):verify_delivery.debug_pairs(v)
 def test_debug_zip_crc_and_identity(self):
  with tempfile.TemporaryDirectory() as t:
   p=pathlib.Path(t)/'sym.zip'
   with zipfile.ZipFile(p,'w') as z:
    z.writestr('DYYY.dylib.dSYM/Contents/Info.plist',b'fixture');z.writestr('DYYY.dylib.dSYM/Contents/Resources/DWARF/DYYY.dylib',dual())
   self.assertEqual(verify_delivery.dsym_zip(p,EXPECTED)['pairs'],sorted(EXPECTED))
   with self.assertRaisesRegex(ValueError,'mismatch'):verify_delivery.dsym_zip(p,{A,('arm64e','33'*16)})
 def test_debug_zip_traversal_rejected(self):
  with tempfile.TemporaryDirectory() as t:
   p=pathlib.Path(t)/'sym.zip'
   with zipfile.ZipFile(p,'w') as z:z.writestr('../escape',b'x')
   with self.assertRaises(ValueError):verify_delivery.dsym_zip(p,EXPECTED)
 def test_dsym_two_thin_and_complete(self):
  with tempfile.TemporaryDirectory() as t:
   root=pathlib.Path(t);p=root/'arm64'/'DYYY.dylib.dSYM';q=root/'arm64e'/'DYYY.dylib.dSYM';p.mkdir(parents=True);q.mkdir(parents=True)
   query=lambda v:uuid_line(*(A if v==p else E))
   found,seen,thin=select_dsym.choose(root,EXPECTED,query);self.assertIsNone(found);self.assertEqual(set(thin),{p,q})
   p.rmdir();p.parent.rmdir();q.rmdir();q.parent.rmdir();p=root/'DYYY.dylib.dSYM';p.mkdir()
   self.assertEqual(select_dsym.choose(root,EXPECTED,lambda v:uuid_line(*A)+uuid_line(*E))[0],p)
 def test_dsym_ambiguity_missing_and_foreign(self):
  with tempfile.TemporaryDirectory() as t:
   root=pathlib.Path(t)
   with self.assertRaises(ValueError):select_dsym.choose(root,EXPECTED,lambda v:'')
   p=root/'DYYY.dylib.dSYM';p.mkdir()
   with self.assertRaises(ValueError):select_dsym.choose(root,EXPECTED,lambda v:uuid_line(*A))
   with self.assertRaises(ValueError):select_dsym.choose(root,EXPECTED,lambda v:uuid_line('arm64','33'*16))
   q=root/'dup'/'DYYY.dylib.dSYM';q.mkdir(parents=True)
   with self.assertRaises(ValueError):select_dsym.choose(root,EXPECTED,lambda v:uuid_line(*A)+uuid_line(*E))
 def test_frozen_source_and_five_file_scope(self):
  r=identity.verify(SOURCE);self.assertEqual(r['files'],1397);self.assertEqual(len(r['changed']),5)
 def test_native_generator_actual_methods_and_adapters(self):
  with tempfile.TemporaryDirectory() as t:
   base=pathlib.Path(t)
   for n in ['ci/dyyy-rotation-fix/ui/run.py','ci/dyyy-four-work/tests/rotation_host_support.h','debs/DYYY/DYYYFullscreenCoordinator.m','debs/DYYY/DYYY.xm']:
    p=base/n;p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(identity.git(SOURCE,'cat-file','blob',identity.BASE+':'+n))
   text,meta=moreview.generate(SOURCE,base,True,'native')
   self.assertIn('[(NSMutableArray *)gTabBars addObject:f.bar];',text)
   self.assertNotIn('[(NSArray *)gTabBars addObject:f.bar];',text)
   self.assertLess(text.index('static Class D29ClassLookup'),text.index('@implementation DYYYFullscreenCoordinator'))
   self.assertIn('@property(strong) UIViewController *',text);self.assertIn('return NSClassFromString(s);',text)
   self.assertIn('#define NSClassFromString D29ClassLookup',text);self.assertIn('[super setFrame:frame];',text)
   self.assertIn(identity.HELPER,text);self.assertEqual(meta['generated_sha256'],hashlib.sha256(text.encode()).hexdigest())
   for mutant in moreview.MUTANTS:
    bad,_=moreview.generate(SOURCE,base,True,'native',mutant);self.assertNotEqual(bad,text)
 def test_complete_gate_no_fallback(self):
  c=(HERE/'regressions.py').read_text();ast.parse(c)
  for s in ['Apple host required; no GNU fallback',"base/'ci/dyyy-four-work/run_ci.py'",'APPLE_HOST_AND_PRIOR_PASS','APPLE_29_TARGET_AND_EXACT_27_COMPLETE_PASS','29 ordinary replay differs from fixed 27']:
   self.assertIn(s,c)
 def test_shell_and_workflow_contract(self):
  build=(HERE/'build.sh').read_text();workflow=(ROOT/'.github/workflows/build-dyyy-collection29.yml').read_text()
  self.assertIn('for scheme in roothide rootless;',build);self.assertIn('ARCHS=\'arm64 arm64e\'',build)
  self.assertIn('INSTALL=0',build);self.assertNotIn('make install',build);self.assertIn('--source "$ROOT/source/debs/DYYY" --output',build)
  self.assertIn('GITHUB_RUN_ATTEMPT',build);self.assertNotIn('workflow_dispatch',workflow)
  self.assertEqual(workflow.count('ref: '+identity.BIND['source_commit']),2)
  for n in ['check_config.py','test_verify_deb.py','test_pipeline.py','regressions.py','build.sh','verify_delivery.py']:self.assertIn('ci/dyyy29/'+n,workflow)
  for n in ['setup.sh','build.sh','resolve_xcrun_tools.sh']:subprocess.run(['bash','-n',str(HERE/n)],check=True)
 def test_python_all_parse(self):
  for p in HERE.glob('*.py'):ast.parse(p.read_text(),filename=str(p))
if __name__=='__main__':unittest.main(verbosity=2)
