#!/usr/bin/env python3
"""Portable C helper checks; never Apple or device validation."""
from pathlib import Path
import shutil,subprocess,tempfile,hashlib,json
S=Path(__file__).resolve().parents[1];cc=shutil.which('cc') or shutil.which('clang')
if not cc: raise SystemExit('host C compiler required')
with tempfile.TemporaryDirectory(prefix='st-repair-core-') as tmp:
    d=Path(tmp)
    for opt in ('-O0','-O2'):
        exe=d/opt[1:]
        subprocess.run([cc,'-std=c11','-Wall','-Wextra','-Werror',opt,'-I'+str(S/'Sources'),str(S/'Tools/test_local_repair_core.c'),'-o',str(exe)],check=True,timeout=120)
        subprocess.run([str(exe)],check=True,timeout=30)
    source=(S/'Sources/STKernel.m').read_text();start='BOOL STKernelReadBufferDetailed(';end='BOOL STKernelReadBuffer('
    assert source.count(start)==source.count(end)==1
    adapter=source[source.index(start):source.index(end)]
    variants=[('raw-error','*primitiveResult=result','*primitiveResult=0','raw-error-preserved'),
              ('cross-page','4096-(size_t)((address+done)&4095)','4096','page-boundary')]
    for name,body,label in [('good',adapter,None)]+[(n,adapter.replace(a,b,1),label) for n,a,b,label in variants]:
        for n,a,b,tag in variants:assert adapter.count(a)==1,n
        (d/'KernelReadDetailed.inc').write_text(body)
        for opt in ('-O0','-O2') if label is None else ('-O2',):
            exe=d/(name+opt)
            subprocess.run([cc,'-std=c11','-Wall','-Wextra','-Werror',opt,'-I'+str(d),str(S/'Tools/test_local_repair_read.c'),'-o',str(exe)],check=True,timeout=120)
            r=subprocess.run([str(exe)],capture_output=True,text=True,timeout=30)
            assert r.returncode==(74 if label else 0),(name,r.returncode,r.stdout,r.stderr)
            assert r.stderr==('READ_DIAG_FAIL '+label+'\n' if label else ''),(name,r.stderr)
            print(name,opt,r.stdout.strip() if not label else 'rejected exact '+label,flush=True)
    print(json.dumps({'adapter_sha256':hashlib.sha256(adapter.encode()).hexdigest(),'mutants_rejected':2,'Apple':0,'device':0}))
print('PASS local repair helpers/read adapter O0/O2; synthetic only, NOT iOS')
