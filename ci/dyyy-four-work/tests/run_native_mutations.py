#!/usr/bin/env python3
"""Required native negatives; exact failure identity and durable per-step outcomes, no retry."""
import argparse,pathlib,sys,json,hashlib,platform,shutil,signal,subprocess,re,os
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parent));import run_four_native as d
R=pathlib.Path(__file__).resolve().parents[1]
def persist(out,stages):
 p=pathlib.Path(out)/'STAGES.json';tmp=p.with_name('.STAGES.json.tmp');tmp.write_text(json.dumps(stages,indent=2)+'\n');os.replace(tmp,p)
def execute_recorded(row,step,cmd,log,limit,stages,out):
 record={'label':row['label'],'step':step,'command':cmd,'exit_code':None,'termination':None,'log_sha256':None,'retry_count':0}
 try:
  code=d.execute(cmd,log,limit)
 except BaseException as ex:
  record['termination']=type(ex).__name__
  record['detail']=str(ex)[:300]
  record['log_sha256']=d.sha(log) if pathlib.Path(log).is_file() else None
  stages.append(record);persist(out,stages);raise
 record['exit_code']=code;record['termination']='exit'
 record['log_sha256']=d.sha(log) if pathlib.Path(log).is_file() else None
 stages.append(record);persist(out,stages)
 return code
def validate_bad_run(row,code,text):
 label=row['label'];expected=row['expect_run']
 if code!=expected:raise ValueError('bad variant exit mismatch: '+label+' expected_exit_code='+str(expected)+' actual_exit_code='+str(code))
 marker=row['expect_marker']
 if marker not in text:raise ValueError('bad variant expected failure marker missing: '+label+' marker='+marker)
 if marker=='FAIL line':
  failures=[line for line in text.splitlines() if line.startswith('FAIL line ')]
  if len(failures)!=1:raise ValueError('bad variant requires one assertion failure: '+label+' count='+str(len(failures)))
  assertion=row.get('expect_assertion')
  if assertion and not re.fullmatch(r'FAIL line [0-9]+: '+re.escape(assertion),failures[0]):
   raise ValueError('bad variant wrong assertion: '+label+' expected='+assertion+' actual='+failures[0])
 elif marker=='BEHAVIOR_FAILED':
  failures=[line for line in text.splitlines() if line.startswith('BEHAVIOR_FAILED ')]
  if len(failures)!=1:raise ValueError('bad variant requires one behavior failure: '+label+' count='+str(len(failures)))
  assertion=row.get('expect_assertion')
  if assertion and not failures[0].endswith(' '+assertion):raise ValueError('bad variant wrong assertion: '+label+' expected='+assertion+' actual='+failures[0])
 if any(line.startswith('PASS ') for line in text.splitlines()):
  raise ValueError('bad variant log contains a success marker: '+label)
def main():
 p=argparse.ArgumentParser();p.add_argument('--output',required=True);p.add_argument('--positive-result',required=True);p.add_argument('--prepare-only',action='store_true');a=p.parse_args()
 if not a.prepare_only and (platform.system()!='Darwin' or not shutil.which('xcrun')):print('REQUIRED_NATIVE_UNAVAILABLE executed=0',file=sys.stderr);return 2
 out=pathlib.Path(a.output);out.mkdir(parents=True,exist_ok=False);stages=[];positive=json.loads(pathlib.Path(a.positive_result).read_text())
 folder=R/'evidence/native-mutants-prepared';m=json.loads((folder/'MANIFEST.json').read_text());rows=m['rows']
 for row in rows:
  assert d.sha(folder/row['fixture'])==row['sha256'];assert d.sha(folder/row['mutated_source'])==row['mutated_source_sha256'];assert d.sha(R/row['good_fixture'])==row['good_sha256'];assert d.sha(R/'candidate/debs/DYYY'/row['original_source'])==row['original_source_sha256']
 if a.prepare_only:
  assert positive['state']=='PREPARED_NOT_COMPILED_NOT_RUN';(out/'RESULT.json').write_text(json.dumps({'state':'PREPARED_NOT_COMPILED_NOT_RUN','variants':len(rows),'native_executed':0,'retry_count':0},indent=2)+'\n');print('NATIVE_NEGATIVE_PREPARED variants='+str(len(rows))+' executed=0');return 0
 assert positive['state']=='MACOS_FOUNDATION_EXCERPTS_PASSED_NOT_UIKIT_OR_CPU_RESULT'
 for row in rows:assert any(r['sha256']==row['good_sha256'] and r['suite']==row['suite'] and r['phase']=='candidate' and r.get('observed_summary') for r in positive['programs']),'exact positive fixture not passed'
 def cancelled(signum,frame):raise d.Cancelled('signal '+str(signum))
 old=signal.signal(signal.SIGTERM,cancelled);state='FAILED_OR_CANCELLED_NO_RETRY';code=1;error=None
 try:
  for row in rows:
   binary=out/row['label'];src=folder/row['fixture'];compilelog=out/(row['label']+'-compile.log');runlog=out/(row['label']+'-run.log')
   compiled=execute_recorded(row,'compile',['xcrun','clang','-fobjc-arc','-fblocks','-O1','-framework','Foundation',str(src),'-o',str(binary)],compilelog,90,stages,out)
   if compiled!=row.get('expect_compile',0):raise ValueError('bad variant compile exit mismatch: '+row['label']+' expected_exit_code='+str(row.get('expect_compile',0))+' actual_exit_code='+str(compiled))
   actual=execute_recorded(row,'run',[str(binary)],runlog,20,stages,out);text=runlog.read_text()
   validate_bad_run(row,actual,text)
  state='ACTUAL_SOURCE_NATIVE_NEGATIVES_REJECTED';code=0
 except (OSError,ValueError,AssertionError,subprocess.SubprocessError,d.Cancelled,KeyboardInterrupt) as e:
  error=str(e);(out/'ERROR.txt').write_text(error+'\n')
 finally:signal.signal(signal.SIGTERM,old)
 last=stages[-1] if stages else None
 (out/'RESULT.json').write_text(json.dumps({'state':state,'stages':stages,'last_stage':last,'retry_count':0,'error':error,'boundary':'controlled Foundation excerpt variants, not target iOS behavior'},indent=2)+'\n')
 return code
if __name__=='__main__':raise SystemExit(main())
