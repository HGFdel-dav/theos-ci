#!/usr/bin/env python3
"""Source contracts only; this does not execute UIKit, Foundation timers or measure CPU."""
import hashlib, json, os, pathlib, re, unittest
ROOT=pathlib.Path(__file__).resolve().parents[1]
SOURCE=pathlib.Path(os.environ.get('DYYY_CPU_SOURCE',ROOT/'source'))
BEFORE=ROOT/'before'
CHANGED={'DYYYFloatClearButton.xm','DYYYFloatClearButton.h','DYYYFloatingButtonCoordinator.m','DYYYConstants.h','control'}

def read(name,root=SOURCE): return (root/name).read_text()
def method(text,signature):
    marker=signature+' {'
    assert text.count(marker)==1,('method marker',signature)
    start=text.index(marker); i=start+len(marker); level=1; quote=None; line=False; block=False
    while i<len(text):
        c=text[i]; nxt=text[i:i+2]
        if line:
            if c=='\n': line=False
        elif block:
            if nxt=='*/': block=False; i+=1
        elif quote:
            if c=='\\': i+=1
            elif c==quote: quote=None
        elif nxt=='//': line=True; i+=1
        elif nxt=='/*': block=True; i+=1
        elif c in ('"',"'"): quote=c
        elif c=='{': level+=1
        elif c=='}':
            level-=1
            if not level: return text[start:i+1]
        i+=1
    raise AssertionError('unclosed method '+signature)
def strip_comments(text):
    return re.sub(r'/\*.*?\*/|//[^\n]*','',text,flags=re.S)

def normalized_clear(text):
    old=read('DYYYFloatClearButton.xm',BEFORE)
    text=text.replace('@property(nonatomic, assign) BOOL dyyyMaintenanceApplicationActive;\n- (BOOL)dyyyShouldRunPeriodicCheck;\n- (void)stopPeriodicCheck;\n','')
    text=text.replace('        self.dyyyMaintenanceApplicationActive = UIApplication.sharedApplication.applicationState == UIApplicationStateActive;\n','')
    span='\n\n'.join(method(text,s) for s in ('- (BOOL)dyyyShouldRunPeriodicCheck','- (void)updatePeriodicCheckForApplicationActive:(BOOL)active','- (void)stopPeriodicCheck','- (void)startPeriodicCheck'))
    assert text.count(span)==1
    text=text.replace(span,method(old,'- (void)startPeriodicCheck'))
    current=method(text,'- (void)stopTimers'); text=text.replace(current,current.replace('    [self stopPeriodicCheck];','    if (self.checkTimer) {\n        [self.checkTimer invalidate];\n        self.checkTimer = nil;\n    }'))
    text=text.replace('    self.isElementsHidden = YES;\n    [self startPeriodicCheck];','    self.isElementsHidden = YES;')
    text=text.replace('    self.isElementsHidden = NO;\n    [self stopPeriodicCheck];','    self.isElementsHidden = NO;')
    return text

