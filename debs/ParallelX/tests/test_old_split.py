"""Actual pre-open rule/scanner/cleanup tests. Host doubles are not device proof."""
from pathlib import Path
import os,shutil,subprocess,sys,tempfile,unittest
ROOT=Path(__file__).resolve().parents[1]
POLICY=(ROOT/'Common/PXCloneOldSplit.h').read_text()
LAUNCH=(ROOT/'Common/PXCloneLaunch.m').read_text()
REPAIR=(ROOT/'Common/PXOldSplitRepair.inc').read_text()
CASES='host dock diagnosticsOff otherApp offMain wrongOwner pending gesture saving missingScene wrongCanvas wrongCard nativeDeclines nativeThrows newWindow dockDuplicate dockExpandedConflict closeThenReopen dockMutate1 dockMutate2 dockMutate3 dockMutate4 dockMutate5 scanChangedOwner scanUnknownOwner scanClosed scanTwo scanThrow scanRejectedOtherOpen scanWeakRelease cancelledRequest guardChangesOwner guardChangesScene'.split()

def check_policy(policy=POLICY):
    main=r'''
#include <assert.h>
#include <stdio.h>
int main(void) { unsigned checks=0;
 for(unsigned own=0;own<4;own++)for(unsigned other=0;other<4;other++)for(unsigned unknown=0;unknown<4;unknown++) {
  PXOldSplitCounts c={own,other,unknown};
  for(unsigned proc=0;proc<3;proc++)for(int same=0;same<2;same++)for(int exact=0;exact<2;exact++) {
   PXOldSplitAction want;
   if(unknown || own>1)want=PXOldSplitWait;
   else if(proc && same && (!own || exact))want=PXOldSplitReuse;
   else if(proc)want=PXOldSplitSwitchLive;
   else want=own?PXOldSplitCloseExact:PXOldSplitNoShell;
   assert(PXOldSplitPlan(c,proc,same,exact)==want);checks++;
  }
  for(int action=0;action<2;action++)for(int gone=0;gone<2;gone++) {
   assert(PXOldSplitReleased(c,action,gone)==(!own && !unknown && (!action || gone)));checks++;
  }
 }
 printf("production_old_split_checks=%u\n",checks);
}'''
    with tempfile.TemporaryDirectory() as tmp:
        p=Path(tmp);(p/'policy.h').write_text(policy);f=p/'check.c';f.write_text('#include "policy.h"\n'+main);exe=p/'check'
        b=subprocess.run(['cc','-std=c11','-Wall','-Wextra','-Werror',f,'-o',exe],text=True,capture_output=True,timeout=35)
        if b.returncode:raise AssertionError('not an executable policy: '+b.stderr)
        def no_core():
            import resource
            resource.setrlimit(resource.RLIMIT_CORE,(0,0))
        return subprocess.run([exe],text=True,capture_output=True,timeout=12,preexec_fn=no_core)

def host_fixture():
    base=(ROOT/'tests/user_quit_runtime.m').read_text().split('int main(int argc,const char **argv)',1)[0]
    base=base.replace('static unsigned SourceCalls, ConfirmCalls, HostCalls, DockCalls;', 'static unsigned SourceCalls, ConfirmCalls, HostCalls, DockCalls;\nstatic int OldMutation; static BOOL OldThrowGetter;')
    base=base.replace('@implementation TestBridge @end','''@implementation TestBridge
@synthesize bundleID=_bundleID;
- (NSString *)bundleID { if(OldThrowGetter) @throw [NSException exceptionWithName:@"getter" reason:nil userInfo:nil];return _bundleID; }
@end''')
    base=base.replace('@property(nonatomic) NSUInteger generation;', '@property(nonatomic) NSUInteger generation;\n@property(nonatomic) BOOL interacting,savePending;')
    old='    assert(!ReadingBack); InventoryCalls++;'
    new=old+'''\n    if(OldMutation==1)Current.bridge.scene=[NSObject new];
    if(OldMutation==2)Current.generation++;
    if(OldMutation==3)Current->native.serial++;
    if(OldMutation==4)PXWMNextSerial++;
    if(OldMutation==5)((UIWindow *)Current.card.window).rootViewController=[NSObject new];'''
    assert base.count(old)==1;base=base.replace(old,new)
    scanner=LAUNCH.split('static PXOldSplitCounts PXOldSplitScan(',1)[1].split('// Read-only observations:',1)[0]
    tail=(ROOT/'tests/old_split_host.inc').read_text()
    assert tail.count('@PRODUCTION_SCAN@')==2
    tail=tail.replace('// @PRODUCTION_SCAN@ is replaced with the actual production scanner by runner.', '// Actual production scanner appended by runner.')
    tail=tail.replace('@PRODUCTION_SCAN@','static PXOldSplitCounts PXOldSplitScan('+scanner)
    return base+'\n#define NSThread UQThread\n#include "PXCloneOldSplit.h"\n#include "PXOldSplitRepair.inc"\n'+tail

