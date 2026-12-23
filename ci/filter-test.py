"""Offline audit: target plist source versus Theos staging semantics."""
from pathlib import Path
import plistlib
p=Path(__file__).resolve().parents[1]
make=(p/'Makefile').read_text()
assert 'LOCAL_INSTALL_PATH = /Library/MobileSubstrate/DynamicLibraries' in make
for name in ['CLXPlainPrefs','CLXDiagPrefs','CLXDiagSpringBoard','CLXDiagUIKit','CLXDiagPaste']:
 src=p/(name+'.plist'); assert src.is_file(),name
 expected={'CLXPlainPrefs':{'Filter':{'Bundles':['com.apple.Preferences']}},
 'CLXDiagPrefs':{'Filter':{'Bundles':['com.apple.Preferences'],'Executables':['Preferences']}},
 'CLXDiagSpringBoard':{'Filter':{'Bundles':['com.apple.springboard']}},
 'CLXDiagUIKit':{'Filter':{'Bundles':['com.apple.UIKit']}},
 'CLXDiagPaste':{'Filter':{'Executables':['druid','pasted']}}}
 assert plistlib.loads(src.read_bytes())==expected[name],name

# Theos copies each same-named target plist into the staging directory.
assert all((p/(name+'.plist')).is_file() for name in ['CLXPlainPrefs','CLXDiagPrefs','CLXDiagSpringBoard','CLXDiagUIKit','CLXDiagPaste'])
print('Theos filter audit: exact per-target filenames present; each independently plist-decodes; fail-closed if missing.')
