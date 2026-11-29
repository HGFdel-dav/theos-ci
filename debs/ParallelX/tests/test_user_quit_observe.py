"""Production close guard + original include/Apple fake-host regression.
Host-only results never stand in for SpringBoard or original-vendor acceptance.
"""
import pathlib, subprocess, tempfile, unittest, shutil, sys, os
ROOT=pathlib.Path(__file__).resolve().parents[1]
SRC=(ROOT/'Common/PXUserQuitObserve.inc').read_text()
NATIVE_CASES='''host dock diagnosticsOff dockDiagnosticsOff bundleObject batchIsolation sameAppOldWindows
    duplicate nested replayAfterReopen reopen pending scene root missingConfirm foreignSource unknownIdentity offMain
    detachedShell loggerThrows sourceThrows confirmThrows nativeDeclines nativeThrows outOfScope
    hostHiddenDecline hostDisabledDecline dockHiddenDecline dockDisabledDecline dockUntrackedDuplicate
    dockReplacedTuple dockExpandedConflict replacedHost dockWrongAction dockRemoteControl
    readbackCannotCloseNew dockReadbackCannotCloseNew'''.split()

def compile_guard(source):
    fn=source[source.index('static unsigned PXUQDecision('):source.index('static unsigned PXUQValidate(')]
    c='#include <assert.h>\n#include <stdbool.h>\n#include <stdio.h>\ntypedef bool BOOL;\n'+fn+'''
int main(void) { for(unsigned bits=0;bits<128;bits++) {
 bool a=bits&1,b=bits&2,c=bits&4,d=bits&8,e=bits&16,f=bits&32,g=bits&64;
 unsigned expected=!a?1:b?12:(!c||!d)?7:(!e||!f)?8:!g?9:0;
 assert(PXUQDecision(a,b,c,d,e,f,g)==expected);
} puts("PASS 128 production guard combinations"); }
'''
    with tempfile.TemporaryDirectory() as tmp:
        exe=pathlib.Path(tmp)/'guard'
        built=subprocess.run(['cc','-Wall','-Wextra','-Werror','-Wno-unused-parameter','-x','c','-','-o',str(exe)],input=c,text=True,capture_output=True,timeout=45)
        if built.returncode: raise AssertionError(built.stderr)
        return subprocess.run([str(exe)],cwd=tmp,capture_output=True,text=True,timeout=15)

