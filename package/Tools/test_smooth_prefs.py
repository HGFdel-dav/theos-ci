#!/usr/bin/env python3
"""Portable behavior/source contracts only: NOT Objective-C, Apple or iOS execution."""
import copy
import math
from pathlib import Path
import plistlib
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
SRC = (ROOT / 'Sources/Prefs/STPrefs.m').read_text()
PLIST = plistlib.loads((ROOT / 'Resources/Root.plist').read_bytes())

class Pane:
    """Small event-order model corresponding to the production lifecycle guards."""
    def __init__(self):
        self.visible = False
        self.generation = 0
        self.scheduled = False
        self.refreshing = False
        self.again = False
        self.snapshot = None
        self.saving = False
        self.failed = False
        self.writes = 0
        self.alerts = 0
        self.reloads = 0
    def appear(self):
        self.visible = True
        self.generation += 1
        self.snapshot = None
        self.notify()
    def leave(self):
        self.visible = False
        self.generation += 1
        self.scheduled = False
    def notify(self):
        if not self.visible: return
        if self.refreshing: self.again = True
        else: self.scheduled = True
    def begin(self):
        if not self.scheduled or not self.visible: return None
        self.scheduled = False
        self.refreshing = True
        return self.generation
    def finish(self, generation, snapshot):
        self.refreshing = False
        if not self.visible or generation != self.generation:
            if self.visible: self.notify()
            return
        self.reloads += snapshot != self.snapshot
        self.snapshot = snapshot
        if self.failed and not self.saving:
            self.failed = False
            self.alerts += 1
        if self.again:
            self.again = False
            self.notify()
    def save(self):
        if not self.visible or self.snapshot is None or self.saving: return False
        self.saving = True
        self.writes += 1
        return True
    def saved(self, ok):
        self.saving = False
        self.failed = not ok
        self.snapshot = None
        self.notify()

DEVICE = {'hw.machine': 'iPhone13,2', 'kern.osversion': '19F77'}
BOOT = {'seconds': 100, 'microseconds': 7}
def valid_receipt(s, enabled=False, floor=0, mtime=0, settings=None, selected=None, capacity_record=None, journal_error=False):
    if not isinstance(s, dict) or s.get('schema') != 5: return False
    if s.get('parameterPolicy') != 'explicit-core-v2': return False
    if journal_error or s.get('capacityPolicy') != 'increase-only-19F77-v1': return False
    if s.get('capacityRecord') != (capacity_record if capacity_record is not None else {}): return False
    if s.get('settingsSnapshot') != (settings if settings is not None else {}): return False
    if s.get('protectionSnapshot') != (selected if selected is not None else []): return False
    if s.get('device') != DEVICE or s.get('boot') != BOOT: return False
    t = s.get('takenAt')
    if not isinstance(t, (int, float)) or not math.isfinite(t): return False
    if t < max(100, floor, mtime) or t > 1005: return False
    if type(s.get('tuningEnabled')) is not bool or s['tuningEnabled'] != enabled: return False
    return s.get('state') in ('applied', 'partial', 'disabled', 'failed', 'conflict') and isinstance(s.get('features'), dict)

def receipt():
    return dict(schema=5, parameterPolicy='explicit-core-v2', device=DEVICE.copy(), boot=BOOT.copy(), takenAt=950.5,
                settingsSnapshot={}, protectionSnapshot=[], capacityPolicy='increase-only-19F77-v1', capacityRecord={},
                tuningEnabled=False, state='disabled', features={k: {'state': 'disabled', 'reason': 'off'} for k in ('freezer', 'capacity', 'protection')})