class SourceContracts(unittest.TestCase):
    def setUp(self): self.clear=read('DYYYFloatClearButton.xm')
    def test_01_before_matches_delivered83_git_manifest(self):
        manifest=json.loads((ROOT/'evidence/BASELINE-MANIFEST.json').read_text())
        self.assertEqual(manifest['commit'],'81342042c2092c3a4fe6a24d0b351db458767c22')
        for p in BEFORE.iterdir():
            row=manifest['files']['debs/DYYY/'+p.name]; data=p.read_bytes()
            self.assertEqual(hashlib.sha256(data).hexdigest(),row['sha256'],p.name)
            self.assertEqual(hashlib.sha1(b'blob '+str(len(data)).encode()+b'\0'+data).hexdigest(),row['git_blob'])
            self.assertEqual(p.stat().st_mode&511,int(row['mode'][-3:],8))
    def test_02_full83_product_only_authorized_five_changed(self):
        self.assertEqual({p.name for p in SOURCE.iterdir()},{p.name for p in BEFORE.iterdir()})
        changed={p.name for p in SOURCE.iterdir() if p.read_bytes()!=(BEFORE/p.name).read_bytes()}
        self.assertEqual(changed,CHANGED)
        for p in SOURCE.iterdir(): self.assertEqual(p.stat().st_mode&511,(BEFORE/p.name).stat().st_mode&511)
    def test_03_clear_inverse_preserves_every_other_byte(self): self.assertEqual(normalized_clear(self.clear),read('DYYYFloatClearButton.xm',BEFORE))
    def test_04_coordinator_only_one_lifecycle_forward(self):
        extra='        // 复用现有生命周期通知；闲置/后台不轮询，恢复后仅启动必要的清屏巡检。\n        [hideButton updatePeriodicCheckForApplicationActive:coordinator.applicationActive];\n'
        text=read('DYYYFloatingButtonCoordinator.m'); self.assertEqual(text.count(extra),1)
        self.assertEqual(text.replace(extra,''),read('DYYYFloatingButtonCoordinator.m',BEFORE))
        refresh=method(text,'+ (void)refresh')
        self.assertLess(refresh.index('hideButton.homePurificationActive ='),refresh.index('[hideButton updatePeriodicCheck'))
        self.assertLess(refresh.index('if (!NSThread.isMainThread)'),refresh.index('[hideButton updatePeriodicCheck'))
    def test_05_public_declaration_only(self):
        line='- (void)updatePeriodicCheckForApplicationActive:(BOOL)active;\n'
        current=read('DYYYFloatClearButton.h'); self.assertEqual(current.count(line),1)
        self.assertEqual(current.replace(line,''),read('DYYYFloatClearButton.h',BEFORE))
    def test_06_version_only_once_and_old_controls(self):
        for name in ('DYYYConstants.h','control'):
            self.assertEqual(read(name).replace('2.3-1+niubi41.1.3','2.3-1+niubi41.1.2'),read(name,BEFORE))
            self.assertEqual(read(name).count('2.3-1+niubi41.1.3'),1)
    def test_07_needed_policy_three_facts_not_button_hidden(self):
        needed=strip_comments(method(self.clear,'- (BOOL)dyyyShouldRunPeriodicCheck'))
        self.assertIn('return self.window != nil && self.isElementsHidden && self.dyyyMaintenanceApplicationActive;',needed)
        self.assertNotIn('self.hidden',needed)
        self.assertEqual(needed.count('return '),1)
    def test_08_initial_activity_is_snapshot_not_new_observer(self):
        init=method(self.clear,'- (instancetype)initWithFrame:(CGRect)frame')
        self.assertIn('self.dyyyMaintenanceApplicationActive = UIApplication.sharedApplication.applicationState == UIApplicationStateActive;',init)
        self.assertEqual(self.clear.count('addObserver'),read('DYYYFloatClearButton.xm',BEFORE).count('addObserver'))
    def test_09_start_main_thread_before_any_timer_effect(self):
        start=method(self.clear,'- (void)startPeriodicCheck')
        off=start[:start.index('    if (![self dyyyShouldRunPeriodicCheck])')]
        self.assertIn('if (!NSThread.isMainThread)',off)
        self.assertIn('dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf startPeriodicCheck]; });',off)
        self.assertIn('return;',off)
        self.assertNotIn('invalidate',off)
        self.assertLess(start.index('if (![self dyyyShouldRunPeriodicCheck])'),start.index('if (self.checkTimer.isValid) return;'))
        self.assertLess(start.index('if (self.checkTimer.isValid) return;'),start.index('scheduledTimerWithTimeInterval'))
    def test_10_current_active_timer_preserved_and_old_invalid_stopped(self):
        start=method(self.clear,'- (void)startPeriodicCheck')
        self.assertIn('    if (self.checkTimer.isValid) return;\n    [self stopPeriodicCheck];',start)
        self.assertIn('if (![self dyyyShouldRunPeriodicCheck]) {\n        [self stopPeriodicCheck];\n        return;\n    }',start)
    def test_11_schedule_same_interval_repeat_and_default_mode(self):
        start=method(self.clear,'- (void)startPeriodicCheck'); old=method(read('DYYYFloatClearButton.xm',BEFORE),'- (void)startPeriodicCheck')
        self.assertEqual(re.search(r'\[NSTimer scheduledTimerWithTimeInterval:([^\n]+)',start).group(1),re.search(r'\[NSTimer scheduledTimerWithTimeInterval:([^\n]+)',old).group(1))
        self.assertIn('repeats:YES',start); self.assertNotIn('addTimer:',start)
        self.assertNotIn('tolerance',start); self.assertEqual(start.count('scheduledTimerWithTimeInterval:'),1)
    def test_12_owner_and_old_callback_cancel_only_themselves(self):
        start=method(self.clear,'- (void)startPeriodicCheck')
        self.assertIn('__weak __typeof(self) weakSelf = self;',start)
        self.assertIn('__strong __typeof(weakSelf) strongSelf = weakSelf;',start)
        self.assertIn('if (!strongSelf || strongSelf.checkTimer != timer) {\n                                                            [timer invalidate];\n                                                            return;\n                                                        }',start)
        self.assertLess(start.index('strongSelf.checkTimer != timer'),start.index('if (![strongSelf dyyyShouldRunPeriodicCheck])'))
        self.assertEqual(start.count('[strongSelf hideUIElements];'),1)
    def test_13_callback_revalidates_facts_before_work(self):
        start=method(self.clear,'- (void)startPeriodicCheck')
        self.assertIn('if (![strongSelf dyyyShouldRunPeriodicCheck]) {\n                                                            [strongSelf stopPeriodicCheck];\n                                                            return;\n                                                        }',start)
        self.assertLess(start.index('if (![strongSelf dyyyShouldRunPeriodicCheck])'),start.index('[strongSelf hideUIElements];'))
        self.assertIn('    self.checkTimer = timer;',start)
    def test_14_stop_periodic_does_not_touch_fade(self):
        stop=method(self.clear,'- (void)stopPeriodicCheck')
        self.assertEqual(stop,'- (void)stopPeriodicCheck {\n    [self.checkTimer invalidate];\n    self.checkTimer = nil;\n}')
        self.assertNotIn('fade',stop)
        self.assertIn('[self stopPeriodicCheck];',method(self.clear,'- (void)stopTimers'))
    def test_15_enter_and_exit_hook_before_original_return(self):
        hide=method(self.clear,'- (void)hideUIElements'); reset=method(self.clear,'- (void)safeResetState')
        self.assertIn('self.isElementsHidden = YES;\n    [self startPeriodicCheck];',hide)
        self.assertLess(hide.index('[self startPeriodicCheck];'),hide.index('if (entering)'))
        self.assertIn('self.isElementsHidden = NO;\n    [self stopPeriodicCheck];',reset)
        self.assertIn('self.manualClearActive = NO;',reset); self.assertIn('_homePurificationActive = NO;',reset)
    def test_16_main_thread_activity_forward_is_only_new_async(self):
        sync=method(self.clear,'- (void)updatePeriodicCheckForApplicationActive:(BOOL)active')
        self.assertIn('if (!NSThread.isMainThread)',sync)
        self.assertIn('dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf updatePeriodicCheckForApplicationActive:active]; });',sync)
        self.assertIn('self.dyyyMaintenanceApplicationActive = active;\n    [self startPeriodicCheck];',sync)
        self.assertNotIn('setBool:',sync); self.assertNotIn('pause',sync)
    def test_17_two_intents_unchanged_and_detach_stops(self):
        for sig in ('- (void)updateClearState','- (void)setHomePurificationActive:(BOOL)active','- (void)didMoveToWindow','- (void)handleTap','- (void)handlePan:(UIPanGestureRecognizer *)gesture','- (void)resetFadeTimer','- (void)dealloc'):
            self.assertEqual(method(self.clear,sig),method(read('DYYYFloatClearButton.xm',BEFORE),sig),sig)
        self.assertIn('BOOL shouldHide = self.manualClearActive || self.homePurificationActive;',self.clear)
    def test_18_original_speed_listen_quality_and_regex_unmodified(self):
        for name in ('DYYY.xm','DYYYFloatSpeedButton.m','DYYYUtils.h','DYYYUtils.m','DYYYSettings.xm','DYYYSettingsHelper.m','DYYYFullscreenCoordinator.m','Makefile','DYYY.plist'):
            self.assertEqual((SOURCE/name).read_bytes(),(BEFORE/name).read_bytes(),name)
    def test_19_no_sampling_private_preload_or_monitor_hooks_added(self):
        self.assertEqual(self.clear.count('%hook'),read('DYYYFloatClearButton.xm',BEFORE).count('%hook'))
        for word in ('samplingCPU','BDPRuntimePreloadCenter','AWEFeedPreloadManager','127.0.0.1','CADisplayLink'):
            self.assertEqual(self.clear.count(word),read('DYYYFloatClearButton.xm',BEFORE).count(word))
    def test_20_source_tests_are_not_native_or_cpu_results(self):
        self.assertTrue((ROOT/'AUTHORIZATION-AND-BASELINE.json').is_file())
        self.assertFalse(json.loads((ROOT/'AUTHORIZATION-AND-BASELINE.json').read_text())['runtime_performance_evidence'])

if __name__=='__main__': unittest.main(verbosity=2)
