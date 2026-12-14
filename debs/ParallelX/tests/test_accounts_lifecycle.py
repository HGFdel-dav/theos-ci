"""Real Accounts controller + real prefs methods on Apple Foundation, fake UI only.

Linux performs source/mutation checks and iOS 15.5 syntax-only checks; it NEVER
claims runtime coverage. Darwin runs the Foundation host at O0/O2 automatically.
PXMENU_REQUIRE_NATIVE=1 makes unavailable Apple execution fail, rather than skip.
No UIKit, device, network, cfprefsd, legacy migration or iOS binary is exercised.
"""
from pathlib import Path
import hashlib
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
CONTROLLER = ROOT / 'Prefs/PXCloneAccountsController.m'
PREFS = ROOT / 'Common/PXClonePrefs.m'
HOST = ROOT / 'tests/fixtures/accounts_lifecycle_host.m'
SDK155 = Path('/opt/theos/sdks/iPhoneOS15.5.sdk')

# These replace unavailable Preferences/UIKit types, not controller behavior.
FAKE_PREFERENCES = r'''#pragma once
#import <Foundation/Foundation.h>
#import <dispatch/dispatch.h>
enum { PSSwitchCell = 6 };
@interface PSSpecifier : NSObject
@property(nonatomic, copy) NSString *name;
@property(nonatomic, weak) id target;
@property(nonatomic) SEL getter;
@property(nonatomic) SEL setter;
@property(nonatomic, strong) id renderedValue;
@property(nonatomic, strong) NSMutableDictionary *properties;
+ (instancetype)groupSpecifierWithName:(NSString *)name;
+ (instancetype)preferenceSpecifierNamed:(NSString *)name target:(id)target
    set:(SEL)set get:(SEL)get detail:(Class)detail cell:(NSInteger)cell edit:(Class)edit;
- (void)setProperty:(id)value forKey:(NSString *)key;
- (id)propertyForKey:(NSString *)key;
@end
@interface PSListController : NSObject {
@protected
    NSArray *_specifiers;
}
@property(nonatomic, getter=isViewLoaded) BOOL viewLoaded;
@property(nonatomic) NSUInteger fixtureReloads, fixtureCellReloads, fixtureInserts, fixtureRemoves;
- (NSArray *)specifiers;
- (void)reloadSpecifiers;
- (void)reloadSpecifier:(PSSpecifier *)specifier animated:(BOOL)animated;
- (void)insertSpecifier:(PSSpecifier *)specifier atIndex:(NSUInteger)index animated:(BOOL)animated;
- (void)removeSpecifier:(PSSpecifier *)specifier animated:(BOOL)animated;
- (void)viewWillAppear:(BOOL)animated;
- (void)viewWillDisappear:(BOOL)animated;
@end
'''
FAKE_NOTIFY = r'''#pragma once
#import <dispatch/dispatch.h>
#include <stdint.h>
#define NOTIFY_STATUS_OK 0
uint32_t notify_register_dispatch(const char *, int *, dispatch_queue_t, void (^)(int));
uint32_t notify_cancel(int);
uint32_t notify_post(const char *);
'''
PREF_METHODS = (
    '-init', '-dealloc', '-reloadSnapshot:', '-snapshot', '-isLoaded',
    '-isVisibleBundle:container:', '-setVisible:bundle:container:completion:',
    '-storageError', '-_queueReload', '-_finishOnMain:ok:error:',
    '-_setError:', '-_publish:root:', '-_loadLockedWithError:',
    '-_mutateVisibility:key:selectionID:error:',
)
PREF_HELPERS = (
    'PXOnWorker', 'PXPrefsError', 'PXDeepImmutable', 'PXVisibleKey',
    'PXHiddenList', 'PXSameDictionary', 'PXCloneNormalizedStore',
)


def masked(source):
    """Keep offsets/braces, ignoring comments and quoted strings/characters."""
    return re.sub(r'//[^\n]*|/\*[\s\S]*?\*/|@?"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\'',
                  lambda m: re.sub(r'[^\n]', ' ', m.group()), source)


