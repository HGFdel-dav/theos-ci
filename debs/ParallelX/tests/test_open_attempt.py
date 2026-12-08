"""Execute shared production retry policy; Apple fixtures execute the real
completion wrapper/adapter and real archive writer. Never claim UIKit hosting."""
from pathlib import Path
import os, plistlib, shutil, subprocess, sys, tempfile, unittest
ROOT=Path(__file__).resolve().parents[1]
FIX=ROOT/'tests/fixtures'
LAUNCH=(ROOT/'Common/PXCloneLaunch.m').read_text()

def method(name):
    start=LAUNCH.index('\n- (' ,LAUNCH.index('@implementation'))
    start=LAUNCH.index(name+' {',start)
    start=LAUNCH.rfind('\n- (',0,start)+1
    end=LAUNCH.find('\n- (',start+1)
    return LAUNCH[start:end if end!=-1 else LAUNCH.index('\n@end',start)]

def prepare_adapter(out):
    wrapper=LAUNCH.split('static void PXHostedOpen(',1)[1].split('\nstatic BOOL PXFullscreenOpen',1)[0]
    (out/'production_open_adapter.inc').write_text('static void PXHostedOpen('+wrapper)
    names=['tokenForOpeningBundle:(id)bundle','attemptForToken:(uint64_t)token','captureOpeningBridge:(id)bridge',
        'completionReceived:(BOOL)raw original:(BOOL)present queuedAt:(CFAbsoluteTime)time bridge:(id)bridge token:(uint64_t)token attempt:(uint64_t)epoch request:(uint64_t)request',
        'completionForwarded:(BOOL)accepted threw:(BOOL)threw bridge:(id)bridge token:(uint64_t)token attempt:(uint64_t)epoch request:(uint64_t)request',
        'observeAttempt',
        'lateCompletion:(BOOL)raw original:(BOOL)present threw:(BOOL)threw accepted:(BOOL)accepted bridge:(id)bridge token:(uint64_t)token attempt:(uint64_t)epoch request:(uint64_t)request']
    (out/'production_open_methods.inc').write_text('\n'.join(method(n) for n in names))