class OldSplit(unittest.TestCase):
    def test_production_decision_matrix(self):
        p=check_policy();self.assertEqual(p.returncode,0,p.stderr);self.assertIn('production_old_split_checks=1024',p.stdout)

    def test_mutated_decisions_are_executable_and_rejected(self):
        for a,b in [('if (c.unknown || c.own > 1)','if (c.own > 1)'),
                    ('(!c.own || exactLiveHost)','(!c.own || exactLiveHost || sameAccount)'),
                    ('return !c.own && !c.unknown &&','return !c.unknown &&'),
                    ('(!exactIssued || oldWindowGone)','(!exactIssued || oldWindowGone || !oldWindowGone)')]:
            with self.subTest(mutation=a):
                self.assertEqual(POLICY.count(a),1);p=check_policy(POLICY.replace(a,b));self.assertNotEqual(p.returncode,0)
                self.assertIn('Assertion',p.stderr)

    def test_existing_account_and_completion_guards_and_no_new_timer(self):
        opening=LAUNCH.split('- (void)pollOpened:(uint64_t)token attempt:(uint64_t)epoch ticket:(uint64_t)ticket {',1)[1]
        self.assertIn('PXCloneFlowMaySucceed(&_flow, token, verified, visible)',opening)
        self.assertIn('hasHostedSurface',opening)
        self.assertIn('PXCloneFlowMayOpen(&_flow, token',LAUNCH)
        self.assertNotIn('_bridges[_bundle]',LAUNCH)
        self.assertNotIn('trackBridge:self bundle:bundle',LAUNCH)
        repair=LAUNCH.split('if (plan == PXOldSplitCloseExact)',1)[1].split('} else if',1)[0]
        self.assertLess(repair.index('PXRunningProcesses(_bundle, &error)'),repair.index('PXWindowMemoryCloseOldSplit'))
        self.assertIn('if (again.count)',repair)
        self.assertIn('checked && checked == unique',repair)
        self.assertIn('PXOldSplitReleased(seen, _exactCloseKind != 0, gone)',LAUNCH)
        self.assertIn('old.hidden && !old.rootViewController',LAUNCH)
        self.assertIn('@"lastClose": _lastCloseDiagnostic',LAUNCH)
        self.assertIn('if (!_oldProcesses.count && running.count)',LAUNCH)
        self.assertEqual(LAUNCH.count('dispatch_after('),7)
        for forbidden in ('dispatch_after','dispatch_source','userQuitConsumed','setHidden','removeFromSuperview','setRootViewController','PXRequestTermination','kill('):
            self.assertNotIn(forbidden,REPAIR)
        self.assertIn('PXWMOldSplitSame',REPAIR)
        self.assertIn('dockOwns:owner bundle:bundle window:w',REPAIR)
        self.assertIn('"completeURLReturnFromSource:window:"',REPAIR)
        self.assertIn('return issued ? 3 : 0',REPAIR)

    def test_new_host_fixture_strict_syntax(self):
        if sys.platform=='darwin':self.skipTest('Apple lane executes host below')
        sdk='/opt/theos/sdks/iPhoneOS15.5.sdk'
        if not Path(sdk).is_dir():self.skipTest('missing SDK; no native execution claimed')
        with tempfile.TemporaryDirectory() as tmp:
            f=Path(tmp)/'host.m';f.write_text(host_fixture())
            p=subprocess.run(['clang','-target','arm64e-apple-ios15.0','-isysroot',sdk,'-fobjc-arc','-fblocks','-fsyntax-only','-I',str(ROOT/'Common'),'-Wall','-Wextra','-Werror','-Wno-unused-function','-Wno-unused-parameter',f],capture_output=True,text=True,timeout=105)
            self.assertEqual(p.returncode,0,p.stdout+p.stderr)

    def test_actual_scanner_and_repair_on_apple_host(self):
        if sys.platform!='darwin':
            if os.environ.get('PXWM_REQUIRE_NATIVE')=='1':self.fail('missing Apple host runtime')
            self.skipTest('Apple Foundation host only, not device validation')
        with tempfile.TemporaryDirectory() as tmp:
            f=Path(tmp)/'host.m';f.write_text(host_fixture());exe=Path(tmp)/'host'
            p=subprocess.run(['xcrun','--sdk','macosx','clang','-fobjc-arc','-fblocks','-I',str(ROOT/'Common'),'-framework','Foundation','-Wall','-Wextra','-Werror','-Wno-unused-function','-Wno-unused-parameter',f,'-o',exe],text=True,capture_output=True,timeout=100)
            self.assertEqual(p.returncode,0,p.stdout+p.stderr)
            for case in CASES:
                with self.subTest(case=case):
                    p=subprocess.run([exe,case],capture_output=True,text=True,timeout=12)
                    self.assertEqual(p.returncode,0,p.stdout+p.stderr);self.assertIn('PASS '+case,p.stdout)

if __name__=='__main__':unittest.main(verbosity=2)