def end_of_body(mask, opening):
    depth = 0
    for i in range(opening, len(mask)):
        if mask[i] == '{':
            depth += 1
        elif mask[i] == '}':
            depth -= 1
            if not depth:
                return i + 1
    raise AssertionError('Unbalanced production method/function')


def members(source):
    """Return verbatim implementation members keyed by +/- and selector."""
    mask = masked(source)
    start = mask.index('@implementation')
    finish = mask.index('@end', start)
    result = {}
    for match in re.finditer(r'^[-+]\s*\(', mask[start:finish], re.M):
        begin = start + match.start()
        opening = mask.index('{', begin, finish)
        signature = mask[begin:opening]
        tail = re.sub(r'^[-+]\s*\([^)]*\)\s*', '', signature)
        parts = re.findall(r'\b([A-Za-z_]\w*)\s*:', tail)
        selector = ''.join(p + ':' for p in parts) if parts else tail.strip()
        key = mask[begin] + selector
        if key in result:
            raise AssertionError('Duplicate production selector: ' + key)
        result[key] = source[begin:end_of_body(mask, opening)]
    return result


def helper(source, name):
    mask = masked(source)
    match = re.search(r'^static [^\n]*\b' + re.escape(name) + r'\s*\(', mask, re.M)
    if not match:
        raise AssertionError('Missing production helper ' + name)
    opening = mask.index('{', match.start())
    return source[match.start():end_of_body(mask, opening)]


def check_source_contract(source):
    """Wiring checks only: execution lives in the Objective-C host, not Python."""
    m = members(source)
    for name in ('-specifiers', '-buildSpecifiers', '-groupNamed:footer:',
                 '-switchForBundle:container:name:'):
        if re.search(r'\b(refreshCatalog\w*|reloadSnapshot|dispatch_\w+|reloadSpecifiers|rebuildAndReload)\b', masked(m[name])):
            raise AssertionError('GETTER_REFRESH: specifier construction must remain memory-only')
    rebuild = masked(m['-rebuildAndReload'])
    guard = re.search(r'if\s*\([^;{}]*_visible[^;{}]*isViewLoaded[^;{}]*\)\s*return\s*;', rebuild)
    if not guard or guard.end() > rebuild.index('[self reloadSpecifiers]'):
        raise AssertionError('VISIBILITY_GUARD: hidden/unloaded rebuild must return before UI')
    refresh = masked(m['-refreshCatalog'])
    if not re.search(r'if\s*\([^;{}]*_visible[^;{}]*isViewLoaded[^;{}]*\)\s*return\s*;', refresh):
        raise AssertionError('VISIBILITY_GUARD: catalog completion requires visible loaded view')
    appear = masked(m['-viewWillAppear:'])
    if appear.count('->_visible') < 2 or appear.count('->_generation') < 2:
        raise AssertionError('LIFECYCLE_GUARD: both async appearance boundaries must reject stale/hidden callbacks')
    # The trace observer also uses the main queue and reloads the table.
    # Only compare events inside the background snapshot request.
    load = appear[appear.index('dispatch_async(dispatch_get_global_queue'):]
    positions = [load.index(s) for s in ('dispatch_get_global_queue', 'reloadSnapshot:',
                 'dispatch_get_main_queue(), ^', 'refreshCatalogWithCompletion:', 'rebuildAndReload')]
    if positions != sorted(positions):
        raise AssertionError('LOAD_ORDER: background load -> main -> catalog -> reload')
    leave = masked(m['-viewWillDisappear:'])
    if not re.search(r'_visible\s*=\s*NO', leave) or not re.search(r'_generation\s*\+\+|\+\+\s*_generation', leave):
        raise AssertionError('CANCEL: disappearing must invalidate visibility and generation')
    write = masked(m['-writeShown:specifier:'])
    if not all(s in write for s in ('setVisible:', 'completion:', 'weakSpecifier', '->_generation')):
        raise AssertionError('WRITE: real async setter must retain stale/weak callback defenses')


