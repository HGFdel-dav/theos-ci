#!/usr/bin/env python3
"""Source/lineage contracts only; not Objective-C execution or a CPU benchmark."""
import hashlib,json,os,pathlib,sys,unittest
sys.dont_write_bytecode=True
HERE=pathlib.Path(__file__).resolve().parent
sys.path.insert(0,str(HERE/'tests'))
from test_speed_local import function,mask
ROOT=HERE.parents[1]
SOURCE=pathlib.Path(os.environ.get('DYYY_HOTPATH_SOURCE',ROOT/'debs/DYYY'))
BASE=json.loads((HERE/'hotpath-baseline.json').read_text())

def digest(b):return hashlib.sha256(b).hexdigest()

class HotPathSource(unittest.TestCase):
 @classmethod
 def setUpClass(cls):
  cls.s=(SOURCE/'DYYYFloatSpeedButton.m').read_text()
  cls.c=(SOURCE/'DYYYFloatingButtonCoordinator.m').read_text()
  cls.cache=function(cls.s,'static NSArray<NSString *> *DYYYCachedParsedSpeedOptionsFromString(')
  cls.norm=function(cls.s,'static NSArray<NSString *> *DYYYNormalizedSpeedOptions(')
  cls.notify=function(cls.c,'- (void)defaultsDidChange:')
 def test_01_complete_products_and_modes(self):
  self.assertEqual({p.name for p in SOURCE.iterdir()},set(BASE['files']))
  for name,row in BASE['files'].items():
   p=SOURCE/name;self.assertFalse(p.is_symlink());self.assertEqual(p.stat().st_mode&511,row['mode'],name)
   if name not in BASE['changed']:self.assertEqual(digest(p.read_bytes()),row['sha256'],name)
 def test_02_only_allowed_edits_in_modified_files(self):
  for name,edits in BASE['edits'].items():
   text=(SOURCE/name).read_text()
   for edit in reversed(edits):
    self.assertEqual(text.count(edit['new']),1,(name,edit['label']))
    text=text.replace(edit['new'],edit['old'],1)
   self.assertEqual(digest(text.encode()),BASE['files'][name]['sha256'],name)
 def test_03_original_parser_preserved_exactly(self):
  self.assertEqual(function(self.s,'static NSArray<NSString *> *DYYYParsedSpeedOptionsFromString('),BASE['parser'])
 def test_04_worker_never_reads_or_writes_cache(self):
  guard='if (!NSThread.isMainThread) {\n        return DYYYParsedSpeedOptionsFromString(speedConfig);\n    }'
  self.assertIn(guard,self.cache);self.assertLess(self.cache.index(guard),self.cache.index('static NSString *cachedConfig;'))
 def test_05_cache_key_is_text_and_copied(self):
  self.assertIn('cachedOptions && [cachedConfig isEqualToString:speedConfig]',self.cache)
  self.assertIn('cachedConfig = [speedConfig copy];',self.cache)
  self.assertIn('[DYYYParsedSpeedOptionsFromString(speedConfig) copy]',self.cache)
  self.assertEqual(self.cache.count('static NSArray<NSString *> *cachedOptions;'),1)
  self.assertNotIn('NSMutableDictionary',self.cache);self.assertNotIn('NSUserDefaults',self.cache)
 def test_06_cached_list_never_caches_current_index(self):
  self.assertNotIn('DYYYCurrentSpeedIndex',self.cache)
  self.assertNotIn('DYYYDefaultSpeed',self.cache);self.assertNotIn('DYYYLongPressSpeed',self.cache)
 def test_07_normalization_still_reads_and_validates_each_call(self):
  self.assertIn('[defaults objectForKey:@"DYYYSpeedSettings"]',self.norm)
  self.assertLess(self.norm.index('objectForKey:'),self.norm.index('DYYYCachedParsedSpeedOptionsFromString('))
  self.assertIn('!DYYYSpeedOptionsCoverRequiredPlaybackSpeeds(validSpeeds)',self.norm)
  self.assertIn('[defaults setObject:kDYYYDefaultSpeedSettingsString forKey:@"DYYYSpeedSettings"]',self.norm)
  self.assertIn('if (didChange) *didChange = changed;',self.norm)
  self.assertNotIn('return cached',self.norm)
 def test_08_all_speed_synchronization_callers_unchanged(self):
  for sig in ['NSArray *getSpeedOptions()','float getCurrentSpeed()','NSInteger getCurrentSpeedIndex()','void setCurrentSpeedIndex(','BOOL setCurrentSpeedValue(','void updateSpeedButtonUI()','+ (void)reloadConfiguration','+ (void)attachToWindow:']:
   self.assertEqual(digest(function(self.s,sig).encode()),BASE['preserved_speed'][sig],sig)
 def test_09_notification_guard_before_enqueue(self):
  gate='@synchronized (self) {\n        if (self.defaultsRefreshScheduled) return;\n        self.defaultsRefreshScheduled = YES;\n    }'
  self.assertIn(gate,self.notify)
  self.assertLess(self.notify.index(gate),self.notify.index('dispatch_async('))
  self.assertEqual(self.notify.count('dispatch_async('),1)
 def test_10_notification_resets_before_refresh(self):
  reset='@synchronized (self) {\n            self.defaultsRefreshScheduled = NO;\n        }'
  self.assertIn(reset,self.notify)
  self.assertLess(self.notify.index(reset),self.notify.index('self.configurationDirty = YES;'))
  self.assertLess(self.notify.index('self.configurationDirty = YES;'),self.notify.index('[DYYYFloatingButtonCoordinator setNeedsRefresh];'))
  self.assertEqual(self.c.count('self.defaultsRefreshScheduled'),3)
 def test_11_no_filtering_new_polling_or_observers(self):
  code=mask(self.notify)
  for token in ['notification.object','userInfo','NSTimer','dispatch_after','addObserver','boolForKey:','objectForKey:']:
   self.assertNotIn(token,code)
  self.assertEqual(self.c.count('addObserver:'),BASE['coordinator_observers'])
 def test_12_lifecycle_selection_reentry_and_render_unchanged(self):
  for sig,expected in BASE['preserved_coordinator'].items():
   self.assertEqual(digest(function(self.c,sig).encode()),expected,sig)

if __name__=='__main__':unittest.main(verbosity=2)
