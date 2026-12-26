#!/usr/bin/env python3
"""Read ONLY local exported diagnostics; never connect to or modify a device."""
import argparse,json,math,plistlib,re
from pathlib import Path
REASONS=['none','inactive','restoring','binding','geometry','disabled','epoch','generation',
 'identity','direction','reference','transient','queued','syncing','no_layout','resize',
 'no_host','host_tree','no_source_method','source_exception','source_size','converted_rect',
 'budget_exhausted','changed_target','no_card','cancelled','save_pending','not_measured','diagnostic_limit','interacting']
INPUT_RING_LIMIT=64
INPUT_RING_BYTES=96*1024
LANES=['arm','ready','content_measurement','queue','callback','frame_reconcile','first_frame']
def load(path):
 raw=Path(path).read_bytes()
 if len(raw)>2*1024*1024:raise ValueError('export exceeds 2 MiB')
 return json.loads(raw) if raw.lstrip().startswith((b'{',b'[')) else plistlib.loads(raw)
def _finite_number(value):
 return isinstance(value,(int,float)) and not isinstance(value,bool) and (not isinstance(value,float) or math.isfinite(value))
def _class_name(value):
 return isinstance(value,str) and len(value)<=128 and (value in ('(nil)','(unknown)','(truncated)') or re.fullmatch(r'[A-Za-z0-9_.$]+',value) is not None)
def _rect_record(value,coordinate_key,count):
 if not isinstance(value,dict) or not isinstance(value.get('valid'),bool):return False
 if value['valid'] is False:return set(value)=={'valid'}
 coords=value.get(coordinate_key)
 return set(value)=={'valid',coordinate_key} and isinstance(coords,list) and len(coords)==count and all(_finite_number(x) for x in coords)
def _input_touch(value):
 keys={'phase','pointWindow','viewClass','viewCategory','viewChain','viewInHost','viewInCanvas','pointInCard','pointInCanvas','pointInHost'}
 if not isinstance(value,dict) or set(value)!=keys:return False
 if not _finite_number(value['phase']) or value['phase'] not in range(5):return False
 if not _finite_number(value['viewCategory']) or value['viewCategory'] not in range(5):return False
 if not _rect_record(value['pointWindow'],'xy',2) or not _class_name(value['viewClass']):return False
 if not isinstance(value['viewChain'],list) or len(value['viewChain'])>13 or not all(_class_name(x) for x in value['viewChain']):return False
 return all(isinstance(value[k],bool) for k in ('viewInHost','viewInCanvas','pointInCard','pointInCanvas','pointInHost'))
def _input_geometry(value):
 keys={'touchGeometrySchema','touchGeometryAfter','windowClass','windowBounds','cardRectInWindow','canvasRectInWindow','hostRectInWindow','touches'}
 if not isinstance(value,dict) or set(value)!=keys or value.get('touchGeometrySchema')!=1 or not isinstance(value.get('touchGeometryAfter'),bool) or not _class_name(value.get('windowClass')):return False
 if not all(_rect_record(value[k],'xywh',4) for k in ('windowBounds','cardRectInWindow','canvasRectInWindow','hostRectInWindow')):return False
 return isinstance(value['touches'],list) and len(value['touches'])<=8 and all(_input_touch(t) for t in value['touches'])
def load_input(path):
 raw=Path(path).read_bytes()
 if len(raw)>INPUT_RING_BYTES:raise ValueError('input export exceeds 96 KiB')
 try:
  stripped=raw.lstrip()
  is_json=Path(path).suffix.lower()=='.json' or stripped.startswith((b'{',b'[',b'null',b'true',b'false',b'"')) or stripped[:1] in b'-0123456789'
  value=json.loads(raw) if is_json else plistlib.loads(raw)
 except Exception as exc:raise ValueError('malformed input export') from exc
 if not isinstance(value,list):raise ValueError('input export must be an event array')
 if len(value)>INPUT_RING_LIMIT:raise ValueError('input export exceeds 64 records')
 for e in value:
  if not isinstance(e,dict) or not isinstance(e.get('event'),str) or not isinstance(e.get('state'),dict):
   raise ValueError('invalid input event')
  for name in ('session','build','event'):
   if name in e and not isinstance(e[name],str):raise ValueError('invalid input metadata')
  for name in ('time','sequence','pid'):
   numeric=e.get(name)
   if name in e and (not isinstance(numeric,(int,float)) or isinstance(numeric,bool) or
       isinstance(numeric,float) and not math.isfinite(numeric)):
    raise ValueError('invalid input numeric metadata')
  state=e['state'];schema=state.get('inputSchema')
  if schema not in (2,3):raise ValueError('input export requires inputSchema 2 or 3')
  for k,v in state.items():
   if not isinstance(k,str):raise ValueError('invalid input state key')
   if isinstance(v,bool) or _finite_number(v):continue
   if schema!=3:raise ValueError('input schema2 requires scalar numbers only')
   if k=='windowClass' and _class_name(v):continue
   if k=='touchGeometryAfter' and _input_geometry(v):continue
   if k in ('windowBounds','cardRectInWindow','canvasRectInWindow','hostRectInWindow') and _rect_record(v,'xywh',4):continue
   if k=='touches' and isinstance(v,list) and len(v)<=8 and all(_input_touch(t) for t in v):continue
   raise ValueError('schema3 input field has invalid or unapproved shape: '+k)
 return value