def mutate(source, kind):
    m = members(source)
    if kind == 'getter-refresh':
        old = m['-specifiers']
        needle = '_specifiers = [self buildSpecifiers];'
        if old.count(needle) != 1:
            raise AssertionError('Getter mutation site changed; review the negative test')
        new = old.replace(needle, needle + '\n        [self refreshCatalog];', 1)
    elif kind == 'visibility':
        old = m['-rebuildAndReload']
        new, count = re.subn(r'if\s*\([^;{}]*_visible[^;{}]*isViewLoaded[^;{}]*\)\s*return\s*;', '', old, count=1)
        if count != 1:
            raise AssertionError('Visibility mutation site changed; review the negative test')
    else:
        raise AssertionError(kind)
    if source.count(old) != 1 or old == new:
        raise AssertionError('Mutation must replace one real production member')
    return source.replace(old, new, 1)


def prepare_adapter(out, controller=None):
    """Preserve the ENTIRE real controller (imports, extension, every method).

    Prefs keeps real initialization, worker, snapshot, mutation, publish and main
    completion code. The native menu/preferences reads, +shared, domain read/write,
    UI and unused legacy migration are fixture seams. Generated files are temporary.
    """
    out = Path(out)
    for name in ('Prefs', 'Common', 'Preferences'):
        (out / name).mkdir(parents=True, exist_ok=True)
    controller = CONTROLLER.read_text() if controller is None else controller
    prefs = PREFS.read_text()
    (out / 'Prefs/PXCloneAccountsController.m').write_text(controller)
    shutil.copyfile(ROOT / 'Prefs/PXCloneAccountsController.h', out / 'Prefs/PXCloneAccountsController.h')
    for name in ('PXClonePrefs.h', 'PXCloneIdentifier.h', 'PXCloneCrane.h', 'PXCloneTrace.h'):
        shutil.copyfile(ROOT / 'Common' / name, out / 'Common' / name)
    (out / 'Preferences/PSListController.h').write_text(FAKE_PREFERENCES)
    (out / 'Preferences/PSSpecifier.h').write_text('#import "PSListController.h"\n')
    (out / 'notify.h').write_text(FAKE_NOTIFY)
    constants = []
    for name in ('PXClonePrefsNotification', 'PXClonePrefsErrorDomain', 'PXClonePrefsStoreDomain', 'PXHiddenKey'):
        found = re.search(r'^(?:static )?NSString \*const ' + name + r'\s*=.*?;', prefs, re.M)
        if not found:
            raise AssertionError('Missing real prefs constant ' + name)
        constants.append(found.group())
    begin = prefs.index('@interface PXClonePrefs ()')
    extension = prefs[begin:prefs.index('@end', begin) + len('@end')]
    extracted = members(prefs)
    parts = constants + [helper(prefs, n) for n in PREF_HELPERS] + [
        'static NSNumber *PXCloneNativeMenuContains(NSString *identifier) {\n'
        '    return NativeApplications ? @([NativeApplications containsObject:identifier]) : nil;\n'
        '}', extension,
        '@implementation PXClonePrefs',
        '+ (instancetype)shared { return FixturePrefs; }']
    parts += [extracted[n] for n in PREF_METHODS]
    parts += ['- (dispatch_queue_t)fixtureWorker { return _worker; }',
        '- (BOOL)_importLegacyStoreWithError:(NSError **)error {\n'
        '    (void)error; PX_CHECK(NO, "UNEXPECTED_LEGACY_MIGRATION"); return NO;\n}', '@end\n']
    # Compile definitions as one .m translation unit, not as public headers.
    # Clang applies header-only nullability completeness to .inc files.
    extracted_text = '\n\n'.join(parts)
    (out / 'production_accounts_prefs.inc').write_text(extracted_text)
    body = HOST.read_text().replace('#include "production_accounts_prefs.inc"', extracted_text)
    body = body.replace('#include "Prefs/PXCloneAccountsController.m"', controller)
    # Controller imports are relative to Prefs/ in the original file.
    (out / 'Prefs/combined_host.m').write_text(body)
    return {'controller_sha256': hashlib.sha256(controller.encode()).hexdigest(),
            'prefs_sha256': hashlib.sha256(prefs.encode()).hexdigest()}


