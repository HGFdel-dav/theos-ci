#!/usr/bin/env python3
"""Required macOS Foundation/ARC replay of actual trace code. Fake UIKit, no iOS."""
from pathlib import Path
import argparse,hashlib,json,platform,re,shutil,subprocess,sys
from replay_driver import imports,method
HERE=Path(__file__).resolve().parent;ROOT=HERE.parents[2]
H=lambda b:hashlib.sha256(b).hexdigest()
def generate(src):
 names=['DYYYRotationTrace.m','DYYYRotationTrace.h','DYYYRotationTracePolicy.h','DYYYRotationTraceStore.h','DYYY.xm','DYYYConstants.h']
 data={n:(src/n).read_bytes() for n in names}
 support=(HERE/'apple_support.h').read_text().replace('/* REAL_STORE_HEADER */',data['DYYYRotationTraceStore.h'].decode())
 hook=data['DYYY.xm'].decode().split('%hook TTPlayerView2\n',1)[1].split('%end',1)[0];wrappers=[];records=[]
 for n,t,v in [('setFrame','CGRect','frame'),('setBounds','CGRect','bounds'),('setCenter','CGPoint','center')]:
  original=method(hook,n);text=original.replace(f'- (void){n}:({t}){v}',f'static void Hook_{n}(UIView *view,{t} {v})',1)
  text=re.sub(r'\bself\b','view',text).replace(f'%orig({v})',f'OrigPoint(view,{v})' if t=='CGPoint' else f'OrigRect(view,@"{v}",{v})')
  wrappers.append(text);records.append({'original_sha256':H(original.encode()),'original':original,'projected':text})
 cases=(HERE/'replay_cases.m').read_text();assert cases.count('class_createInstance(cls,0)')==1
 cases=cases.replace('class_createInstance(cls,0)','[cls new]',1)
 version=re.search(r'^#define\s+DYYY_VERSION\s+(.+)$',data['DYYYConstants.h'].decode(),re.M);assert version
 code=support+'\n#define DYYY_VERSION '+version[1]+'\n'+imports(data['DYYYRotationTrace.h'].decode())+'\n'+data['DYYYRotationTracePolicy.h'].decode()+'\n'+imports(data['DYYYRotationTrace.m'].decode())+'\n'+'\n'.join(wrappers)+'\n'+cases
 meta={'source_sha256':{n:H(b) for n,b in data.items()},'test_sha256':{n:H((HERE/n).read_bytes()) for n in ['native_driver.py','apple_support.h','replay_driver.py','replay_cases.m']},'generated_sha256':H(code.encode()),'hook_projection':records,'weak_to_unsafe_rewrites':0,'arc_enabled':True,'serialization':'actual Foundation JSON encode and decode, test-only bounded sink; real C store checked separately','boundary':'macOS Foundation/ARC and fake UIKit objects, not iOS, PAC, real display or timing validation.'}
 return code,meta,data

def main():
 p=argparse.ArgumentParser();p.add_argument('--source',default=str(ROOT/'debs/DYYY'));p.add_argument('--output',required=True);p.add_argument('--generate-only',action='store_true');a=p.parse_args();src=Path(a.source);out=Path(a.output);out.mkdir(parents=True,exist_ok=False)
 code,meta,data=generate(src);file=out/'native-replay.m';file.write_text(code);(out/'INPUTS.json').write_text(json.dumps(meta,indent=2)+'\n')
 result={'state':'GENERATED_NOT_EXECUTED','ok':False,'apple_foundation_executed':False,'ios_compiled':False,'boundary':meta['boundary'],'cases':[]}
 if a.generate_only:(out/'RESULT.json').write_text(json.dumps(result,indent=2)+'\n');print('APPLE_REPLAY_GENERATED_NOT_EXECUTED');return 0
 try:
  if platform.system()!='Darwin' or not shutil.which('xcrun'):raise RuntimeError('REQUIRED_APPLE_HOST_UNAVAILABLE')
  cmd=['xcrun','clang','-x','objective-c','-std=gnu11','-O1','-fobjc-arc','-fobjc-exceptions','-fexceptions','-framework','Foundation','-framework','CoreGraphics',str(file),'-o',str(out/'native-replay')]
  r=subprocess.run(cmd,capture_output=True,text=True,timeout=60);(out/'compile.log').write_text(r.stdout+r.stderr);result.update(compile_exit=r.returncode,command=cmd);assert r.returncode==0,r.stderr[-2000:]
  for name in re.findall(r'CASE\("([^\"]+)"',(HERE/'replay_cases.m').read_text()):
   r=subprocess.run([str(out/'native-replay'),name],capture_output=True,text=True,timeout=15);(out/(name+'.log')).write_text(r.stdout+r.stderr)
   result['cases'].append({'name':name,'exit':r.returncode,'stdout':r.stdout,'stderr':r.stderr});assert r.returncode==0,(name,r.stderr[-1000:])
  assert all((src/n).read_bytes()==b for n,b in data.items()),'source changed while checking'
  result.update(state='APPLE_FOUNDATION_ARC_TRACE_REPLAY_PASS',ok=True,apple_foundation_executed=True)
 except BaseException as error:result.update(state='FAILED_OR_INTERRUPTED',error=repr(error));raise
 finally:(out/'RESULT.json').write_text(json.dumps(result,indent=2)+'\n')
 print(result['state']);return 0
if __name__=='__main__':raise SystemExit(main())
