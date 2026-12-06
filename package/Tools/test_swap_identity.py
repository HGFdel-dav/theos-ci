#!/usr/bin/env python3
"""Real production read core, substituted I/O, independent official data fixtures."""
from pathlib import Path
import hashlib,json,subprocess,tempfile,sys
S=Path(__file__).resolve().parents[1]
def main():
 core=(S/'Sources/STSwapIdentityCore.h').read_text();reference=(S/'Sources/STSwapIdentity19F77.h').read_text();loc=(S/'Sources/STLocate.m').read_text()
 assert loc.count('swap mutation unavailable: candidate identity and live-file ownership unverified on 19F77; no write')==3
 assert 'STSIState state=STSIObserve(true,constants.staticBase,constants.kernelBase,constants.slide,&ops,observation);' in loc
 assert 'STPolicyTargetSupported(NULL)' in loc and 'STKernelReadBufferDetailed(a,p,n,&primitiveResult)' in loc
 assert 'STSIReadFailed||identity==STSIChanged' in loc
 assert 'STSIObserve' not in (S/'Sources/STRuntime.m').read_text()
 fixtures=[S/'Tools/fixtures/19f77-header.bin',S/'Tools/fixtures/19f77-code.bin']
 variants=[
  ('skip-uuid','memcmp(p+8,STSI_UUID,16)','(memcmp(p+8,STSI_UUID,16)&&false)','uuid-mismatch'),
  ('skip-code','if(memcmp(buffer,code->bytes+done,n))','if(false&&memcmp(buffer,code->bytes+done,n))','code-mismatch'),
  ('skip-recheck','if(memcmp(pairs[0],pairs[1],8)||memcmp(thresholds[0],thresholds[1],32))','if(false&&(memcmp(pairs[0],pairs[1],8)||memcmp(thresholds[0],thresholds[1],32)))','count-changed'),
  ('skip-cancel','if(ops->canceled(ops->context))return STSICanceled;','if(false&&ops->canceled(ops->context))return STSICanceled;','cancel-stop'),
  ('unconditional-old-ratio','(uint32_t)(maxSegments*17u)/10u','value.initialHiwater*34/10','initial-floor-at-correct-stage'),
  ('double-scale-regression','maxSegments*17u','maxSegments*34u','initial-ratios-official'),
  ('fake-zero','value.active=STSIU32(pairs[1]+4);','value.active=0;','independent-live-count'),
  ('double-slide','value.activeAddress=STSI_ACTIVE+slide;','value.activeAddress=STSI_ACTIVE+slide+slide;','slide-once'),
 ]
 for name,old,new,label in variants:assert old in core,name
 rows=[]
 with tempfile.TemporaryDirectory(prefix='swaptune-identity-') as tmp:
  d=Path(tmp);(d/'STSwapIdentity19F77.h').write_text(reference)
  for name,body,opt,label in [('good-O0',core,'-O0',None),('good-O2',core,'-O2',None)]+[(n,core.replace(o,r),'-O2',label) for n,o,r,label in variants]:
   print('IDENTITY_STAGE '+name, file=sys.stderr,flush=True)
   (d/'STSwapIdentityCore.h').write_text(body);binary=d/name
   p=subprocess.run(['cc','-std=c11','-Wall','-Wextra','-Werror',opt,'-I'+str(d),str(S/'Tools/test_swap_identity.c'),'-o',str(binary)],capture_output=True,text=True,timeout=120)
   assert p.returncode==0,(name,'compile',p.stdout,p.stderr)
   r=subprocess.run([str(binary),*[str(x) for x in fixtures]],capture_output=True,text=True,timeout=30)
   assert r.returncode==(71 if label else 0),(name,'run',r.returncode,r.stdout,r.stderr)
   if label:assert r.stderr=='IDENTITY_FAIL '+label+'\n',(name,r.stderr,label)
   rows.append(dict(variant=name,exit=r.returncode,stdout=r.stdout,stderr=r.stderr))
 print(json.dumps(dict(mode='PRODUCTION_READ_CORE_WITH_FAKE_IO',source_sha256=hashlib.sha256(core.encode()).hexdigest(),reference_sha256=hashlib.sha256(reference.encode()).hexdigest(),fixtures={p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in fixtures},results=rows,Apple_executed=0,device_access=0,writes_enabled=False),indent=2))
if __name__=='__main__':main()
