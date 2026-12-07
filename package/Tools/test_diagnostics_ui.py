#!/usr/bin/env python3
"""Source contracts, lifecycle order and rejected mutants; never executes ObjC/UIKit."""
import argparse
import copy
import hashlib
import json
from pathlib import Path
import plistlib
import re

ROOT = Path(__file__).resolve().parents[1]
PREFS = Path('Sources/Prefs/STPrefs.m')
PLIST = Path('Resources/Root.plist')


def need(ok, label):
    if not ok:
        raise AssertionError(label)


def body(text, signature):
    """Balanced source block; braces inside comments/string literals are ignored."""
    start = text.index(signature) + len(signature)
    start = text.index('{', start)
    depth = 0
    for m in re.finditer(r'//[^\n]*|/\*.*?\*/|@?"(?:\\.|[^"\\])*"|[{}]', text[start:], re.S):
        if m[0] == '{':
            depth += 1
        elif m[0] == '}':
            depth -= 1
            if depth == 0:
                return text[start + 1:start + m.start()]
    raise AssertionError('unbalanced source block: ' + signature)


def digest(text):
    return hashlib.sha256(text.encode()).hexdigest()


def audit_source(s, items):
    """Check source shape and ordering, not the UIKit implementation behind it."""
    roles = [x.get('stDiagnosticsRole') for x in items if 'stDiagnosticsRole' in x]
    need(roles == ['group', 'detailed', 'view', 'copy'], 'four diagnostic rows')
    rows = {x['stDiagnosticsRole']: x for x in items if 'stDiagnosticsRole' in x}
    need(rows['group']['cell'] == 'PSGroupCell', 'diagnostic group')
    switch = rows['detailed']
    need(switch['cell'] == 'PSSwitchCell' and switch['default'] is False and switch['enabled'] is False, 'default off, disabled pending readback')
    need(switch['get'] == 'detailedDiagnostics:' and switch['set'] == 'setDetailedDiagnostics:specifier:', 'switch wiring')
    for role in ('view', 'copy'):
        need(rows[role]['cell'] == 'PSButtonCell' and rows[role]['action'] == role + 'Diagnostics', 'button wiring: ' + role)
    need(all('icon' not in r and 'defaults' not in r and 'key' not in r for r in rows.values()), 'no icons or ordinary preference domain')
    old_items = copy.deepcopy([x for x in items if 'stDiagnosticsRole' not in x])
    keyboard = [x for x in old_items if x.get('detail') == 'STKeyboardListController']
    need(len(keyboard) == 1 and 'bundle' not in keyboard[0], 'internal keyboard entry must not reload bundle')
    # Reverse exactly the approved internal-link removal, retain the old digest.
    keyboard[0]['bundle'] = 'SwapTunePrefs'
    need(digest(json.dumps(old_items, sort_keys=True, ensure_ascii=False)) == '019f65324c211e5ab261593dae18f08f8ed162d09e8f6a709e241d27006b010c', 'all old plist inputs unchanged')
    need(': PSListController' in s and '@interface STPrefsRootListController : STPrefsBaseController' in s, 'real controller inheritance')
    need(not re.search(r'(?:NSArray|NSMutableArray)\s*\*\s*_specifiers\s*;', s), 'inherited cache')
    root_impl = s.split('@implementation STPrefsRootListController\n', 1)[1]
    specs = body(root_impl, '- (NSArray *)specifiers ')
    need('if (_specifiers == nil)' in specs and '_specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self]' in specs and 'return _specifiers;' in specs, 'root cache wiring')
    diag = s[s.index('// Only the shared snapshot queue'):s.index('// Getters use the main-thread')]
    for bad in ('STPathsUpdateObject(', 'saveSetting:', 'saveLeaf:', 'settingsDidChange', 'STPathsSettingsChangedNotification', 'STPathsRuntimeChangedNotification', 'tuning_enabled', 'STPrefsLoadSnapshot', 'STPrefsStatusNow', 'STPrefsInstalledApps', 'STPrefsScan', 'sysctl', 'system(', 'posix_spawn', 'popen(', 'exec', 'NSTask', 'NSURLSession', 'NSURLConnection', 'openURL', 'UIWebView', 'WKWebView', 'contentViewController', 'localizedDescription'):
        need(bad not in diag, 'diagnostics must not invoke ' + bad)
    need('#import "STDiagnostics.h"' in s and 'STDiagnostics.inc' not in s, 'header only; implementation belongs to product units')
    need(s.count('STPathsUpdateObject(') == 1, 'one original writer only')
    need(set(re.findall(r'\bSTDiagnostics\w+(?=\()', s)) <= {'STDiagnosticsReadSummary', 'STDiagnosticsSetDetailed', 'STDiagnosticsUIEvent'}, 'only three permitted diagnostic APIs')
    summary = body(s, 'static NSDictionary *STPrefsDiagnosticsSnapshot(void) ')
    for token in ('[summary count]!=3', 'isKindOfClass:NSDictionary.class', 'isKindOfClass:NSString.class', '![text length]', '[text length]>20*1024', 'lengthOfBytesUsingEncoding:NSUTF8StringEncoding]>20*1024', '!STPathsStrictBoolean(detailed)', '!STPathsStrictBoolean(valid)', 'return nil;', '@"controlValid"', '[text copy]'):
        need(token in summary, 'summary shape/bounds: ' + token)
    need(s.count('STDiagnosticsReadSummary()') == 1 and 'STDiagnosticsReadSummary()' in summary, 'read only via bounded helper')
    need(s.count('STPrefsDiagnosticsSnapshot()') == 3, 'three queued summary callsites')
    refresh = body(root_impl, '- (void)refreshDiagnostics ')
    setter = body(root_impl, '- (void)setDetailedDiagnostics:(id)value specifier:(PSSpecifier *)specifier ')
    action = body(root_impl, '- (void)readDiagnosticsForCopy:(BOOL)copyRequested ')
    for name, method in [('refresh', refresh), ('save', setter), ('button', action)]:
        for token in ('dispatch_async(STPrefsIOQueue(),^{', 'STPrefsDiagnosticsSnapshot()', 'dispatch_async(dispatch_get_main_queue(),^{', '!live->_stVisible||generation!=live->_stGeneration', 'live->_stDiagnosticsSnapshot=summary'):
            need(token in method, name + ': serial read/main/guard/update present')
        io = method.index('dispatch_async(STPrefsIOQueue(),^{')
        read = method.index('STPrefsDiagnosticsSnapshot()')
        main = method.index('dispatch_async(dispatch_get_main_queue(),^{')
        guard = method.index('!live->_stVisible||generation!=live->_stGeneration')
        update = method.index('live->_stDiagnosticsSnapshot=summary')
        need(io < read < main < guard < update, name + ': off-main read/main-thread update/late result guard')
        for bad in ('UIAlert', 'UIPasteboard', 'reloadSpecifiers', 'presentViewController:'):
            need(bad not in method[io:main], name + ': no UIKit on I/O queue')
        need('__weak STPrefsRootListController *weakSelf=self' in method and 'if(!live)return;' in method, name + ': weak lifetime')
    need('if(!_stVisible)return;' in refresh and '_stDiagnosticsReading){_stDiagnosticsReadAgain=YES;return;}' in refresh, 'notification coalescing')
    appear = body(root_impl, '- (void)viewWillAppear:(BOOL)animated ')
    need(appear.index('_stDiagnosticsSnapshot=nil;') < appear.index('[super viewWillAppear:animated]'), 'clear stale diagnostic switch before rows')
    need('STPathsDiagnosticsChangedNotification.UTF8String' in appear and '[live refreshDiagnostics];' in appear, 'independent main-queue observer')
    need('if(!live||!live->_stVisible||generation!=live->_stGeneration)return;' in appear, 'observer rejects departed generation')
    need('dispatch_get_main_queue()' in appear and root_impl.count('notify_cancel(_stDiagnosticsToken)') == 2, 'observer main dispatch and cancellation')
    leave = body(root_impl, '- (void)viewWillDisappear:(BOOL)animated ')
    need('_stDiagnosticsSaveFailed=NO;' in leave and '[super viewWillDisappear:animated];' in leave, 'leave clears pending error and inherits invalidation')
    prepare = body(root_impl, '- (void)prepareRows:(NSArray *)rows ')
    for token in ('[super prepareRows:rows]', '_stVisible&&!_stDiagnosticsSaving&&!_stDiagnosticsActionPending', 'enabled=enabled&&[_stDiagnosticsSnapshot[@"controlValid"] boolValue]', 'forKey:@"enabled"', '不代表已关闭'):
        need(token in prepare, 'row truthfulness: ' + token)
    getter = body(root_impl, '- (id)detailedDiagnostics:(PSSpecifier *)specifier ')
    need('return [_stDiagnosticsSnapshot[@"controlValid"] boolValue]?_stDiagnosticsSnapshot[@"detailed"]:nil;' in getter, 'invalid control remains unknown, not default off')
    for token in ('!_stVisible||_stDiagnosticsSaving||_stDiagnosticsActionPending', '!STPathsStrictBoolean(value)||![_stDiagnosticsSnapshot[@"controlValid"] boolValue]', 'BOOL saved=STDiagnosticsSetDetailed(enabled,&error);', 'BOOL confirmed=saved&&[summary[@"controlValid"] boolValue]&&[summary[@"detailed"] boolValue]==enabled;', 'live->_stDiagnosticsSaveFailed=!confirmed;', '[live showDiagnosticsSaveErrorIfNeeded]'):
        need(token in setter, 'independent save/readback/error: ' + token)
    need(setter.index('STDiagnosticsSetDetailed') < setter.index('STPrefsDiagnosticsSnapshot()'), 'readback after independent save')
    need('if(live->_stVisible)[live refreshDiagnostics];return;' in setter, 'stale save must refresh actual state')
    need(s.count('STDiagnosticsSetDetailed(') == 1 and '@"detailed":@(enabled)' not in diag, 'no alternate or optimistic save')
    need('STDiagnosticsUIEvent(' not in refresh, 'automatic refresh never records or loops')
    need(s.count('[UIPasteboard generalPasteboard].string=') == 1, 'one clipboard writer')
    need('- (void)copyDiagnostics {[self readDiagnosticsForCopy:YES];}' in s and '- (void)viewDiagnostics {[self readDiagnosticsForCopy:NO];}' in s, 'explicit copy only')
    clipboard = action.index('[UIPasteboard generalPasteboard].string=summary[@"text"];')
    need(action.index('if(copyRequested)') < clipboard and action.index('!live->_stVisible||generation!=live->_stGeneration') < clipboard, 'copy requires live click')
    need(setter.index('!live->_stVisible||generation!=live->_stGeneration') < setter.index('live->_stDiagnosticsSaveFailed=!confirmed;'), 'late errors are discarded')
    save = body(s, '- (void)saveLeaf:(NSString *)leaf transform:(id (^)(id))transform ')
    need('if(ok&&changed)STDiagnosticsUIEvent(@"settings_saved_notified",0);' in save, 'only actual change claims notification')
    need('else if(ok)STDiagnosticsUIEvent(@"settings_unchanged",0);' in save, 'noop has distinct outcome')
    need(save.index('BOOL ok=STPathsUpdateObject(') < save.index('if(ok&&changed)'), 'record follows actual write and readback')
    return {'mode': 'source-order-only-not-UIKit', 'old_plist_rows': len(old_items), 'diagnostic_rows': 4}


