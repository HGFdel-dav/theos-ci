"""Static safety contract for the content-free diagnostic build."""
from pathlib import Path
import plistlib,re,struct
from macho import (_policy,_DIAG_RUNTIME_MARKERS,_verify_diag_runtime_markers,
                   _DIAG_TARGETS,_diag_cxx_allowed)
P=Path(__file__).resolve().parents[1]
read=lambda n:(P/n).read_text()
src={p.name:p.read_text() for p in (P/'source').glob('CLXDiag*')}
# Every inserted hook must forward to the original implementation exactly once.
for name in ['CLXDiagPrefs.xm','CLXDiagSpringBoard.xm','CLXDiagUIKit.xm']:
 text=src[name]
 assert text.count('%orig')>=1,(name,'original not forwarded')
 assert not any(x in text for x in ['return NO','return nil','enabled=NO','enabled = NO','setUserInteractionEnabled:NO'])
# Logs contain only fixed event labels, booleans, integer masks, and five allow-listed scalar values.
common=src['CLXDiagCommon.m']
allowed=['Enabled','ActivationMethods','DisablePasteTips','IgnoreRemoteReplication','FineGrainedClipboardEnabled']
for line in common.splitlines():
 if 'objectForKey:@' in line or 'values[@' in line:
  assert any(k in line for k in allowed),line
for forbidden in ['UIPasteboard','sqlite3_','FavoriteCategories','CopylogX.sqlite','clipboardString','clipboardContent','textValue','fileName','writeToFile','unlink(','CFPreferencesSet','setObject:','setUserInteractionEnabled']:
 assert forbidden not in common,forbidden
for name in ['CLXDiagPrefs.xm','CLXDiagSpringBoard.xm','CLXDiagUIKit.xm','CLXDiagPaste.xm']:
 assert not any(x in src[name] for x in ['UIPasteboard','sqlite3_','FavoriteCategories','CopylogX.sqlite','setObject:','CFPreferencesSet']),name
for marker in ['__sync_fetch_and_add(&CLXDiagNotificationCount,1)>=192','__sync_fetch_and_add(&CLXDiagEventCount,1)>=256','__sync_fetch_and_add(&CLXDiagRootCount,1)>=16','__sync_fetch_and_add(&CLXDiagManagerCount,1)>=32']:
 assert marker in common,marker
filters={
 'CLXDiagPrefs.plist':{'Bundles':['com.apple.Preferences'],'Executables':['Preferences']},
 'CLXDiagSpringBoard.plist':{'Bundles':['com.apple.springboard']},
 'CLXDiagUIKit.plist':{'Bundles':['com.apple.UIKit']},
 'CLXDiagPaste.plist':{'Executables':['druid','pasted']}}
for n,v in filters.items():
 x=plistlib.loads((P/n).read_bytes());assert x=={'Filter':v},(n,x)
make=read('Makefile')
for name,source in [('CLXPlainPrefs','source/CLXIBackupController.m'),('CLXDiagPrefs','source/CLXDiagPrefs.xm'),
 ('CLXDiagSpringBoard','source/CLXDiagSpringBoard.xm'),('CLXDiagUIKit','source/CLXDiagUIKit.xm'),('CLXDiagPaste','source/CLXDiagPaste.xm')]:
 assert 'TWEAK_NAME = CLXPlainPrefs CLXDiagPrefs CLXDiagSpringBoard CLXDiagUIKit CLXDiagPaste' in make
 assert name+'_FILES = ' in make and source in make
 assert Path(name+'.plist').is_file()
assert 'com.wkk.copylogx.diag' in common
for marker in ['event=diag_target_loaded','event=darwin_received name=','os_log_create','os_log_with_type']:
 assert marker in common,marker
assert b'os_log_with_type' not in _DIAG_RUNTIME_MARKERS
assert 'void CLXDiagLoaded(void)' in common and 'os_log_t CLXDiagLogger(void)' in common
marker_fixture=b'|'.join(_DIAG_RUNTIME_MARKERS)
_verify_diag_runtime_markers(marker_fixture)
for marker in _DIAG_RUNTIME_MARKERS:
 try: _verify_diag_runtime_markers(marker_fixture.replace(marker,b''))
 except ValueError: pass
 else: raise AssertionError('missing runtime marker was accepted: '+str(marker))
for name in ['CLXDiagPrefs.xm','CLXDiagSpringBoard.xm','CLXDiagUIKit.xm','CLXDiagPaste.xm']:
 assert 'CLXDiagLoaded();' in src[name],name
