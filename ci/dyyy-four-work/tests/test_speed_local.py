#!/usr/bin/env python3
"""Source gates. Native excerpts prepared elsewhere, never native run here."""
import pathlib,re,unittest,os
ROOT=pathlib.Path(__file__).resolve().parents[1]
S=pathlib.Path(os.environ.get('DYYY_FOUR_SOURCE',ROOT/'candidate/debs/DYYY'))
B=ROOT/'before/debs/DYYY'

def mask(text):
 pat=r'//[^\n]*|/\*[\s\S]*?\*/|"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\''
 return re.sub(pat,lambda m: ''.join('\n' if c=='\n' else ' ' for c in m[0]),text)

def function(text,sig):
 # Search raw signature, but balance only code braces (literals/comments masked).
 starts=[m.start() for m in re.finditer(re.escape(sig),text)]
 starts=[s for s in starts if text.find('{',s)<text.find(';',s) or text.find(';',s)<0]
 if len(starts)!=1:raise ValueError('missing/ambiguous function '+sig)
 start=starts[0];code=mask(text);opening=code.index('{',start);depth=0
 for i in range(opening,len(code)):
  depth+=(code[i]=='{')-(code[i]=='}')
  if depth==0:return text[start:i+1]
 raise ValueError('unbalanced '+sig)

class SpeedContracts(unittest.TestCase):
 @classmethod
 def setUpClass(cls):
  cls.speed=(S/'DYYYFloatSpeedButton.m').read_text();cls.xm=(S/'DYYY.xm').read_text();cls.coord=(S/'DYYYFloatingButtonCoordinator.m').read_text()
 def test_one_list_in_speed_getter(self):
  body=function(self.speed,'float getCurrentSpeed()')
  self.assertEqual(body.count('getSpeedOptions()'),1);self.assertIn('DYYYCurrentSpeedIndexForOptions(speeds)',body);self.assertNotIn('getCurrentSpeedIndex()',body)
 def test_normalize_shared_body(self):
  body=function(self.speed,'NSArray *getSpeedOptions()')
  self.assertEqual(body.count('DYYYNormalizedSpeedOptions(NULL)'),1);self.assertNotIn('DYYYNormalizeSpeedSettingsForRequiredSpeeds()',body)
 def test_normalization_preserves_required_speeds(self):
  body=function(self.speed,'static NSArray<NSString *> *DYYYNormalizedSpeedOptions(')
  for t in ['speedConfig.length == 0','validSpeeds.count == 0','DYYYSpeedOptionsCoverRequiredPlaybackSpeeds(validSpeeds)','DYYYCachedParsedSpeedOptionsFromString(kDYYYDefaultSpeedSettingsString)','if (didChange) *didChange = changed'] :self.assertIn(t,body)
 def test_match_stores_same_list_index(self):
  body=function(self.speed,'BOOL setCurrentSpeedValue(')
  self.assertIn('DYYYSpeedValuesMatch',body);self.assertIn('setInteger:index',body);self.assertNotIn('setCurrentSpeedIndex(index)',body)
 def test_config_every_position_timer_input_is_compared(self):
  body=function(self.speed,'+ (void)reloadConfiguration')
  marker='if (![snapshot isEqualToDictionary:speedButton.dyyyConfigurationSnapshot])'
  self.assertIn(marker,body)
  gate=body.index(marker)
  for key in ['DYYYSpeedButtonCenterXPercent','DYYYSpeedButtonCenterYPercent','DYYYSpeedButtonLocked','DYYYSpeedButtonStickToEdgeEnabled()','DYYYAutoHideSpeedButtonEnabled()','DYYYAutoHideSpeedButtonInterval()','speedButton.superview.bounds']:
   self.assertIn(key,body[:gate])
  self.assertGreater(body.index('[speedButton loadSavedPosition]'),gate);self.assertGreater(body.index('[speedButton resetFadeTimer]'),gate)
  self.assertIn('NSNull.null',body[:gate]);self.assertIn('speedButton.dyyyConfigurationSnapshot = snapshot',body[gate:])
 def test_size_applied_before_position(self):
  b=function(self.speed,'+ (void)reloadConfiguration');self.assertLess(b.index('speedButton.bounds ='),b.index('[speedButton loadSavedPosition]'))
 def test_no_queued_refresh_on_registration(self):
  b=function(self.coord,'+ (void)registerInteractionController:');self.assertNotIn('[self setNeedsRefresh]',b);self.assertIn('addObject:controller',b)
 def test_ensure_keeps_video_sync_and_selected_page(self):
  b=function(self.xm,'static void DYYYEnsureFloatSpeedButton(')
  self.assertEqual(b.count('DYYYCurrentSpeedInteractionController()'),1);self.assertIn('DYYYClearLongPressSpeedState()',b)
  self.assertIn('refreshWithCurrentInteractionController:currentController',b)
  self.assertLess(b.index('DYYYRestoreFloatSpeedButtonForAwemeIfNeeded'),b.index('refreshWithCurrentInteractionController:currentController'))
 def test_generic_refresh_still_selects(self):
  self.assertIn('UIViewController *current = resolved ? controller : [self currentInteractionController];',self.coord)
  self.assertIn('[self refreshWithInteractionController:nil resolved:NO]',self.coord)
 def test_reentrant_refresh_not_lost(self):
  b=function(self.coord,'+ (void)refreshWithInteractionController:');self.assertRegex(b,r'if \(coordinator.refreshing\)\s*\{[\s\S]*?\[self setNeedsRefresh\]')
 def test_preserved_speed_methods_exact(self):
  old=(B/'DYYYFloatSpeedButton.m').read_text()
  for sig in ['static NSArray<NSString *> *DYYYParsedSpeedOptionsFromString(', 'void updateSpeedButtonUI()', '- (void)handlePan:', '- (void)resetFadeTimer', '- (void)loadSavedPosition','- (void)stopTimers','+ (void)attachToWindow:']:
   self.assertEqual(function(old,sig),function(self.speed,sig),sig)
 def test_clear_timer_and_other_components_unchanged(self):
  for name in ['DYYYFloatClearButton.xm','DYYYFloatClearButton.h','DYYYCommentPlaybackCoordinator.m','DYYYCommentPlaybackHooks.xm','DYYYFullscreenCoordinator.m','DYYYManager.m','DYYYLoginBypassManager.m','DYYYSettingsHelper.m']:
   self.assertEqual((S/name).read_bytes(),(B/name).read_bytes(),name)

if __name__=='__main__':unittest.main(verbosity=2)
