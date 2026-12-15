"""Independent receipt checks for the reviewed compiler/executor pipeline."""
import hashlib,importlib.util,json,pathlib,re,sys
from layout_trace import LABELS,ORDERS,compare

def verify_orders(out,r):
 # Read the original transcripts again, including the three default runs.
 require(len(ORDERS)==len(set(ORDERS))==24,'order coverage incomplete')
 runs=r.get('order_runs',[])
 require([(row['order'],row['label']) for row in runs]==[(o,l) for o in ORDERS[1:] for l in LABELS],'order receipts missing or out of sequence')
 runs=iter(runs);results=[]
 for order in ORDERS:
  outputs=[]
  for label,rec in zip(LABELS,r['replays']):
   if order==ORDERS[0]:log=out/label/'run.log'
   else:
    receipt=next(runs);log=out/label/(order+'.log')
    require(receipt['exit']==0 and receipt['binary_sha256']==rec['binary_sha256'],'incorrect order executable or exit: '+label+' '+order)
    require(log.is_file() and not log.is_symlink() and sha(log)==receipt['log_sha256'],'order log missing or changed: '+label+' '+order)
   outputs.append(log.read_text())
  results.append(compare(order,outputs))
 require(len({v['steps_sha256'] for v in results})==24,'fixture orders did not exercise 24 distinct paths')
 require(results==r.get('order_comparisons') and results[0]['layout']==r.get('layout_comparison'),'layout summaries differ from transcripts')
 return len(results)
HERE=pathlib.Path(__file__).resolve().parent;ROOT=HERE.parents[1]
def require(ok,why):
 if not ok:raise ValueError(why)
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def load(p):return json.loads(p.read_bytes())
def verify(out,root=ROOT):
 out=pathlib.Path(out);root=pathlib.Path(root);r=load(out/'RESULT.json')
 require(r.get('state')=='DIAGNOSTIC_HOST_PASS' and r.get('pass') is True,'diagnostic suite not complete')
 require(r.get('actual_diagnostic_executed') is True and r['mode'] in ('gnu-host','native'),'actual host identity missing')
 required=['baseline27','layout-off','layout-on','diagnostic-cases','mutant-drop-reason','mutant-ignore-disabled','mutant-unlimited-budget']
 require([x['label'] for x in r.get('replays',[])]==required,'missing compiler/execution receipts')
 product=root/'debs/DYYY';sources={n:sha(product/n) for n in r['source_sha256']}
 require(sources==r['source_sha256'] and {'DYYYFullscreenCoordinator.m','DYYYFullscreenGeometry.m','DYYYPreviewDiagnostic.h','DYYYPreviewDiagnosticCore.h'}<=set(sources),'candidate identity differs')
 spec=importlib.util.spec_from_file_location('d28_evidence_ui',root/'ci/dyyy-rotation-fix/ui/run.py');ui=importlib.util.module_from_spec(spec);spec.loader.exec_module(ui)
 coord=(product/'DYYYFullscreenCoordinator.m').read_text()
 traces=[];seen=[]
 for receipt in r['replays']:
  label=receipt['label'];p=out/label
  for filename,key in [('RESULT.json','result_sha256'),('INPUTS.json','inputs_sha256'),('replay.m','generated_sha256'),('run.log','run_sha256'),('replay','binary_sha256')]:
   require((p/filename).is_file() and not(p/filename).is_symlink(),'missing replay artifact: '+label+'/'+filename)
   require(sha(p/filename)==receipt[key],'replay artifact changed: '+label+'/'+filename)
  binary=(p/'replay').read_bytes();require(binary[:4] in (b'\x7fELF',b'\xcf\xfa\xed\xfe',b'\xfe\xed\xfa\xcf'),'not an executable host image')
  value=load(p/'RESULT.json');inputs=load(p/'INPUTS.json');text=(p/'replay.m').read_text();output=(p/'run.log').read_text()
  want=1 if label.startswith('mutant-') else 0
  require(receipt['compile_exit']==value['compile_exit']==0 and receipt['exit']==value['run_exit']==want,'compile failure is not a behavior result')
  require(value['mode']==inputs['mode']==r['mode'] and output==value['output'],'execution identity/output mismatch')
  require(inputs['generated_sha256']==sha(p/'replay.m'),'generated replay mismatch')
  require((p/'compile.log').is_file() and (p/'work-counts.log').is_file(),'compiler or run transcript missing')
  require(value['command'][-2:]==['-o',str(p/'replay')] and str(p/'replay.m') in value['command'],'compiler did not target this replay')
  if label=='baseline27':
   require(inputs['source_sha256']=={'DYYYFullscreenCoordinator.m':'ef04eadae633a093374316d7ae068b54c856c2436e846c7834d9a6ca89d111be','DYYYFullscreenGeometry.m':'2cd7b72650905631d29e521f22a5dadd8cb3383f8b089027bfc5d2e932c53fd6'},'replay did not bind actual 27 sources')
  else:
   require(inputs['source_sha256']==sources,'replay did not bind actual 28 sources')
   # All real coordinator bodies, not a version-labelled substitute algorithm.
   for sig in ui.SIGS:
    body=ui.method(coord,sig)
    if r['mode']=='gnu-host':body=body.replace('__weak','/* GNU alias, weak semantics untested */')
    require(body in text,'actual production method missing: '+sig)
  if label in ('baseline27','layout-off','layout-on'):
   require(re.search(r'^checks=462 failures=0$',output,re.M),'old execution missing')
   matches=re.findall(r'^D28_LAYOUT events=(\d+) assertions=(\d+) digest=([0-9a-f]{16})$',output,re.M)
   require(len(matches)==1 and matches[0][1]=='462' and int(matches[0][0])>0,'layout events missing');traces.append(matches[0])
  if want==1:require('FAIL D28 ' in output,'compiled mutant did not fail the diagnostic assertions')
  if label=='layout-off':require('D28_CAPTURE records=0 errors=0 pending=0 batches=0' in output,'OFF collected data')
  if label=='layout-on':
   x=re.search(r'D28_CAPTURE records=(\d+) errors=0 pending=0 batches=(\d+)',output)
   require(x and int(x[1])>0 and int(x[2])<=24,'ON did not actually collect bounded data')
  if label=='diagnostic-cases':
   m=re.search(r'^D28_DIAGNOSTIC cases=(\d+) records=(\d+) failures=0$',output,re.M)
   require(m and int(m[1])>=44 and int(m[2])>0,'targeted cases not executed')
   lines=[x[len('D28_RECORD '):] for x in output.splitlines() if x.startswith('D28_RECORD ')]
   require(len(lines)==int(m[2]),'record summary differs from actual log')
   require(all(len(x.encode())<1024 and 'v=41.1.28' in x and 'PRIVATE_' not in x and 'https://' not in x for x in lines),'privacy/size/version bound failed')
   seen={int(x) for x in re.findall(r' code=(\d+) ',output)}
   require({1,100,101,102,200,201,202,203,206,211,215,217,219,221,300,301,302,303,304,305,306,401,402,403,501,502}<=seen,'missing actual rejection categories')
 orders=verify_orders(out,r)
 require(len(traces)==3 and traces[0]==traces[1]==traces[2],'old/on/off observed layouts differ')
 return dict(status='EXECUTION_RECEIPTS_VERIFIED',layout_orders=orders,layout_runs=3*orders,replays=len(required),source_sha256=sources,layout_trace=traces[0],reason_codes=sorted(seen),limits='host fake UIKit only; reviewed execution code is trusted, summary booleans alone are not')
