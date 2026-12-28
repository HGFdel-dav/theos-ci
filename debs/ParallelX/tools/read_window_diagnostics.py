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
UNKNOWN='UNKNOWN'
HOST='window_host_checkpoint'
TRACE='edge_window_trace_summary'
HOST_REASONS={1:'baseline',2:'change',3:'heartbeat',4:'close',5:'gesture-begin',
 6:'gesture-end-or-cancel',7:'park',8:'expand',9:'layout-change'}
HOST_BITS=('surfaceKnown surface foregroundKnown foreground scenePresent hostPresent canvasWindow '
 'hostWindow sameWindow hostInCanvas visibleChain intersectsWindow hostPresentation canvasPresentation '
 'cardPresent geometryReady interacting parkedOrTransition ownershipOK readError intersectionKnown cardWindowSame').split()
PHASES={1:'park-transition',2:'native-expansion',3:'post-native-settle',4:'post-open'}
PROXY_LIMIT='仅为宿主侧观测，不能证明出画或未出画，不能判定白屏；真实远端帧未知。'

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
def _uint(x):
 return x if type(x) is int and 0<=x<1<<64 else UNKNOWN

def _bit(x):
 return bool(x) if type(x) in (int,bool) and x in (0,1) else UNKNOWN

def _identified(e):
 s=e['state']
 for name in ('session','build'):
  value=e.get(name)
  if not isinstance(value,str) or value.strip().lower() in ('','?','legacy-no-session','unknown','null','none','0'):return False
 return all(_uint(x) not in (UNKNOWN,0) for x in (e.get('pid'),s.get('appHash'),s.get('openSerial')))

def _slot(e):
 # Display keys remain compatible. A placeholder is never a shared window ID.
 return key(e),None if _identified(e) else object()

def _input_field(k,v):
 if k=='windowClass':return _class_name(v)
 if k=='touchGeometryAfter':return _input_geometry(v)
 if k in ('windowBounds','cardRectInWindow','canvasRectInWindow','hostRectInWindow'):return _rect_record(v,'xywh',4)
 return k=='touches' and isinstance(v,list) and len(v)<=8 and all(_input_touch(t) for t in v)

def _record(e):
 # Never echo arbitrary export payloads (e.g. text, image bytes or nested objects).
 if not isinstance(e,dict) or not isinstance(e.get('state'),dict) or not _class_name(e.get('event')):
  raise ValueError('invalid event')
 out={'event':e['event']}
 for k in ('session','build'):
  if isinstance(e.get(k),str):out[k]=e[k]
 for k in ('pid','time','sequence'):
  if _finite_number(e.get(k)):out[k]=e[k]
 s=e['state']
 out['state']={k:v for k,v in s.items() if _class_name(k) and
  (isinstance(v,bool) or _finite_number(v) or (s.get('inputSchema')==3 and _input_field(k,v)))}
 return out

def _host_flags(mask):
 if _uint(mask)==UNKNOWN or mask>=1<<len(HOST_BITS):return dict.fromkeys(HOST_BITS,UNKNOWN)
 bits={name:bool(mask&(1<<i)) for i,name in enumerate(HOST_BITS)}
 if bits['readError']:return dict(dict.fromkeys(HOST_BITS,UNKNOWN),readError=True)
 for known,name in [('surfaceKnown','surface'),('foregroundKnown','foreground'),('intersectionKnown','intersectsWindow')]:
  if not bits[known]:bits[name]=UNKNOWN
 if not (bits['canvasWindow'] and bits['hostWindow']):bits['sameWindow']=UNKNOWN
 if not (bits['cardPresent'] and bits['canvasWindow']):bits['cardWindowSame']=UNKNOWN
 return bits

