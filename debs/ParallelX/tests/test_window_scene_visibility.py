from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
HEADER = ROOT / 'Common/PXWindowVisibilityPolicy.h'
CASES = r'''
#include "PXWindowVisibilityPolicy.h"
#include <assert.h>
int main(void) {
#define PLAN(cur,move,surface,small,match,fg,full,owned) PXWMVisibilityDecide(cur,move,surface,small,match,fg,full,owned)
    assert(PLAN(1,0,1,1,1,1,0,0)==PXWMVisibilityReport);
    assert(PLAN(1,0,1,1,1,1,0,1)==PXWMVisibilityKeep);
    assert(PLAN(0,0,1,1,1,1,0,1)==PXWMVisibilityKeep); /* close removes explicitly */
    assert(PLAN(1,1,1,1,1,1,0,1)==PXWMVisibilityKeep); /* drag/resize */
    assert(PLAN(1,0,0,1,1,1,0,1)==PXWMVisibilityKeep); /* transient detach */
    assert(PLAN(1,0,1,0,1,1,0,1)==PXWMVisibilityRemoveReport); /* expanded */
    assert(PLAN(1,0,1,1,0,1,0,1)==PXWMVisibilityRemoveReport); /* another scene */
    assert(PLAN(1,0,1,1,1,0,0,1)==PXWMVisibilityRemoveReport); /* background */
    assert(PLAN(1,0,1,1,1,1,1,1)==PXWMVisibilityRemoveReport); /* fullscreen */
    assert(PLAN(1,0,1,1,1,1,1,0)==PXWMVisibilityKeep); /* never remove another owner */
    assert(PLAN(1,0,1,1,1,1,0,0)==PXWMVisibilityReport);
    assert(PLAN(1,0,1,0,1,1,0,0)==PXWMVisibilityKeep);
    assert(PXWMVisibilityManagerClassAllowed(1,1,1,0)); /* base manager returned by workspace */
    assert(PXWMVisibilityManagerClassAllowed(1,1,0,1)); /* main-display subclass */
    assert(!PXWMVisibilityManagerClassAllowed(1,1,0,0)); /* unrelated class */
    assert(!PXWMVisibilityManagerClassAllowed(0,0,0,0)); /* class absent */
    return 0;
}
'''

class WindowVisibilityPolicy(unittest.TestCase):
    def test_production_policy_compiles_and_runs_transition_matrix(self):
        with tempfile.TemporaryDirectory(prefix='px138-vis-') as d:
            source=Path(d)/'cases.c'; binary=Path(d)/'cases'
            source.write_text(CASES)
            build=subprocess.run(['clang','-std=c11','-Wall','-Wextra','-Werror','-I',str(ROOT/'Common'),
                                  str(source),'-o',str(binary)],capture_output=True,text=True)
            self.assertEqual(build.returncode,0,build.stderr)
            run=subprocess.run([str(binary)],capture_output=True,text=True)
            self.assertEqual(run.returncode,0,run.stderr)

    def test_live_path_is_scene_handle_not_application_url_or_touch_replay(self):
        source=(ROOT/'Common/PXWindowMemory.m').read_text()
        self.assertIn('NSSelectorFromString(@"sceneManager")',source)
        self.assertIn('existingSceneHandleForScene:',source)
        self.assertIn('_addReportedForegroundExternalApplicationSceneHandle:',source)
        self.assertIn('_removeReportedForegroundExternalApplicationSceneHandle:',source)
        self.assertIn('externalForegroundApplicationSceneHandles',source)
        self.assertNotIn('fetchOrCreateApplicationSceneHandleForRequest:',source)
        self.assertNotIn('applicationActivated',source)
        self.assertNotIn('openURL',source)
        self.assertNotIn('sendEvent:',source)
        self.assertIn('PXWMSceneVisibilitySurface(',source)
        self.assertIn('PXWMVisibilityDecide(',source)
        callback=source.split('void PXWindowMemorySceneDidUpdate(id scene)',1)[1].split('\n}',1)[0]
        self.assertIn('dispatch_async(dispatch_get_main_queue()',callback)
        self.assertIn('context.visibilityScene == scene',callback)
        self.assertIn('PXWMVisibilityReconcile(weakContext)',source)
        input_source=(ROOT/'Common/PXWindowInputDiagnostics.m').read_text()
        self.assertIn('PXWindowMemorySceneDidUpdate(scene)',input_source)

    def test_register_needs_exact_live_surface_and_closed_window_paths_remove(self):
        source=(ROOT/'Common/PXWindowMemory.m').read_text()
        reconcile=source.split('static void PXWMVisibilityReconcile(PXWMContext *context) {',1)[1].split('\n}',1)[0]
        self.assertIn('PXWMSceneVisibilitySurface(',reconcile)
        self.assertIn('PXWMVisibilityDecide(',reconcile)
        self.assertIn('isForeground',reconcile)
        self.assertIn('context.deferredDockFrame || context->native.entering',reconcile)
        self.assertIn('context.visibilityParkSettled && PXWMIsParked(context, NO)',reconcile)
        self.assertIn('BOOL parkingTransition = context.visibilityParkPending && !parked',reconcile)
        park_retry=source.split('static void PXWMVisibilityAfterPark(',1)[1].split('static void PXWMVisibilityAfterParkWindow',1)[0]
        self.assertIn('visibilityParkSettled = YES',park_retry)
        self.assertIn('const unsigned checkpoints[] = {180, 430, 850, 1250}',park_retry)
        self.assertLess(source.index('static void PXWMVisibilityAfterParkWindow'),
                        source.index('static void PXWMVisibilityReconcileWindow'))
        self.assertLess(source.index('if (context.visibilityHandle && context.visibilityHandle != handle)'),
                        source.index('SEL add = NSSelectorFromString(@"_addReportedForegroundExternalApplicationSceneHandle:")'))
        self.assertIn('existingSceneHandleForScene:',source)
        unreport=source.split('static void PXWMVisibilityUnreport(',1)[1].split('\n}',1)[0]
        self.assertIn('context.visibilityOwned',unreport)
        self.assertIn('externalForegroundApplicationSceneHandles',source)
        self.assertIn('NSSelectorFromString(@"_removeReportedForegroundExternalApplicationSceneHandle:")',source)
        for marker in ('static void PXWMDockTapped(', 'static void PXWMBottomDoubleTapped(',
                       'static void PXWMBottomHeld('):
            body=source.split(marker,1)[1].split('\n}',1)[0]
            self.assertIn('PXWMPrepareForNativePark(',body)
        park=source.split('static void PXWMPrepareForNativePark(',1)[1].split('\n}',1)[0]
        self.assertIn('PXWMVisibilityUnreport(',park)
        self.assertIn('context.visibilityParkPending = YES',park)
        detach=source.split('static PXWMContext *PXWMDetachBinding(',1)[1].split('\n}',1)[0]
        self.assertIn('PXWMVisibilityUnreport(',detach)
        expansion=source.split('static void PXWMEndExpansion(',1)[1].split('\n}',1)[0]
        self.assertIn('PXWMVisibilityReconcile(',expansion)
        self.assertIn('!context.deferredDockFrame &&',expansion)
        self.assertIn('context.visibilityParkPending=NO',expansion)
        layout=source.split('static void PXWMLayout(',1)[1].split('\n}',1)[0]
        self.assertIn('PXWMVisibilityReconcile(',layout)
        self.assertNotIn('setHostedInteractionEnabled:',reconcile)
        self.assertNotIn('setVisible:',reconcile)

if __name__=='__main__': unittest.main()
