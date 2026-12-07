#!/usr/bin/env python3
import pathlib,json,hashlib,unittest,sys
R=pathlib.Path(__file__).resolve().parents[1]
class LifecyclePreparation(unittest.TestCase):
 def test_both_exact_excerpts_bound_to_current_source(self):
  out=R/'evidence/lifecycle-native-prepared';m=json.loads((out/'MANIFEST.json').read_text());self.assertEqual(len(m['fixtures']),2)
  for row in m['fixtures']:
   raw=(R/'candidate/debs/DYYY'/row['source']).read_bytes();self.assertEqual(hashlib.sha256(raw).hexdigest(),row['source_sha256']);t=raw.decode();p=out/row['fixture'];text=p.read_text();self.assertEqual(hashlib.sha256(p.read_bytes()).hexdigest(),row['sha256'])
   for e in row['excerpts']:
    body=t[t.index(e['start']):t.index(e['end'])];self.assertEqual(hashlib.sha256(body.encode()).hexdigest(),e['raw_sha256']);self.assertEqual(text.count(body),1)
 def test_no_product_method_reimplementation(self):
  for suite,marker in [('live','PRODUCTION_LIVE'),('observer','PRODUCTION_OBSERVER')]:
   t=(R/'tests'/(suite+'_native.m.in')).read_text();self.assertEqual(t.count('/* '+marker+' */'),1)
   self.assertEqual(t.count('BEHAVIOR_FAILED'),1);self.assertEqual(t.count('printf("PASS '+suite+'-production-'),1)
 def test_live_deferred_and_stale_paths_are_asserted(self):
  t=(R/'tests/live_native.m.in').read_text()
  for token in ['[first lateFire]','gLoads==0','root.window=nil','DYYYLiveDurationSetApplicationActive(NO)','second!=first','overlay.isDragging=YES','!lastTimer.isValid']:
   self.assertIn(token,t)
 def test_observer_ownership_and_actual_notification_center(self):
  t=(R/'tests/observer_native.m.in').read_text()
  for token in ['NSNotificationCenter *center=[NSNotificationCenter defaultCenter]','[old refreshIfCurrent]','!weakOwner&&!weakObservation','dispatch_semaphore_signal(posted)','CHECK(completed&&c==4&&b==2)']:
   self.assertIn(token,t)
if __name__=='__main__':unittest.main(verbosity=2)
