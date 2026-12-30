"""No compiler or UIKit here: actual policy-expression interpreter + static fences.
Sequence model below is separate from Objective-C; it is not an App runtime test.
"""
from pathlib import Path
import ast,itertools,json,re,plistlib
ROOT=Path(__file__).resolve().parents[1]
H=ROOT/'KeyboardPrewarmHost'
header=(H/'KeyboardPrewarmHostPolicy.h').read_text()
methods={}
for name,params,body in re.findall(r'static inline int (kpw_two_host_\w+)\(([^)]*)\)\s*\{\s*return ([^;]+);\s*\}',header):
    code=body.replace('&&',' and ').replace('||',' or ')
    code=re.sub(r'!(?!=)',' not ',code).strip()
    tree=ast.parse(code,mode='eval')
    args=[p.strip().split()[-1] for p in params.split(',')]
    for n in ast.walk(tree):
        assert isinstance(n,(ast.Expression,ast.BoolOp,ast.And,ast.Or,ast.UnaryOp,ast.Not,ast.Compare,ast.Eq,ast.GtE,ast.LtE,ast.BinOp,ast.Sub,ast.Name,ast.Load,ast.Constant)),type(n)
        if isinstance(n,ast.Name):assert n.id in args
    methods[name]=(args,compile(tree,'<actual production expression>','eval'))
def run(name,*args):
    names,code=methods['kpw_two_host_'+name];assert len(names)==len(args)
    return bool(eval(code,{'__builtins__':{}},dict(zip(names,args))))
count=0
for args in itertools.product((0,1),repeat=9):
    expected=args==(1,0,1,1,1,1,1,1,1)
    assert run('allow',*args)==expected,args;count+=1
for a,b in itertools.product((0,1,2,15,65535,2**32-1),repeat=2):
    assert run('ticket',a,b)==(a==b);count+=1
for t,expected in [(-.001,False),(0,True),(.074,True),(.075,True),(.076,False),(1,False)]:
    assert run('timely',0,t)==expected;count+=1
for t,expected in [(-.001,False),(0,True),(.249,True),(.250,True),(.251,False),(2,False)]:
    assert run('fresh',0,t)==expected;count+=1
src=(H/'KeyboardPrewarmHost.xm').read_text()
def fences(s):
    assert s.count('[field becomeFirstResponder]')==1
    assert 'kpwhSpent=YES;kpwhRunning=YES;' in s
    assert s.index('kpwhSpent=YES;kpwhRunning=YES;')<s.index('[field becomeFirstResponder]')
    assert 'kpwhSpent=NO' not in s
    assert '__block BOOL accepted=NO' in s
    assert 'request!=kpwhReadGeneration' in s and 'kpw_two_host_ticket(ticket,kpwhGeneration)' in s
    input_body=s.split('static void kpw_two_host_input(void) {')[1].split('static void kpw_two_host_environment')[0]
    assert 'kpwhReadGeneration++' in input_body and 'kpw_two_host_cancel(KPWH_INPUT,YES)' in input_body
    env=s.split('static void kpw_two_host_environment(void) {')[1].split('// Read-only private getters')[0]
    assert 'kpwhReadGeneration++' in env and 'kpwhEnabled=NO' in env
    assert 'fresh isEqual:settings' in s and 'kpw_two_host_fresh(readAt,kpw_two_host_now())' in s
    assert 'kCFRunLoopBeforeWaiting,NO,0' in s and 'kpw_two_host_timely(expected,kpw_two_host_now())' in s
    assert 'if (field.isFirstResponder) clean=[field resignFirstResponder];' in s
    assert '[field removeFromSuperview];' in s and '@finally' in s
    assert '@try { [field removeFromSuperview]; }' in s and 'kpwhField=clean?nil:field' in s
    ctor=s.split('%ctor {',1)[1]
    assert 'kpw_two_host_installHooks();' in ctor
    assert ctor.index('kpw_two_host_installHooks();')<ctor.index('dispatch_async(dispatch_get_main_queue()')
    assert 'if(note.object!=kpwhField) kpw_two_host_input();' in s
    assert 'if(!kpwhRunning) kpw_two_host_input();' in s and s.count('%orig(event);')==1
    assert 'if (![NSBundle.mainBundle.bundleIdentifier isEqual:KPWH_ID]) return;' in s
    assert 'kpwhPressure=YES' in s and 'kpwhPressure=NO' not in s
    assert 'window==kpwhWindow && window==kpw_two_host_window()' in s and 'window!=kpw_two_host_window()' in s
    assert 'kpw_two_host_target()' in s and 'kpw_two_host_clear()' in s
    assert 'count>2048' in s and 'pending.count+view.subviews.count>2048' in s
    assert 'root.stringByResolvingSymlinksInPath' in s and 'kpw_two_readPlist(kpw_two_preferencesPath())' in s
    assert 'raw[@"HostPreload"] isKindOfClass:NSNumber.class' in s
    for forbidden in ('endEditing:', 'makeKeyWindow]', 'makeKeyAndVisible]', 'setCurrentInputMode:', 'setKeyboardInputMode:', 'kpw_two_save(', 'kpw_two_migratePreferences(', 'kpw_two_report(', 'CFPreferencesCopy', 'writeToFile:', 'posix_spawn(', 'setpriority(', 'dispatch_source_set_timer('):
        assert forbidden not in s,forbidden
