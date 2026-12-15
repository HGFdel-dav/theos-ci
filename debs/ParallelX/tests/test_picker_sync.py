"""0.127: picker wiring / reference scenarios / real menu on Apple Foundation.
No running iOS, UIKit, CFPreferences service or real catalog used by this test.
"""
from pathlib import Path
import os, re, shutil, subprocess, sys, tempfile, unittest


ROOT = Path(__file__).resolve().parents[1]
MENU = (ROOT/'Common/PXCloneMenu.m').read_text()
PICK = (ROOT/'Prefs/PXClonePickerRefresh.m').read_text()
TWEAK = (ROOT/'Tweak.xm').read_text()
PREFS = (ROOT/'Common/PXClonePrefs.m').read_text()
UI = (ROOT/'Prefs/PXCloneAccountsController.m').read_text()
HOST = ROOT/'tests/fixtures/clone_menu_host.m'


def insert_real_menu(source=MENU):
    # Preserve the complete sync function, ID algorithm, and reverse lookup.
    # Replace only platform IO, image drawing and service providers.
    begin = source.index('static NSString *const PXPXDomain')
    model = source[begin:source.index('#pragma mark - Preferences')]
    # Preferences and UIKit drawing live BETWEEN these sections. The host
    # provides the only icon stub and counts attempts to catch retry storms.
    if 'PXBadgedIcon(' in model or 'CFPreferences' in model:
        raise AssertionError('platform boundary moved; review adapter')
    update = source[source.index('#pragma mark - Sync'):]
    return HOST.read_text().replace('/* REAL_MODEL */', model).replace('/* REAL_SYNC */', update)


def checks(menu, picker, tweak):
    sync = menu[menu.index('void PXCloneSyncMenu(void) {'):]
    if re.search(r'\[applications\s+(?:addObject|insertObject|addObjectsFromArray|setArray):',sync):
        raise AssertionError('implicit membership')
    if 'if (!found) [actions addObject:record]' not in sync:
        raise AssertionError('missing candidate')
    if 'notify_post(PXClonePickerUpdated)' not in sync or 'notify_register_dispatch(PXClonePickerUpdated' not in picker:
        raise AssertionError('missing acknowledgment')
    if 'notify_post(PXClonePickerEdited)' not in picker or 'notify_register_dispatch(PXClonePickerEdited' not in tweak:
        raise AssertionError('missing edit')
    if any(x in menu for x in ('notify_post(PXClonePickerEdited)', 'PXWrite(@"searchFavorites"')):
        raise AssertionError('feedback or favorites write')
    if 'notify_register_dispatch(PXClonePickerUpdated' in tweak or 'notify_register_dispatch("com.moxuan.parallelx.dock-updated"' in tweak:
        raise AssertionError('self observation')
    if sync.index('if (!changed.count)') > sync.index('PXWrite(') or sync.index('PXRead(key) isEqual:after[key]') > sync.index('notify_post('):
        raise AssertionError('unguarded update')
    if '[applications removeObject:identifier]' not in sync or 'applied[identifier] isEqual:revision' not in sync:
        raise AssertionError('missing one-shot reset')


