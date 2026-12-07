#!/usr/bin/env python3
"""Four generated Foundation fixtures; MUST run on macOS CI, never local iOS/iSH."""
import argparse,pathlib,platform,shutil,subprocess,json,hashlib,sys
R=pathlib.Path(__file__).resolve().parents[1]
def main():
 p=argparse.ArgumentParser();p.add_argument('--output',required=True);a=p.parse_args()
 if platform.system()!='Darwin' or not shutil.which('xcrun'):
  print('REQUIRED_NATIVE_UNAVAILABLE macOS Foundation required; executed=0',file=sys.stderr);return 2
 O=pathlib.Path(a.output);O.mkdir(parents=True,exist_ok=False);stages=[]
 for suite,manifestname in [('speed-native-prepared','MANIFEST.json'),('config-native-prepared','MANIFEST.json')]:
  folder=R/'evidence'/suite;m=json.loads((folder/manifestname).read_text());items=m.get('fixtures',m.get('rows'))
  for row in items:
   phase=row['phase'];src=folder/row.get('fixture',phase+'.m');expected=row.get('sha256',row.get('fixture_sha256'))
   if hashlib.sha256(src.read_bytes()).hexdigest()!=expected:raise ValueError('fixture changed')
   binary=O/(suite+'-'+phase)
   for step,cmd,limit in [('compile',['xcrun','clang','-fobjc-arc','-fblocks','-framework','Foundation',str(src),'-o',str(binary)],90),('run',[str(binary)],20)]:
    log=O/(suite+'-'+phase+'-'+step+'.log')
    with log.open('wb') as stream:
     proc=subprocess.run(cmd,stdout=stream,stderr=subprocess.STDOUT,timeout=limit)
    stages.append({'suite':suite,'phase':phase,'step':step,'exit':proc.returncode,'sha256':hashlib.sha256(log.read_bytes()).hexdigest()})
    (O/'STAGES.json').write_text(json.dumps(stages,indent=2)+'\n')
    if proc.returncode:raise ValueError('native stage failed; no retry')
   text=log.read_text()
   required='PASS production-excerpt speed-label scenarios=15 assertions=' if suite.startswith('speed') else 'PASS configuration-exact-method assertions='
   if sum(line.startswith(required) for line in text.splitlines())!=1:raise ValueError('missing/duplicate summary')
 (O/'RESULT.json').write_text(json.dumps({'state':'MACOS_FOUNDATION_EXCERPTS_PASSED_NOT_UIKIT_OR_CPU_RESULT','stages':stages},indent=2)+'\n');return 0
if __name__=='__main__':raise SystemExit(main())
