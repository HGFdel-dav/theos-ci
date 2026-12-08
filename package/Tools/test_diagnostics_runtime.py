#!/usr/bin/env python3
"""Separate service+diagnostic Foundation cases, never a replacement for 57/30."""
from pathlib import Path
import argparse,hashlib,json,os,platform,re,resource,signal,subprocess,sys,tempfile
import test_service_runtime as service
import test_diagnostics as core
from test_service_runtime import materialize,render
if not __debug__:
 raise RuntimeError('diagnostic checks require assertions; optimized Python refused')
S=Path(__file__).resolve().parents[1]
MUTANTS=[
 ('skip-end','    STDiagnosticsEnd(diagnostic,diagnosticResult);\n    return diagnosticResult;\n}\nint STRuntimeApply(', '    return diagnosticResult;\n}\nint STRuntimeApply(', 'diag-apply','diag-apply-has-end'),
 ('skip-boot-stage','    STDiagnosticsStep(diagnostic,@"boot");\n','', 'diag-boot','diag-boot-stage'),
 ('diagnostic-controls-return','    return diagnosticResult;\n}\nint STRuntimeApply(', '    if(![STDiagnosticsReadSummary()[@"controlValid"] boolValue])return EX_IOERR;\n    return diagnosticResult;\n}\nint STRuntimeApply(', 'diag-fault-isolation','diag-storage-fault-original-return'),
]

def prepare():
 old=service.source_check();code,_=service.production()
 f=(S/'Tools/test_service_runtime_native.m').read_text();cases=(S/'Tools/test_diagnostic_runtime_cases.inc').read_text()
 assert f.count('#include "STDiagnostics.inc"')==1 and f.count('#include "diagnostic_service_io.inc"')==1
 assert '#import "STDiagnostics.h"' in f and '#include "test_diagnostic_runtime_cases.inc"' in f
 names=re.findall(r'\{"(diag-[a-z-]+)",diag\w+\}',cases)
 assert len(names)==15 and len(set(names))==15
 for name,a,b,case,label in MUTANTS:
  assert code.count(a)==1 and a!=b and case in names and '"'+label+'"' in cases,name
  render(S,service.FIXTURE,'#include "ServiceRuntime.inc"',service.specs(),(a,b))
 seeds=[service.FIXTURE]+[S/'Sources'/name for name,_,_ in service.specs()]
 seeds += [S/'Sources/Prefs/STPrefs.m', S/'Tools/test_prefs_recovery.py']
 seeds += [S/'Tools'/name for name in ('test_diagnostics_runtime.py','test_service_runtime.py','native_context.py','service_test_oracles.py','test_diagnostics.py')]
 inputs=core.project_input_hashes(seeds,generated=('ServiceRuntime.inc',))
 return dict(cases=names,mutants=len(MUTANTS),old_scenarios_prepared=old['scenarios_prepared'],old_mutants_prepared=old['negative_variants_prepared'],inputs=inputs)

def run(cmd,timeout):
 result=subprocess.run([str(x) for x in cmd],capture_output=True,text=True,timeout=timeout)
 print(json.dumps(dict(exit=result.returncode,stdout=result.stdout,stderr=result.stderr)),flush=True);return result

def main():
 parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('--native',action='store_true');args=parser.parse_args()
 if args.native and (platform.system()!='Darwin' or os.environ.get('GITHUB_ACTIONS')!='true'):
  print('DIAGNOSTIC_RUNTIME_NOT_RUN: Darwin+GITHUB_ACTIONS required; Apple=0 device=0');return 2
 report=prepare()
 if args.native:
  resource.setrlimit(resource.RLIMIT_CORE,(0,0))
  with tempfile.TemporaryDirectory(prefix='st-diag-service-') as tmp:
   root=Path(tmp)
   for name,mutation,case,label in [('good',None,None,None)]+[(n,(a,b),c,l) for n,a,b,c,l in MUTANTS]:
    primary=materialize(S,service.FIXTURE,'#include "ServiceRuntime.inc"',service.specs(),root/(name+'-src'),mutation)
    exe=root/name
    print('DIAGNOSTIC_RUNTIME_BUILD '+name,flush=True)
    built=run(['xcrun','--sdk','macosx','clang','-fobjc-arc','-fblocks','-Wall','-Werror=implicit-function-declaration','-Werror=incompatible-pointer-types','-I'+str(S/'Sources'),'-I'+str(primary.parent),'-I'+str(S/'Tools'),primary,'-framework','Foundation','-o',exe],120)
    assert built.returncode==0,('build-failure-not-mutant-pass',name)
    for selected in ([case] if case else report['cases']):
     if case:
      control=run([root/'good',selected],30)
      assert control.returncode==0 and 'DIAGNOSTIC_RUNTIME_CASE_PASS '+selected in control.stdout,('unmodified-control-failed',name)
     result=run([exe,selected],30)
     if label:
      assert result.returncode==-signal.SIGABRT and result.stderr.splitlines().count('SERVICE_RUNTIME_FAIL '+label)==1,(name,'wrong-mutant-rejection')
     else:
      assert result.returncode==0 and 'DIAGNOSTIC_RUNTIME_CASE_PASS '+selected in result.stdout and 'DIAGNOSTIC_RUNTIME_PASS 1 scenario' in result.stdout,selected
 assert all(hashlib.sha256((S/n).read_bytes()).hexdigest()==v for n,v in report['inputs'].items()),'inputs changed'
 print(json.dumps(dict(report,Apple=int(args.native),device=0,status='DIAGNOSTIC_RUNTIME_NATIVE_PASS' if args.native else 'DIAGNOSTIC_RUNTIME_PREPARED_ONLY'),indent=2));return 0
if __name__=='__main__':raise SystemExit(main())