fences(src)
mutations=[src.replace('kpwhSpent=YES;kpwhRunning=YES;','kpwhRunning=YES;'),src+'\nkpwhSpent=NO;',src.replace('request!=kpwhReadGeneration','request==kpwhReadGeneration'),src.replace('kpwhReadGeneration++;kpw_two_host_cancel(KPWH_INPUT,YES)','kpw_two_host_cancel(KPWH_INPUT,YES)'),src.replace('fresh isEqual:settings','fresh isEqual:fresh'),src.replace('if (field.isFirstResponder) clean=[field resignFirstResponder];','[window endEditing:YES];'),src.replace('kCFRunLoopBeforeWaiting,NO,0','kCFRunLoopBeforeWaiting,YES,0'),src.replace('bundleIdentifier isEqual:KPWH_ID','bundleIdentifier hasPrefix:KPWH_ID'),src+'\nkpw_two_save(@{});',src.replace('count>2048','count>999999'),src.replace('window==kpwhWindow && window==kpw_two_host_window()','window!=nil'),src.replace('__block BOOL accepted=NO','BOOL accepted=NO')]
mutations += [src.replace('        kpw_two_host_installHooks();\n        dispatch_async(dispatch_get_main_queue(),^{','        dispatch_async(dispatch_get_main_queue(),^{'),src.replace('@try { [field removeFromSuperview]; }','[field removeFromSuperview];')]
for mutant in mutations:
    try:fences(mutant)
    except AssertionError:pass
    else:raise AssertionError('unsafe source mutation accepted')
assert plistlib.loads((H/'KeyboardPrewarmHost.plist').read_bytes())=={'Filter':{'Bundles':['com.openminis.app']}}
assert plistlib.loads((ROOT/'KeyboardPrewarm.plist').read_bytes())=={'Filter':{'Bundles':['com.apple.springboard']}}
config=(ROOT/'Sources/KeyboardPrewarmConfig.m').read_text()
assert '@"HostPreload":@([v[@"HostPreload"] isKindOfClass:NSNumber.class] && [v[@"HostPreload"] boolValue])' in config
assert '![kpw_two_readPlist(path) isEqual:v]' in config and 'notify_post(KPW_CHANGE)' in config
panel=(ROOT/'KeyboardPrewarmPrefs/KeyboardPrewarmRootListController.m').read_text()
assert '[key isEqual:@"HostPreload"]' in panel and '[hostToggle setProperty:@"HostPreload"' in panel
assert 'notify_register_dispatch(KPWH_STATE' in panel and 'kpw_two_host_statusText()' in panel
assert 'SUBPROJECTS += KeyboardPrewarmHost' in (ROOT/'Makefile').read_text()
assert 'Config.m' not in (H/'Makefile').read_text()
print(json.dumps({'actual_policy_expression_cases':count,'static_mutants_rejected':len(mutations),'scope_and_settings_static_checks':'pass','objc_compile_or_ios_runtime':False}))