macho=read('ci/macho.py')
assert "b'event=diag_target_loaded'" in macho and "b'event=darwin_received name='" in macho
assert "b'CLXDiagLoaded'" not in macho and "b'CLXDiagLogger'" not in macho
assert 'marker_errno=' in common and 'marker_read10=' in common
assert 'event=root_visible' in common and 'marker_magic=' in common
assert 'CLXDiagPrefs_FILES = source/CLXDiagCommon.m source/CLXIPaths.m source/CLXDiagPrefs.xm' in make
assert 'CLXDiagSpringBoard_FILES = source/CLXDiagCommon.m source/CLXIPaths.m source/CLXDiagSpringBoard.xm' in make
assert 'CLXDiagUIKit_FILES = source/CLXDiagCommon.m source/CLXIPaths.m source/CLXDiagUIKit.xm' in make
assert 'CLXDiagPaste_FILES = source/CLXDiagCommon.m source/CLXIPaths.m source/CLXDiagPaste.xm' in make
assert src['CLXDiagPrefs.xm'].count('%orig')==3
assert src['CLXDiagSpringBoard.xm'].count('%orig')==5
assert src['CLXDiagUIKit.xm'].count('%orig')==7
assert 'manager_reloadPreferences_before' in src['CLXDiagSpringBoard.xm']
assert 'manager_showPanel_before' in src['CLXDiagSpringBoard.xm'] and 'manager_togglePanel_before' in src['CLXDiagSpringBoard.xm']
assert 'root_table_set_interaction_disabled' in src['CLXDiagPrefs.xm'] and 'root_logout_set_disabled' in src['CLXDiagPrefs.xm']
root_hook=src['CLXDiagPrefs.xm'].split('%hook CopylogXRootListController',1)[1].split('%end',1)[0]
assert root_hook.count('self.table')==2 and 'self.tableView' not in root_hook
assert '@selector(table)' in common and '[controller table]' in common and '@selector(tableView)' not in common
assert 'manager_showPanel_before' in src['CLXDiagSpringBoard.xm'] and 'manager_togglePanel_before' in src['CLXDiagSpringBoard.xm']
assert 'keyboardExtension:(BOOL)extension' in src['CLXDiagUIKit.xm']
assert 'shouldRecognizeSimultaneouslyWithGestureRecognizer:' in src['CLXDiagUIKit.xm']
assert 'keyboard_swipe_touch_rejected' in src['CLXDiagUIKit.xm']
assert 'helper.probe' in common and 'show' in common
assert '/var/mobile/Library/Preferences' not in common

# Apple handoff has shown libc++ on the shared diagnostic logger path.
# Allow it only for the four diagnostic dylibs, never the plain preferences target.
def dylib_command(path):
 name=path.encode('ascii')
 return (12,struct.pack('<6I',12,25+len(name),24,0,0,0)+name+b'\0')
def build_version_command():
 return (0x32,struct.pack('<6I',0x32,24,2,0xf0000,0xf0500,0))
foundation='/System/Library/Frameworks/Foundation.framework/Foundation'
uikit='/System/Library/Frameworks/UIKit.framework/UIKit'
prefs='/System/Library/PrivateFrameworks/Preferences.framework/Preferences'
libcxx='/usr/lib/libc++.1.dylib'
base=[build_version_command(),dylib_command(foundation),dylib_command(uikit)]
assert _policy(base,False)==sorted([foundation,uikit])
try: _policy(base+[dylib_command(libcxx)],False)
except ValueError: pass
else: raise AssertionError('libc++ unexpectedly accepted by generic diagnostic policy')
prefs_policy=base+[dylib_command(prefs),dylib_command(libcxx)]
assert _DIAG_TARGETS=={'CLXDiagPrefs.dylib','CLXDiagSpringBoard.dylib','CLXDiagUIKit.dylib','CLXDiagPaste.dylib'}
for target in sorted(_DIAG_TARGETS):
 assert _diag_cxx_allowed(target)=={libcxx},target
try: _diag_cxx_allowed('CLXPlainPrefs.dylib')
except ValueError: pass
else: raise AssertionError('plain target received diagnostic libc++ opt-in')
assert libcxx in _policy(prefs_policy,True,_diag_cxx_allowed('CLXDiagPrefs.dylib'))
try: _policy(prefs_policy,True)
except ValueError: pass
else: raise AssertionError('libc++ accepted without diagnostic-target opt-in')
# The existing backup detail remains a plain plist; no diagnostic path reads its clipboard DB.
assert plistlib.loads((P/'BackupRow.plist').read_bytes())=={'cell':'PSLinkCell','detail':'CLXIBackupController','label':'备份与恢复'}
assert 'postinst' not in make.lower() and 'uninstall' not in make.lower()
print('diagnostic safety PASS: 4 scoped filters, %d fixed log hooks, four per-process caps; no content/database reads or configuration writes' % sum(s.count('CLXDiagEvent(') for s in src.values()))
