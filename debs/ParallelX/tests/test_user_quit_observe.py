"""Host forwarding test plus source guards; not an Apple runtime test."""
import pathlib, subprocess, tempfile, unittest

SRC = (pathlib.Path(__file__).resolve().parents[1] / 'Common/PXUserQuitObserve.inc').read_text()

class UserQuit(unittest.TestCase):
    def test_forwarding(self):
        fn = SRC[SRC.index('static void PXUQQuit('):SRC.index('static void PXUQInstallOne(')]
        fn = fn.replace('NSThread.isMainThread','mainThread').replace('@try','').replace('@catch (__unused NSException *exception) {}','')
        host = '''#include <assert.h>
typedef int id, SEL; typedef long NSInteger;
typedef void (*PXUQReasonIMP)(id, SEL, id, NSInteger);
enum {NO=0}; static int mainThread, calls, observations;
static void PXUQObserve(id l, NSInteger r,int d){assert(l==3 && r==-4 && !d && mainThread);observations++;}
static void PXUQQuitOriginal(id s,SEL c,id l,NSInteger r){assert(s==1 && c==2 && l==3 && r==-4);calls++;}
''' + fn + '''int main(void){PXUQQuit(1,2,3,-4);assert(calls==1 && observations==0);
mainThread=1;PXUQQuit(1,2,3,-4);assert(calls==2 && observations==1);}'''
        with tempfile.TemporaryDirectory() as tmp:
            exe=pathlib.Path(tmp)/'forward'
            subprocess.run(['cc','-Wall','-Werror','-x','c','-','-o',exe],input=host,text=True,check=True)
            subprocess.run([exe],check=True)

    def test_no_deferred_close_or_reopen_authority(self):
        for token in ('dispatch_', 'PXWMClose', 'PXWMRemoveExitedWindow', 'PXWMOriginalClose'):
            self.assertNotIn(token,SRC)
        for token in ('@finally { PXUQScopedLayout = previous;', 'layout == PXUQScopedLayout',
                      'PXWMBindingIsActive(c)', '[bundles containsObject:c.bundle]', '@"closeRequested":@NO'):
            self.assertIn(token,SRC)

    def test_abi(self):
        self.assertIn('PXCloneClassInstanceMethodMatches(cls,sel,@encode(void)',SRC)
        self.assertIn('@[@"@",[NSString stringWithUTF8String:@encode(NSInteger)]]',SRC)
        self.assertIn('typedef void (*PXUQReasonIMP)(id, SEL, id, NSInteger)',SRC)
