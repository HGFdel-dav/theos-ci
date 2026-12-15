"""Independent receipt checks for the reviewed compiler/executor pipeline."""
import hashlib,importlib.util,json,pathlib,re,sys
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
  if label!='baseline27':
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
 require(len(traces)==3 and traces[0]==traces[1]==traces[2],'old/on/off observed layouts differ')
 return dict(status='EXECUTION_RECEIPTS_VERIFIED',replays=len(required),source_sha256=sources,layout_trace=traces[0],reason_codes=sorted(seen),limits='host fake UIKit only; reviewed execution code is trusted, summary booleans alone are not')
