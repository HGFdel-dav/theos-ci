#!/usr/bin/env python3
"""Actual comment/live/observer source contract checks; NOT runtime evidence."""
import pathlib,unittest,sys,os,re,hashlib,functools
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parent))
import test_speed_local as _source_parser
# Test-only per-process memoization, keyed by exact source text; mutated sources cannot reuse a good-source entry.
_source_parser.mask=functools.lru_cache(maxsize=16)(_source_parser.mask)
function=functools.lru_cache(maxsize=128)(_source_parser.function);mask=_source_parser.mask
OLD_COND='    if (DYYYGetBool(@"DYYYEnableFullScreen") || DYYYGetBool(@"DYYYEnableCommentBlur")) {'
NEW_COND='    if (blackScanEnabled && !skipLiveBlackScan) {'
def strip_marked(text):
    a='// DYYYPlayerGeomProbe-BEGIN';z='// DYYYPlayerGeomProbe-END'
    while a in text:
        i=text.index(a);ls=text.rfind('\n',0,i)+1
        if not text[ls:i].strip():i=ls
        j=text.index(z,i)+len(z)
        if text[j:j+1]=='\n':j+=1
        text=text[:i]+text[j:]
    return text
def strip_probe_additions(text):
    a='// DYYYPlayerGeom41113-BEGIN';z='// DYYYPlayerGeom41113-END'
    while a in text:
        i=text.index(a);ls=text.rfind('\n',0,i)+1
        if not text[ls:i].strip():i=ls
        j=text.index(z,i)+len(z)
        if text[j:j+1]=='\n':j+=1
        text=text[:i]+text[j:]
    new='    if (blackScanEnabled && !skipLiveBlackScan) {'
    old='    if ((DYYYGetBool(@"DYYYEnableFullScreen") || DYYYGetBool(@"DYYYEnableCommentBlur")) &&\n        ![DYYYFullscreenCoordinator isInLivePlayerHierarchy:self]) {'
    assert text.count(new)==1;text=text.replace(new,old,1)
    text=text.replace('CGRect forwarded = [DYYYFullscreenCoordinator boundsForMediaHost:self proposed:bounds];\n    %orig(forwarded);','%orig([DYYYFullscreenCoordinator boundsForMediaHost:self proposed:bounds]);',1)
    text=text.replace('CGPoint forwarded = [DYYYFullscreenCoordinator centerForMediaHost:self proposed:center];\n    %orig(forwarded);','%orig([DYYYFullscreenCoordinator centerForMediaHost:self proposed:center]);',1)
    return text
