from pathlib import Path
import os,subprocess,tempfile,unittest,shutil,sys
ROOT=Path(__file__).resolve().parents[1]
CASES=['hostCheckpoint','history','rollover','corrupt','symlink','fifo','quitHistory','quitValidation','quitRollover','quitLegacy','quitCorrupt','archiveEncoding','inputSchema3']+['fault'+str(i) for i in range(1,8)]
class WindowDiagnostics(unittest.TestCase):
 def portable(self,mutation=None):
  with tempfile.TemporaryDirectory(prefix='px-diagnostic-') as t:
   p=Path(t);(p/'Common').mkdir();(p/'tests').mkdir()
   s=(ROOT/'Common/PXWindowDiagnosticPolicy.h').read_text()
   if mutation:
    old,new=mutation;self.assertEqual(s.count(old),1);s=s.replace(old,new)
   (p/'Common/PXWindowDiagnosticPolicy.h').write_text(s)
   shutil.copyfile(ROOT/'tests/window_diagnostic_policy_harness.c',p/'tests/test.c')
   build=subprocess.run(['cc','-std=c11','-Wall','-Wextra','-Werror',str(p/'tests/test.c'),'-lm','-o',str(p/'run')],capture_output=True,text=True)
   self.assertEqual(build.returncode,0,build.stderr)
   return subprocess.run([str(p/'run')],capture_output=True,text=True)
 def test_actual_policy(self):
  r=self.portable();self.assertEqual(r.returncode,0,r.stderr);self.assertIn('DIAGNOSTIC_POLICY_PASS',r.stdout)
 def test_compiled_diagnostic_mutations_rejected(self):
  for m in [('(gate->seen[lane]&bit) ||','false ||'),('gate->count>=PXWMDiagnosticReasonLimit','false'),
            ('count<PXWMDiagnosticAfterLimit','count<999'),('now-started<=120','now-started<=999'),
            ('samples<PXWMEdgeTraceSampleLimit','samples<999'),
            ('elapsedMs<PXWMEdgeTraceDurationMs','elapsedMs<999999'),
            ('delta>tolerance','delta>=tolerance')]:
   with self.subTest(m=m):self.assertNotEqual(self.portable(m).returncode,0)
 def test_edge_window_trace_is_bounded_and_observation_only(self):
  source=(ROOT/'Common/PXWindowMemory.m').read_text()
  self.assertIn('CADisplayLink *link=[CADisplayLink displayLinkWithTarget:trace selector:@selector(sample:)]',source)
  self.assertIn('forMode:NSRunLoopCommonModes',source)
  self.assertIn('PXWMEdgeTraceMaySample((unsigned)self.sampleCount,elapsed)',source)
  self.assertIn('PXWMScheduleExpansionProbe(context,1);',source)
  self.assertIn('PXWMScheduleExpansionProbe(context,2);',source)
  self.assertIn('PXWMStopExpansionProbe(context,PXWMEdgeTraceReasonWindowClosed)',source)
  body=source.split('@implementation PXWMEdgeTrace',1)[1].split('static void PXWMScheduleExpansionProbe',1)[0]
  for forbidden in ('card.frame=','canvas.frame=','setNeedsLayout','layoutIfNeeded','transform='):
   self.assertNotIn(forbidden,body)
  policy=(ROOT/'Common/PXWindowDiagnosticPolicy.h').read_text()
  self.assertIn('PXWMEdgeTraceSampleLimit=300',policy)
  self.assertIn('PXWMEdgeTraceDurationMs=2500',policy)
 def test_white_window_proxy_timeline_is_bounded_read_only_and_never_claims_render_receipt(self):
  source=(ROOT/'Common/PXWindowMemory.m').read_text()
  sample=source.split('@implementation PXWMEdgeTrace',1)[1].split('static void PXWMScheduleExpansionProbe',1)[0]
  for field in ('hostedSurfaceKnownSamples','sceneForegroundKnownSamples','hostAttachedSamples','hostVisibleSamples',
                'hostWindowMismatchSamples','canvasLayerPresentationSamples','hostLayerPresentationSamples',
                'remoteRenderReceiptKnown','displayedPixelsObserved','proxyOnlyNotRenderProof','geometryProbeSamples',
                'geometryUnavailableSamples'):
   self.assertIn(field,source)
  self.assertIn('self.sampleCount%PXWMHostCheckStride',sample)
  self.assertIn('self.phase==2 || self.phase==3 || checkHost',sample)
  self.assertIn('self.lastHostWindowSame=(f&PXWHSameWindow)!=0',sample)
  self.assertIn('@"traceCapture":@(self.phase==2 || self.phase==3)',sample)
  self.assertIn('displayLink!=self.displayLink',sample)
  self.assertIn('self.hostEpoch!=PXWindowMemoryStore.shared.hostDiagnosticEpoch',sample)
  self.assertIn('PXWMContentGeometryDetailed(context,&content,&expected,&scale,&source)',sample)
  self.assertIn('PXWMEdgeTraceSampleLimit=300', (ROOT/'Common/PXWindowDiagnosticPolicy.h').read_text())
  self.assertIn('PXWMEdgeTraceDurationMs=2500', (ROOT/'Common/PXWindowDiagnosticPolicy.h').read_text())
  self.assertIn('PXWMScheduleExpansionProbe(ticket,4)',source)
  self.assertIn('PXWMHostObserve(ticket,0);',source)
  self.assertIn('PXWMHostObserve(context,PXWHClose);',source)
  self.assertIn('PXWMStopExpansionProbe(context,PXWMEdgeTraceReasonWindowClosed)',source)
  self.assertIn('context.generation!=self.generation',sample)
  self.assertIn('context->native.serial!=self.openSerial',sample)
  self.assertIn('!PXWMBindingIsActive(context)',sample)
  for forbidden in ('renderInContext:','drawViewHierarchyInRect:','layer.contents','CGImageDestination','UIImagePNGRepresentation'):
   self.assertNotIn(forbidden,sample)
 def test_host_snapshot_bounds_and_lifetime(self):
  import re,plistlib
  source=(ROOT/'Common/PXWindowMemory.m').read_text()
  fields=set(re.findall(r'state\[@"(\w+)"\] =',source.split('static void PXWMLog(',1)[1].split('[store diagnostic:',1)[0]))
  self.assertTrue({'session','sequence'}.isdisjoint(fields))
  self.assertTrue({'appHash','openSerial','generation','elapsedMs','monotonicMs'}<=fields)
  for event in ('window_host_checkpoint','edge_window_trace_summary'):
   body=source.split('@"'+event+'",@{',1)[1].split('});',1)[0]
   keys=re.findall(r'@"(\w+)":',body)
   self.assertEqual(len(keys),len(set(keys)))
   state={k:i for i,k in enumerate(sorted(fields|set(keys)))}
   self.assertLessEqual(len(state),128)
   self.assertTrue({'hostEpoch','proxyOnlyNotRenderProof','remoteRenderReceiptKnown','displayedPixelsObserved'}<=state.keys())
   self.assertEqual(plistlib.loads(plistlib.dumps(state,fmt=plistlib.FMT_BINARY)),state)
  watch=source.split('static unsigned PXWMHostBoolean',1)[1].split('/* SpringBoard already displays',1)[0]
  for guard in ('PXWMHostClock!=live','!PXWMBindingIsActive(current)','generation!=context.generation',
                'serial!=context->native.serial','epoch!=PXWindowMemoryStore.shared.hostDiagnosticEpoch',
                'PXWMHostObserve(current,0)','dispatch_source_cancel(PXWMHostClock)','checked<PXWMHostContextLimit'):
   self.assertIn(guard,watch)
  for op in ('renderInContext:', 'drawViewHierarchy', 'layer.contents','layoutIfNeeded','setNeedsLayout',
             'foregroundScene:', 'sendEvent:', 'setFrame:', 'saveGeometry:', 'savePosition:', 'writeToFile:'):
   self.assertNotIn(op,watch)
 def test_full_diagnostics_ios155_syntax(self):
  if sys.platform=='darwin':self.skipTest('Apple lane executes real Foundation below')
  clang=shutil.which('clang');sdk=Path('/opt/theos/sdks/iPhoneOS15.5.sdk');self.assertTrue(clang and sdk.exists())
  r=subprocess.run([clang,'-fsyntax-only','-target','arm64e-apple-ios15.0','-isysroot',str(sdk),'-fobjc-arc','-fblocks','-Wall','-Wextra','-Werror','-I'+str(ROOT),str(ROOT/'tests/window_diagnostics_host.m'),str(ROOT/'Common/PXWindowMemoryStore.m')],capture_output=True,text=True,timeout=150)
  self.assertEqual(r.returncode,0,r.stderr)
 def test_real_foundation_diagnostic_storage(self):
  if sys.platform!='darwin' or not shutil.which('xcrun'):
   if os.environ.get('PXWM_REQUIRE_NATIVE')=='1' or sys.platform=='darwin':self.fail('native diagnostic storage REQUIRED: missing macOS/xcrun')
   self.skipTest('Apple diagnostic I/O behavior not run; Linux syntax is separate')
  with tempfile.TemporaryDirectory(prefix='px-diagnostics-native-') as t:
   p=Path(t).resolve();exe=p/'run'
   r=subprocess.run(['xcrun','clang','-fobjc-arc','-fblocks','-Wall','-Wextra','-Werror','-framework','Foundation',str(ROOT/'tests/window_diagnostics_host.m'),str(ROOT/'Common/PXWindowMemoryStore.m'),'-o',str(exe)],capture_output=True,text=True,timeout=60)
   self.assertEqual(r.returncode,0,r.stderr)
   for case in CASES:
    with self.subTest(case=case):
     root=p/case/'Containers/Shared/AppGroup/.jbroot-fixture';root.mkdir(parents=True)
     r=subprocess.run([str(exe),case],env={**os.environ,'PXWM_TEST_ROOT':str(root)},capture_output=True,text=True,timeout=45)
     self.assertEqual(r.returncode,0,r.stdout+r.stderr);self.assertIn('PASS '+case,r.stdout)
if __name__=='__main__':unittest.main(verbosity=2)