class AccountsLifecycleTests(unittest.TestCase):
    def run_checked(self, command, timeout=90):
        p = subprocess.run(command, text=True, capture_output=True, timeout=timeout)
        self.assertEqual(p.returncode, 0, '\n'.join(command) + '\n' + p.stdout + p.stderr)
        return p.stdout

    def require_apple(self):
        xcrun = shutil.which('xcrun')
        if sys.platform != 'darwin' or not xcrun:
            reason = 'Apple Foundation runtime unavailable; real accounts lifecycle NOT EXECUTED'
            if os.environ.get('PXMENU_REQUIRE_NATIVE') == '1' or sys.platform == 'darwin':
                self.fail(reason + ' (PXMENU_REQUIRE_NATIVE/Darwin fails closed)')
            self.skipTest(reason)
        return xcrun

    def compile_native(self, xcrun, out, opt):
        exe = out / ('accounts' + opt)
        self.run_checked([xcrun, '--sdk', 'macosx', 'clang', opt, '-fobjc-arc', '-fblocks',
                          '-Wall', '-Wextra', '-Werror', '-Wno-unused-parameter',
                          '-I' + str(out), str(out / 'Prefs/combined_host.m'), '-framework', 'Foundation', '-o', str(exe)])
        return exe

    def test_production_extraction_is_verbatim(self):
        controller = CONTROLLER.read_text()
        with tempfile.TemporaryDirectory(prefix='px-accounts-') as tmp:
            out = Path(tmp)
            identity = prepare_adapter(out, controller)
            self.assertEqual((out / 'Prefs/PXCloneAccountsController.m').read_text(), controller)
            extracted = (out / 'production_accounts_prefs.inc').read_text()
            for name in PREF_METHODS:
                self.assertIn(members(PREFS.read_text())[name], extracted)
            self.assertEqual(len(identity['controller_sha256']), 64)
            print('accounts_source_identity=' + repr(identity), flush=True)

    def test_real_source_lifecycle_contract(self):
        check_source_contract(CONTROLLER.read_text())

    def test_reverse_failure_fixture_starts_with_native_selection(self):
        host = HOST.read_text()
        reverse = host.split('static void CaseReverseFails(void) {', 1)[1].split(
            'static void CaseMissingDomain(void)', 1)[0]
        selected = 'NativeApplications = @[identifier];'
        off = 'TapRow(r, NO);'
        self.assertIn(selected, reverse)
        self.assertLess(reverse.index(selected), reverse.index(off))
        self.assertIn('OFF_WITHOUT_REVISION', reverse)
        empty_then_selected = host.split('static void CaseOffOnlyResetsSelectedNativeItem(void) {', 1)[1].split(
            'static void CaseInitialFailure(void)', 1)[0]
        self.assertLess(empty_then_selected.index('TapRow(row, NO);'),
                        empty_then_selected.index(selected))
        self.assertIn('OFF_EMPTY_MENU_NOT_STORED', empty_then_selected)
        self.assertIn('UNSELECTED_OFF_CREATED_RESET', empty_then_selected)

    def test_off_reset_requires_current_native_selection(self):
        probe = helper(PREFS.read_text(), 'PXCloneNativeMenuContains')
        self.assertIn('CFPreferencesAppSynchronize',probe)
        self.assertIn('CFPreferencesCopyAppValue',probe)
        self.assertIn('com.moxuan.parallelx',probe)
        self.assertIn('isKindOfClass:NSArray.class',probe)
        self.assertIn('containsObject:identifier',probe)
        reset = PREFS.read_text().split('- (BOOL)_mutateVisibility:')[1]
        reset = reset[:reset.index('dictionary[PXHiddenKey]')]
        self.assertIn('PXCloneNativeMenuContains(identifier)',reset)
        self.assertIn('if (selected.boolValue) resets[key] = NSUUID.UUID.UUIDString;',reset)
        self.assertIn('else [resets removeObjectForKey:key];',reset)
        self.assertIn('if (resets.count)',reset)
        self.assertIn('NativeApplications = @[];',HOST.read_text())
        self.assertIn('off_reset_only_for_selected_native_item',HOST.read_text())

    def test_source_negative_getter_refresh_is_rejected(self):
        bad = mutate(CONTROLLER.read_text(), 'getter-refresh')
        with self.assertRaisesRegex(AssertionError, 'GETTER_REFRESH'):
            check_source_contract(bad)

    def test_source_negative_visibility_guard_is_rejected(self):
        bad = mutate(CONTROLLER.read_text(), 'visibility')
        with self.assertRaisesRegex(AssertionError, 'VISIBILITY_GUARD'):
            check_source_contract(bad)

    def test_real_controller_and_host_ios155_syntax_only(self):
        clang = shutil.which('clang')
        if not clang or not SDK155.is_dir():
            self.skipTest('Fixed iOS 15.5 SDK/clang absent; syntax check NOT EXECUTED')
        flags = [clang, '-fsyntax-only', '-target', 'arm64e-apple-ios15.5',
                 '-isysroot', str(SDK155), '-fobjc-arc', '-fblocks', '-Wall', '-Wextra',
                 '-Werror', '-Wno-unused-parameter']
        with tempfile.TemporaryDirectory(prefix='px-accounts-syntax-') as tmp:
            out = Path(tmp)
            prepare_adapter(out)
            self.run_checked(flags + ['-I' + tmp, str(CONTROLLER)])
            self.run_checked(flags + ['-I' + tmp, str(out / 'Prefs/combined_host.m')])
            # Negative inputs must remain valid Objective-C, not fail by typo.
            for kind in ('getter-refresh', 'visibility'):
                prepare_adapter(out, mutate(CONTROLLER.read_text(), kind))
                self.run_checked(flags + ['-I' + tmp, str(out / 'Prefs/combined_host.m')])

    def test_native_real_accounts_and_prefs_o0_o2(self):
        xcrun = self.require_apple()
        with tempfile.TemporaryDirectory(prefix='px-accounts-native-') as tmp:
            out = Path(tmp)
            prepare_adapter(out)
            for opt in ('-O0', '-O2'):
                exe = self.compile_native(xcrun, out, opt)
                result = self.run_checked([str(exe)], timeout=45)
                self.assertIn('accounts_lifecycle_cases=20', result)
                self.assertIn('ACCOUNTS_CASE off_reset_only_for_selected_native_item', result)
                self.assertIn('ACCOUNTS_CASE unconfirmed_reopen_external_value', result)
                self.assertIn('ACCOUNTS_CASE refresh_while_write_fails', result)
                self.assertIn('ACCOUNTS_CASE reverse_denied_and_reopen', result)
                self.assertIn('ACCOUNTS_CASE rapid_opposite', result)
                self.assertIn('ACCOUNTS_CASE rapid_failure_then_latest_success', result)
                print(opt + '\n' + result, flush=True)

    def test_native_real_source_mutations_are_rejected(self):
        xcrun = self.require_apple()
        for kind, case, marker in (
            ('getter-refresh', 'pure', 'GETTER_TRIGGERED_REFRESH'),
            ('visibility', 'hidden', 'HIDDEN_REBUILD_TOUCHED_UI'),
        ):
            with self.subTest(mutation=kind), tempfile.TemporaryDirectory(prefix='px-accounts-bad-') as tmp:
                out = Path(tmp)
                prepare_adapter(out, mutate(CONTROLLER.read_text(), kind))
                exe = self.compile_native(xcrun, out, '-O0')
                p = subprocess.run([str(exe), case], capture_output=True, text=True, timeout=15)
                self.assertEqual(p.returncode, 73, p.stdout + p.stderr)
                self.assertIn('ACCOUNTS_FAIL', p.stderr)
                self.assertIn(marker, p.stderr)
                self.assertNotIn('accounts_lifecycle_cases=', p.stdout)


if __name__ == '__main__':
    unittest.main(verbosity=2)
