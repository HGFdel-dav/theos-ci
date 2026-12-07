#!/usr/bin/env python3
"""Real plist/class internal entry checks; no UIKit execution."""
from pathlib import Path
import copy,plistlib,re,unittest
S=Path(__file__).resolve().parents[1]
def validate(root,info,code):
 items=root['items'];links=[r for r in items if r.get('cell')=='PSLinkCell']
 expected={'STCapacityListController','STProtectListController','STKeyboardListController','STFreezerResultsController'}
 if len(links)!=4 or {r.get('detail') for r in links}!=expected:raise ValueError('internal controller set')
 for row in links:
  if row.get('isController') is not True:raise ValueError('explicit controller bool')
  if any(k in row for k in ('bundle','lazy-bundle','lazy-bundle-path','pl_bundlePath')):raise ValueError('internal bundle reload')
  name=row['detail']
  if not re.search(r'@interface\s+'+name+r'\s*:\s*STPrefsBaseController\b',code):raise ValueError('real subclass')
  if '@implementation '+name not in code:raise ValueError('real implementation')
 if not re.search(r'@interface\s+STPrefsBaseController\s*:\s*PSListController\b',code):raise ValueError('real PSListController')
 keyboard=code.split('@implementation STKeyboardListController',1)[1].split('@end',1)[0]
 if 'if(!_specifiers)' not in keyboard or '_specifiers=list' not in keyboard or 'return _specifiers;' not in keyboard:raise ValueError('inherited cached specifiers')
 if info['CFBundleExecutable']!='SwapTunePrefs' or info['NSPrincipalClass']!='STPrefsRootListController':raise ValueError('main entry')
 return True
class Entry(unittest.TestCase):
 def setUp(self):
  self.root=plistlib.loads((S/'Resources/Root.plist').read_bytes());self.info=plistlib.loads((S/'Resources/Info.plist').read_bytes());self.code=(S/'Sources/Prefs/STPrefs.m').read_text()
 def test_real_inputs(self):self.assertTrue(validate(self.root,self.info,self.code))
 def test_serialized_bad_inputs(self):
  for key,value in [('bundle','SwapTunePrefs'),('lazy-bundle-path',''),('detail','MissingController'),('isController',1),('isController',False)]:
   with self.subTest(key=key,value=value):
    root=copy.deepcopy(self.root);row=next(r for r in root['items'] if r.get('detail')=='STKeyboardListController');row[key]=value
    real=plistlib.loads(plistlib.dumps(root))
    with self.assertRaises(ValueError):validate(real,self.info,self.code)
 def test_real_class_negative(self):
  for old,new in [('@interface STKeyboardListController : STPrefsBaseController','@interface STKeyboardListController : NSObject'),('@implementation STKeyboardListController','@implementation AbsentController'),('_specifiers=list','_specifiers=nil')]:
   with self.subTest(anchor=old):
    self.assertIn(old,self.code)
    with self.assertRaises(ValueError):validate(self.root,self.info,self.code.replace(old,new))
if __name__=='__main__':unittest.main(verbosity=2)
