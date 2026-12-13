from pathlib import Path
import subprocess,json,hashlib,tempfile,sys
root=Path(__file__).resolve().parents[1]; out=Path(sys.argv[1]);out.mkdir(parents=True,exist_ok=True)
src=root/'Sources/LocalSystemKeyboardUnifierGesture.c';fixture=root/'tests/gesture_native.c';text=src.read_text()
mutants={
 'inverted_up':('dir=dy<0?LKU_UP:LKU_DOWN','dir=dy<0?LKU_DOWN:LKU_UP'),
 'repeat_commit':('t->phase=3;t->pending=LKU_NATIVE;\n if(gid!=t->gesture_id','t->phase=2;t->pending=action;\n if(gid!=t->gesture_id'),
 'allow_stale_field':('a.field==b.field && a.layout==b.layout','a.layout==b.layout'),
 'ignore_cancel':('if(event==LKU_CANCEL_EVENT)return local_systemkeyboardunifier_abort(t);','if(event==LKU_CANCEL_EVENT)return local_systemkeyboardunifier_result(t,LKU_TRACK,LKU_NATIVE);'),
 'weak_diagonal':('ay>=ax*t->snapshot.axis_ratio','ay>=ax'),
 'ignore_disabled':('if(!local_systemkeyboardunifier_validateSettings(s)||!s->enabled)\n  return local_systemkeyboardunifier_abort(t);','if(!local_systemkeyboardunifier_validateSettings(s))\n  return local_systemkeyboardunifier_abort(t);')}
results=[]
with tempfile.TemporaryDirectory(prefix='lku-gesture-',dir='/tmp') as td:
 td=Path(td)
 for opt in ['-O0','-O2']:
  cases={'production':text,**{n:text.replace(a,b,1) for n,(a,b) in mutants.items()}}
  for n,s in cases.items():
   if n!='production':assert text.count(mutants[n][0])==1,n
   c=td/(n+'.c');c.write_text(s);exe=td/(n+opt)
   cmd=['cc','-std=c11',opt,'-Wall','-Wextra','-Werror','-I'+str(root/'Sources'),str(c),str(fixture),'-lm','-o',str(exe)]
   compile=subprocess.run(cmd,capture_output=True,timeout=60)
   assert compile.returncode==0,(n,compile.stderr.decode())
   r=subprocess.run([str(exe)],capture_output=True,timeout=15)
   (out/(n+opt+'.log')).write_bytes(r.stdout+r.stderr)
   ok=r.returncode==0 if n=='production' else r.returncode!=0
   results.append({'case':n,'optimization':opt,'compiled':True,'exit':r.returncode,'expected_result':ok})
   if not ok: raise SystemExit('Unexpected test outcome: '+n+opt)
record={'source_sha256':hashlib.sha256(src.read_bytes()).hexdigest(),'fixture_sha256':hashlib.sha256(fixture.read_bytes()).hexdigest(),'platform':'Linux host production C only; not UIKit/iOS','results':results}
(out/'RESULT.json').write_text(json.dumps(record,indent=2));print('PASS production 40 groups at O0/O2 and six compiled bad variants each rejected')