class UserQuit(unittest.TestCase):
    def test_actual_close_guard_exhaustive(self):
        r=compile_guard(SRC);self.assertEqual(r.returncode,0,r.stderr)
        self.assertIn('PASS 128 production guard combinations',r.stdout)

    def test_compiled_guard_mutations_rejected(self):
        changes=[('if (!confirmed) return 1;','if (0) return 1;'),
                 ('if (consumed) return 12;','if (0) return 12;'),
                 ('!sameOpening || !noPending','!sameOpening && !noPending'),
                 ('!sameBinding || !sameScene','!sameBinding && !sameScene'),
                 ('if (!sameWindow) return 9;','if (0) return 9;')]
        for old,new in changes:
            with self.subTest(change=old):
                self.assertEqual(SRC.count(old),1)
                r=compile_guard(SRC.replace(old,new));self.assertNotEqual(r.returncode,0)
                self.assertIn('Assertion',r.stderr)

    def test_install_failures_and_no_duplicate_hook(self):
        fn = SRC[SRC.index('static BOOL PXUQInstallOne('):SRC.index('static BOOL PXUQInstall(void')]
        fn = fn.replace('NSString *', 'const char *').replace('@encode(void)', '"v"')
        fn = fn.replace('hookID==1 ? @[@"@"] : @[@"@",@"@"]', '0')
        fn = fn.replace('[PXWindowMemoryStore.shared.snapshot[@"diagnostics"] boolValue]', 'diagnostics')
        fn = fn.replace('PXUQLog(nil,@"switcher_hook_status",@{@"hookID":@(hookID),@"status":@(status)});', 'record(hookID,status);')
        fn = fn.replace('@try','').replace('@catch (__unused NSException *e) {}','')
        host = '''#include <assert.h>
typedef int BOOL, Class, SEL, IMP;
static int hostClass, hostMethod, abi, hookOK, writesOriginal, hookCalls, logs, diagnostics=1;
static unsigned observed, PXUQHookStatus[2];
#define NSClassFromString(n) (hostClass)
#define NSSelectorFromString(s) 1
#define class_getInstanceMethod(c,s) (hostMethod)
#define PXCloneClassInstanceMethodMatches(c,s,r,a) (abi)
static void record(unsigned id,unsigned status){assert(id==1 || id==2);observed=status;logs++;}
static int PXCloneHookMessage(Class c,SEL s,IMP r,IMP *p){(void)c;(void)s;(void)r;hookCalls++;if(writesOriginal)*p=42;return hookOK;}
''' + fn + '''int main(void){IMP slots[2]={0};
for(unsigned h=1;h<=2;h++){
IMP *slot=&slots[h-1];
hostClass=hostMethod=abi=hookOK=writesOriginal=hookCalls=logs=0; diagnostics=1;
assert(!PXUQInstallOne("x","y",1,slot,h) && observed==1 && logs==1 && !hookCalls);
assert(!PXUQInstallOne("x","y",1,slot,h) && logs==1);
hostClass=1;assert(!PXUQInstallOne("x","y",1,slot,h) && observed==2 && !hookCalls);
hostMethod=1;assert(!PXUQInstallOne("x","y",1,slot,h) && observed==3 && !hookCalls);
abi=1;assert(!PXUQInstallOne("x","y",1,slot,h) && observed==4 && hookCalls==1);
hookOK=1;assert(!PXUQInstallOne("x","y",1,slot,h) && observed==4 && hookCalls==2);
writesOriginal=1;assert(PXUQInstallOne("x","y",1,slot,h) && observed==5 && hookCalls==3 && *slot==42);
int before=logs;assert(PXUQInstallOne("x","y",1,slot,h) && logs==before && hookCalls==3);
assert(PXUQInstallOne("x","y",1,slot,h) && logs==before && hookCalls==3);
assert(PXUQHookStatus[h-1]==5);
before=logs; diagnostics=0; PXUQHookStatus[h-1]=0;
assert(PXUQInstallOne("x","y",1,slot,h) && logs==before && PXUQHookStatus[h-1]==0);
diagnostics=1; assert(PXUQInstallOne("x","y",1,slot,h) && logs==before+1 && PXUQHookStatus[h-1]==5);
}
assert(slots[0]==42 && slots[1]==42);
}'''
        with tempfile.TemporaryDirectory() as tmp:
            exe = pathlib.Path(tmp)/'install'
            subprocess.run(['cc','-Wall','-Werror','-x','c','-','-o',exe],input=host,text=True,check=True)
            subprocess.run([exe],check=True)

    def test_retry_precedes_existing_ready_shortcut(self):
        memory = (pathlib.Path(__file__).resolve().parents[1]/'Common/PXWindowMemory.m').read_text()
        fn = memory[memory.index('BOOL PXWindowMemoryInstall('):]
        self.assertLess(fn.index('BOOL quitReady = PXUQInstall()'),fn.index('if (PXWMOriginalOpen &&'))
        self.assertIn('PXWMOriginalExternalOpen) return quitReady;', fn)
        self.assertIn('return ready && quitReady;', fn)
        self.assertIn('(void)PXUQInstall();', fn)
        self.assertEqual(SRC.count('dispatch_after('),1)

    def test_only_exact_objects_and_no_late_close(self):
        # Only two system listeners; no private input inspection, animation hook or exit fallback.
        for token in ('gestureRecognizers', 'UIGestureRecognizer', '_targets', 'dockSwiped:',
                      'closeTapped', 'object_getIvar', 'object_setIvar', 'animateWithDuration:',
                      'performWithoutAnimation:', 'PXWMRemoveExitedWindow', 'DISPATCH_PROC_EXIT',
                      'deletedDisplayItem:', 'killContainer:', 'PXUQScopedLayout'):
            self.assertNotIn(token,SRC)
        owner=SRC[SRC.index('static id PXUQOwner('):SRC.index('static NSArray *PXUQCapture(')]
        for token in ('control.allTargets', 'actionsForTarget:t forControlEvent:UIControlEventTouchUpInside',
                      'containsObject:@"dockTapped:"', 'if (v!=row[UQCanvas])'):
            self.assertIn(token,owner)
        close=SRC[SRC.index('static void PXUQClose('):SRC.index('static void PXUQConfirm(')]
        # Both class actions must be inline, after validation. The bundle-only action
        # additionally requires the complete inventory to attest the *captured* tuple.
        ordered=('PXUQValidate(row,scope)', 'NSSelectorFromString(@"completeURLReturnFromSource:window:")',
                 'id owner=PXUQOwner(row)', 'NSSelectorFromString(@"switcherRemovedApplication:")',
                 'if (![PXCloneQuitInventory dockOwns:owner bundle:bundle window:w card:card canvas:row[UQCanvas] bridge:row[UQBridge]])',
                 'why=PXUQValidate(row,scope); if (why)', 'c->userQuitConsumed=YES',
                 'objc_msgSend)((id)panel,close,bundle,w)', 'objc_msgSend)((id)panel,close,bundle)',
                 'if (!started)', 'c->userQuitConsumed=NO', 'dispatch_after(')
        positions=[close.index(t) for t in ordered]; self.assertEqual(positions,sorted(positions))
        self.assertIn('(!hidden && w.hidden) || (input && !w.userInteractionEnabled)',close)
        readback=close[close.index('dispatch_after('):]
        self.assertIn('@"switcher_close_readback"',readback)
        for token in ('objc_msgSend','PXUQClose(','dockOwns:', 'switcherRemovedApplication:', 'completeURLReturnFromSource:'):
            self.assertNotIn(token,readback)
        self.assertNotRegex(readback,r'\.(?:hidden|userInteractionEnabled|rootViewController|window)\s*=(?!=)')
        self.assertNotIn('dispatch_async',SRC)
        confirm=SRC[SRC.index('static void PXUQConfirm('):SRC.index('static void PXUQSource(')]
        self.assertIn('source!=scope->source',confirm)
        self.assertEqual(confirm.count('((PXUQConfirmIMP)PXUQConfirmOriginal)(self,cmd,source,application);'),1)
        source=SRC[SRC.index('static void PXUQSource('):SRC.index('// 1 class absent')]
        self.assertIn('((PXUQSourceIMP)PXUQSourceOriginal)(self,cmd,notification);',source)
        self.assertLess(source.index('@finally { PXUQCurrent=previous; }'),source.index('PXUQClose(row,&scope,mode)'))
        exit_watch=(ROOT/'Common/PXWindowExitWatch.inc').read_text()
        self.assertIn('exit_without_user_quit_no_close_request',exit_watch)
        self.assertNotIn('PXUQClose',exit_watch)

    def test_logging_wrapper_contract(self):
        # This does not replace the native exception cases below.
        body=SRC[SRC.index('static void PXUQLog('):SRC.index('static NSString *PXUQBundle(')]
        self.assertIn('@try { PXWMLog(c,event,details); }',body)
        self.assertIn('@catch (__unused NSException *e) {}',body)
        self.assertEqual(SRC.count('PXWMLog('),1)
        self.assertIn('@try { PXUQLog(c,@"switcher_close_skipped"',body)

    def test_abi(self):
        self.assertIn('typedef void (*PXUQSourceIMP)(id, SEL, id);',SRC)
        self.assertIn('typedef void (*PXUQConfirmIMP)(id, SEL, id, id);',SRC)
        self.assertIn('hookID==1 ? @[@"@"] : @[@"@",@"@"]',SRC)
        install=SRC[SRC.index('static BOOL PXUQInstall(void)'):]
        self.assertEqual(install.count('PXUQInstallOne('),2)
        for cls,sel,slot,hook in [('SBMainDisplayWorkspaceAppInteractionEventSource','_userQuitApplication:','Source',1),
                                ('SBRecentDisplayItemsController','eventSource:userQuitApplicationInSwitcher:','Confirm',2)]:
            self.assertRegex(install,rf'PXUQInstallOne\(@"{cls}",@"{sel}",\s*\(IMP\)PXUQ{slot},&PXUQ{slot}Original,{hook}\)')
        self.assertIn('return source && confirmed;',install)
        for args in ('@[@"@",@"@"]','@[@"@"]'):
            self.assertIn(f'PXCloneClassMethodMatches(panel,close,@encode(void),{args},NULL)',SRC)
        inventory=(ROOT/'Common/PXQuitInventory.swift').read_text()
        self.assertIn('@objc(PXCloneQuitInventory)',inventory)
        self.assertIn('@objc(dockOwns:bundle:window:card:canvas:bridge:)',inventory)
        self.assertIn('Common/PXQuitInventory.swift',(ROOT/'Makefile').read_text())

    def test_full_include_and_native_fixture_sdk_syntax(self):
        if sys.platform=='darwin':self.skipTest('Apple lane executes fixture instead')
        sdk=pathlib.Path('/opt/theos/sdks/iPhoneOS15.5.sdk')
        self.assertTrue(sdk.exists() and shutil.which('clang'))
        r=subprocess.run(['clang','-target','arm64e-apple-ios15.0','-isysroot',str(sdk),'-fobjc-arc','-fblocks','-Wall','-Wextra','-Werror','-Wno-unused-parameter','-fsyntax-only',str(ROOT/'tests/user_quit_runtime.m')],capture_output=True,text=True,timeout=120)
        self.assertEqual(r.returncode,0,r.stdout+r.stderr)

    def require_apple_host(self):
        if sys.platform != 'darwin':
            if os.environ.get('PXWM_REQUIRE_NATIVE') == '1':
                self.fail('user quit native REQUIRED: missing macOS')
            self.skipTest('requires Darwin/macOS; no Apple runtime on this host')
        self.assertTrue(shutil.which('xcrun'), 'missing macOS/xcrun')

    def test_apple_swift_quit_inventory(self):
        self.require_apple_host()
        with tempfile.TemporaryDirectory() as tmp:
            exe = pathlib.Path(tmp)/'quit-inventory'
            r = subprocess.run(['xcrun','--sdk','macosx','swiftc','-parse-as-library',
                                ROOT/'Common/PXQuitInventory.swift', ROOT/'tests/quit_inventory_fixture.swift',
                                '-o',exe], cwd=tmp, capture_output=True,text=True,timeout=120)
            self.assertEqual(r.returncode,0,r.stdout+r.stderr)
            r = subprocess.run([exe],cwd=tmp,capture_output=True,text=True,timeout=20)
            self.assertEqual(r.returncode,0,r.stdout+r.stderr)
            self.assertIn('PASS quit_inventory_fixture',r.stdout)

    def test_apple_actual_include_object_actions(self):
        self.require_apple_host()
        with tempfile.TemporaryDirectory() as tmp:
            exe=pathlib.Path(tmp)/'quit-runtime'
            r=subprocess.run(['xcrun','--sdk','macosx','clang','-fobjc-arc','-fblocks','-Wall','-Wextra','-Werror','-Wno-unused-parameter','-framework','Foundation',str(ROOT/'tests/user_quit_runtime.m'),'-o',str(exe)],cwd=tmp,capture_output=True,text=True,timeout=90)
            self.assertEqual(r.returncode,0,r.stdout+r.stderr)
            for case in NATIVE_CASES:
                with self.subTest(case=case):
                    r=subprocess.run([str(exe),case],cwd=tmp,capture_output=True,text=True,timeout=15)
                    self.assertEqual(r.returncode,0,r.stdout+r.stderr)
                    self.assertIn('PASS '+case,r.stdout)

if __name__=='__main__':unittest.main(verbosity=2)
