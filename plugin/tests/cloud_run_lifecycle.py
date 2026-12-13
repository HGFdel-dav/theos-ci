from pathlib import Path
import subprocess,tempfile,hashlib,json,sys
root=Path(__file__).resolve().parents[1]
out=Path(sys.argv[1]);out.mkdir(parents=True,exist_ok=True)
src=root/'Sources/LocalSystemKeyboardUnifierCloudLifecycle.c'
fixture=root/'tests/cloud_lifecycle.c';text=src.read_text()
mutants={
 'ignore_session':('a->session==b->session','a->session!=0'),
 'ignore_composition':('a->composition==b->composition','a->composition!=0'),
 'ignore_settings':('a->settings==b->settings','a->settings!=0'),
 'ignore_provider':('a->provider==b->provider','a->provider!=0'),
 'allow_secure':('c->secureKnown&&!c->secure','c->secureKnown'),
 'allow_unknown_secure':('c->secureKnown&&!c->secure','!c->secure'),
 'ignore_query':('strcmp(s->query,q)==0','q[0]!=0'),
 'ignore_token':('token==s->pending','token!=0'),
 'no_invalidation':('s->active=false;s->pending=0;','s->active=s->active;'),
 'repeat_delivery':('local_systemkeyboardunifier_cloudInvalidate(s);return accepted;','return accepted;')}
rows=[]
with tempfile.TemporaryDirectory(prefix='lku-cloud-lifecycle-') as td:
 td=Path(td)
 for opt in ['-O0','-O2']:
  for name in ['production',*mutants]:
   content=text
   if name in mutants:
    a,b=mutants[name];assert content.count(a)==1,name;content=content.replace(a,b)
   source=td/(name+'.c');source.write_text(content);exe=td/(name+opt)
   compile=subprocess.run(['cc','-std=c11','-Wall','-Wextra','-Werror',opt,'-I'+str(root/'Sources'),str(source),str(fixture),'-o',str(exe)],capture_output=True,timeout=60)
   (out/(name+opt+'.compile.log')).write_bytes(compile.stdout+compile.stderr)
   assert compile.returncode==0,(name,compile.stderr.decode())
   result=subprocess.run([str(exe)],capture_output=True,timeout=15)
   (out/(name+opt+'.log')).write_bytes(result.stdout+result.stderr)
   passed=(result.returncode==0) if name=='production' else (result.returncode!=0)
   rows.append(dict(name=name,optimization=opt,compile=compile.returncode,run=result.returncode,expected=passed))
   assert passed,name
report={'scope':'host C production lifecycle; no network or Foundation runtime','sha256':{str(p.relative_to(root)):hashlib.sha256(p.read_bytes()).hexdigest() for p in [src,fixture,root/'Sources/LocalSystemKeyboardUnifierCloudLifecycle.h']},'results':rows}
(out/'RESULT.json').write_text(json.dumps(report,indent=2))
print('PASS lifecycle 37 groups at O0/O2; 10 compiled negative variants rejected at each optimization')
