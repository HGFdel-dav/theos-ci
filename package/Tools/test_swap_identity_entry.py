#!/usr/bin/env python3
"""Verbatim production adapter + previews as host C, no Objective-C runtime execution."""
from pathlib import Path
import hashlib,json,subprocess,tempfile,sys
S=Path(__file__).resolve().parents[1]
def extract(text,start,end):
 assert text.count(start)==text.count(end)==1,(start,end)
 return text[text.index(start):text.index(end)]
def main():
 text=(S/'Sources/STLocate.m').read_text()
 code=extract(text,'static bool STLocIdentityRead(','// Prints every (config, files) candidate near the triple')
 header=(S/'Sources/STKernel.h').read_text();constants=extract(header,'typedef struct {','/// Loads the bootstrap')
 entry=extract(text,'int STLocateSwapRun(void) {','int STLocateRun(void) {')
 assert entry.index('STLocObserveIdentity')<entry.index('STLocSwapDerivedFiles')
 assert 'if(identity==STSICanceled||identity==STSIReadFailed||identity==STSIChanged||identity==STSIValues||identity==STSITarget||identity==STSIBase)return 2;' in entry
 assert 'STSIState state=STSIObserve(true,constants.staticBase,constants.kernelBase,constants.slide,&ops,observation);' in code
 assert 'return state;' in code and 'STKernelReadBufferDetailed(a,p,n,&primitiveResult)' in code
 assert 'no write' in code and 'STKernelWrite' not in code
 assert code.count('if(!dryRun) {')==3
 variants=[('skip-target','if(!STPolicyTargetSupported(NULL)){','if(false&&!STPolicyTargetSupported(NULL)){','entry-target-gate'),
 ('skip-decrease','if(files<observation.configRaw||files<observation.active)','if(false&&(files<observation.configRaw||files<observation.active))','entry-decrease-not-undo'),
 ('permit-nondry','if(!dryRun) {','if(false&&!dryRun) {','entry-nondry-no-read'),
 ('lose-read-code','STLocalCapKindPrimitiveReadResult,primitiveResult','STLocalCapKindPrimitiveReadResult,0','entry-read-diagnostic'),
 ('lose-load-code','if(issue)*issue=loadIssue;','if(issue)*issue=(STLocalCapIssue){0};','entry-load-diagnostic')]
 for name,old,new,label in variants:
  assert old in code and old!=new,(name,'missing mutation anchor')
 rows=[]
 with tempfile.TemporaryDirectory(prefix='swaptune-identity-entry-') as tmp:
  d=Path(tmp);(d/'KernelConstants.inc').write_text(constants)
  for name,body,opt,label in [('good-O0',code,'-O0',None),('good-O2',code,'-O2',None)]+[(n,code.replace(o,r),'-O2',label) for n,o,r,label in variants]:
   print('ENTRY_STAGE '+name,file=sys.stderr,flush=True);(d/'IdentityEntry.inc').write_text(body);binary=d/name
   p=subprocess.run(['cc','-std=c11','-Wall','-Wextra','-Werror',opt,'-I'+str(d),'-I'+str(S/'Sources'),str(S/'Tools/test_swap_identity_entry.c'),'-o',str(binary)],capture_output=True,text=True,timeout=120)
   assert p.returncode==0,(name,'compile',p.stdout,p.stderr)
   r=subprocess.run([str(binary),str(S/'Tools/fixtures/19f77-header.bin'),str(S/'Tools/fixtures/19f77-code.bin')],capture_output=True,text=True,timeout=30)
   assert r.returncode==(71 if label else 0),(name,'run',r.returncode,r.stdout,r.stderr)
   if label:assert r.stderr=='IDENTITY_FAIL '+label+'\n',(name,r.stderr)
   rows.append(dict(variant=name,exit=r.returncode,stdout=r.stdout,stderr=r.stderr))
 print(json.dumps(dict(mode='VERBATIM_PRODUCTION_ADAPTER_PREVIEW_SUBSTITUTED_IO_LOGS',extracted_sha256=hashlib.sha256(code.encode()).hexdigest(),results=rows,ObjC_runtime_executed=0,Apple_executed=0,device_access=0),indent=2))
if __name__=='__main__':main()
