#!/usr/bin/env python3
"""Required macOS Foundation excerpts, bounded stages, no retries or iOS builds."""
import argparse,hashlib,json,os,pathlib,platform,re,shutil,signal,subprocess,sys
R=pathlib.Path(__file__).resolve().parents[1]
FOLDERS=['speed-native-prepared','config-native-prepared','lifecycle-native-prepared','comment-coordinator-prepared']
PATTERNS={
 'speed':r'PASS production-excerpt speed-label scenarios=15 assertions=\d+',
 'config':r'PASS configuration-exact-method assertions=\d+',
 'live':r'PASS live-production-methods scenarios=12 assertions=\d+',
 'observer':r'PASS observer-production-class scenarios=7 assertions=\d+',
 'comment':r'PASS comment-production-methods scenarios=13 assertions=\d+',
 'coordinator':r'PASS coordinator-production-methods scenarios=16 assertions=\d+'}
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def collect(root):
 rows=[]
 for folder in FOLDERS:
  path=root/'evidence'/folder;m=json.loads((path/'MANIFEST.json').read_text());items=m.get('fixtures',m.get('rows'));assert items
  for item in items:
   row=dict(item);suite=row.get('suite', 'speed' if folder.startswith('speed') else 'config');phase=row['phase'];p=path/row.get('fixture',phase+'.m')
   expected=row.get('sha256',row.get('fixture_sha256'));assert sha(p)==expected,'fixture hash mismatch'
   if 'source' in row:assert sha(root/phase/'debs/DYYY'/row['source'])==row['source_sha256'],'source changed'
   for name,digest in row.get('sources',{}).items():assert sha(root/phase/'debs/DYYY'/name)==digest,'source changed: '+name
   rows.append({'suite':suite,'phase':phase,'file':str(p),'sha256':expected,'summary':PATTERNS[suite]})
 assert len({(r['suite'],r['phase']) for r in rows})==len(rows),'duplicate native program'
 assert {r['suite'] for r in rows}==set(PATTERNS),'missing required suite'
 return rows
class Cancelled(Exception):pass
def terminate(proc):
 if proc.poll() is not None:return
 try:os.killpg(proc.pid,signal.SIGTERM)
 except ProcessLookupError:return
 try:proc.wait(timeout=3)
 except subprocess.TimeoutExpired:
  try:os.killpg(proc.pid,signal.SIGKILL)
  except ProcessLookupError:pass
  proc.wait(timeout=3)
def execute(cmd,log,limit):
 with pathlib.Path(log).open('wb') as stream:
  proc=subprocess.Popen(cmd,stdout=stream,stderr=subprocess.STDOUT,start_new_session=True)
  try:return proc.wait(timeout=limit)
  except BaseException:
   terminate(proc);raise

def summary(text,pattern):
 lines=[line for line in text.splitlines() if line.startswith('PASS ') and re.fullmatch(pattern,line)]
 if len(lines)!=1 or 'BEHAVIOR_FAILED' in text:raise ValueError('missing/duplicate exact summary or behavior failure')
 return lines[0]
def main():
 p=argparse.ArgumentParser();p.add_argument('--output',required=True);p.add_argument('--prepare-only',action='store_true');p.add_argument('--prepared-root',type=pathlib.Path,default=R);a=p.parse_args()
 if not a.prepare_only and (platform.system()!='Darwin' or not shutil.which('xcrun')):
  print('REQUIRED_NATIVE_UNAVAILABLE macOS Foundation required; executed=0',file=sys.stderr);return 2
 out=pathlib.Path(a.output);out.mkdir(parents=True,exist_ok=False);stages=[];rows=collect(a.prepared_root);(out/'PLAN.json').write_text(json.dumps(rows,indent=2)+'\n')
 if a.prepare_only:
  (out/'RESULT.json').write_text(json.dumps({'state':'PREPARED_NOT_COMPILED_NOT_RUN','programs':len(rows),'native_executed':0},indent=2)+'\n');print('NATIVE_PREPARED programs='+str(len(rows))+' executed=0');return 0
 def cancelled(signum,frame):raise Cancelled('signal '+str(signum))
 old=signal.signal(signal.SIGTERM,cancelled)
 try:
  for row in rows:
   label=row['suite']+'-'+row['phase'];binary=out/label
   for step,cmd,limit in [('compile',['xcrun','clang','-fobjc-arc','-fblocks','-O1','-framework','Foundation',row['file'],'-o',str(binary)],90),('run',[str(binary)],20)]:
    log=out/(label+'-'+step+'.log');code=execute(cmd,log,limit)
    stages.append({'label':label,'step':step,'command':cmd,'exit':code,'log_sha256':sha(log)});(out/'STAGES.json').write_text(json.dumps(stages,indent=2)+'\n')
    if code!=0:raise ValueError('native stage failed: '+label+' '+step+'; no retry')
   text=log.read_text();row['observed_summary']=summary(text,row['summary'])
   if row['suite']=='speed' and row['phase']=='candidate':
    row['hotpath_summary']=summary(text,r'PASS hotpath-speed-cache additional_contracts=stable-text,index-fresh,required-speeds,invalid,mutable-key,worker-isolation')
    if text.splitlines().count('METRIC hotpath_stable_reads=101 parser_calls=1')!=1:raise ValueError('hotpath parser metric missing or repeated')
  state='MACOS_FOUNDATION_EXCERPTS_PASSED_NOT_UIKIT_OR_CPU_RESULT';code=0
 except (OSError,ValueError,subprocess.SubprocessError,Cancelled,KeyboardInterrupt) as e:
  state='FAILED_OR_CANCELLED_NO_RETRY';code=1;(out/'ERROR.txt').write_text(str(e)+'\n')
 finally:signal.signal(signal.SIGTERM,old)
 (out/'RESULT.json').write_text(json.dumps({'state':state,'stages':stages,'programs':rows,'boundary':'fake UIKit/timers; actual Foundation ownership; not iOS scheduling/player/audio/CPU'},indent=2)+'\n');return code
if __name__=='__main__':raise SystemExit(main())
