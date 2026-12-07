#!/usr/bin/env python3
"""Native negative variants require their exact positive program to have passed first."""
import argparse,pathlib,sys,json,hashlib,platform,shutil,signal,subprocess
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parent));import run_four_native as d
R=pathlib.Path(__file__).resolve().parents[1]
def main():
 p=argparse.ArgumentParser();p.add_argument('--output',required=True);p.add_argument('--positive-result',required=True);p.add_argument('--prepare-only',action='store_true');a=p.parse_args()
 if not a.prepare_only and (platform.system()!='Darwin' or not shutil.which('xcrun')):print('REQUIRED_NATIVE_UNAVAILABLE executed=0',file=sys.stderr);return 2
 out=pathlib.Path(a.output);out.mkdir(parents=True,exist_ok=False);folder=R/'evidence/native-mutants-prepared';m=json.loads((folder/'MANIFEST.json').read_text());rows=m['rows'];stages=[];positive=json.loads(pathlib.Path(a.positive_result).read_text())
 for row in rows:
  assert d.sha(folder/row['fixture'])==row['sha256'];assert d.sha(folder/row['mutated_source'])==row['mutated_source_sha256'];assert d.sha(R/row['good_fixture'])==row['good_sha256'];assert d.sha(R/'candidate/debs/DYYY'/row['original_source'])==row['original_source_sha256']
 if a.prepare_only:
  assert positive['state']=='PREPARED_NOT_COMPILED_NOT_RUN';(out/'RESULT.json').write_text(json.dumps({'state':'PREPARED_NOT_COMPILED_NOT_RUN','variants':len(rows),'native_executed':0},indent=2)+'\n');print('NATIVE_NEGATIVE_PREPARED variants='+str(len(rows))+' executed=0');return 0
 assert positive['state']=='MACOS_FOUNDATION_EXCERPTS_PASSED_NOT_UIKIT_OR_CPU_RESULT'
 for row in rows:
  assert any(r['sha256']==row['good_sha256'] and r['suite']==row['suite'] and r['phase']=='candidate' and r.get('observed_summary') for r in positive['programs']),'exact positive fixture not passed'
 def cancelled(signum,frame):raise d.Cancelled('signal '+str(signum))
 old=signal.signal(signal.SIGTERM,cancelled)
 try:
  for row in rows:
   binary=out/row['label'];src=folder/row['fixture'];compilelog=out/(row['label']+'-compile.log');runlog=out/(row['label']+'-run.log')
   code=d.execute(['xcrun','clang','-fobjc-arc','-fblocks','-O1','-framework','Foundation',str(src),'-o',str(binary)],compilelog,90)
   if code!=0:raise ValueError('bad variant must compile, not count compiler failure: '+row['label'])
   code=d.execute([str(binary)],runlog,20);text=runlog.read_text()
   if code!=row['expect_run'] or row['expect_marker'] not in text or any(line.startswith('PASS ') for line in text.splitlines()):raise ValueError('bad variant must fail its exact behavior assertion: '+row['label'])
   stages.append({'label':row['label'],'compile':0,'run':code,'compile_log_sha256':d.sha(compilelog),'run_log_sha256':d.sha(runlog),'positive_fixture_sha256':row['good_sha256']});(out/'STAGES.json').write_text(json.dumps(stages,indent=2)+'\n')
  state='ACTUAL_SOURCE_NATIVE_NEGATIVES_REJECTED';code=0
 except (OSError,ValueError,AssertionError,subprocess.SubprocessError,d.Cancelled,KeyboardInterrupt) as e:state='FAILED_OR_CANCELLED_NO_RETRY';code=1;(out/'ERROR.txt').write_text(str(e)+'\n')
 finally:signal.signal(signal.SIGTERM,old)
 (out/'RESULT.json').write_text(json.dumps({'state':state,'stages':stages,'boundary':'controlled Foundation excerpt variants, not target iOS behavior'},indent=2)+'\n');return code
if __name__=='__main__':raise SystemExit(main())
