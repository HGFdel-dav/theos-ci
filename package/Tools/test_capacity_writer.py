#!/usr/bin/env python3
"""Production writer extraction; bounded C host execution, external IO substituted."""
from pathlib import Path
import hashlib,json,subprocess,tempfile,sys
S=Path(__file__).resolve().parents[1]
def main():
 t=(S/'Sources/STKernel.m').read_text();start='STCapDispatch STKernelIncreaseSwapConfig(';end='BOOL STKernelWrite32('
 assert t.count(start)==t.count(end)==1
 code=t[t.index(start):t.index(end)]
 assert 'result.result=write32(current.configAddress,files);' in code
 variants=[('upper-bound','||files>32','', 'upper-bound'),
 ('external-change','current.configRaw!=expected->configRaw||','', 'current-config-changed'),
 ('permission','!STPolicyCapacityIncreaseAllowed(files)','(!STPolicyCapacityIncreaseAllowed(files)&&files!=8)','initial-permission'),
 ('lost-attempt','result.submitted=true;','result.submitted=false;','one-exact-write'),
 ('wrong-payload','write32(current.configAddress,files)','write32(current.configAddress,files+1)','one-exact-write')]
 rows=[]
 with tempfile.TemporaryDirectory(prefix='swaptune-capacity-writer-') as tmp:
  d=Path(tmp)
  for name,body,opt,label in [('good-O0',code,'-O0',None),('good-O2',code,'-O2',None)]+[(n,code.replace(a,b),'-O2',label) for n,a,b,label in variants]:
   print('WRITER_STAGE '+name,file=sys.stderr,flush=True);(d/'CapacityWriter.inc').write_text(body);exe=d/name
   p=subprocess.run(['cc','-std=c11','-Wall','-Wextra','-Werror',opt,'-I'+str(S/'Sources'),'-I'+str(d),str(S/'Tools/test_capacity_writer.c'),'-o',str(exe)],capture_output=True,text=True,timeout=120)
   assert p.returncode==0,(name,'compile',p.stderr)
   r=subprocess.run([str(exe)],capture_output=True,text=True,timeout=30)
   assert r.returncode==(73 if label else 0),(name,r.returncode,r.stdout,r.stderr)
   if label:assert r.stderr=='CAP_WRITER_FAIL '+label+'\n',(name,r.stderr)
   rows.append(dict(variant=name,exit=r.returncode,stdout=r.stdout,stderr=r.stderr))
 print(json.dumps(dict(mode='VERBATIM_NARROW_WRITER_FAKE_IO',extracted_sha256=hashlib.sha256(code.encode()).hexdigest(),results=rows,Apple=0,device=0),indent=2))
if __name__=='__main__':main()
