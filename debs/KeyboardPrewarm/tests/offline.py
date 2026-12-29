from pathlib import Path
from itertools import product
from pycparser import c_parser,c_ast
import re,operator,plistlib,sys
S=Path('Sources')
# Interpret the production decision expressions without invoking a compiler.
text=(S/'KeyboardPrewarmRules.h').read_text()
tree=c_parser.CParser().parse(re.sub(r'//.*|#.*','',text))
ops={'&&':lambda a,b:int(bool(a and b)),'||':lambda a,b:int(bool(a or b)),'==':operator.eq,'>':operator.gt,'>=':operator.ge,'<=':operator.le,'<':operator.lt,'-':operator.sub}
def expr(n,e):
    if isinstance(n,c_ast.ID):return e[n.name]
    if isinstance(n,c_ast.Constant):return int(n.value)
    if isinstance(n,c_ast.UnaryOp) and n.op=='!':return int(not expr(n.expr,e))
    if isinstance(n,c_ast.BinaryOp):return ops[n.op](expr(n.left,e),expr(n.right,e))
    if isinstance(n,c_ast.TernaryOp):return expr(n.iftrue if expr(n.cond,e) else n.iffalse,e)
    raise ValueError(n)
functions={x.decl.name:x for x in tree.ext}
count=0
def check(name,expected,*args):
    global count
    decl=functions['kpw_two_'+name]; vals=dict(zip([p.name for p in decl.decl.type.args.params],args,strict=True))
    result=expr(decl.body.block_items[0].expr,vals)
    assert result==expected,(name,args,result,expected)
    count+=1
for a,b,c,d,e,f in product([0,1],repeat=6):
    for pid in [-1,0,288]:
        for t in [20,21,22]:
            check('allowRead',int((a,b,c,d,e,f)==(1,1,1,1,0,0) and pid==0 and t!=20),a,b,c,d,e,f,pid,t,21)
            check('allowPreflight',int((a,b,c,d,e,f)==(1,1,1,1,0,0) and pid==0 and t!=20),a,b,c,d,e,f,pid,t,21)
for locked,protected,known,isHome in product([0,1],repeat=4):
    check('allowForegroundFallback',int(not locked and protected and known and not isHome),locked,protected,known,isHome)
for a,b,c in product([0,1],repeat=3):
    for pid in [-1,0,234]:check('ready',int((a,b,c,pid)==(1,1,1,234)),a,b,c,pid)
    for age,n in product([0,2.9,3,8,23,23.1,600],[0,1,2,3]):
        check('mayShow',int((a,b,c)==(1,1,0) and age in (3,8,23) and n!=3),a,age,n,b,c)
for a,b in product([0,1],repeat=2):check('windowPlan',0 if not a else 1+b,a,b)
for args in product([0,1],repeat=4):check('reselect',int(args==(1,1,0,0)),*args)
for f,t in enumerate((900,300,300,3600,3600)):check('wait',t,f)
for start,size,n in product([-1,0,65536,99999,120000],[1,65536,100000,320000],[-1,0,1,65535,65536,65537]):check('chunk',int(start>=0 and 1<=n<=65536 and start+n<=size),start,size,n)
print(count,'production expression cases passed (AST, not iOS runtime)')
source={p.stem:p.read_text() for p in S.glob('*.m')}
v=source['KeyboardPrewarmVisible']; c=source['KeyboardPrewarmCoordinator']; q=source['KeyboardPrewarmQuiet'];cfg=source['KeyboardPrewarmConfig']
def ordered(s,*parts):
    pos=0
    for part in parts:
        at=s.find(part,pos)
        assert at>=0,part
        pos=at+len(part)