def key(event):
 s=event.get('state',{})
 return (str(event.get('session','legacy-no-session')),str(event.get('build','?')),
         str(event.get('pid','?')),str(s.get('appHash','?')),str(s.get('openSerial','?')))
def describe(event):
 e=dict(event);s=e.get('state',{})
 if e.get('event')=='continuity_decision':
  r=s.get('reason');l=s.get('lane')
  e['reasonName']=REASONS[r] if isinstance(r,int) and 0<=r<len(REASONS) else 'unknown'
  e['laneName']=LANES[l] if isinstance(l,int) and 0<=l<len(LANES) else 'unknown'
 if e.get('event')=='content_geometry_probe':
  if s.get('probeSchema',1)<2:
   e['interpretation']='legacy_bounds_ratio_not_display_scale; clip/scaleMismatch alone are not failure evidence'
  elif not s.get('measured',False):e['interpretation']='unmeasured; no successful display geometry conclusion'
  else:e['interpretation']='converted_content_rectangle; model evidence, not pixel/video proof'
 if s.get('inputSchema'):
  e['interpretation']='host_side_observation_only; no remote receipt or app responsiveness proof'
  phases=['began','moved','stationary','ended','cancelled']; receivers=['none','hosted_app_view','canvas_other','keyboard_overlay','window_other']
  pm=s.get('phaseMask');rm=s.get('receiverMask')
  e['phases']=[name for bit,name in enumerate(phases) if int(pm)&(1<<bit)] if isinstance(pm,(int,bool)) else 'UNKNOWN'
  e['receivers']=[name for bit,name in enumerate(receivers) if int(rm)&(1<<bit)] if isinstance(rm,(int,bool)) else 'UNKNOWN'
  e['phaseObservation']='observed' if isinstance(pm,(int,bool)) else 'UNKNOWN'
  e['receiverObservation']='observed' if isinstance(rm,(int,bool)) else 'UNKNOWN'
  e['bindingObservation']='observed' if any(k in s for k in ('currentBinding','bindingCurrentAfter','bindingKnown')) else 'UNKNOWN'
  e['ordinaryNativeOpen']=(s.get('launchToken')==0) if 'launchToken' in s else 'UNKNOWN'
  e['remoteReceipt']='not_measured';e['applicationResponsiveness']='not_measured'
 if e.get('event')=='first_frame_boundary':
  e['boundaryPath']={1:'bind',2:'prepare',3:'settle'}.get(s.get('path'),'unknown')
  e['boundaryPhase']={0:'before',1:'after'}.get(s.get('phase'),'unknown')
 if e.get('event') in ('edge_window_trace_started','edge_window_trace_sample','edge_window_trace_summary'):
  e['tracePhase']={1:'park-transition',2:'native-expansion',3:'post-native-settle'}.get(s.get('phase'),'unknown')
  e['interpretation']='content-free geometry sampling only; not screen pixels or proof of visual appearance'
  if e.get('event')=='edge_window_trace_summary':
   e['captureReason']='bounded transition record; persistentFault is a geometry heuristic, not a diagnosis'
 return e
