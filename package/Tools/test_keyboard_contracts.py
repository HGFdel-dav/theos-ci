#!/usr/bin/env python3
"""0.6.22 wiring/source regressions; NOT Foundation/UIKit/device execution."""
from pathlib import Path
import hashlib,plistlib,re,unittest
R=Path(__file__).resolve().parents[1]
def text(name):return (R/name).read_text()
def span(s,a,b):
 assert s.count(a)==1 and s.count(b)==1,(a,b)
 return a+s.split(a,1)[1].split(b,1)[0]
P=text('Sources/Prefs/STPrefs.m');B=text('Sources/STBand.m');T=text('Sources/STRuntime.m');K=text('Sources/STKeyboard.h');H=text('Sources/STPaths.h')
class Contracts(unittest.TestCase):
 def test_default_and_two_identity_selection(self):
  self.assertIn('if(enabled&&!STKBoolean(enabled))return NO;',K)
  self.assertIn('STKSettingsValid(settings)&&[settings[@"keyboard_protection_enabled"] boolValue]',K)
  self.assertIn('[pair[@"parent"] isEqual:parent]&&[pair[@"extension"] isEqual:extension]',K)
  self.assertIn('com.apple.keyboard-service',K)
  self.assertIn('[identity count]!=11',K)
  for key in ('parentVersion','extensionVersion','parentExecutable','extensionExecutable'):
   self.assertIn('@"'+key+'"',K)
 def test_strict_storage_keeps_old_validation(self):
  self.assertIn('valid = STKSettingsValid(object) && (!capacity || STPathsCapacity(capacity))',H)
  for check in ('(!core || STPathsStrictBoolean(core))','targets count]<=32','STPathsRuntimeChangedNotification'):
   self.assertIn(check,H)
 def test_only_existing_save_path_and_background_scan(self):
  pane=span(P,'@implementation STKeyboardListController','@interface STFreezerResultsController')
  self.assertIn('[self saveLeaf:ST_SETTINGS_LEAF transform:',pane)
  self.assertNotIn('ST_PROTECT_LEAF',pane)
  self.assertIn('_specifiers=list',pane)
  self.assertIn('STKSettingsValid(old?:@{})',pane)
  self.assertIn('STKSettingsValid(settings)?settings:nil',pane)
  self.assertIn('STPrefsKeyboardBundles()',pane)
  self.assertEqual(P.count('STPathsUpdateObject('),1)
  self.assertIn('dispatch_async(STPrefsIOQueue()',P)
  for bad in ('writeToFile:', 'memorystatus_control(', 'system('):self.assertNotIn(bad,pane)
 def test_new_getters_snapshot_only(self):
  for name in ('keyboardEnabled','keyboardSelected','keyboardSummaryText','customTargetsText','recoveryText'):
   m=re.search(r'- \(id\)'+name+r':[^;\{]+\{(.*?)\n?\}',P,re.S)
   self.assertIsNotNone(m,name)
   for bad in ('STPathsRead','STPrefsKeyboardBundles','sysctlbyname','STPathsUpdate'):
    self.assertNotIn(bad,m[1])
 def test_actual_feature_time_never_falls_back_to_overall(self):
  feature=span(P,'static NSString *STPrefsFeatureText(', 'static NSString *STPrefsRecoveryText(')
  self.assertIn('observed=feature[@"observedAt"]',feature)
  self.assertIn('不能用总回执时间代替',feature)
  self.assertIn('dateWithTimeIntervalSince1970:checked',feature)
  self.assertNotIn('dateWithTimeIntervalSince1970:receipt',feature)
  self.assertIn('if(!protectionOnly)freezer=STRunObserved(freezer);',T)
  self.assertIn('if(!protectionOnly)custom=STRunObserved(custom);',T)
  self.assertIn('if(protectionOnly) {\n            id oldCustom=',T)
 def test_recovery_bound_in_writer_reader_and_ui(self):
  self.assertIn('status[@"recovery"]=STRunRecovery(journal,dry);',T)
  for src in (T,P):
   self.assertIn('[recovery[@"journalSnapshot"] isEqual:journal?:@{}]',src)
  self.assertIn('if((restoreOnly||!enabled)&&remaining)failed=YES;',T)
  for key in ('remainingKnobs','remainingMainProtection','remainingKeyboardProtection','remainingCapacity'):
   self.assertIn('@"'+key+'"',T);self.assertIn('@"'+key+'"',P)
 def test_identity_and_intent_before_submit(self):
  check=span(B,'static int STBandCheck(', 'static bool STBandIntent(')
  self.assertLess(check.index('STBandIdentityGate(enable,expected)'),check.index('STBandRead('))
  self.assertIn('if(!STBandSame(expected,snapshot))return ESTALE;',check)
  self.assertTrue(check.rstrip().endswith('return STBandIdentityGate(enable,expected);\n}'))
  self.assertIn('STBandSave(records,next,(STBandPersist)c[@"persist"],c[@"result"])',B)
  self.assertIn('if(enable&&STPolicyRuntimeRestoreOnly())return EPERM;',B)
 def test_main_and_keyboard_records_separate(self):
  self.assertIn('keyboard?@2:@1',B);self.assertIn('keyboard?@"stkeyboard-v1":@"stband-v1"',B)
  self.assertIn('STKValidatedIdentity(d[@"keyboardIdentity"])',B)
  self.assertIn('!STBandInteger(d[@"schema"])',B)
  self.assertIn('||d[@"keyboardIdentity"]',B)
  for name in ('STB_MAX_RECORDS','STB_MAX_PROTECTED'):self.assertIn(name,B)
 def test_native_suite_preserves_original_plus_new(self):
  driver=text('Tools/test_service_runtime.py');fixture=text('Tools/test_service_runtime_native.m');cases=text('Tools/test_keyboard_runtime_cases.inc')
  self.assertIn('len(scenarios) != 57',driver);self.assertIn('len(MUTANTS) != 30',driver)
  self.assertIn('STLegacyBandValidateRecords',cases)
  for name in ('keyboard-default','keyboard-apply','keyboard-bad-identity','keyboard-identity-race','keyboard-cancel','keyboard-save-failed','keyboard-mixed-restore','keyboard-unknown','keyboard-off','keyboard-selection-off','keyboard-time','keyboard-settings'):
   self.assertIn('"'+name+'"',fixture)
  self.assertIn('timeout=30',driver);self.assertIn('timeout=120',driver)
  self.assertIn('require_mutant(result, case, label)',driver)
 def test_exact_extraction_dependency_regressions(self):
  import test_compat0620 as compat,test_runtime_contracts as runtime
  from native_context import extract
  c,_=extract(R,compat.adapter_specs());r=runtime.production()
  self.assertIn('static BOOL STBandMainInfo(',c)
  self.assertNotIn('STBandKeyboardIdentity',c)
  self.assertNotIn('STBandInfo(',c)
  self.assertNotRegex(c,r'\bSTK(?:Identity|PathParts|Enabled|Selected)\s*\(')
  self.assertEqual(r.count('static BOOL STBandIsKeyboard('),1)
  self.assertIn('STBandIsKeyboard(identity)',r)
  old=compat.adapter_specs();old[-1]=(old[-1][0],old[-1][1],'static STMProcBSDInfo STBandBirth(')
  wrong,_=extract(R,old);self.assertIn('STBandInfo(',wrong)
  self.assertNotIn('static NSDictionary *STBandInfo(',wrong)
  self.assertEqual(r.count('static BOOL STBandIsKeyboard('),1)
 def test_entries_and_unavailable_features_unchanged(self):
  root=plistlib.loads((R/'Resources/Root.plist').read_bytes())
  rows={x.get('get'):x for x in root['items']}
  self.assertFalse(rows['swapAllApps:']['enabled'])
  self.assertIn('STKeyboardListController',str(root))
  self.assertIn('recoveryText:',rows);self.assertIn('customTargetsText:',rows)
  build=text('Tools/test_local.py')
  self.assertIn("'test_keyboard_core.py'",build);self.assertIn("'test_keyboard_contracts.py'",build)
if __name__=='__main__':unittest.main(verbosity=2)