class Behavior(unittest.TestCase):
    def ready(self):
        p=Pane();p.appear();p.finish(p.begin(), {'enabled':False});return p
    def test_normal_read_save_readback(self):
        p=self.ready();self.assertTrue(p.save());p.saved(True)
        self.assertIsNone(p.snapshot);p.finish(p.begin(), {'enabled': True})
        self.assertEqual(p.snapshot, {'enabled':True});self.assertEqual(p.alerts,0)
    def test_cancel_without_click_never_writes(self):
        p=self.ready();p.leave();self.assertEqual(p.writes,0)
    def test_leave_before_debounce_cancels_read(self):
        p=Pane();p.appear();p.leave();self.assertIsNone(p.begin())
    def test_late_read_after_exit_not_displayed(self):
        p=Pane();p.appear();g=p.begin();p.leave();p.finish(g, {'old':1})
        self.assertIsNone(p.snapshot);self.assertEqual(p.reloads,0)
    def test_return_rejects_previous_generation(self):
        p=Pane();p.appear();g=p.begin();p.leave();p.appear();p.finish(g, {'old':1})
        self.assertIsNone(p.snapshot);p.finish(p.begin(), {'new':1});self.assertEqual(p.snapshot,{'new':1})
    def test_repeat_click_blocked(self):
        p=self.ready();self.assertTrue(p.save());self.assertFalse(p.save());self.assertEqual(p.writes,1)
    def test_failure_restores_readback_then_alerts(self):
        p=self.ready();p.save();p.saved(False);self.assertEqual(p.alerts,0)
        p.finish(p.begin(), {'enabled':False});self.assertEqual(p.alerts,1)
    def test_save_finishes_after_exit_without_alert(self):
        p=self.ready();p.save();p.leave();p.saved(False);self.assertEqual(p.alerts,0)
        p.appear();p.finish(p.begin(), {'enabled':False});self.assertEqual(p.alerts,1)
    def test_duplicate_notifications_coalesce(self):
        p=Pane();p.appear()
        for _ in range(100): p.notify()
        g=p.begin()
        for _ in range(100): p.notify()
        p.finish(g, {'same':1});self.assertTrue(p.scheduled)
        p.finish(p.begin(), {'same':1});self.assertEqual(p.reloads,1);self.assertFalse(p.scheduled)
    def test_valid_status_states(self):
        for state in ('applied','partial','disabled','failed','conflict'):
            s=receipt();s['state']=state;self.assertTrue(valid_receipt(s))
    def test_bad_old_missing_status(self):
        for s in (None,{}, {'schema':3}): self.assertFalse(valid_receipt(s))
        for key,value in [('device',{}),('boot',{}),('schema',4),('takenAt',99),('takenAt',float('nan')),('takenAt',1100),('tuningEnabled',0),('tuningEnabled',True),('state','in_progress'),('features',[])]:
            s=receipt();s[key]=value;self.assertFalse(valid_receipt(s), (key,value))
    def test_parameter_policy_receipt_rejected(self):
        self.assertIn('![status[@"parameterPolicy"] isEqual:@"explicit-core-v2"]',SRC)
        for value in (None, 'old-three-knobs', 1):
            s=receipt();s['parameterPolicy']=value;self.assertFalse(valid_receipt(s))
        s=receipt();del s['parameterPolicy'];self.assertFalse(valid_receipt(s))
    def test_capacity_policy_and_record_binding(self):
        self.assertIn('![status[@"capacityPolicy"] isEqual:@"increase-only-19F77-v1"]', SRC)
        self.assertIn('![status[@"capacityRecord"] isEqual:journal[@"capacity"]?:@{}]', SRC)
        self.assertIn('journalError.code!=ENOENT', SRC)
        for field in ('capacityPolicy','capacityRecord'):
            s=receipt();del s[field];self.assertFalse(valid_receipt(s))
        old={'state':'readback_verified'};pending={'state':'pending'}
        s=receipt();s['capacityRecord']=old
        self.assertTrue(valid_receipt(s,capacity_record=old))
        self.assertFalse(valid_receipt(s,capacity_record=pending))
        self.assertFalse(valid_receipt(s,capacity_record=old,journal_error=True))
    def test_receipt_for_other_content_rejected(self):
        self.assertFalse(valid_receipt(receipt(), settings={'capacity_mb':2048}))
        self.assertFalse(valid_receipt(receipt(), selected=['com.example.app']))
        for key in ('settingsSnapshot','protectionSnapshot'):
            s=receipt();del s[key];self.assertFalse(valid_receipt(s))
        s=receipt();s['settingsSnapshot']={'capacity_mb':2048};s['protectionSnapshot']=['com.example.app']
        self.assertTrue(valid_receipt(s,settings={'capacity_mb':2048},selected=['com.example.app']))
    def test_reenter_clears_previously_valid_snapshot(self):
        p=self.ready();p.leave();p.appear();self.assertIsNone(p.snapshot)
        self.assertFalse(p.save());p.finish(p.begin(), {'fresh':1});self.assertTrue(p.save())
    def test_receipt_older_than_save_or_disk_rejected(self):
        self.assertFalse(valid_receipt(receipt(),floor=951))
        self.assertFalse(valid_receipt(receipt(),mtime=951))