def summarize_input(events):
 groups={}
 for raw in events:
  state=raw['state']
  k=(str(raw.get('session','legacy-no-session')),str(raw.get('pid','?')),
     str(state.get('appHash','?')),str(state.get('openSerial','?')))
  groups.setdefault(k,[]).append(dict(describe(raw),evidenceSource='input_ring'))
 result=[]
 for k,items in groups.items():
  items.sort(key=lambda e:(e.get('time',0),e.get('sequence',0)))
  binding=any(e['event'] in ('input_binding','input_bound') or
      any(name in e['state'] for name in ('currentBinding','bindingCurrentAfter','bindingKnown')) for e in items)
  hooks=any(e['event'] in ('input_observer_hooks','input_hook_status','input_hooks') or
      any('hook' in name.lower() for name in e['state']) for e in items)
  pre=any(e['event'] in ('input_host_arrived','input_host_pre_dispatch','input_pre_dispatch','input_dispatch_before') or
      any(name in e['state'] for name in ('preDispatchKnown','hostBeforeKnown')) for e in items)
  post=any(e['event'] in ('input_host_dispatch','input_host_after','input_post_dispatch') or
      any(name in e['state'] for name in ('postDispatchKnown','receiverAfterKnown')) for e in items)
  coverage={'binding':'observed' if binding else 'UNKNOWN','hooks':'observed' if hooks else 'UNKNOWN',
      'preDispatch':'observed' if pre else 'UNKNOWN','postDispatch':'observed' if post else 'UNKNOWN'}
  loss=[]
  for e in items:
   for name,value in e['state'].items():
    low=name.lower()
    if any(token in low for token in ('suppress','drop','rate','omitted','truncat','lost')):
     loss.append({'event':e['event'],'field':name,'value':value})
  reasons=[name+'_UNKNOWN' for name,value in coverage.items() if value=='UNKNOWN']
  if any(isinstance(x['value'],(int,float)) and x['value']>0 for x in loss):
   reasons.append('rate_limited_or_dropped_records')
  result.append({'session':k[0],'pid':k[1],'appHash':k[2],'openSerial':k[3],
      'appPIDs':sorted({str(e['state'].get('appPID','UNKNOWN')) for e in items}),
      'events':items,'coverage':coverage,'rateLimitOrDroppedFields':loss,
      'incompleteEvidence':bool(reasons),'incompleteEvidenceReasons':reasons,
      'interpretation':'host-side observations only; absence is UNKNOWN; remote receipt and scrolling are not proven'})
 return {'source':'input_ring','recordCount':len(events),'groups':result,
     'limits':'independent ring<=64 records and <=96 KiB; missing events and missing binding/hook/pre/post observations are UNKNOWN',
     'interpretation':'input ring is separate from geometry; no remote receipt or application responsiveness proof'}
def summarize(recent,archive=None,input=None):
 if not isinstance(recent,list):raise ValueError('recent export must be an event array')
 archive=archive or {'schema':1,'incidents':[]}
 if not isinstance(archive,dict) or archive.get('schema')!=1:raise ValueError('unsupported archive schema')
 groups={};seen=set()
 def add(e,source):
  if not isinstance(e,dict) or not isinstance(e.get('state'),dict):raise ValueError('invalid event')
  k=key(e);identity=(k,e.get('sequence'),e.get('time'),e.get('event'))
  if identity in seen:return
  seen.add(identity);groups.setdefault(k,[]).append(dict(describe(e),evidenceSource=source))
 for e in recent:add(e,'recent')
 for e in archive.get('quitEvents',[]):add(e,'quit_archive')
 for e in archive.get('quitHooks',{}).values():add(e,'quit_hook_status')
 incidents=[]
 for item in archive.get('incidents',[]):
  for slot in ('before','after'):
   for e in item[slot]:add(e,'incident_'+slot)
  add(item['trigger'],'incident_trigger')
  if item.get('lastOutcome'):add(item['lastOutcome'],'incident_outcome')
  trigger=item['trigger'];state=trigger.get('state',{})
  if state.get('traceCapture') and trigger.get('event')=='edge_window_trace_summary':kind='edge_window_trace_capture'
  else:kind='input_observation' if state.get('inputSchema') else 'geometry'
  incidents.append({'window':key(trigger),'triggerTime':trigger.get('time'),
   'beforeCount':len(item['before']),'afterCount':len(item['after']),
   'kind':kind,'persistentFault':bool(state.get('persistentFault',False)),
   'contentRecovered':bool(item.get('recovered',False)),'closed':bool(item.get('closed',False))})
 result=[]
 for k,events in groups.items():
  events.sort(key=lambda e:(e.get('time',0),e.get('sequence',0)))
  result.append({'session':k[0],'build':k[1],'pid':k[2],'appHash':k[3],'openSerial':k[4],'events':events})
 result={'schema':1,'groups':result,'incidents':incidents,
  'limits':'recent<=256; incidents<=4; quitEvents<=32; quitHooks<=2; each before<=12 after<=12 plus trigger/outcome; after<=120s; missing events are unknown'}
 if input is not None:result['inputRing']=summarize_input(input)
 return result
def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--recent',required=True);p.add_argument('--incidents');p.add_argument('--input');args=p.parse_args()
 inputEvents=load_input(args.input) if args.input else None
 print(json.dumps(summarize(load(args.recent),load(args.incidents) if args.incidents else None,inputEvents),ensure_ascii=False,indent=2))
if __name__=='__main__':main()