def _host(e,s):
 valid=_uint(s.get('hostSchema'))==1
 reason=HOST_REASONS.get(_uint(s.get('hostReason'))) if valid else None
 current=_host_flags(s.get('hostFlags') if valid else None)
 previous=_bit(s.get('hostPreviousKnown')) if valid else UNKNOWN
 e.update(hostReasonName=reason or 'unknown',hostObservation=current,hostPreviousKnown=previous,
          hostPreviousObservation=_host_flags(s.get('hostPreviousFlags')) if previous is True else UNKNOWN,
          hostLost=_bit(s.get('hostLost')) if valid else UNKNOWN,
          hostLossConfirmed=_bit(s.get('hostLossConfirmed')) if valid else UNKNOWN,
          hostLossMask=_uint(s.get('hostLossMask')),
          remoteFrame=UNKNOWN,interpretation=PROXY_LIMIT+' geometryReady 只指宿主与画布的边界非空。')
 loss=e['hostLossMask']
 e['hostLossHints']=UNKNOWN if loss==UNKNOWN or loss>7 else [name for mask,name in
     ((1,'previously-attached-host-path-lost'),(2,'host-surface-reported-absent'),
      (4,'host-path-unavailable-since-stable-open')) if loss&mask]
 if current['readError'] is not False:
  e['hostSignals']=['读取失败' if current['readError'] is True else '格式或标志未知']
  return
 notes=[]
 for k,yes,no in [('ownershipOK','归属校验通过','归属校验未通过'),('foreground','前台','非前台'),('surface','有宿主表面','无宿主表面')]:
  notes.append({True:yes,False:no,UNKNOWN:k+' 未知'}[current[k]])
 for k,text in [('scenePresent','场景缺失'),('hostPresent','宿主缺失'),('canvasWindow','画布未接窗'),
                ('hostWindow','宿主未接窗'),('sameWindow','宿主与画布不同窗'),('hostInCanvas','宿主不在画布内'),
                ('cardPresent','卡片缺失'),('cardWindowSame','卡片不同窗'),('geometryReady','边界未就绪'),
                ('visibleChain','可见链未通过'),('intersectsWindow','未与窗口相交')]:
  if current[k] is False:notes.append(text)
 if current['interacting']:notes.append('交互中')
 if current['parkedOrTransition']:notes.append('停靠或过渡中')
 e['hostSignals']=notes

def describe(event):
 e=_record(event);s=e['state']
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
 if e['event']==HOST:_host(e,s)
 if e['event'] in ('edge_window_trace_started','edge_window_trace_sample','edge_window_trace_unavailable',TRACE):
  e['tracePhase']=PHASES.get(_uint(s.get('phase')),'unknown')
  e['interpretation']='host and geometry only; not screen pixels or proof of visual appearance'
  e['remoteFrame']=UNKNOWN
  pairs=[(_uint(s.get(a)),_uint(s.get(b))) for a,b in [('traceOpenSerial','openSerial'),('traceGeneration','generation')]]
  complete=_identified(e) and all(UNKNOWN not in pair for pair in pairs)
  e['traceIdentity']=('mismatch' if any(a!=b and UNKNOWN not in (a,b) for a,b in pairs) else 'matched' if complete else UNKNOWN)
  if e['event']==TRACE:
   e['captureReason']='bounded transition record; persistentFault is a geometry heuristic, not a diagnosis'
   e['persistentFault']=_bit(s.get('persistentFault')) if e['traceIdentity']=='matched' else UNKNOWN
   if e['traceIdentity']=='matched' and _uint(s.get('proxyChecks')) not in (0,UNKNOWN):
    e['lastHostObservation']=_host_flags(s.get('lastProxyFlags'))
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
def _timeline(events,identified):
 rows=[];last=None;unreliable=not identified; omitted=0
 for e in events:
  if e['event']!=HOST:continue
  s=e['state']; epoch=_uint(s.get('hostEpoch')); elapsed=_uint(s.get('elapsedMs'))
  usable=identified and epoch not in (0,UNKNOWN) and elapsed!=UNKNOWN and e['hostReasonName']!='unknown'
  gap=s.get('hostGapMs'); dropped=_uint(s.get('hostDropped')); why=[]
  if not usable:why.append('identity_or_schema_unknown')
  if not _finite_number(gap) or gap<0 or gap>12000:why.append('sampling_gap_or_unknown')
  if dropped==UNKNOWN or dropped:why.append('rate_limit_or_unknown')
  if dropped!=UNKNOWN:omitted+=dropped
  if e['hostObservation']['readError'] is not False:why.append('host_read_unknown')
  if not e['hostObservation']['ownershipOK'] is True:why.append('unverified_owner')
  same=usable and last is not None and last['epoch']==epoch and last['elapsedMs']<=elapsed
  if last and not same:why.append('epoch_or_clock_changed')
  if same and elapsed-last['elapsedMs']>90000:why.append('missing_heartbeat')
  if not same and e['hostReasonName']!='baseline':why.append('no_prior_checkpoint')
  if not same or why:
   e['hostPreviousKnown']=False;e['hostPreviousObservation']=UNKNOWN
  if why:unreliable=True
  row={'epoch':epoch,'elapsedMs':elapsed,'time':e.get('time'), 'reason':e['hostReasonName'],
       'generation':s.get('generation',UNKNOWN),'checks':s.get('hostChecks',UNKNOWN),'maxCheckGapMs':gap,
       'lossCandidate':_bit(s.get('hostLost')),'lossMask':e.get('hostLossMask',UNKNOWN),
       'lossHints':e.get('hostLossHints',UNKNOWN),'repeatedLoss':_bit(s.get('hostLossConfirmed')),
       'signals':e['hostSignals'],'coverageWarnings':why}
  rows.append(row); last=row if usable and row['reason']!='close' else None
 bad=sum(e.get('traceIdentity')=='mismatch' for e in events)
 return {'checkpoints':rows,'dropped':omitted,'mismatchedTraces':bad,'windowIdentified':identified,
         'incompleteEvidence':unreliable or not rows or bool(bad),'remoteFrame':UNKNOWN,'interpretation':PROXY_LIMIT}