class PickerWiring(unittest.TestCase):
    def test_channels_and_membership(self):
        checks(MENU, PICK, TWEAK)
        header = (ROOT/'Common/PXCloneMenu.h').read_text()
        self.assertEqual(len(set(re.findall(r'#define PXClonePicker\w+ "([^"]+)"',header))),2)
        self.assertIn('Prefs/PXClonePickerRefresh.m', (ROOT/'Makefile').read_text())
        self.assertIn('loaded && catalog.count && !catalogError', TWEAK)
        self.assertIn('PXPickerOriginalAppear(controller, @selector(viewWillAppear:), NO)', PICK)
        self.assertIn('PXPickerVisible removeObject:object', PICK)
        self.assertIn('!controller.view.window',PICK)
        self.assertIn('PXPickerRefreshQueued || PXPickerRefreshing', PICK)
        self.assertIn('@encode(UITableViewCellEditingStyle)', PICK)
        edit = PICK.split('static void PXPickerEdit(')[1].split('\n}')[0]
        self.assertLess(edit.index('PXPickerOriginalEdit('),edit.index('PXPickerRequest(YES)'))
        self.assertNotIn('CFPreferencesSet', PICK)
        self.assertNotIn('notify_post',PICK.split('static void PXPickerQueueRefresh(void) {')[1].split('static void PXPickerInstall')[0])
        self.assertEqual(MENU.count('PXRead(@"searchFavorites")'),2)
        self.assertIn('[stale minusSet:[NSSet setWithArray:favorites]]',MENU)
        self.assertIn('known[identifier] || [owned containsObject:identifier]',MENU)
        self.assertIn('!prefs.isLoaded || prefs.storageError', MENU)
        self.assertIn('!images[identifier] && ![iconAttempts containsObject:identifier]',MENU)
        self.assertIn('isVisibleBundle:bundle container:containerID', MENU.split('static void PXRebuildMap(void)')[1].split('#pragma mark - Preferences')[0])

    def test_edit_without_repair_and_short_deferral(self):
        request = PICK.split('static void PXPickerObserve(')[1].split('\n}')[0]
        self.assertIn('CFSTR("applications")',PICK)
        self.assertIn('CFSTR("customActions")',PICK)
        self.assertIn('![PXPickerLastSelection isEqualToArray:selection]',request)
        self.assertIn('![PXPickerDefinitions isEqualToSet:definitions]',request)
        self.assertLess(request.index('CFPreferencesAppSynchronize'),request.index('PXPickerSelection()'))
        self.assertLess(request.index('if (action.repaint)'),request.index('PXPickerChanged();'))
        self.assertIn('if (action.dock) notify_post("com.moxuan.parallelx.dock-updated")',request)
        self.assertLess(request.index('PXPickerChanged();'),request.index('notify_post(PXClonePickerEdited)'))
        self.assertIn('if (ticket != PXPickerTicket) return;',request)
        self.assertIn('if (valid && !receipt)',request)
        self.assertIn('PXPickerObserve(PXPickerTicket, 0, NO, YES)',PICK)
        self.assertIn('PXPickerObserve(ticket, pass + 1, YES, NO)',request)
        refresh = PICK.split('static void PXPickerQueueRefresh(void) {')[1].split('static void PXPickerInstall')[0]
        for condition in ('!controller.view.window', 'controller.presentedViewController',
                          'controller.transitionCoordinator','table.hasUncommittedUpdates', 'table.isDragging'):
            self.assertLess(refresh.index(condition),refresh.index('objc_setAssociatedObject'))
        self.assertIn('if (deferred && PXPickerRetries)',refresh)
        self.assertIn('--PXPickerRetries;',refresh)
        self.assertIn('PXPickerRevision != revision',refresh)
        self.assertNotIn('PXPickerRequest(',refresh)
        self.assertNotIn('CFPreferences',refresh)

    def test_scope_and_first_read_fail_closed(self):
        io = (ROOT/'Common/PXAccountStorageIO.h').read_text()
        writer = PREFS.split('static NSDictionary *PXAccountAccess(')[1].split('\n}')[0]
        self.assertLess(writer.index('PXAccountOpen('),writer.index('PXAccountCommit('))
        self.assertLess(writer.index('PXSameDictionary(expected,old)'),writer.index('PXAccountCommit('))
        self.assertLess(writer.index('PXAccountCommit('),writer.index('isEqualToDictionary:verified'))
        self.assertIn('PXWM_STORE_RUNTIME_ONLY',writer)
        self.assertIn('a.st_dev == b.st_dev && a.st_ino == b.st_ino',io)
        self.assertIn('!PXCloneRootIsAppGroup(root)',io)
        self.assertIn('!PXClonePathIsContained(root,parent)',io)
        self.assertIn('PXAccountCheck(f,root,parent)',io)
        self.assertIn('O_NOFOLLOW',io)
        self.assertNotIn('/var/mobile/Library/Preferences',PREFS)
        self.assertIn('if (!PXClonePrefs.shared.isLoaded)',UI)
        self.assertIn('if (!desired[identifier] && (known[identifier] || !row[@"app"]))',MENU)
        self.assertNotIn('isEqual:row[@"app"]', MENU)
        self.assertIn('conflict=3; Run()', HOST.read_text())
        self.assertIn('!events.count && !Defined(mine)', HOST.read_text())

    def test_bad_current_file_is_not_fresh_install(self):
        migration = PREFS.split('- (BOOL)_importLegacyStoreWithError:')[1].split('\n}')[0]
        self.assertIn('if (!ownPath.length) return NO;',migration)
        self.assertIn('if (!raw && probe == 0 && [path isEqualToString:ownPath])',migration)
        self.assertIn('if (!candidate && [path isEqualToString:ownPath])',migration)
        self.assertLess(migration.index('if (!candidate &&'),migration.index('if (!chosen)'))
        self.assertLess(migration.index('if (!candidate &&'),migration.index('PXWriteDomainStore('))

    def test_reject_source_regressions(self):
        for which, original, bad in [
            (0, '[actions addObject:record]', '[applications addObject:identifier]'),
            (0, '[actions addObject:record]', '(void)record'),
            (0, 'notify_post(PXClonePickerUpdated)', 'notify_post(PXClonePickerEdited)'),
            (1, 'notify_post(PXClonePickerEdited)', '(void)0'),
            (2, 'notify_register_dispatch(PXClonePickerEdited', 'notify_register_dispatch(PXClonePickerUpdated'),
            (0, 'applied[identifier] isEqual:revision','applied[identifier] isEqual:@""'),
            (0, 'PXWrite(key,after[key])','PXWrite(@"searchFavorites",after[key])')]:
            sources = [MENU,PICK,TWEAK]
            self.assertIn(original, sources[which]); sources[which] = sources[which].replace(original,bad)
            with self.subTest(change=original), self.assertRaises(AssertionError): checks(*sources)

    def test_store_guard_and_refresh_scope(self):
        manual = UI.split('- (void)refreshCatalog {')[1].split('\n}')[0]
        self.assertNotRegex(manual, r'\+\+_generation|_generation\+\+')
        self.assertIn('++_catalogRequest',manual)
        self.assertIn('->_switchWrites[writeKey]',UI)
        self.assertIn('for (PSSpecifier *current in strongSelf->_specifiers)',UI)
        self.assertIn('if (!self.isLoaded && ![self _loadLockedWithError:error]) return NO;',PREFS)
        self.assertIn('if (!current && self.snapshot.count)',PREFS)
        self.assertIn('resets[key] = NSUUID.UUID.UUIDString;',PREFS)
        self.assertIn('visibility[@"CXSelectionResets"]',MENU)
        self.assertIn('PXClonePrefsErrorReadbackMismatch',PREFS)

    def test_apple_adapter_keeps_production_methods(self):
        host = insert_real_menu()
        for marker,stop in [('static NSString *PXVirtualIdentifier(', '#pragma mark - Preferences'),
                            ('void PXCloneSyncMenu(void) {',None)]:
            self.assertIn(MENU[MENU.index(marker):MENU.index(stop) if stop else None],host)
        self.assertNotIn('/* REAL_',host)

    def test_apple_menu_host(self):
        if sys.platform != 'darwin':
            if os.getenv('PXMENU_REQUIRE_NATIVE')=='1': self.fail('Apple runtime required')
            self.skipTest('Apple menu host not executed on this system')
        xcrun = shutil.which('xcrun'); self.assertIsNotNone(xcrun)
        with tempfile.TemporaryDirectory(prefix='px-menu-') as tmp:
            work = Path(tmp); path=work/'menu.m'; exe=work/'menu'
            path.write_text(insert_real_menu())
            for opt in ['-O0','-O2']:
                subprocess.run([xcrun,'--sdk','macosx','clang',opt,'-fobjc-arc','-fblocks','-Wall','-Wextra','-Werror',
                                '-I'+str(ROOT/'Common'),str(path),'-framework','Foundation','-o',str(exe)],check=True,timeout=90)
                result = subprocess.check_output([str(exe)],text=True,timeout=30)
                self.assertIn('MENU_OK manual-minus',result)
                print(opt,result,flush=True)


if __name__ == '__main__': unittest.main(verbosity=2)
