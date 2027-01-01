#!/usr/bin/env python3
"""Host policy execution + source wiring guards. Not an iOS runtime proof."""
from pathlib import Path
import os, shutil, subprocess, tempfile, unittest
ROOT = Path(__file__).resolve().parents[1]
MODULE = (ROOT/'Common/PXVisibleActivity.m').read_text()
WINDOW = (ROOT/'Common/PXWindowMemory.m').read_text()
TWEAK = (ROOT/'Tweak.xm').read_text()

def function(text, name):
    at = text.index(name+'(')
    at = text.index('{', at) + 1
    start, depth = at, 1
    while depth:
        depth += (text[at] == '{') - (text[at] == '}')
        at += 1
    return text[start:at-1]

class VisibleActivitySafety(unittest.TestCase):
    def test_host_policy_executes_all_boolean_and_aslr_cases(self):
        compiler = shutil.which('clang') or shutil.which('cc')
        if not compiler: self.skipTest('host C compiler absent')
        with tempfile.TemporaryDirectory() as td:
            exe = str(Path(td)/'policy')
            subprocess.run([compiler,'-std=c11','-Wall','-Wextra','-Werror',
                            '-I'+str(ROOT/'Common'), str(ROOT/'tests/visible_activity_policy_host.c'),
                            '-o',exe],check=True,capture_output=True,text=True)
            result = subprocess.run([exe],check=True,capture_output=True,text=True)
            self.assertIn('4116 visible-activity',result.stdout)
            self.assertIn('7056 clip cases, 6 clip edges, 33 reentrant snapshot cases',result.stdout)
    def test_original_result_and_exact_native_caller(self):
        s = function(MODULE,'PXVAHasVisibleApplication')
        self.assertEqual(s.count('PXVAOriginal(application)'),1)
        self.assertLess(s.index('PXVAOriginal(application)'),s.index('PXWindowMemoryHasVisibleApplication'))
        self.assertIn('caller != PXVACallerReturn',s)
        self.assertIn('nativeResult ||',s)
        self.assertIn('__builtin_return_address(0)',s)
        self.assertIn('ptrauth_key_return_address',s)
        self.assertEqual(s.count('PXVAUnlocked()'),2)
        self.assertNotIn('PXURL',s)
    def test_missing_original_uses_no_visibility_supplement(self):
        s = function(MODULE,'PXVAHasVisibleApplication')
        self.assertIn('if (!PXVAOriginal) return PXVANativeFallback(application);',s)
        fallback = function(MODULE,'PXVANativeFallback')
        self.assertIn('PXVASceneSet()',fallback)
        self.assertIn('isSameExecutableAsApplication:',fallback)
        self.assertNotIn('PXWindowMemory',fallback)
    def test_exact_build_image_range_and_entry_fingerprints_before_hook(self):
        s = function(MODULE,'PXVisibleActivityInstall')
        hook = s.index('PXCloneHookFunction')
        for guard in ('version.majorVersion != 15','version.minorVersion != 5',
                      'LC_UUID','expectedUUID','VM_PROT_EXECUTE','PXVisibleActivityTargetRange',
                      'memcmp((const void *)address, entry', 'memcmp((const void *)call, caller'):
            self.assertLess(s.index(guard),hook)
        self.assertIn('PXVACallerReturn = call + 8',s)
        self.assertIn('PXVAOriginal != NULL',s)
        self.assertIn('if (attempted) return NO',s)
    def test_real_pid_uses_scalar_abi_and_canonical_lookup(self):
        pid = function(WINDOW,'PXWMActivityPIDObserved')
        lookup = function(WINDOW,'PXWMActivityApplicationForPIDObserved')
        self.assertEqual(function(WINDOW,'PXWMActivityPID').strip(), 'return PXWMActivityPIDObserved(object, NULL);')
        self.assertEqual(function(WINDOW,'PXWMActivityApplicationForPID').strip(), 'return PXWMActivityApplicationForPIDObserved(pid, NULL);')
        initial = function(WINDOW,'PXWindowMemoryHasVisibleApplicationObserved')
        self.assertIn('PXWMActivityPIDObserved(application, &initial->process)', initial)
        self.assertIn('PXWMActivityApplicationForPIDObserved(pid, &initial->reverse)', initial)
        self.assertIn('if (found != application)', initial)
        for name in ('@encode(int)','@encode(NSInteger)'): self.assertIn(name,pid)
        self.assertIn('INT_MAX',pid)
        self.assertIn('currentPID',pid)
        self.assertIn('applicationWithPid:',lookup)
        self.assertIn('id (*)(id,SEL,int)',lookup)
        self.assertIn('id (*)(id,SEL,NSInteger)',lookup)
        self.assertNotIn('PXCloneSendId',pid)
    def test_binding_scene_and_current_process_revalidated(self):
        s = function(WINDOW,'PXWindowMemoryHasVisibleApplicationObserved')
        for gate in ('isMainThread','SBApplication','PXWMActivityApplicationForPID(pid) != application',
                     'if (match)', 'PXWMActivityStable(match)', 'clientProcess',
                     'PXWMActivityPID(process) != pid','isForeground','!reduced',
                     'match.generation != generation','match->native.serial != serial',
                     'match.bridge != bridge','match.canvas != canvas','reason = 8'):
            self.assertIn(gate,s)
        self.assertIn('PXWMSceneVisibilitySurface(match, &reduced, NO)',s)
        self.assertNotIn('visibilityOwned',s)
        self.assertNotIn('dispatch_',s)
    def test_closed_transient_fullscreen_and_unknown_state_deny(self):
        s = function(WINDOW,'PXWMActivityStable') + function(WINDOW,'PXWMActivityLocalStable')
        for gate in ('PXWMBindingIsActive','PXCloneInstanceMethodMatches','native.entering',
                     'visibilityCancelled','visibilityReleasing','visibilityAwaitingOpen',
                     'visibilityRestorePending','visibilityParkPending','deferredDockFrame',
                     'interacting','savePending','continuityMove','fullscreenHandoff'):
            self.assertIn(gate,s)
    def test_backup_selector_and_parity_are_verified_before_entry_patch(self):
        s = function(MODULE,'PXVisibleActivityInstall')
        hook = s.index('PXCloneHookFunction')
        for check in ('__objc_selrefs','selectorRangeOK','selectorLoad','sel_getName(nativeSelector)',
                      'PXVAHandleApplicationSelector = nativeSelector',
                      'untouched(nil) != PXVANativeFallback(nil)',
                      'untouched(application) != PXVANativeFallback(application)'):
            self.assertLess(s.index(check), hook)
        fallback = function(MODULE,'PXVANativeFallback')
        self.assertIn('PXVAHandleApplicationSelector',fallback)
        self.assertNotIn('NSSelectorFromString(@"application")',fallback)
        self.assertNotIn('@catch',fallback)
        self.assertIn('PXVAOriginal = NULL',s)
    def test_clipping_is_extra_gate_and_rechecks_all_ancestors(self):
        s = function(WINDOW,'PXWMActivityClippedSurface')
        self.assertIn('view.clipsToBounds',s)
        self.assertIn('view.superview',s)
        self.assertIn('depth < 128',s)
        self.assertIn('PXVisibleActivityClip',s)
        self.assertIn('view == window',s)
        self.assertNotIn('allowParked',s)
    def test_final_snapshot_follows_last_private_identity_query(self):
        s = function(WINDOW,'PXWindowMemoryHasVisibleApplicationObserved')
        last_query = s.rindex('PXWMActivityApplicationForPID(pid)')
        final = s.rindex('PXVisibleActivityFresh')
        self.assertLess(last_query, final)
        self.assertIn('PXWMActivityLocalStable(match)',s[final:])
        for private in ('PXWMObject(', 'PXWMBool(', 'PXWMActivityPID(', 'PXWMActivityApplicationForPID('):
            self.assertNotIn(private,s[final:])
        local = function(WINDOW,'PXWMActivityLocalStable')
        self.assertNotIn('PXWMBool',local)
        self.assertNotIn('PXWMObject',local)
    def test_native_routing_and_callbacks_not_replaced(self):
        self.assertIn('#import "Common/PXVisibleActivity.h"',TWEAK)
        self.assertIn('(void)PXVisibleActivityInstall();',TWEAK)
        self.assertIn('Common/PXVisibleActivity.m', (ROOT/'Makefile').read_text())
        for forbidden in ('_handleTrustedOpenRequest','hasEntitlement:', 'setForeground:',
                          'dispatch_async','withResult:', 'openURL:'):
            self.assertNotIn(forbidden,MODULE)
        self.assertNotIn('PXVisibleActivity',function(TWEAK,'PXHandleUntrustedWorkspaceRequest'))
        record = function(MODULE,'PXVADRecord')
        self.assertIn('static PXVADBudget budget;',record)
        self.assertIn('if (PXVADTake(&budget, group, reason, accepted, CACurrentMediaTime()))',record)
        self.assertLess(record.index('PXVADTake('),record.index('[PXCloneProbe log:'))
        policy = (ROOT/'Common/PXActivityDiagnosticPolicy.h').read_text()
        self.assertIn('budget->next[group][lane]',policy)
        self.assertIn('lane == PXVADInitial ? 1.0',policy)
        self.assertNotIn('lastLog',MODULE)

if __name__ == '__main__': unittest.main()
