"""Execute the real C canvas policy; Apple/UIKit adapter behavior is separate."""
import pathlib, shutil, subprocess, tempfile, unittest
ROOT=pathlib.Path(__file__).resolve().parents[1]

class WindowCanvasPolicy(unittest.TestCase):
    def run_actual(self,old=None,new=None):
        compiler=shutil.which('cc')
        self.assertIsNotNone(compiler, 'a host C compiler is required')
        with tempfile.TemporaryDirectory(prefix='px-canvas-policy-') as temp:
            p=pathlib.Path(temp)
            for name in ('PXWindowMemoryPolicy.h','PXWindowContinuity.h','PXWindowCanvasPolicy.h'):
                text=(ROOT/'Common'/name).read_text()
                if name=='PXWindowCanvasPolicy.h' and old:
                    self.assertEqual(text.count(old),1,old)
                    text=text.replace(old,new)
                (p/name).write_text(text)
            shutil.copyfile(ROOT/'tests/window_canvas_harness.c',p/'harness.c')
            r=subprocess.run([compiler,'-std=c11','-Wall','-Wextra','-Werror',
                str(p/'harness.c'),'-lm','-o',str(p/'run')],capture_output=True,text=True,timeout=45)
            self.assertEqual(r.returncode,0,r.stderr)
            return subprocess.run([str(p/'run')],capture_output=True,text=True,timeout=10)

    def test_actual_canvas_geometry_and_repair_gates_execute(self):
        r=self.run_actual()
        self.assertEqual(r.returncode,0,r.stderr)
        self.assertRegex(r.stdout,r'CANVAS_POLICY_PASS checks=[0-9]+')
        self.assertGreater(int(r.stdout.strip().split('checks=')[1]),2000)
        print(r.stdout.strip(),flush=True)

    def test_compiled_unsafe_permission_mutations_rejected(self):
        mutants=[('!g.ready || ','!true || '),('!g.sameObjects || ','!true || '),
            ('!g.normalSpace ||','!true ||'),('g.nativeExpansion || ','false || '),
            ('g.deferred || ','false || '),('g.interacting || ','false || '),
            ('g.savePending ||','false ||'),('!g.directChild || ','!true || '),
            ('!g.canvasIdentity || ','!true || '),('!g.frameAtTarget','!true'),
            ('cardBounds.width < 64','cardBounds.width < 1')]
        for old,new in mutants:
            with self.subTest(mutation=old):
                r=self.run_actual(old,new)
                self.assertNotEqual(r.returncode,0,'compiled unsafe policy was accepted')
                self.assertIn('FAIL:',r.stderr)

    def test_compiled_false_success_mutations_rejected(self):
        for old,new in [('outerMatches && canvasMatches && measured','outerMatches && true && measured'),
                        ('outerMatches && canvasMatches && measured','true && canvasMatches && measured'),
                        ('outerMatches && canvasMatches && measured','outerMatches && canvasMatches && true')]:
            # Preserve -Werror: explicitly consume the removed parameter.
            removed={'outerMatches && true && measured':'canvasMatches',
                     'true && canvasMatches && measured':'outerMatches',
                     'outerMatches && canvasMatches && true':'measured'}[new]
            r=self.run_actual('return '+old,'return ((void)'+removed+'), '+new)
            self.assertNotEqual(r.returncode,0,'false success variant passed')
            self.assertIn('FAIL:',r.stderr)

    def test_unsettled_move_cannot_bypass_layout_gate(self):
        old='return !savePending && (!interacting || moving);'
        for new in ('(void)savePending; return !interacting || moving;',
                    'return (!savePending && !interacting) || moving;',
                    '(void)moving; return !savePending && !interacting;',
                    '(void)moving; (void)interacting; return !savePending;'):
            with self.subTest(mutation=new):
                r=self.run_actual(old,new)
                self.assertEqual(r.returncode,1,r.stderr)
                self.assertIn('PXWMContentSyncMayLayout',r.stderr)

    def test_real_adapter_calls_policy_after_native_card_layout(self):
        # These are wiring assertions only, not UIKit execution claims.
        s=(ROOT/'Common/PXWindowMemory.m').read_text()
        self.assertIn('#import "PXWindowCanvasPolicy.h"',s)
        self.assertIn('PXWMCanvasRepairTarget(gate,',s)
        self.assertEqual(s.count('PXWMRestoredContentMatches('),4)
        self.assertIn('@"matches":@(restored)',s)
        self.assertIn('PXWMContentSyncOwns(current,card,canvas,carrier,bridge,window,',s)
        queue=s.split('static void PXWMQueueContentSync(PXWMContext *context) {',1)[1].split('static void PXWMVerifyRestore',1)[0]
        owns=s.split('static BOOL PXWMContentSyncOwns(',1)[1].split('static UIView *PXWMCanvasCarrier',1)[0]
        self.assertIn('PXWMContentSyncMayLayout(c.savePending,c.interacting,c.continuityMove)',owns)
        self.assertLess(queue.index('!PXWMContentSyncMayLayout(context.savePending,'),queue.index('context.continuityScheduled=YES'))
        self.assertLess(queue.index('current.continuityScheduled=NO'),queue.index('!PXWMContentSyncOwns('))
        self.assertLess(queue.index('!PXWMContentSyncOwns('),queue.index('current.continuitySyncAttempts++'))
        self.assertLess(queue.index('!PXWMContentSyncMayLayout(current.savePending,'),queue.index('[card setNeedsLayout]'))
        self.assertIn('!PXWMContentSyncOwns(',queue.split('[card layoutIfNeeded];')[1].split('PXWMOriginalLayout(bridge')[0])
        adapter=(ROOT/'tests/test_window_continuity_adapter.py').read_text()
        for name in ('PXWMExpansionTarget','PXWMBeginExpansion','PXWMEndExpansion','PXWMPrepareForNativePark','PXWMVerifyRestore'):
            self.assertIn("'"+name+"'",adapter)
        self.assertNotIn('(void)context;(void)incoming;(void)result;return NO;',adapter)
        cases=(ROOT/'tests/window_continuity_adapter/cases.m').read_text()
        self.assertIn('#include "canvas_cases.inc"',cases)
        for name in ('canvas_repair','canvas_cancel','canvas_refuses','canvas_expansion','canvas_two_windows','canvas_verifier'):
            self.assertIn('"'+name+'"',cases)

if __name__=='__main__':unittest.main(verbosity=2)