class SourceContracts(unittest.TestCase):
    def test_inherited_preferences_and_safety(self):
        self.assertIn(': PSListController', SRC)
        self.assertNotRegex(SRC, r'(NSArray|NSMutableArray)\s*\*\s*_specifiers\s*;')
        self.assertIn('#define ST_PATHS_IMPLEMENTATION 1', SRC)
        self.assertEqual(SRC.count('STPathsUpdateObject('),1)
        for bad in ('writeToFile:', 'chmod(', 'setuid(', 'task_for_pid(', 'memorystatus_control(', 'system('): self.assertNotIn(bad,SRC)
    def test_all_getters_are_disk_free(self):
        names = ['storageText','capacityText','tuningEnabled','swapUsageText','kernelSwapAllText','daemonText','swapAllApps','protectedRunningText','applyStatusText','versionText','swapFilesText','appEnabled','capacity','freezerText','capacityResultText','coreTuningSelected']
        for name in names:
            match=re.search(r'- \(id\)'+name+r':[^;\{]+\{(.*?)\n?\}',SRC,re.S)
            self.assertIsNotNone(match,name)
            for bad in ('STPathsRead','STPrefsRead','STPrefsScan','sysctlbyname','STPrefsInstalledApps'):
                self.assertNotIn(bad,match[1],name)
    def test_background_and_lifecycle_guards(self):
        for token in ('DISPATCH_QUEUE_SERIAL','dispatch_async(STPrefsIOQueue()', 'dispatch_get_main_queue()', 'generation!=live->_stGeneration','_stRefreshAgain', '100*NSEC_PER_MSEC', 'STPathsRuntimeChangedNotification','notify_cancel(_stRuntimeToken)', 'STPrefsReceiptFloor', 'info.st_mtimespec'):
            self.assertIn(token,SRC)
        self.assertIn('!_stSaving',SRC)
        self.assertIn('settings[key]=value',SRC)
        self.assertIn('value:[value boolValue]?@YES:@NO',SRC)
    def test_exact_receipt_and_early_exit_guards(self):
        self.assertIn('![status[@"settingsSnapshot"] isEqual:settings]',SRC)
        self.assertIn('![status[@"protectionSnapshot"] isEqual:protected]',SRC)
        appear=SRC.split('- (void)viewWillAppear:',1)[1].split('- (void)viewWillDisappear:',1)[0]
        self.assertIn('_stSnapshot=nil;',appear)
        leave=SRC.split('- (void)viewWillDisappear:',1)[1].split('- (void)dealloc',1)[0]
        self.assertLess(leave.index('_stVisible=NO'),leave.index('[super viewWillDisappear:'))
    def test_all_root_selectors_exist(self):
        for item in PLIST['items']:
            for key in ('get','set'):
                if key in item: self.assertIn(item[key].split(':')[0]+':',SRC)
    def test_preserve_capacity_and_picker(self):
        for size in (128,256,384,512,640,768,896,1024,1280,1536,2048,3072,4096): self.assertIn('@'+str(size), SRC)
        self.assertIn('LSApplicationWorkspace',SRC)
        self.assertIn('/var/containers/Bundle/Application',SRC)
        self.assertIn('STCapacityListController',str(PLIST));self.assertIn('STProtectListController',str(PLIST))
    def test_separate_freezer_choice_not_implicitly_saved(self):
        save=SRC.split('- (void)saveSetting:(NSString *)key value:(NSNumber *)value {',1)[1].split('- (void)showSaveError',1)[0]
        self.assertIn('settings[key]=value',save)
        self.assertNotIn('core_tuning_selected',save)
        core=SRC.split('- (void)setCoreTuningSelected:(id)value specifier:(PSSpecifier *)specifier {',1)[1].split('\n}',1)[0]
        self.assertIn('saveSetting:@"core_tuning_selected"',core)
        self.assertNotIn('tuning_enabled',core)
        items={i.get('get'):i for i in PLIST['items']}
        self.assertNotIn('default',items['coreTuningSelected:'])
        paths=(ROOT/'Sources/STPaths.h').read_text()
        self.assertIn('core=object[@"core_tuning_selected"]',paths)
        self.assertIn('(!core || STPathsStrictBoolean(core))',paths)
    def test_readonly_detail_controller_uses_only_validated_snapshot(self):
        pane=SRC.split('@implementation STFreezerResultsController',1)[1].split('@end',1)[0]
        self.assertIn('_specifiers=list',pane)
        self.assertIn('_stSnapshot[@"freezerDetails"]',pane)
        for bad in ('STPathsRead','saveSetting','saveLeaf','sysctlbyname'):
            self.assertNotIn(bad,pane)
        self.assertIn('STFreezerResultsController',str(PLIST))
        self.assertIn('features',SRC);self.assertIn('details',SRC)
    def test_enabled_default_and_unsupported_choice(self):
        items={i.get('get'):i for i in PLIST['items']}
        self.assertNotEqual(items['tuningEnabled:'].get('enabled'),False)
        self.assertFalse(items['swapAllApps:']['enabled'])
        self.assertNotIn('default',items['tuningEnabled:'])
        self.assertIn('0.6.24',SRC);self.assertIn('未选择；不覆盖当前系统冻结参数',SRC)

if __name__ == '__main__': unittest.main(verbosity=2)
