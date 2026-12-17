#!/usr/bin/env python3
from pathlib import Path
import argparse,hashlib,json,subprocess,tempfile
p=argparse.ArgumentParser();p.add_argument('--source',required=True);p.add_argument('--tests',required=True);p.add_argument('--output',required=True);a=p.parse_args()
source=Path(a.source).resolve();tests=Path(a.tests).resolve();out=Path(a.output).resolve();out.mkdir(parents=True,exist_ok=False)
core=source/'DYYYPlaybackLayoutDiagnosticCore.h';src=tests/'core_test.c';results=[]
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def run(opt,header,expect):
 with tempfile.TemporaryDirectory(prefix='d30-') as td:
  td=Path(td);inc=td/'DYYYPlaybackLayoutDiagnosticCore.h';inc.write_bytes(header.read_bytes() if isinstance(header,Path) else header);exe=td/'test';cmd=['clang','-std=c11',opt,'-Wall','-Wextra','-Werror','-Wno-unused-function','-I'+str(td),str(src),'-lm','-o',str(exe)];c=subprocess.run(cmd,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
  if c.returncode:ok=False;output='COMPILE_FAIL\n'+c.stdout
  else:
   r=subprocess.run([str(exe)],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True);ok=r.returncode==0;output=r.stdout
  rec={'opt':opt,'expectedPass':expect,'pass':ok,'compileCode':c.returncode,'out':output[-5000:]};results.append(rec)
  if ok!=expect:raise SystemExit(json.dumps(rec,indent=2))
for opt in ('-O0','-O2'):run(opt,core,True)
base=core.read_text();mutations={'total_cap_plus_one':('D30_TOTAL_MAX 64','D30_TOTAL_MAX 65'),'role_cap_plus_one':('D30_ROLE_MAX 24','D30_ROLE_MAX 25'),'pending_cap_plus_one':('D30_PENDING_MAX 2','D30_PENDING_MAX 3'),'reject_nonfinite_rect':('if (isfinite(x)&&isfinite(y)&&isfinite(w)&&isfinite(h)&&fabs(x)<=1e7&&fabs(y)<=1e7&&w>=0&&h>=0&&w<=1e7&&h<=1e7) {','if (1) {'),'omit_candidate_geometry_output':('D30PrintView(&w,&r->nodes[i]);','/* mutated omit candidate */;'),'overflow_not_zeroed':('if(w.failed){out[0]=0;return 0;}return w.used;','if(w.failed){return w.used;}return w.used;')}
for name,(x,y) in mutations.items():
 if base.count(x)!=1:raise SystemExit('mutation source mismatch '+name)
 run('-O0',base.replace(x,y,1).encode(),False)
result={'status':'PASS','inputs':{'core_sha256':sha(core),'test_sha256':sha(src)},'results':results,'scope':'Apple-host Clang C tests; no UIKit runtime or device'};(out/'RESULT.json').write_text(json.dumps(result,indent=2)+'\n');print(json.dumps(result,indent=2))