def routing(co,quiet):
    assert co.count('kpw_two_launch(')==1
    boot=co[co.index('static void kpw_two_boot('):co.index('static void kpw_two_reload(')]
    assert 'kpw_two_launch(' in boot and 'kpw_two_mayShow(' in boot
    assert co.count('kpw_two_reload(YES)')==1 and co.count('kpw_two_boot(')==3
    assert 'if (first) kpw_two_delay' in co and 'kpw_two_boot(key,0)' in co
    skipboot=boot.split('bootDone=YES;visibleNote=reason ?: @"已过启动时限";',1)[1].split('return;',1)[0]
    assert 'kpw_two_foregroundPreflight();' in skipboot and 'pending && !foregroundWake' in skipboot
    assert 'Silent' not in boot and 'kpw_two_readAhead(' not in boot
    visible=boot[boot.index('kpw_two_launch('):]
    assert 'showing=NO;bootDone=YES;' in visible
    ordered(visible,'if (key!=revision) return;','kpw_two_watch(pid);','kpw_two_foregroundPreflight();','pending && !foregroundWake')
    assert co.count('kpw_two_readAhead(')==2
    assert 'kpw_two_allowRead' in co and 'kpw_two_allowPreflight' in co and 'kpw_two_foregroundHost' in co and 'stamp!=job' in co and 'atomic_load(&stopToken)' in co
    pre=co[co.index('static BOOL kpw_two_preflightOK('):co.index('static void kpw_two_schedule(void) {')]
    entry=co[co.index('static void kpw_two_foregroundPreflight('):co.index('static void kpw_two_schedule(void) {')]
    assert 'resigned' not in entry
    gate=co[co.index('static NSString *kpw_two_preflightGateReason('):co.index('static BOOL kpw_two_preflightOK(')]
    assert all(x in gate for x in ['boot-not-ready','memory-pressure-latched','thermal-protection','low-power','locked-or-unknown','protected-data-unavailable','host-not-confirmed'])
    gateLog=co[co.index('static void kpw_two_preflightLogGate('):co.index('static void kpw_two_foregroundPreflight(')]
    assert 'preflight-gate' in gateLog and 'now-lastTime<30.0' in gateLog
    assert 'kpw_two_foregroundHost()' in pre and 'foregroundWake || foregroundRunning' in co
    assert 'foregroundRunning=YES' in pre and 'foregroundRunning=NO' in pre
    assert 'foregroundRunning=NO' in co[co.index('static void kpw_two_interrupt('):co.index('static void kpw_two_detach(')]
    assert 'foregroundRunning=NO' in co[co.index('static void kpw_two_found('):co.index('static BOOL kpw_two_preflightOK(')]
    assert 'pid>0' in pre and 'pid<0' in pre and 'kpw_two_readAhead(path,stop)' in pre
    assert 'kpw_two_preflightDelay' in pre and 'kpw_two_pid(path)' in pre and 'kpw_two_finishPreflight' in pre
    first=pre.index('pid=kpw_two_pid(path);')
    second=pre.index('pid_t before=stop() ? -1 : kpw_two_pid(path);')
    read=pre.index('kpw_two_readAhead(path,stop)')
    third=pre.index('pid_t after=before>0 ? before : (stop() ? -1 : kpw_two_pid(path));')
    assert first<second<read<third
    assert 'double due=now+0.25;' in (S/'KeyboardPrewarmRecovery.h').read_text()
    assert 'UIKeyboardWillShowNotification' in co and 'kpw_two_interrupt(@"开始输入")' in co
    assert 'frontmostapplicationchanged' in co and 'kpw_two_foregroundPreflight();' in co
    assert 'kpw_two_stressed()' in pre and 'lowPowerModeEnabled' in pre
    change=co[co.index('static void kpw_two_change(NSString *reason) {'):co.index('static void kpw_two_event(')]
    assert 'kpw_two_change(reason);' not in change
    assert 'if (foregroundWake) return;' in change and change.rstrip().endswith('kpw_two_schedule();\n}')
    assert co.count('kpw_two_foregroundPreflight();')>=3
    assert not re.search('UIWindow|UITextField|becomeFirstResponder|makeKeyAndVisible|kpw_two_select|setKeyboardInputMode|kpw_two_launch|posix_spawn|dlopen|dispatch_source_set_timer',quiet+co.replace(boot,''))
    assert 'total+count>1048576' in quiet and 'O_RDONLY' in quiet and 'O_NOFOLLOW' in quiet
    assert 'off_t offsets[5]' in quiet and 'ranges<5' in quiet
    assert 'BOOL text=!strncmp(s.segname,"__TEXT",6)' in quiet and 'offsets[ranges++]=(off_t)first' in quiet
    assert '192*1024' in quiet and 'No process launch' in quiet
    assert 'kpw_two_foregroundHost' in v and '已有应用在前台' in v
    assert '未确认处于桌面' in v and 'isShowingHomescreen' in v and 'protectedDataAvailable' in v
    host=v[v.index('BOOL kpw_two_foregroundHost('):v.index('static UIWindowScene *kpw_two_scene(')]
    assert 'if (isHome) return NO;' not in host
    assert 'kpw_two_allowForegroundFallback(locked,app.protectedDataAvailable,supportsB||supportsC,isHome)' in host
    assert 'BOOL locked=kpw_two_bool(lock,@"isUILocked",YES);' in host
    assert 'if (locked) return NO;' in host
routing(c,q)
mutations=[(c+'kpw_two_launch(',q),(c,q+'[field becomeFirstResponder]'),(c,q+'UIWindow'),(c.replace('kpw_two_allowRead','always'),q),(c.replace('kpw_two_allowPreflight','always'),q),(c,q.replace('1048576','2097152')),(c.replace('kpw_two_mayShow','always'),q),(c+'kpw_two_boot(',q),(c,q+'dlopen')]
for pair in mutations:
    try:routing(*pair)
    except AssertionError:continue
    raise RuntimeError('unsafe mutation was accepted')
assert all(x in v for x in ('0.2,','1.2,','2.5,','resignFirstResponder','kpw_two_ready(own,shown,matches,pid)','s.tries<3','removeObserver:'))
assert 'notify_post(KPW_CHANGE)' in cfg and 'kpw_two_event(KPW_CHANGE' in c and 'notify_post(KPW_ACK)' in cfg
assert 'kpw_two_writablePreferencePath' in cfg and 'CFPreferencesSet' not in cfg
assert plistlib.loads(Path('KeyboardPrewarm.plist').read_bytes())=={'Filter':{'Bundles':['com.apple.springboard']}}
r=Path('KeyboardPrewarmPrefs/Resources');assert (r/'Root.plist').read_bytes()==(r/'KeyboardPrewarmRoot.plist').read_bytes()
assert {x['key']:x['default'] for x in plistlib.loads((r/'Root.plist').read_bytes())['items'] if 'key' in x}=={'Enabled':False,'Silent':True}
print('PASS routing, 9 negative mutations, settings, bounds and scope')