class OpenAttemptTests(unittest.TestCase):
    def run_checked(self,cmd,timeout=90,env=None):
        p=subprocess.run(cmd,capture_output=True,text=True,timeout=timeout,env=env)
        self.assertEqual(p.returncode,0,p.stdout+'\n'+p.stderr)
        return p.stdout
    def test_shared_policy_o0_o2(self):
        cc=shutil.which('cc') or shutil.which('clang');self.assertIsNotNone(cc)
        with tempfile.TemporaryDirectory() as tmp:
            for opt in ('-O0','-O2'):
                exe=Path(tmp)/('policy'+opt)
                self.run_checked([cc,'-std=c11','-Wall','-Wextra','-Werror',opt,str(FIX/'open_attempt_policy.c'),'-o',str(exe)])
                self.assertIn('open_attempt_policy_checks=330',self.run_checked([str(exe)]))
    def test_real_policy_mutations_refused(self):
        source=(ROOT/'Common/PXCloneOpenAttempt.h').read_text()
        mutations=[('s->epoch == epoch && s->active','s->active'),
          (' || s->pendingTicket ||',' || false ||'),
          ('s->waiting && !s->active','true'),
          ('    s->pendingTicket = 0;\n    return true;','    return true;'),
          ('    s->active = s->waiting = false;','    s->active = true; s->waiting = true;')]
        cc=shutil.which('cc') or shutil.which('clang')
        for old,new in mutations:
            with self.subTest(mutation=old),tempfile.TemporaryDirectory() as tmp:
                root=Path(tmp);(root/'Common').mkdir();(root/'tests/fixtures').mkdir(parents=True)
                self.assertEqual(source.count(old),1)
                (root/'Common/PXCloneOpenAttempt.h').write_text(source.replace(old,new,1))
                shutil.copy(FIX/'open_attempt_policy.c',root/'tests/fixtures')
                exe=root/'bad';self.run_checked([cc,'-std=c11','-O0',str(root/'tests/fixtures/open_attempt_policy.c'),'-o',str(exe)])
                p=subprocess.run([str(exe)],capture_output=True,text=True,timeout=15)
                self.assertEqual(p.returncode,73,p.stdout+p.stderr)
                self.assertIn('OPEN_ATTEMPT_FAIL',p.stderr)
    def test_production_adapter_wiring_and_unchanged_limits(self):
        retry=method('retrySplit:(uint64_t)token')
        self.assertLess(retry.index('PXCloneOpenAttemptBegin'),retry.index('@"switcherRemovedApplication:"'))
        self.assertIn('PXCloneOpenAttemptWaiting',retry);self.assertIn('PXCloneOpenAttemptActivate',retry)
        poll=method('pollOpened:(uint64_t)token attempt:(uint64_t)epoch ticket:(uint64_t)ticket')
        self.assertIn('PXCloneOpenAttemptConsume',poll)
        self.assertIn('[self queueOpenPoll:token attempt:epoch immediate:NO]',poll)
        for s in ('++_attempt >= 100','_splitRetries < 2','PXCloneFlowMaySucceed(&_flow, token, verified, visible)'):
            self.assertIn(s,LAUNCH)
        finish=method('finish:(uint64_t)token error:(NSError *)error')
        self.assertLess(finish.index('PXCloneOpenAttemptStop'),finish.index('@"switcherRemovedApplication:"'))
        self.assertIn('PXCloneOpenAttemptHostCurrent', LAUNCH)
        self.assertIn('original(accepted)', LAUNCH)
        with tempfile.TemporaryDirectory() as tmp:
            prepare_adapter(Path(tmp))
            self.assertIn('original(accepted)',(Path(tmp)/'production_open_adapter.inc').read_text())
    def test_real_production_ios155_syntax_only(self):
        sdk=Path('/opt/theos/sdks/iPhoneOS15.5.sdk');clang=shutil.which('clang')
        if not clang or not sdk.exists(): self.skipTest('iOS 15.5 syntax unavailable; no binary execution')
        self.run_checked([clang,'-fsyntax-only','-target','arm64e-apple-ios15.0','-isysroot',str(sdk),
            '-fobjc-arc','-fblocks','-Werror','-Wno-unused-parameter','-I'+str(ROOT),str(ROOT/'Common/PXCloneLaunch.m')],timeout=90)
        with tempfile.TemporaryDirectory() as tmp:
            prepare_adapter(Path(tmp))
            for name in ('open_attempt_host.m','open_attempt_evidence_host.m'):
                self.run_checked([clang,'-fsyntax-only','-target','arm64e-apple-ios15.0','-isysroot',str(sdk),
                    '-fobjc-arc','-fblocks','-Werror','-I'+tmp,str(FIX/name)],timeout=90)
    def require_apple(self):
        x=shutil.which('xcrun')
        if sys.platform!='darwin' or not x:
            if os.environ.get('PXOPEN_REQUIRE_NATIVE')=='1' or sys.platform=='darwin': self.fail('Apple Foundation retry fixture required')
            self.skipTest('Apple Foundation runtime unavailable; not executed')
        return x
    def test_real_wrapper_late_duplicate_throw_cancel(self):
        x=self.require_apple()
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp);prepare_adapter(root)
            for opt in ('-O0','-O2'):
                exe=root/('wrapper'+opt)
                self.run_checked([x,'clang',opt,'-fobjc-arc','-fblocks','-Werror','-I'+tmp,str(FIX/'open_attempt_host.m'),'-framework','Foundation','-framework','QuartzCore','-o',str(exe)])
                self.assertIn('production_open_wrapper_cases=',self.run_checked([str(exe)],timeout=15))
    def test_first_result_guard_and_failed_poll_meaning(self):
        header=(ROOT/'Common/PXCloneTransactionDiagnostics.h').read_text()
        self.assertIn('[a[@"nativeFirstRequest"] unsignedLongLongValue] == request &&',header)
        self.assertIn('![a[@"nativeFirstForwarded"] boolValue]',header)
        # poll is the existing failed-check budget, not a new sample counter.
        poll=method('pollOpened:(uint64_t)token attempt:(uint64_t)epoch ticket:(uint64_t)ticket')
        self.assertLess(poll.index('if (_pending)'),poll.index('[self observeOpenCandidates:'))
        self.assertLess(poll.index('PXCloneFlowMaySucceed'),poll.index('++_attempt >= 100'))
        self.assertIn('row[@"poll"] = @(_attempt);',method('observeAttempt'))
        self.assertIn('OPEN_FIRST_EXCEPTION_LOST',(FIX/'open_attempt_host.m').read_text())

    def test_first_exception_guard_mutation_is_rejected_on_apple(self):
        x=self.require_apple()
        header=(ROOT/'Common/PXCloneTransactionDiagnostics.h').read_text()
        old='if ([a[@"nativeFirstRequest"] unsignedLongLongValue] == request &&'
        self.assertEqual(header.count(old),1)
        with tempfile.TemporaryDirectory() as tmp:
            out=Path(tmp);(out/'Common').mkdir();fixture=out/'tests/fixtures';fixture.mkdir(parents=True)
            for name in ('PXCloneOpenAttempt.h','PXCloneTrace.h'):
                shutil.copy(ROOT/'Common'/name,out/'Common'/name)
            (out/'Common/PXCloneTransactionDiagnostics.h').write_text(header.replace(old,'if (NO &&',1))
            shutil.copy(FIX/'open_attempt_host.m',fixture/'open_attempt_host.m')
            prepare_adapter(out)
            exe=out/'bad-first-result'
            self.run_checked([x,'clang','-O0','-fobjc-arc','-fblocks','-Werror','-I'+tmp,
                str(fixture/'open_attempt_host.m'),'-framework','Foundation','-framework','QuartzCore','-o',str(exe)])
            p=subprocess.run([str(exe)],capture_output=True,text=True,timeout=15)
            self.assertEqual(p.returncode,73,p.stdout+p.stderr)
            self.assertIn('OPEN_FIRST_EXCEPTION_LOST',p.stderr)
            self.assertNotIn('production_open_wrapper_cases=',p.stdout)

    def test_first_round_survives_ring_and_persists(self):
        x=self.require_apple()
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp).resolve()/'Containers/Shared/AppGroup/.jbroot-open-fixture';root.mkdir(parents=True)
            exe=Path(tmp)/'evidence'
            self.run_checked([x,'clang','-fobjc-arc','-fblocks','-Werror',str(FIX/'open_attempt_evidence_host.m'),
                str(ROOT/'Common/PXCloneTrace.m'),'-framework','Foundation','-o',str(exe)])
            self.assertIn('production_attempt_evidence_saved=3',self.run_checked([str(exe)],timeout=30,env=dict(os.environ,PXTRACE_TEST_ROOT=str(root))))
            doc=plistlib.loads((root/'var/mobile/Library/Preferences/fixture.launch-trace.plist').read_bytes())
            rows=doc['CXLaunchTransactions'][0]['openAttempts'];self.assertEqual(len(rows),3)
            self.assertIs(rows[0]['completionRawOK'],True);self.assertEqual(rows[0]['generationAtArrival'],20)
            self.assertIs(rows[0]['lateRawOK'],True);self.assertIs(rows[0]['lateThrew'],False)
            self.assertIs(rows[0]['lateAccepted'],True);self.assertEqual(rows[0]['lateRequest'],100)
            self.assertEqual(rows[0]['nativeFirstRequest'],101)
            self.assertIs(rows[0]['nativeFirstRawOK'],True)
            self.assertIs(rows[0]['nativeFirstOriginalPresent'],True)
            self.assertIs(rows[0]['nativeFirstForwarded'],True)
            self.assertIs(rows[0]['nativeFirstThrew'],True)
            self.assertIs(rows[0]['nativeFirstAccepted'],False)

if __name__=='__main__':unittest.main(verbosity=2)