def main():
    parser=argparse.ArgumentParser(description=__doc__);parser.parse_args()
    s=(ROOT/PREFS).read_text();p=(ROOT/PLIST).read_bytes()
    document=plistlib.loads(p);items=document['items']
    result=audit_source(s,items)
    variants=[
        ('auto-log','// Intentionally no panel_received/unavailable event on automatic reads:', 'STDiagnosticsUIEvent(@"panel_received",0); // bad'),
        ('stale-copy','if(!live->_stVisible||generation!=live->_stGeneration){','if(NO){'),
        ('unknown-off','return [_stDiagnosticsSnapshot[@"controlValid"] boolValue]?_stDiagnosticsSnapshot[@"detailed"]:nil;', 'return @NO;'),
        ('optimistic-save','BOOL confirmed=saved&&[summary[@"controlValid"] boolValue]&&[summary[@"detailed"] boolValue]==enabled;', 'BOOL confirmed=YES;'),
        ('off-main-read','dispatch_async(STPrefsIOQueue(),^{','dispatch_async(dispatch_get_main_queue(),^{'),
        ('no-copy-intent','if(copyRequested) {','if(YES) {'),
        ('no-op-claims-notify','if(ok&&changed)STDiagnosticsUIEvent(@"settings_saved_notified",0);','if(ok)STDiagnosticsUIEvent(@"settings_saved_notified",0);'),
    ]
    rejected=[]
    for name,old,new in variants:
        assert old in s,name
        bad=s.replace(old,new)
        try:audit_source(bad,items)
        except (AssertionError,ValueError) as error:rejected.append({'name':name,'reason':str(error)})
        else:raise AssertionError('bad source accepted '+name)
    bad=copy.deepcopy(items)
    next(row for row in bad if row.get('stDiagnosticsRole')=='detailed')['default']=True
    try:audit_source(s,bad)
    except AssertionError as error:rejected.append({'name':'default-on','reason':str(error)})
    else:raise AssertionError('bad default accepted')
    assert (ROOT/PREFS).read_text()==s and (ROOT/PLIST).read_bytes()==p
    print(json.dumps(dict(result,rejected=rejected,source_sha256=digest(s),plist_sha256=hashlib.sha256(p).hexdigest(),Apple=0,UIKit=0,device=0),ensure_ascii=False,indent=2))

if __name__=='__main__':main()
