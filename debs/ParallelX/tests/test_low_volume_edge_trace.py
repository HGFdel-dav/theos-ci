from pathlib import Path
import re,unittest

ROOT=Path(__file__).resolve().parents[1]
SOURCE=(ROOT/'Common/PXWindowMemory.m').read_text()
POLICY=(ROOT/'Common/PXWindowDiagnosticPolicy.h').read_text()

class LowVolumeEdgeTrace(unittest.TestCase):
 def test_edge_trace_persists_only_start_summary_and_failure_notes(self):
  body=SOURCE.split('@implementation PXWMEdgeTrace',1)[1].split('static BOOL PXWMReconcileRuntimeFrame',1)[0]
  names=re.findall(r'PXWMLog\([^,]+,@"(edge_window_trace_[a-z_]+)"',body)
  self.assertEqual(names.count('edge_window_trace_started'),1)
  self.assertEqual(names.count('edge_window_trace_summary'),1)
  self.assertIn('edge_window_trace_unavailable',names)
  self.assertNotIn('edge_window_trace_sample',names)
  sampler=body.split('- (void)sample:',1)[1].split('\n}\n@end',1)[0]
  self.assertNotIn('PXWMLog(',sampler)
  self.assertNotIn('PXWMEdgeTraceLogInterval',body)

 def test_sampling_metrics_and_bounded_lifecycle_are_preserved(self):
  body=SOURCE.split('@implementation PXWMEdgeTrace',1)[1].split('static BOOL PXWMReconcileRuntimeFrame',1)[0]
  for value in ('sampleCount','measuredSamples','mismatchSamples','settledSamples',
                'persistentFault','maxPresentedContentPositionDelta','maxTargetSizeDelta'):
   self.assertIn(value,body)
  self.assertIn('PXWMEdgeTraceMaySample((unsigned)self.sampleCount,elapsed)',body)
  self.assertIn('PXWMEdgeTraceReasonDisabled',body)
  self.assertIn('PXWMEdgeTraceReasonInvalidContext',body)
  self.assertIn('PXWMEdgeTraceReasonWindowClosed',SOURCE)
  self.assertIn('PXWMEdgeTraceSampleLimit=300',POLICY)
  self.assertIn('PXWMEdgeTraceDurationMs=2500',POLICY)
  self.assertIn('CADisplayLink *link=[CADisplayLink displayLinkWithTarget:trace selector:@selector(sample:)]',SOURCE)

if __name__=='__main__':unittest.main(verbosity=2)