def summarize(recent,archive=None,input=None):
 if not isinstance(recent,list):raise ValueError('recent export must be an event array')
 archive=archive or {'schema':1,'incidents':[]}
 if not isinstance(archive,dict) or archive.get('schema')!=1:raise ValueError('unsupported archive schema')
 groups={};seen=set()
 def add(e,source):
  if not isinstance(e,dict) or not isinstance(e.get('state'),dict):raise ValueError('invalid event')
  e=_record(e);k=_slot(e);seq=_uint(e.get('sequence'))
  identity=(key(e),seq,e.get('time'),e['event'])
  if seq!=UNKNOWN:
   if identity in seen:return
   seen.add(identity)
  groups.setdefault(k,[]).append(dict(describe(e),evidenceSource=source))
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
  host=trigger.get('event')==HOST
  if host:kind='host_observation'
  def same(e):return _identified(trigger) and _identified(e) and key(e)==key(trigger)
  incidents.append({'window':key(trigger),'triggerTime':trigger.get('time'),
   'beforeCount':sum(same(e) for e in item['before']),'afterCount':sum(same(e) for e in item['after']),
   'kind':kind,'persistentFault':describe(trigger).get('persistentFault',UNKNOWN),
   'contentRecovered':UNKNOWN if host else bool(item.get('recovered',False)),
   'remoteFrame':UNKNOWN,'closed':bool(item.get('closed',False))})
 result=[]
 for (k,missing),events in groups.items():
  if all('sequence' in e for e in events):events.sort(key=lambda e:e['sequence'])
  else:events.sort(key=lambda e:(e.get('time',0),e.get('sequence',0)))
  group={'session':k[0],'build':k[1],'pid':k[2],'appHash':k[3],'openSerial':k[4],'events':events}
  if any(e['event'] in (HOST,TRACE) for e in events):group['hostTimeline']=_timeline(events,missing is None)
  result.append(group)
 result={'schema':1,'groups':result,'incidents':incidents,
  'limits':'recent<=256; incidents<=4; quitEvents<=32; quitHooks<=2; each before<=12 after<=12 plus trigger/outcome; after<=120s; missing events are unknown'}
 if input is not None:result['inputRing']=summarize_input(input)
 return result
def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--recent',required=True);p.add_argument('--incidents');p.add_argument('--input');args=p.parse_args()
 inputEvents=load_input(args.input) if args.input else None
 print(json.dumps(summarize(load(args.recent),load(args.incidents) if args.incidents else None,inputEvents),ensure_ascii=False,indent=2))
if __name__=='__main__':main()
