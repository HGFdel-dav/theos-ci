from pathlib import Path
import subprocess,tempfile,json,sys,hashlib
root=Path(__file__).resolve().parents[1];out=Path(sys.argv[1]);out.mkdir(parents=True,exist_ok=True)
source=root/'Sources/LocalSystemKeyboardUnifierCloudCore.c';fixture=root/'tests/cloud_native.c';text=source.read_text()
mutants={
 'no_cancel':('g->active=false;g->pending=0;','g->active=g->active;'),
 'accept_old':('||token!=g->pending',''),
 'wrong_request_checksum':('sum^=out[i]','sum=(uint8_t)(sum+out[i])'),
 'no_field_binding':('field==g->field&&',''),
 'ignore_count':('count<1||count>32||',''),
 'allow_odd_payload':('||(n&1)','')}
# Avoid unused-variable warnings masking behavioral rejection: keep compiled mutated references.
mutants['no_field_binding']=('field==g->field&&','(field!=0)&&')
mutants['ignore_count']=('count<1||count>32||','count>999||')
results=[]
with tempfile.TemporaryDirectory(prefix='lku-cloud-',dir='/tmp') as td:
 td=Path(td)
 for opt in ['-O0','-O2']:
  for name in ['production',*mutants]:
   s=text
   if name in mutants:
    a,b=mutants[name];assert text.count(a)==1,name;s=text.replace(a,b,1)
   c=td/(name+'.c');c.write_text(s);exe=td/(name+opt)
   r=subprocess.run(['cc','-std=c11',opt,'-Wall','-Wextra','-Werror','-I'+str(root/'Sources'),str(c),str(fixture),'-o',str(exe)],capture_output=True,timeout=60)
   (out/(name+opt+'.compile.log')).write_bytes(r.stdout+r.stderr)
   assert r.returncode==0,(name,r.stderr.decode())
   run=subprocess.run([str(exe)],capture_output=True,timeout=15)
   (out/(name+opt+'.log')).write_bytes(run.stdout+run.stderr)
   ok=run.returncode==0 if name=='production' else run.returncode!=0
   results.append({'case':name,'optimization':opt,'compile':r.returncode,'run':run.returncode,'expected_result':ok})
   if not ok:raise SystemExit('Unexpected '+name)
(out/'RESULT.json').write_text(json.dumps({'source_sha256':hashlib.sha256(source.read_bytes()).hexdigest(),'fixture_sha256':hashlib.sha256(fixture.read_bytes()).hexdigest(),'scope':'offline protocol and token lifecycle; no networking','results':results},indent=2))
print('PASS cloud core 20 groups O0/O2; six compiled bad variants rejected each')
