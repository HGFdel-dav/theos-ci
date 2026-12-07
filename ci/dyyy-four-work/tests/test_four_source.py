#!/usr/bin/env python3
"""Actual comment/live/observer source contract checks; NOT runtime evidence."""
import pathlib,unittest,sys,os,re
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parent));from test_speed_local import function
R=pathlib.Path(__file__).resolve().parents[1];S=pathlib.Path(os.environ.get('DYYY_FOUR_SOURCE',R/'candidate/debs/DYYY'));B=R/'before/debs/DYYY'
class FourSource(unittest.TestCase):
 @classmethod
 def setUpClass(cls):cls.x=(S/'DYYY.xm').read_text();cls.u=(S/'DYYYUtils.m').read_text();cls.settings=(S/'DYYYSettings.xm').read_text()
 def test_comment_one_multiclass_discovery(self):
  block=self.x[self.x.index('Class containerViewClass = NSClassFromString(@"AWECommentInputViewSwiftImpl.CommentInputContainerView")'):self.x.index('Class containerViewClass = NSClassFromString(@"AWECommentInputViewSwiftImpl.CommentInputContainerView")')+4500]
  self.assertEqual(block.count('findAllSubviewsOfClasses:inputClasses inContainer:self.view'),1)
  self.assertNotIn('findAllSubviewsOfClass:containerViewClass',block)
  self.assertEqual(block.count('findAllSubviewsOfClass:middleContainerClass'),1)
  self.assertIn('if (inputMaterialWasApplied && middleContainerClass)',block)
  self.assertIn('inputMaterialWasApplied = YES;',block)
  self.assertIn('inputViews[containerViewClass ? 1 : 0]',block)
 def test_multiclass_reuses_existing_traversal(self):
  body=function(self.u,'+ (NSArray<NSArray<UIView *> *> *)findAllSubviewsOfClasses:')
  self.assertEqual(body.count('_traverseViewHierarchy:'),1);self.assertIn('forClass:[UIView class]',body);self.assertIn('isKindOfClass:targetClasses[index]',body);self.assertIn('return NO;',body);self.assertNotIn('static ',body)
 def test_blur_effects_initialized_once(self):
  b=function(self.u,'+ (void)applyBlurEffectToView:')
  self.assertIn('dispatch_once(&blurEffectsOnceToken',b);self.assertEqual(b.count('effectWithStyle:'),2)
  self.assertIn('if (![existingBlurView.effect isEqual:blurEffect])',b);self.assertIn('if (existingBlurView.alpha != (CGFloat)userTransparency)',b)
 def test_original_traversal_and_fixed_regex_preserved(self):
  before=(B/'DYYYUtils.m').read_text()
  for sig in ['+ (NSArray<__kindof UIView *> *)findAllSubviewsOfClass:', '+ (NSRegularExpression * _Nullable)fixedRegularExpressionForPurpose:']:
   self.assertEqual(function(before,sig),function(self.u,sig),sig)
 def test_live_timer_checks_activity_and_window_before_create(self):
  b=function(self.x,'static void DYYYLiveDurationEnsureTimer(')
  for tok in ['!root.window','!DYYYGetBool(@"DYYYShowLiveDuration")','!DYYYLiveDurationApplicationIsActive()']:
   self.assertIn(tok,b);self.assertLess(b.index(tok),b.index('timerWithTimeInterval:1.0'))
  self.assertIn('if (timer && timer.isValid)',b);self.assertIn('NSRunLoopCommonModes',b)
 def test_live_tick_checks_timer_identity_before_cleanup(self):
  b=function(self.x,'- (void)tick:(NSTimer *)timer')
  marker='objc_getAssociatedObject(root, kDYYYLiveDurationTimerKey) != timer';self.assertIn(marker,b);self.assertLess(b.index(marker),b.index('if (!root.window)'));self.assertIn('[timer invalidate];',b)
 def test_live_inactive_keeps_room_and_position(self):
  b=function(self.x,'static void DYYYLiveDurationSetApplicationActive(')
  self.assertIn('DYYYLiveDurationTrackedRoots().allObjects',b);self.assertIn('if (!active)',b)
  inactive=b.split('if (!active)',1)[1].split('} else',1)[0];self.assertIn('DYYYLiveDurationStopTimer(root)',inactive);self.assertNotIn('DYYYLiveDurationRemoveFromView',inactive)
  self.assertLess(b.index('DYYYLiveDurationUpdateView(root)'),b.index('DYYYLiveDurationEnsureTimer(root)'))
 def test_live_disabled_cleanup_precedes_activity_skip(self):
  b=function(self.x,'static void DYYYLiveDurationUpdateView(')
  self.assertLess(b.index('DYYYLiveDurationRemoveFromView(root)'),b.index('!DYYYLiveDurationApplicationIsActive()'))
 def test_live_controller_lazy_load_gate(self):
  b=function(self.x,'static UIView *DYYYLiveDurationRootForController(')
  self.assertIn('return controller.viewIfLoaded;',b);self.assertIn('!DYYYGetBool(@"DYYYShowLiveDuration")',b)
  self.assertNotIn('DYYYLiveDurationInstallOnView(self.view,',self.x);self.assertNotIn('DYYYLiveDurationInstallOnView(viewController.view,',self.x)
  self.assertNotIn('DYYYLiveDurationRemoveFromView(self.view);',self.x);self.assertNotIn('DYYYLiveDurationRemoveFromView(viewController.view);',self.x)
 def test_live_detached_install_cleans_before_state_write(self):
  b=function(self.x,'static void DYYYLiveDurationInstallOnView(')
  self.assertIn('if (!root.window)',b);self.assertIn('[DYYYLiveDurationTrackedRoots() addObject:root]',b)
  detached=b.index('if (!root.window)');tracked=b.index('[DYYYLiveDurationTrackedRoots() addObject:root]')
  self.assertLess(detached,tracked);cleanup=b[detached:tracked];self.assertIn('DYYYLiveDurationRemoveFromView(root);',cleanup);self.assertIn('return;',cleanup)
 def test_live_layout_no_second_update(self):
  block=self.x.split('%hook IESLiveAudienceViewController\n',1)[1].split('%end',1)[0];b=function(block,'- (void)viewDidLayoutSubviews')
  self.assertEqual(b.count('DYYYLiveDurationInstallOnView('),1);self.assertNotIn('DYYYLiveDurationUpdateView',b)
 def test_lifecycle_hooks_reused_not_observers_added(self):
  self.assertEqual(self.x.count('addObserverForName:'),(B/'DYYY.xm').read_text().count('addObserverForName:'))
  self.assertIn('DYYYLiveDurationSetApplicationActive(YES);',self.x);self.assertIn('DYYYLiveDurationSetApplicationActive(NO);',self.x)
 def test_live_format_frame_and_audio_untouched(self):
  before=(B/'DYYY.xm').read_text()
  for sig in ['static NSString *DYYYLiveDurationFormatElapsed(', 'static CGRect DYYYLiveDurationFrameForRoot(']:self.assertEqual(function(before,sig),function(self.x,sig))
  for name in ['DYYYManager.m','DYYYDownloadScheduler.m','DYYYCommentPlaybackCoordinator.m','DYYYCommentPlaybackHooks.xm','DYYYFullscreenCoordinator.m','DYYYSettingsHelper.m','DYYYLoginBypassManager.m','DYYYFloatClearButton.xm']:
   self.assertEqual((S/name).read_bytes(),(B/name).read_bytes(),name)
 def test_observer_item_owned_not_global(self):
  self.assertNotIn('dyyyRemoteConfigChangedToken',self.settings);self.assertIn('__weak AWESettingItemModel *_owner;',self.settings)
  self.assertIn('DYYYInstallRemoteConfigObserver(checkUpdateItemRef, refreshConfigConflictState);',self.settings)
  self.assertIn('objc_setAssociatedObject(owner, &kDYYYRemoteConfigObserverKey, observation, OBJC_ASSOCIATION_RETAIN_NONATOMIC)',self.settings)
 def test_observer_queued_callbacks_require_current_identity(self):
  b=function(self.settings,'- (void)refreshIfCurrent')
  self.assertIn('!_active || !_token || !owner || objc_getAssociatedObject(owner, &kDYYYRemoteConfigObserverKey) != self',b)
  self.assertIn('objc_precise_lifetime',b);self.assertIn('@synchronized (self)',b)
 def test_observer_invalidate_before_remove(self):
  b=function(self.settings,'- (void)invalidate')
  self.assertIn('_refreshState = nil;',b);self.assertIn('_token = nil;',b);self.assertLess(b.index('_active = NO;'),b.index('removeObserver:token'))
  observation=self.settings.split('@implementation DYYYRemoteConfigObservation\n',1)[1].split('\n@end',1)[0]
  self.assertIn('[self invalidate];',function(observation,'- (void)dealloc'))
 def test_observer_refresh_owner_not_retained_by_block(self):
  for name in ['remoteURLItemRef','checkUpdateItemRef','loadConfigItemRef','deleteConfigItemRef']:
   self.assertIn('__block __weak AWESettingItemModel *'+name,self.settings)
  self.assertIn('__weak DYYYRemoteConfigObservation *weakObservation = self;',self.settings);self.assertIn('__weak AWESettingItemModel *weakCheckUpdateItem = item;',self.settings)
 def test_observer_install_after_all_targets_exist(self):
  install=self.settings.index('DYYYInstallRemoteConfigObserver(checkUpdateItemRef, refreshConfigConflictState);')
  self.assertLess(self.settings.index('checkUpdateItemRef = item;'),install);self.assertLess(self.settings.index('[hotUpdateItems addObject:item];'),install)
if __name__=='__main__':unittest.main(verbosity=2)
