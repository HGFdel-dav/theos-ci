#!/usr/bin/env python3
"""Contract checks on exact scripts, with real mutated text rejection."""
from pathlib import Path
import re,unittest
HERE=Path(__file__).resolve().parent;ROOT=HERE.parents[1]
W=ROOT/'.github/workflows/build-dyyy-dylib-41.1.yml'

def code(text):return '\n'.join(l for l in text.splitlines() if not l.lstrip().startswith('#'))
def require(ok,why):
 if not ok:raise ValueError(why)
def validate(w,b,s):
 for t in ['bash ci/dyyy-dylib/setup.sh','bash ci/dyyy-dylib/build.sh','ref: 1ef2180b13ab4e57c0a5b2e4fd59eb1181f494a3','path: source','fetch-depth: 0','persist-credentials: false','timeout-minutes: 25','if: always()','contents: read']:
  require(t in w,'workflow: '+t)
 require('branches: [dyyy-dylib-41.1.28-preview-diagnostic-20261215]' in w,'wrong branch')
 require("'debs/DYYY/**'" not in w,'source push must not trigger pinned unrelated source')
 require('matrix:' not in w,'single job only')
 for t in ['make all FINALPACKAGE=1 INSTALL=0 ARCHS=arm64e','TARGET_CODESIGN="$LDID"','TARGET_CODESIGN_FLAGS=-S','THEOS_OBJ_DIR_NAME=obj/dyyy-dylib-only','selected="$OBJECTS/obj/dyyy-dylib-only/DYYY.dylib"','"_THEOS_LOCAL_DATA_DIR=$OBJECTS"','set -euo pipefail','cmp "$selected" "$ROOT/artifacts/$name"','SOURCE-AFTER.json','seal_delivery.py']:
  require(t in b,'build: '+t)
 require(b.index('verify_thin.py')<b.index('mkdir "$ROOT/artifacts"'),'verify before delivery')
 require(b.index('check_source.py')<b.index('mkdir "$ROOT/artifacts"'),'source check before delivery')
 require('name="DYYY-41.1.28.dylib"' in b,'simple versioned release filename required')
 require('check_release.py' in b and b.index('check_release.py')<b.index('mkdir "$ROOT/artifacts"'),'binary/source release version checked before delivery')
 require('PRODUCT_VERSION: 41.1.28' in w and 'name: DYYY-41.1.28\n' in w,'consistent workflow release identity')
 for t in ['make package','make stage','make install','make do','make clean','dpkg','brew install','apt-get install','git push','ssh ','scp ']:
  require(t not in code(w+'\n'+b+'\n'+s),'forbidden: '+t)
 for t in ['958fea4f779943505b15b93c88bb4db8d97b346d','4a48e5409f8ea6ac422c44d91b86fa0f8ae010ff','d15baf446b7908b202210f3d852e8ba794c6fba4d7f83fe55f9db89b2a2ff9f6','iPhoneOS15.5.sdk','shasum -a 256 -c -','submodule update --init --recursive','SETUP_FAILED','BASH_COMMAND','resolve_xcrun_tools.sh','lipo "$LDID" -verify_arch x86_64','LDID_ARCH_VERIFY_FAILED']:
  require(t in s,'setup pin/diagnostic: '+t)
 require('lipo -verify_arch x86_64 "$LDID"' not in s,'lipo input must precede operation')
 for text in [b,s]:require('requires an Intel macOS CI runner' in text and 'exit 2' in text,'host fail-closed gate')
 require('"$LDID" -h' not in s,'ldid -h is not help')
 require('--source-only' not in w,'native CI regression retained')
 return True
class WorkflowTests(unittest.TestCase):
 def setUp(self):self.w=W.read_text();self.b=(HERE/'build.sh').read_text();self.s=(HERE/'setup.sh').read_text()
 def test_01_exact_configuration(self):self.assertTrue(validate(self.w,self.b,self.s))
 def test_02_package_mutant(self):
  with self.assertRaises(ValueError):validate(self.w,self.b.replace('make all','make package',1),self.s)
 def test_03_wrong_architecture(self):
  with self.assertRaises(ValueError):validate(self.w,self.b.replace('ARCHS=arm64e','ARCHS=arm64',1),self.s)
 def test_04_old_branch_collision(self):
  with self.assertRaises(ValueError):validate(self.w.replace('dyyy-dylib-41.1.28-preview-diagnostic-20261215','dyyy-41.1-local-20261127'),self.b,self.s)
 def test_05_dependency_regression(self):
  with self.assertRaises(ValueError):validate(self.w,self.b,self.s+'\nbrew install ldid dpkg\n')
 def test_06_source_pin_removed(self):
  with self.assertRaises(ValueError):validate(self.w.replace('ref: 1ef2180b13ab4e57c0a5b2e4fd59eb1181f494a3','ref: main'),self.b,self.s)
 def test_07_intermediate_collection(self):
  with self.assertRaises(ValueError):validate(self.w,self.b.replace('selected="$OBJECTS/obj/dyyy-dylib-only/DYYY.dylib"','selected="arm64e/DYYY.dylib"'),self.s)
 def test_08_signer_hash_changed(self):
  with self.assertRaises(ValueError):validate(self.w,self.b,self.s.replace('d15baf446b7908b202210f3d852e8ba794c6fba4d7f83fe55f9db89b2a2ff9f6','0'*64))
 def test_09_native_not_silently_skipped(self):
  with self.assertRaises(ValueError):validate(self.w+'\n--source-only',self.b,self.s)
if __name__=='__main__':unittest.main(verbosity=2)
