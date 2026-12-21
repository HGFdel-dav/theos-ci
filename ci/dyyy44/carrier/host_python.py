#!/usr/bin/env python3
"""Run unchanged test scripts, pinning ONLY their real host compiler subprocesses."""
from pathlib import Path
import argparse,hashlib,json,os,platform,runpy,subprocess,sys

def need(ok,msg):
 if not ok:raise ValueError(msg)
def adapt(command,compiler,sdk):
 argv=[str(x) for x in command] if isinstance(command,(list,tuple)) else command
 if not isinstance(argv,list) or not argv or argv[0]!='/usr/bin/clang':return command,False
 need('-std=c11' in argv and '-Werror' in argv and '-pedantic' in argv,'unexpected inner compiler contract')
 need('-isysroot' not in argv and not any(x.startswith('--sysroot') for x in argv),'inner compiler already supplies alternate SDK')
 return [compiler,'-D_DARWIN_C_SOURCE=1','-isysroot',sdk,*argv[1:]],True

def main(argv=None):
 ap=argparse.ArgumentParser();ap.add_argument('--tests',type=Path,required=True);ap.add_argument('--kind',choices=('disk','mutants'),required=True);ap.add_argument('--compiler',required=True);ap.add_argument('--sdk',required=True);ap.add_argument('--receipt',type=Path,required=True)
 a=ap.parse_args(argv);need(platform.system()=='Darwin','Darwin only; no host native pass promotion')
 tests=a.tests.resolve(strict=True);compiler=Path(a.compiler).resolve(strict=True);sdk=Path(a.sdk).resolve(strict=True)
 version=subprocess.check_output([str(compiler),'--version'],text=True,timeout=30);need(version.startswith('Apple clang version '),'non-Apple compiler')
 target=tests/('test_disk_protocol.py' if a.kind=='disk' else 'run_mutants.py')
 raw=target.read_bytes();before=hashlib.sha256(raw).hexdigest();need(not a.receipt.exists(),'new inner compiler receipt required')
 original=subprocess.run;commands=[];exit_code=0
 def execute(command,*args,**kwargs):
  mapped,changed=adapt(command,str(compiler),str(sdk))
  if changed:commands.append(mapped)
  return original(mapped,*args,**kwargs) # same real process; never synthesize output
 oldargv=sys.argv[:];oldpath=sys.path[:]
 try:
  subprocess.run=execute;sys.path.insert(0,str(tests));sys.argv=[str(target)]
  try:runpy.run_path(str(target),run_name='__main__')
  except SystemExit as e:exit_code=e.code if isinstance(e.code,int) else 0 if e.code is None else 1
 finally:subprocess.run=original;sys.argv=oldargv;sys.path[:]=oldpath
 count=1 if a.kind=='disk' else 6
 after=hashlib.sha256(target.read_bytes()).hexdigest()
 result={'status':'REAL_HOST_COMPILER_PINNED_TEST_SCRIPT_UNCHANGED' if exit_code==0 and len(commands)==count and before==after else 'FAILED',
         'test_exit':exit_code,'compiler':str(compiler),'mac_sdk':str(sdk),'commands':commands,'before_sha256':before,'after_sha256':after,'expected_compiler_calls':count}
 a.receipt.write_text(json.dumps(result,sort_keys=True,indent=2)+'\n')
 need(result['status']=='REAL_HOST_COMPILER_PINNED_TEST_SCRIPT_UNCHANGED','inner real compiler calls/test result incomplete')
 return 0
if __name__=='__main__':raise SystemExit(main())
