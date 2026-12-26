import importlib.util,unittest
from pathlib import Path
P=Path(__file__).resolve().parents[1]/'tools/read_window_diagnostics.py'
spec=importlib.util.spec_from_file_location('window_reader',P);r=importlib.util.module_from_spec(spec);spec.loader.exec_module(r)
class WindowDiagnosticReader(unittest.TestCase):
 def event(self,pid=1,session='a',serial=19):
  return {'event':'content_geometry_probe','pid':pid,'build':'clone-test','session':session,'time':1,'sequence':1,'state':{'appHash':5,'openSerial':serial,'scale':1,'clip':1,'scaleMismatch':1}}
 def test_join_includes_process_session_not_only_serial(self):
  a=self.event();b=self.event(pid=2);c=self.event(session='b')
  self.assertEqual(len(r.summarize([a,b,c])['groups']),3)
 def test_legacy_scale_cannot_be_interpreted_as_display_failure(self):
  e=r.describe(self.event());self.assertIn('not_display_scale',e['interpretation'])
  e=self.event();e['state'].update(probeSchema=3,measured=False)
  self.assertIn('unmeasured',r.describe(e)['interpretation'])
 def test_incident_preserves_evicted_events_and_only_content_recovered(self):
  a=self.event();a['event']='continuity_decision';a['state'].update(reason=22,lane=3)
  b=self.event();b.update(sequence=2,time=2,event='restore_postlayout_geometry_verified')
  x=r.summarize([b],{'schema':1,'incidents':[{'trigger':a,'before':[],'after':[b]}]})
  self.assertEqual(len(x['groups'][0]['events']),2)
  self.assertEqual(x['groups'][0]['events'][0]['reasonName'],'budget_exhausted')
  self.assertFalse(x['incidents'][0]['contentRecovered'])
 def test_quit_archive_and_hook_status_remain_readable_without_recent(self):
  e=self.event();e.update(event='switcher_quit_observed',sequence=2)
  h=self.event();h.update(event='switcher_hook_status',sequence=1)
  h['state']={'hookID':1,'status':3}
  x=r.summarize([e],{'schema':1,'incidents':[],'quitEvents':[e],'quitHooks':{'1':h}})
  events=[a for group in x['groups'] for a in group['events']]
  self.assertEqual(len(events),2)
  self.assertEqual([a['evidenceSource'] for a in events if a['event']=='switcher_hook_status'],['quit_hook_status'])
  self.assertIn('quitEvents<=32',x['limits'])
 def test_edge_trace_is_labeled_as_geometry_not_visual_proof(self):
  e={'event':'edge_window_trace_summary','pid':1,'build':'clone-test','session':'a','time':3,'sequence':9,
     'state':{'appHash':5,'openSerial':19,'phase':3,'traceID':8,'traceCapture':True,
              'persistentFault':False,'modelW':312,'shownW':56}}
  d=r.describe(e)
  self.assertEqual(d['tracePhase'],'post-native-settle')
  self.assertIn('not screen pixels',d['interpretation'])
  self.assertIn('not a diagnosis',d['captureReason'])
 def test_host_dispatch_never_claims_remote_input_processed(self):
  e=self.event();e['event']='input_host_dispatch';e['state'].update(inputSchema=1,launchToken=0,phaseMask=10,receiverMask=2,dispatchReturned=True)
  x=r.describe(e)
  self.assertEqual(x['phases'],['moved','ended']);self.assertEqual(x['receivers'],['hosted_app_view'])
  self.assertTrue(x['ordinaryNativeOpen']);self.assertEqual(x['remoteReceipt'],'not_measured')
  self.assertEqual(x['applicationResponsiveness'],'not_measured')
