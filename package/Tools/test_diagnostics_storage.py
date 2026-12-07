#!/usr/bin/env python3
"""Actual temporary-root Foundation storage suite; Linux prepares only."""
from pathlib import Path
import argparse,hashlib,json,os,platform,re,sys,tempfile
import test_diagnostics as core
if not __debug__:
 raise RuntimeError('diagnostic checks require assertions; optimized Python refused')
S=Path(__file__).resolve().parents[1]
MUTANTS=[
 ('read-creates','int dir=STPathsOpenDirectory(NO,error);if(dir<0)return nil;','int dir=STPathsOpenDirectory(YES,error);if(dir<0)return nil;','summary-does-not-create-or-notify'),
 ('tuning-notify','(__bridge CFStringRef)STPathsDiagnosticsChangedNotification,NULL,NULL,YES);','(__bridge CFStringRef)STPathsSettingsChangedNotification,NULL,NULL,YES);','only-diagnostic-notification'),
 ('lock-leak','@finally {close(lock);close(dir);}','@finally {(void)lock;(void)dir;}','real-noop-no-notification'),
]
def prepare():
 sources,_=core.snapshot();fixture=(S/'Tools/test_diagnostics_storage.m').read_bytes()
 assert fixture.count(b'#include "STDiagnostics.inc"')==1
 assert fixture.count(b'#define ST_PATHS_IMPLEMENTATION 1')==1 and b'STPathsTestingConfigure' in fixture
 paths=sources['STPaths.h']
 for name,old,new,label in MUTANTS:
  assert old!=new and paths.count(old.encode())==1,name
  assert ('"'+label+'"').encode() in fixture,label
 return sources,fixture

def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--native',action='store_true');args=p.parse_args()
 if args.native and (platform.system()!='Darwin' or os.environ.get('GITHUB_ACTIONS')!='true'):
  print('DIAGNOSTICS_STORAGE_NOT_RUN Darwin+GITHUB_ACTIONS required; Apple=0 device=0');return 2
 sources,fixture=prepare();inputs={'Sources/'+n:hashlib.sha256(b).hexdigest() for n,b in sources.items()}
 inputs['Tools/test_diagnostics_storage.m']=hashlib.sha256(fixture).hexdigest()
 for name in ('test_diagnostics_storage.py','test_diagnostics.py'):
  inputs['Tools/'+name]=hashlib.sha256((S/'Tools'/name).read_bytes()).hexdigest()
 results=[]
 with tempfile.TemporaryDirectory(prefix='st-diag-storage-') as tmp:
  for name,opt,mutation in [('good-O0','-O0',None),('good-O2','-O2',None)]+[(m[0],'-O2',m) for m in MUTANTS]:
   folder=Path(tmp)/name;folder.mkdir()
   for n,b in sources.items():
    if mutation and n=='STPaths.h':b=b.replace(mutation[1].encode(),mutation[2].encode(),1)
    (folder/n).write_bytes(b)
   primary=folder/'fixture.m';primary.write_bytes(fixture)
   if not args.native:continue
   exe=folder/'fixture';print('DIAGNOSTICS_STORAGE_BUILD '+name,flush=True)
   built=core.execute(['xcrun','--sdk','macosx','clang','-fobjc-arc','-fblocks','-Wall','-Werror=implicit-function-declaration','-Werror=incompatible-pointer-types',opt,'-I'+str(folder),str(primary),'-framework','Foundation','-framework','CoreFoundation','-o',str(exe)],120)
   assert built['returncode']==0,('compile-failure-not-mutant-pass',name,built)
   run=core.execute([str(exe),str(folder/'private-root')],30)
   if mutation:
    label='DIAGNOSTICS_STORAGE_FAIL '+mutation[3]
    assert run['returncode']==73 and run['stdout']=='' and run['stderr'].splitlines().count(label)==1,(name,run)
    assert all(line==label or re.fullmatch(r'SWAPTUNE_DIAGNOSTIC_STORAGE_UNCONFIRMED code=-?\d+',line) for line in run['stderr'].splitlines()),(name,run)
   else:
    assert run['returncode']==0 and re.fullmatch(r'DIAGNOSTICS_STORAGE_PASS \d+ checks; REAL_TEMP_ROOT_FAKE_NOTIFICATION_NOT_DEVICE\n',run['stdout']),run
   results.append(dict(name=name,compile=built,run=run));print(json.dumps(results[-1]),flush=True)
 assert all(hashlib.sha256((S/n).read_bytes()).hexdigest()==h for n,h in inputs.items()),'source changed'
 print(json.dumps(dict(status='STORAGE_NATIVE_PASS' if args.native else 'STORAGE_INPUTS_PREPARED_ONLY',inputs=inputs,results=results,mutants=len(MUTANTS),Apple=int(args.native),device=0),indent=2));return 0
if __name__=='__main__':sys.exit(main())