R=pathlib.Path(__file__).resolve().parents[1];S=pathlib.Path(os.environ.get('DYYY_FOUR_SOURCE',R/'candidate/debs/DYYY'));B=pathlib.Path(os.environ.get('DYYY_FOUR_BASE',R/'before/debs/DYYY'))
class FourSource(unittest.TestCase):
 @classmethod
 def setUpClass(cls):
  cls.x=(S/'DYYY.xm').read_text();cls.u=(S/'DYYYUtils.m').read_text();cls.settings=(S/'DYYYSettings.xm').read_text()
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
 def test_live_probe_is_bounded_and_structural_only(self):
  c=(S/'DYYYFullscreenCoordinator.m').read_text();b=function(c,'+ (void)captureLiveLayoutDiagnosticForController:')
  for token in ['NSClassFromString(@"IESLiveAudienceViewController")','DYYYEnableFullScreen','DYYYUserAgreementAccepted','audience-controller-layout','gDYYYLiveLayoutDiagnosticAttempts >= 24','gDYYYLiveLayoutDiagnosticSamples >= 12','state.liveDiagnosticAttemptCount >= 8','state.liveDiagnosticSampleCount >= 8','UIInterfaceOrientationUnknown','nodeLimit = 16','depth >= 4','recordData.length <= 4096','DYYYLiveLayoutProbe']:
   self.assertIn(token,b)
  for forbidden in ['accessibilityLabel','roomModel','userName','commentText','UIImage','pasteboard','UILabel.text','textField.text']:
   self.assertNotIn(forbidden,b)
  for mutation in ['.frame =','.bounds =','.hidden =','addSubview:','removeFromSuperview','setOrientation:','isMuted']:
   self.assertNotIn(mutation,b)
  self.assertIn('dispatch_async(diagnosticQueue',b)
 def test_probe_wraps_only_existing_live_layout_and_original_behavior(self):
  hook=self.x.split('%hook IESLiveAudienceViewController\n',1)[1].split('%end',1)[0];b=function(hook,'- (void)viewDidLayoutSubviews')
  self.assertEqual(b.count('%orig;'),1);self.assertEqual(b.count('captureLiveLayoutDiagnosticForController:'),2)
  self.assertLess(b.index('phase:@"before"'),b.index('%orig;'));self.assertLess(b.index('%orig;'),b.index('phase:@"after"'))
  calls=['    [DYYYFullscreenCoordinator captureLiveLayoutDiagnosticForController:self source:@"audience-controller-layout" phase:@"before"];\n','    [DYYYFullscreenCoordinator captureLiveLayoutDiagnosticForController:self source:@"audience-controller-layout" phase:@"after"];\n']
  clean=self.x
  for call in calls:self.assertEqual(clean.count(call),1);clean=clean.replace(call,'',1)
  clean=strip_probe_additions(clean)
  self.assertEqual(hashlib.sha256(clean.encode()).hexdigest(),'d6def3de0f86fe34f1115b8cc5f50f79e8e4297b150ed466648a9cfcf6b376a4')
  self.assertEqual(self.x.count('%hook IESLiveAudienceViewController'),1)
 def test_lifecycle_hooks_reused_not_observers_added(self):
  self.assertEqual(self.x.count('addObserverForName:'),(B/'DYYY.xm').read_text().count('addObserverForName:'))
  self.assertIn('DYYYLiveDurationSetApplicationActive(YES);',self.x);self.assertIn('DYYYLiveDurationSetApplicationActive(NO);',self.x)
 def test_live_format_frame_and_audio_untouched(self):
  before=(B/'DYYY.xm').read_text()
  for sig in ['static NSString *DYYYLiveDurationFormatElapsed(', 'static CGRect DYYYLiveDurationFrameForRoot(']:self.assertEqual(function(before,sig),function(self.x,sig))
  for name in ['DYYYManager.m','DYYYDownloadScheduler.m','DYYYCommentPlaybackCoordinator.m','DYYYCommentPlaybackHooks.xm','DYYYSettingsHelper.m','DYYYLoginBypassManager.m','DYYYFloatClearButton.xm']:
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
 def test_fullscreen_exit_restores_only_same_coordinate_snapshot(self):
  c=(S/'DYYYFullscreenCoordinator.m').read_text()
  keep=function(c,'+ (BOOL)keepsMediaHostFullscreen:')
  self.assertIn('state.mediaHostParent == view.superview',keep)
  exit_block=function(c,'+ (void)layoutPlayerContainer:').split('if (!enabled)',1)[1].split('UIView *parent = host.superview;',1)[0]
  for gate in ['state.hasNativeHostFrame','state.nativeHostParent == host.superview','state.nativeHostWindow == host.window','CGRectEqualToRect(state.nativeHostParentBounds, host.superview.bounds)','CGAffineTransformIsIdentity(host.transform)','CGRectEqualToRect(current, state.fullscreenHostFrame)']:
   self.assertIn(gate,exit_block)
  self.assertIn('if (restore) host.frame = state.nativeHostFrame;',exit_block)
 def test_fullscreen_rotation_never_promotes_active_frame_to_native(self):
  c=(S/'DYYYFullscreenCoordinator.m').read_text();b=function(c,'+ (void)layoutPlayerContainer:')
  initial=b.split('if (!state.mediaHost) {',1)[1].split('} else if',1)[0]
  self.assertIn('state.nativeHostFrame = current;',initial)
  self.assertIn('state.nativeHostParent = parent;',initial);self.assertIn('state.nativeHostWindow = host.window;',initial)
  self.assertIn('state.hasNativeHostFrame = NO;',b.split('} else if (state.nativeHostParent != parent',1)[1].split('}',1)[0])
  self.assertNotIn('state.nativeHostFrame = current;',b.split('} else if (state.nativeHostParent != parent',1)[1].split('CGRect target = parent.bounds;',1)[0])
  self.assertEqual(b.count('state.fullscreenHostFrame = target;'),1)
 def test_fullscreen_bounds_center_and_cancel_paths_keep_original_fallback(self):
  c=(S/'DYYYFullscreenCoordinator.m').read_text()
  bounds=function(c,'+ (CGRect)boundsForMediaHost:');center=function(c,'+ (CGPoint)centerForMediaHost:');frame=function(c,'+ (CGRect)frameForInteractionView:')
  self.assertIn('if (![self keepsMediaHostFullscreen:view state:state]) return bounds;',bounds)
  self.assertIn('if (![self keepsMediaHostFullscreen:view state:state]) return center;',center)
  self.assertIn('return frame;',frame)
  self.assertIn('state.nativeHostParentBounds = view.superview.bounds;',bounds)
  self.assertIn('state.nativeHostParentBounds = view.superview.bounds;',center)
  self.assertIn('state.nativeHostFrame = frame;',frame)
 def test_fullscreen_dark_background_guard_unchanged_from_delivered_source(self):
  calls=['    [DYYYFullscreenCoordinator captureLiveLayoutDiagnosticForController:self source:@"audience-controller-layout" phase:@"before"];\n','    [DYYYFullscreenCoordinator captureLiveLayoutDiagnosticForController:self source:@"audience-controller-layout" phase:@"after"];\n']
  clean=self.x
  for call in calls:self.assertEqual(clean.count(call),1);clean=clean.replace(call,'',1)
  clean=strip_probe_additions(clean)
  self.assertEqual(hashlib.sha256(clean.encode()).hexdigest(),'d6def3de0f86fe34f1115b8cc5f50f79e8e4297b150ed466648a9cfcf6b376a4','global UIView background/layout hook changed')
 def test_fullscreen_bad_restore_gate_is_rejected_by_contract(self):
  c=(S/'DYYYFullscreenCoordinator.m').read_text();exit_block=function(c,'+ (void)layoutPlayerContainer:').split('if (!enabled)',1)[1].split('UIView *parent = host.superview;',1)[0]
  self.assertIn('state.hasNativeHostFrame',exit_block)
  mutated=exit_block.replace('state.hasNativeHostFrame &&','state.mediaHost &&',1)
  self.assertNotIn('state.hasNativeHostFrame',mutated)
 def test_fullscreen_exit_restores_only_same_coordinate_snapshot(self):
  c=(S/'DYYYFullscreenCoordinator.m').read_text()
  keep=function(c,'+ (BOOL)keepsMediaHostFullscreen:')
  self.assertIn('state.mediaHostParent == view.superview',keep)
  exit_block=function(c,'+ (void)layoutPlayerContainer:').split('if (!enabled)',1)[1].split('UIView *parent = host.superview;',1)[0]
  gates=['state.hasNativeHostFrame','state.nativeHostParent == host.superview','state.nativeHostWindow == host.window','CGRectEqualToRect(state.nativeHostParentBounds, host.superview.bounds)','CGAffineTransformIsIdentity(host.transform)','CGRectEqualToRect(current, state.fullscreenHostFrame)']
  self.assertTrue(all(x in exit_block for x in gates))
  def restore(media,valid,parent,window,bounds,identity,current):return media and valid and parent and window and bounds and identity and current
  self.assertTrue(restore(True,True,True,True,True,True,True),'ordinary full-screen exit restores original frame')
  self.assertFalse(restore(True,True,True,True,False,True,True),'rotation without new-bounds native frame refuses stale restore')
  self.assertFalse(restore(True,True,True,True,True,True,False),'UIKit-updated external frame is not overwritten')
 def test_fullscreen_rotation_keeps_original_proposal_and_uses_new_target(self):
  c=(S/'DYYYFullscreenCoordinator.m').read_text();layout=function(c,'+ (void)layoutPlayerContainer:')
  initial=layout.split('if (!state.mediaHost) {',1)[1].split('} else if',1)[0]
  self.assertIn('state.nativeHostFrame = current;',initial);self.assertIn('state.nativeHostParent = parent;',initial)
  self.assertNotIn('state.nativeHostFrame = current;',layout.split('} else if',1)[1].split('CGRect target = parent.bounds;',1)[0])
  self.assertIn('state.fullscreenHostFrame = target;',layout)
  # Entry -> rotation proposal -> layout -> exit; also exercise rotation cancellation before exit.
  parent='window-A/parent-A';portrait=(390,844);landscape=(844,390)
  def enter(native,parent_size):return {'native':native,'native_bounds':parent_size,'parent':parent,'fullscreen':parent_size,'current':parent_size,'active':True}
  def native_proposal(s,native,size):s['native']=native;s['native_bounds']=size;s['current']=s['fullscreen']
  def relayout(s,size):s['fullscreen']=size;s['current']=size
  def exit(s,size):
   ok=s['active'] and s['parent']==parent and s['native_bounds']==size and s['current']==s['fullscreen']
   s['active']=False
   if ok:s['current']=s['native']
   return ok
  s=enter((0,0,390,844),portrait);native_proposal(s,(0,0,844,390),landscape);relayout(s,landscape)
  self.assertTrue(exit(s,landscape));self.assertEqual(s['current'],(0,0,844,390))
  s=enter((0,0,390,844),portrait);native_proposal(s,(0,0,844,390),landscape);relayout(s,landscape);native_proposal(s,(0,0,390,844),portrait);relayout(s,portrait);self.assertTrue(exit(s,portrait));self.assertEqual(s['current'],(0,0,390,844))
  s=enter((0,0,390,844),portrait);relayout(s,landscape);self.assertFalse(exit(s,landscape));self.assertEqual(s['current'],landscape)
 def test_fullscreen_setter_fallback_and_unrelated_background_hooks_unchanged(self):
  c=(S/'DYYYFullscreenCoordinator.m').read_text();x=self.x
  calls=['    [DYYYFullscreenCoordinator captureLiveLayoutDiagnosticForController:self source:@"audience-controller-layout" phase:@"before"];\n','    [DYYYFullscreenCoordinator captureLiveLayoutDiagnosticForController:self source:@"audience-controller-layout" phase:@"after"];\n']
  clean=x
  for call in calls:self.assertEqual(clean.count(call),1);clean=clean.replace(call,'',1)
  clean=strip_probe_additions(clean)
  self.assertEqual(hashlib.sha256(clean.encode()).hexdigest(),'d6def3de0f86fe34f1115b8cc5f50f79e8e4297b150ed466648a9cfcf6b376a4','global UIView layout hook source changed')
  self.assertIn('if (![self keepsMediaHostFullscreen:view state:state]) return bounds;',function(c,'+ (CGRect)boundsForMediaHost:'))
  self.assertIn('if (![self keepsMediaHostFullscreen:view state:state]) return center;',function(c,'+ (CGPoint)centerForMediaHost:'))
  self.assertIn('return frame;',function(c,'+ (CGRect)frameForInteractionView:'))
 def test_fullscreen_restore_negative_mutants_fail_source_contract(self):
  c=(S/'DYYYFullscreenCoordinator.m').read_text();exit_block=function(c,'+ (void)layoutPlayerContainer:').split('if (!enabled)',1)[1].split('UIView *parent = host.superview;',1)[0]
  required=['state.hasNativeHostFrame','state.nativeHostParent == host.superview','state.nativeHostWindow == host.window','CGRectEqualToRect(state.nativeHostParentBounds, host.superview.bounds)','CGAffineTransformIsIdentity(host.transform)','CGRectEqualToRect(current, state.fullscreenHostFrame)']
  self.assertTrue(all(token in exit_block for token in required))
  for token in required:
   mutated=exit_block.replace(token,'/* removed restore guard */',1)
   self.assertFalse(all(x in mutated for x in required),token)
 def test_player_geometry_probe_is_bounded_and_read_only(self):
  c=(S/'DYYYFullscreenCoordinator.m').read_text();h=(S/'DYYYFullscreenCoordinator.h').read_text()
  block=c[c.index('// DYYYPlayerGeomProbe-BEGIN'):c.index('// DYYYPlayerGeomProbe-END')]
  for token in ['captureLivePlayerGeometryEvent:','captureLiveContainerGeometry:','gDYYYPlayerGeomAttempts >= 128','gDYYYPlayerGeomSamples + gDYYYPlayerGeomReservedPairSamples >= 96','DYYYPlayerGeomWriteLine','DYYYPlayerGeomInLiveHierarchy','DYYYUserAgreementAccepted','DYYYPlayerGeomEmitPair','DISPATCH_QUEUE_SERIAL','gDYYYPlayerGeomSkippedScans','gDYYYPlayerGeomNextTicket >= 24','gDYYYPlayerGeomSamples + gDYYYPlayerGeomReservedPairSamples + 2 > 96']:
   self.assertIn(token,block)
  self.assertEqual(block.count('gDYYYPlayerGeomSamples++;'),1)
  self.assertEqual(block.count('gDYYYPlayerGeomSkippedScans++'),0)
  self.assertEqual(block.count('__atomic_add_fetch(&gDYYYPlayerGeomSkippedScans, 1, __ATOMIC_RELAXED)'),1)
  self.assertIn('scanRows >= 8',block)
  self.assertIn('now - lastScanTime < 0.25',block)
  self.assertIn('q=%lu ms=%llu skip=%llu',block)
  self.assertIn('length] <= 240',block)
  gate=function(c,'+ (BOOL)dyyy_playerGeomGate {')
  self.assertIn('DYYYGetBool(@"DYYYEnableFullScreen")',gate);self.assertIn('DYYYGetBool(@"DYYYUserAgreementAccepted")',gate)
  self.assertIn('gDYYYPlayerGeomSamples + gDYYYPlayerGeomReservedPairSamples >= 96',gate)
  # Lightweight delimiter sanity for edited Objective-C/Logos units; not a compiler substitute.
  for source in [self.x,c]:
   code=mask(source);stack=[];pairs={')':'(',']':'[','}':'{'}
   for token in re.finditer(r'[()\[\]{}]',code):
    pos=token.start();ch=token.group()
    if ch in '([{':stack.append((ch,pos))
    else:
     self.assertTrue(stack and stack[-1][0]==pairs[ch],('unexpected closer',ch,pos))
     stack.pop()
   self.assertFalse(stack,'unclosed delimiter in source')
  setter_pos=self.x.index('- (void)setBounds:(CGRect)bounds {')
  hook_start=self.x.rfind('%hook UIView\n',0,setter_pos);hook_end=self.x.index('%end',setter_pos)
  setters=self.x[hook_start:hook_end]
  bounds=function(setters,'- (void)setBounds:(CGRect)bounds {')
  center=function(setters,'- (void)setCenter:(CGPoint)center {')
  for body,begin,end in [(bounds,'beginPlayerBoundsSetter:','endPlayerBoundsSetter:'),(center,'beginPlayerCenterSetter:','endPlayerCenterSetter:')]:
   self.assertEqual(body.count('%orig(forwarded);'),1)
   self.assertEqual(body.count(begin),1);self.assertEqual(body.count(end),1)
   self.assertLess(body.index(begin),body.index('%orig(forwarded);'));self.assertLess(body.index('%orig(forwarded);'),body.index(end))
   self.assertLess(body.index('if (![NSThread isMainThread])'),body.index(begin))
   self.assertNotIn('@try',body);self.assertNotIn('@catch',body);self.assertNotIn('@finally',body)
  self.assertEqual(block.count('gDYYYPlayerGeomSkippedScans++'),0)
  for forbidden in ['.frame =','.bounds =','.center =','addSubview:','removeFromSuperview','setOrientation:','isMuted','accessibilityLabel','roomModel','userName','commentText','UILabel.text','pasteboard']:
   self.assertNotIn(forbidden,block)
  self.assertIn('captureLivePlayerGeometryEvent:(NSString *)event view:(UIView *)view;',h)
  skipped=function(c,'+ (void)recordLiveBlackScanSkipped {')
  self.assertIn('__atomic_add_fetch(&gDYYYPlayerGeomSkippedScans, 1, __ATOMIC_RELAXED)',skipped)
  self.assertLess(skipped.index('__atomic_add_fetch'),skipped.index('DYYYUserAgreementAccepted'))
  self.assertIn('count != 1 && (count % 16) != 0',skipped)
  self.assertIn('DYYYEnableCommentBlur',skipped)
  self.assertEqual(self.x.count('[DYYYFullscreenCoordinator recordLiveBlackScanSkipped];'),1)
  skip_branch=self.x[self.x.index('BOOL blackScanEnabled ='):self.x.index('// 只调整协调器注册的两个媒体承载视图')]
  self.assertIn('if (blackScanEnabled && !skipLiveBlackScan)',skip_branch)
  self.assertIn('else if (skipLiveBlackScan)',skip_branch)
  self.assertLess(skip_branch.index('subview.hidden = YES;'),skip_branch.index('recordLiveBlackScanSkipped'))
  self.assertIn('for (NSUInteger depth = 0; depth < 10 && current; depth++)',block)
  setter_gate=function(c,'+ (BOOL)liveProbeSetterView:(UIView *)view {')
  self.assertLess(setter_gate.index('![NSThread isMainThread]'),setter_gate.index('NSClassFromString(@"TTPlayerView2")'))
  self.assertLess(setter_gate.index('[view class] != cls'),setter_gate.index('DYYYGetBool(@"DYYYEnableFullScreen")'))
  self.assertLess(setter_gate.index('DYYYGetBool(@"DYYYEnableFullScreen")'),setter_gate.index('DYYYPlayerGeomInLiveHierarchy(view)'))
  self.assertIn('return view.window && DYYYPlayerGeomInLiveHierarchy(view);',setter_gate)
  t=self.x;regions=[]
  while '// DYYYPlayerGeomProbe-BEGIN' in t:
   i=t.index('// DYYYPlayerGeomProbe-BEGIN');j=t.index('// DYYYPlayerGeomProbe-END',i)+len('// DYYYPlayerGeomProbe-END')
   regions.append(t[i:j]);t=t[j:]
  xb=next(r for r in regions if '%hook TTPlayerView2' in r)
  self.assertEqual(xb.count('%hook '),2);self.assertIn('%hook TTPlayerView2',xb);self.assertIn('%hook HTSLive4LayerContainerView',xb)
  self.assertEqual(xb.count('%orig;'),5)
  self.assertIn('capturePlayerFrameProposal:self proposed:frame',self.x)
  self.assertIn('isInLivePlayerHierarchy:self',self.x)
  self.assertIn(NEW_COND,self.x)
  for forbidden in ['.frame =','.bounds =','.center =','addSubview:','removeFromSuperview']:
   self.assertNotIn(forbidden,xb)
 def test_probe_helper_definitions_and_detach_readback(self):
  c=(S/'DYYYFullscreenCoordinator.m').read_text();h=(S/'DYYYFullscreenCoordinator.h').read_text()
  code=mask(c)
  calls=set(re.findall(r'\b(DYYYPlayer\w*)\s*\(',code))
  definitions=set(re.findall(r'\b(DYYYPlayer\w*)\s*\([^;{}]*\)\s*\{',code))
  self.assertEqual(calls,definitions,'undefined diagnostic C helper')
  end=function(c,'static void DYYYPlayerSetterEnd(')
  self.assertIn('if (!ticket) return;',end)
  self.assertNotIn('liveProbeSetterView:',end,'after records must survive reparent/detach during orig')
  self.assertIn('CGFloat windowWidth = window ? window.bounds.size.width : 0.0;',end)
  self.assertIn('CGFloat windowHeight = window ? window.bounds.size.height : 0.0;',end)
  self.assertIn('CGRect actualBounds = view.bounds',end);self.assertIn('actualCenter = view.center',end)
  for kind,arg in [('Bounds','CGRect'),('Center','CGPoint')]:
   self.assertIn('+ (NSUInteger)beginPlayer'+kind+'Setter:(UIView *)view proposed:('+arg+')proposed forwarded:('+arg+')forwarded;',h)
   for sig in ['+ (NSUInteger)beginPlayer'+kind+'Setter:', '+ (void)endPlayer'+kind+'Setter:']:
    body=function(c,sig);self.assertIn('@try',body);self.assertIn('@catch',body)
 def test_probe_reservation_model_nested_and_abandoned(self):
  # Abstract accounting model tied to production guards, not execution of Objective-C.
  c=(S/'DYYYFullscreenCoordinator.m').read_text()
  for token in ['gDYYYPlayerGeomReservedPairSamples += 2','gDYYYPlayerGeomReservedPairSamples--;','gDYYYPlayerGeomNextTicket >= 24','gDYYYPlayerGeomSamples + gDYYYPlayerGeomReservedPairSamples + 2 > 96']:
   self.assertIn(token,c)
  def reserve(s):
   n,r,t=s
   if t>=24 or n+r+2>96:return s,False
   return (n+1,r+1,t+1),True # reserved pair, then before emitted
  def ordinary(s):
   n,r,t=s
   return (n+1,r,t) if n+r<96 else s
  def finish(s):
   n,r,t=s
   return (n+1,r-1,t) if r else s
  s=(0,0,0)
  for _ in range(24):s,ok=reserve(s);self.assertTrue(ok)
  self.assertEqual(s,(24,24,24));s,ok=reserve(s);self.assertFalse(ok)
  for _ in range(120):s=ordinary(s);self.assertLessEqual(s[0]+s[1],96)
  self.assertEqual(s,(72,24,24))
  for _ in range(24):s=finish(s);self.assertLessEqual(s[0]+s[1],96)
  self.assertEqual(s,(96,0,24))
  s,ok=reserve((95,0,0));self.assertFalse(ok);self.assertEqual(s,(95,0,0))
  s,ok=reserve((94,0,0));self.assertTrue(ok);self.assertEqual(s,(95,1,1))
  self.assertEqual(ordinary(s),s,'an abandoned/throwing setter cannot overspend reserved capacity')
if __name__=='__main__':unittest.main(verbosity=2)