class IndependentInputRingReader(unittest.TestCase):
 def event(self,event='input_host_arrived',sequence=1,**extra):
  state={'inputSchema':2,'appHash':88,'openSerial':19,'launchToken':0,'appPID':420,
         'phaseMask':1,'receiverMask':2,'scenePresent':1,'hostPresent':1,
         'ignoredAncestors':0,'ancestorDepth':3,'hostInteractive':1,'canvasInteractive':1}
  state.update(extra)
  return {'event':event,'session':'input-session','build':'alpha508','pid':1,
          'time':sequence,'sequence':sequence,'state':state}
 def write(self,path,value):
  import plistlib
  path.write_bytes(plistlib.dumps(value,fmt=plistlib.FMT_BINARY))
 def test_independent_plist_ring_survives_geometry_rollover_and_cli(self):
  import json,subprocess,sys,tempfile
  with tempfile.TemporaryDirectory() as tmp:
   root=Path(tmp); recent=root/'recent.plist'; exported=root/'input.plist'
   self.write(recent,[{'event':'content_geometry_probe','session':'geometry','pid':2,
       'build':'alpha508','time':9,'sequence':9,'state':{'appHash':4,'openSerial':9}}])
   older=self.event(sequence=1);latest=self.event('input_host_dispatch',sequence=2,receiverAfterKnown=1,receiverAfterMask=2)
   self.write(exported,[older,latest])
   loaded=r.load_input(exported)
   summary=r.summarize(r.load(recent),None,loaded)
   self.assertEqual(len(summary['groups']),1)
   ring=summary['inputRing'];self.assertEqual(ring['recordCount'],2)
   self.assertEqual(ring['groups'][0]['session'],'input-session')
   self.assertEqual([e['evidenceSource'] for e in ring['groups'][0]['events']],['input_ring','input_ring'])
   self.assertEqual(ring['source'],'input_ring')
   run=subprocess.run([sys.executable,str(P),'--recent',str(recent),'--input',str(exported)],capture_output=True,text=True)
   self.assertEqual(run.returncode,0,run.stderr)
   self.assertEqual(json.loads(run.stdout)['inputRing']['recordCount'],2)
 def test_input_limits_and_schema_are_refused(self):
  import tempfile
  with tempfile.TemporaryDirectory() as tmp:
   p=Path(tmp)/'input.plist'
   self.write(p,[self.event(sequence=i) for i in range(65)])
   with self.assertRaisesRegex(ValueError,'64 records'):r.load_input(p)
   p.write_bytes(b'x'*(r.INPUT_RING_BYTES+1))
   with self.assertRaisesRegex(ValueError,'96 KiB'):r.load_input(p)
   self.write(p,[{'event':'input_host_arrived','state':{'inputSchema':1}}])
   with self.assertRaisesRegex(ValueError,'inputSchema 2'):r.load_input(p)
   self.write(p,[{'event':'input_host_arrived','state':{'inputSchema':2,'private':['nested']}}])
   with self.assertRaisesRegex(ValueError,'scalar numbers'):r.load_input(p)
 def test_schema3_geometry_records_parse_without_accepting_arbitrary_nested_data(self):
  import tempfile
  point={'valid':True,'xy':[100.0,200.0]}
  rect={'valid':True,'xywh':[10.0,20.0,312.0,675.0]}
  touch={'phase':0,'pointWindow':point,'viewClass':'PXIFakeView','viewCategory':1,
         'viewChain':['PXIFakeView','PXHostCard'],'viewInHost':True,'viewInCanvas':True,
         'pointInCard':True,'pointInCanvas':True,'pointInHost':True}
  geometry={'touchGeometrySchema':1,'touchGeometryAfter':False,'windowClass':'UIWindow',
            'windowBounds':rect,'cardRectInWindow':rect,'canvasRectInWindow':rect,
            'hostRectInWindow':rect,'touches':[touch]}
  event=self.event(inputSchema=3,windowClass='UIWindow',windowBounds=rect,
       cardRectInWindow=rect,canvasRectInWindow=rect,hostRectInWindow=rect,
       touches=[touch],touchGeometryAfter=geometry)
  with tempfile.TemporaryDirectory() as tmp:
   p=Path(tmp)/'input.plist'; self.write(p,[event]); loaded=r.load_input(p)
  self.assertEqual(loaded[0]['state']['touchGeometryAfter'],geometry)
  self.assertEqual(r.summarize_input(loaded)['recordCount'],1)
  bad=dict(event);bad['state']=dict(event['state']);bad['state']['touchGeometryAfter']=dict(geometry,private='message text')
  with tempfile.TemporaryDirectory() as tmp:
   p=Path(tmp)/'bad.plist';self.write(p,[bad])
   with self.assertRaisesRegex(ValueError,'shape'):r.load_input(p)
 def test_null_malformed_and_empty_exports(self):
  import tempfile
  with tempfile.TemporaryDirectory() as tmp:
   p=Path(tmp)/'input.json'
   p.write_text('null')
   with self.assertRaisesRegex(ValueError,'event array'):r.load_input(p)
   p.write_text('{not-json')
   with self.assertRaisesRegex(ValueError,'malformed'):r.load_input(p)
   p.write_text('[]')
   self.assertEqual(r.load_input(p),[])
 def test_old_summarize_call_is_unchanged_without_input(self):
  out=r.summarize([{'event':'content_geometry_probe','session':'s','pid':1,'time':1,
      'sequence':1,'state':{'appHash':2,'openSerial':3}}])
  self.assertNotIn('inputRing',out)
 def test_pre_without_post_or_binding_is_unknown(self):
  ring=r.summarize_input([self.event()]);group=ring['groups'][0]
  self.assertEqual(group['coverage'],{'binding':'UNKNOWN','hooks':'UNKNOWN',
      'preDispatch':'observed','postDispatch':'UNKNOWN'})
  event=group['events'][0]
  self.assertEqual(event['phases'],['began'])
  self.assertEqual(event['remoteReceipt'],'not_measured')
  self.assertIn('scrolling are not proven',group['interpretation'])
 def test_current_input_fields_and_window_pairs_survive_plist(self):
  import tempfile
  rows=[]
  for n,(app,serial) in enumerate(((101,9),(202,11),(303,12),(202,53))):
   common=dict(appHash=app,openSerial=serial,hostDispatch=True,interaction=False,
               foreground=True,sceneUpdate=False,suppressSelection=-1,movesSuppressed=0)
   a=self.event('input_host_arrived',2*n+1,**common)
   b=self.event('input_host_dispatch',2*n+2,bindingCurrentAfter=True,
                receiverAfterKnown=True,receiverAfterMask=2,dispatchReturned=True,**common)
   a['build']=b['build']='clone0.138'; rows.extend((a,b))
  with tempfile.TemporaryDirectory() as tmp:
   p=Path(tmp)/'ring.plist'; self.write(p,list(reversed(rows)))
   ring=r.summarize_input(r.load_input(p))
  self.assertEqual(ring['recordCount'],8); self.assertEqual(len(ring['groups']),4)
  for i in range(0,8,2):
   a,b=rows[i:i+2]; s=a['state']
   group,=[g for g in ring['groups'] if (g['appHash'],g['openSerial'])==
           (str(s['appHash']),str(s['openSerial']))]
   self.assertEqual([v['event'] for v in group['events']],['input_host_arrived','input_host_dispatch'])
   self.assertEqual([v['state'] for v in group['events']],[s,b['state']])
   for key in ('binding','preDispatch','postDispatch'):
    self.assertEqual(group['coverage'][key],'observed')
   for row in group['events']:
    self.assertEqual(row['remoteReceipt'],'not_measured')
    self.assertEqual(row['applicationResponsiveness'],'not_measured')
 def test_current_suppression_counters_are_not_lost(self):
  for field in ('movesSuppressed','stateSuppressed','suppressed'):
   for count in (0,3):
    with self.subTest(field=field,count=count):
     group,=r.summarize_input([self.event(**{field:count})])['groups']
     self.assertEqual('rate_limited_or_dropped_records' in group['incompleteEvidenceReasons'],count>0)
     if count:
      self.assertIn((field,count),[(x['field'],x['value']) for x in group['rateLimitOrDroppedFields']])
 def test_suppressed_and_dropped_counts_mark_incomplete_evidence(self):
  group=r.summarize_input([self.event(suppressedMoves=4,droppedRecords=2)])["groups"][0]
  self.assertTrue(group['incompleteEvidence'])
  self.assertIn('rate_limited_or_dropped_records',group['incompleteEvidenceReasons'])
  self.assertEqual({x['field'] for x in group['rateLimitOrDroppedFields']},{'suppressedMoves','droppedRecords'})

if __name__=='__main__':unittest.main(verbosity=2)
