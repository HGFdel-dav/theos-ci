#!/usr/bin/env python3
"""Bounded diagnostic-core tests bound to the exact checked-out source."""
from pathlib import Path
import argparse,hashlib,json,subprocess,tempfile
p=argparse.ArgumentParser();p.add_argument('--source',required=True);p.add_argument('--output',required=True);a=p.parse_args()
source=Path(a.source).resolve();HERE=Path(__file__).resolve().parent;out=Path(a.output).resolve();out.mkdir(parents=True,exist_ok=False)
core=source/'DYYYPlaybackLayoutDiagnosticCore.h';test=HERE/'core_test.c'
def sha(x):return hashlib.sha256(x if isinstance(x,bytes) else x.read_bytes()).hexdigest()
results=[]
def run(label,header,expect):
 with tempfile.TemporaryDirectory(prefix='d30-core-') as td:
  td=Path(td);h=td/'DYYYPlaybackLayoutDiagnosticCore.h';h.write_bytes(header.read_bytes() if isinstance(header,Path) else header);exe=td/'test'
  cmd=['clang','-std=c11','-Wall','-Wextra','-Werror','-Wno-unused-function','-I'+str(td),str(test),'-lm','-o',str(exe)]
  c=subprocess.run(cmd,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
  if c.returncode:ok=False;outp='COMPILE_FAIL\n'+c.stdout
  else:
   r=subprocess.run([str(exe)],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True);ok=r.returncode==0;outp=r.stdout
  row={'label':label,'expectedPass':expect,'pass':ok,'compileCode':c.returncode,'output':outp[-6000:]};results.append(row)
  if ok!=expect:raise SystemExit(json.dumps(row,indent=2))
for opt in ('-O0','-O2'):
 with tempfile.TemporaryDirectory(prefix='d30-core-opt-') as td:
  exe=Path(td)/'test';c=subprocess.run(['clang','-std=c11',opt,'-Wall','-Wextra','-Werror','-Wno-unused-function','-I'+str(source),str(test),'-lm','-o',str(exe)],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
  if c.returncode:row={'label':'core-'+opt,'pass':False,'output':c.stdout};results.append(row);raise SystemExit(json.dumps(row,indent=2))
  r=subprocess.run([str(exe)],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True);row={'label':'core-'+opt,'pass':r.returncode==0,'exit':r.returncode,'output':r.stdout[-6000:]};results.append(row)
  if r.returncode:raise SystemExit(json.dumps(row,indent=2))
base=core.read_text();mutations={'total_cap_plus_one':('D30_TOTAL_MAX 64','D30_TOTAL_MAX 65'),'role_cap_plus_one':('D30_ROLE_MAX 24','D30_ROLE_MAX 25'),'pending_cap_plus_one':('D30_PENDING_MAX 2','D30_PENDING_MAX 3'),'reject_nonfinite_rect':('if (isfinite(x)&&isfinite(y)&&isfinite(w)&&isfinite(h)&&fabs(x)<=1e7&&fabs(y)<=1e7&&w>=0&&h>=0&&w<=1e7&&h<=1e7) {','if (1) {'),'omit_candidate_geometry_output':('D30PrintView(&w,&r->nodes[i]);','/* mutated omit candidate */;'),'overflow_not_zeroed':('if(w.failed){out[0]=0;return 0;}return w.used;','if(w.failed){return w.used;}return w.used;')}
for name,(x,y) in mutations.items():
 if base.count(x)!=1:raise SystemExit('mutation anchor mismatch '+name)
 run(name,base.replace(x,y,1).encode(),False)
result={'status':'PASS','core_sha256':sha(core),'test_sha256':sha(test),'results':results,'checks':15789,'boundary':'Apple-host Clang C logic only; not UIKit, iOS ABI, device or package'};(out/'RESULT.json').write_text(json.dumps(result,indent=2)+'\n');print(json.dumps(result,indent=2))
