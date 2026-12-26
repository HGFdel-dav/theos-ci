"""Static contract for the new split-input geometry diagnostics.
No UIKit execution and no touch rewriting are claimed here.
"""
from pathlib import Path
import unittest

ROOT=Path(__file__).resolve().parents[1]
SRC=(ROOT/'Common/PXWindowInputDiagnostics.m').read_text()

class InputHitDiagnosticContract(unittest.TestCase):
    def test_geometry_observation_is_bounded_and_content_free(self):
        for marker in ('PXInputTouchGeometry','touchGeometrySchema','pointWindow',
                       'cardRectInWindow','canvasRectInWindow','hostRectInWindow',
                       'viewClass','viewChain','pointInHost','pointInCanvas'):
            self.assertIn(marker,SRC)
        self.assertIn('++count>8',SRC)
        self.assertIn('depth<12',SRC)
        self.assertNotIn('touch.locationInView:hostView',SRC)
        self.assertNotIn('NSStringFromClass(c.bundle',SRC)

    def test_observation_keeps_original_event_forwarding_unchanged(self):
        self.assertIn('PXInputTouchGeometry(c,event,host,keyboard,NO)',SRC)
        body=SRC.split('static void PXInputSendEvent(',1)[1].split('static void PXInputInteraction(',1)[0]
        self.assertEqual(body.count('PXInputOriginalSendEvent(self,command,event)'),1)
        self.assertIn('PXInputTouchSnapshot(c,event)',body)
        self.assertIn('PXInputAfterDispatch(c,event)',body)
        self.assertIn('receiverAfterKnown',body)
        self.assertNotIn('hitTest:',body)
        self.assertNotIn('pointInside:',body)

    def test_macos_adapter_links_the_production_geometry_framework(self):
        driver=(ROOT/'tests/test_window_input_adapter.py').read_text()
        self.assertIn("'-framework', 'Foundation'",driver)
        self.assertIn("'-framework', 'CoreGraphics'",driver)

    def test_after_dispatch_carries_same_geometry_schema(self):
        body=SRC.split('static NSDictionary *PXInputAfterDispatch(',1)[1].split('static void PXInputSendEvent(',1)[0]
        self.assertIn('PXInputTouchGeometry(c,event,host,keyboard,YES)',body)
        self.assertIn('receiverAfterMask',body)
        self.assertIn('receiverAfterKnown',body)

    def test_persistent_input_ring_allows_only_schema3_geometry_shapes(self):
        store=(ROOT/'Common/PXWindowMemoryStore.m').read_text()
        history=(ROOT/'Common/PXWindowDiagnosticHistory.h').read_text()
        self.assertIn('PXWMDiagnosticSanitizeInputValue',store)
        self.assertIn('PXWMDiagnosticValidEvent(entry)',store)
        for marker in ('PXWMDiagnosticInputGeometry','PXWMDiagnosticInputTouch',
                       'PXWMDiagnosticClassName','touchGeometrySchema'):
            self.assertIn(marker,history)
        self.assertIn('schema3',history)

if __name__=='__main__':unittest.main(verbosity=2)
