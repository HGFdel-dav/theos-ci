from pathlib import Path
import os,hashlib,json,resource,sys,subprocess,tempfile
r=Path(__file__).resolve().parents[1];s=r/'Sources';name='LocalSystemKeyboardUnifier';a=s/(name+'Release.c');b=s/(name+'Gesture.c');f=r/'tests/release_native.c';m=r/'Resources/us-qwerty-keymap.json';out=Path(sys.argv[1]);out.mkdir(parents=True,exist_ok=True)
resource.setrlimit(resource.RLIMIT_CORE,(0,0));rows=[]
changes={'wrongGesture':('gesture!=saved.gesture','gesture==0'),'wrongKey':('key!=saved.keyIdentity','key==0'),'flagsTruncated':('||flags||','||(unsigned int)flags||'),'forceTap':('&&feedback&&','&&(feedback||t->key>=0)&&'),'longPressTap':('t->direction<0&&\n         now-t->start_ms<t->snapshot.hold_ms','t->direction<=LKU_HOLD&&\n         now-t->start_ms<=t->snapshot.hold_ms'),'movementTap':('<=t->snapshot.tap_slop*t->snapshot.tap_slop','<=10000'),'otherLetter':("letter!='A'+(unsigned)saved.index","letter==0"),'nativeOwner':('t->owner==2','t->owner!=0')}
changes['twice']=('local_systemkeyboardunifier_releaseClose(r);\n if(!live','(void)r;\n if(!live')
changes['lostFocus']=('!live||flags','(!live&&gesture==0)||flags')
changes['noPassiveFeedback']=('return LKU_FORWARD;\n return local_systemkeyboardunifier_routeMove','return local_systemkeyboardunifier_routeMove(t,now,r,x,y,ms);\n return local_systemkeyboardunifier_routeMove')
changes['swallowNativeDrag']=('return LKU_FORWARD;\n return local_systemkeyboardunifier_routeMove','return LKU_DEFER;\n return local_systemkeyboardunifier_routeMove')
changes['passiveOwnsNative']=('return LKU_FORWARD;\n return local_systemkeyboardunifier_routeMove','return (t->owner=1,LKU_FORWARD);\n return local_systemkeyboardunifier_routeMove')
changes['gestureBecomesPassive']=('!t->snapshot.symbols_enabled&&!t->snapshot.optional_enabled&&!t->snapshot.dismiss_down','t->snapshot.enabled')
with tempfile.TemporaryDirectory() as d:
 t=Path(d);exe=t/'test';variant=t/'variant.c'
 for opt in ['-O0','-O2']:
  compiler=os.environ.get('CC','cc');common=['-std=c11','-Wall','-Wextra','-Werror',opt,'-I'+str(s)]
  objects=[]
  for source in [b,f]:
   obj=t/(source.stem+'.o');built=subprocess.run([compiler,*common,'-c',str(source),'-o',str(obj)],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=180)
   (out/(source.stem+opt+'.compile.log')).write_bytes(built.stdout);assert built.returncode==0,(source,built.stdout[-1000:]);objects.append(obj)
  for tag in ['production',*changes]:
   code=a.read_text()
   if tag in changes:
    old,new=changes[tag];assert code.count(old)==1,tag;code=code.replace(old,new)
   variant.write_text(code)
   build=subprocess.run([compiler,*common,str(variant),*map(str,objects),'-lm','-o',str(exe)],capture_output=True,timeout=100)
   (out/(tag+opt+'.compile.log')).write_bytes(build.stdout+build.stderr)
   assert not build.returncode,(tag,build.stderr[-900:]);run=subprocess.run([exe],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=20);(out/(tag+opt+'.log')).write_bytes(run.stdout)
   if tag=='production':
    lines=run.stdout.decode().splitlines();assert run.returncode==0 and len(lines)==27 and lines[-1].startswith('PASS release 63 groups'),lines
    assert dict(line.split(':',1) for line in lines[:26])==json.loads(m.read_text())
   else:assert run.returncode==-6 and b'assert' in run.stdout.lower(),(tag,run.returncode)
   rows.append(dict(tag=tag,optimization=opt,compiled=True,exit=run.returncode,expected=True))
inputs={str(x.relative_to(r)):hashlib.sha256(x.read_bytes()).hexdigest() for x in (a,a.with_suffix('.h'),b,b.with_suffix('.h'),f,m)}
(out/'RESULT.json').write_text(json.dumps(dict(scope='C release policy, no UIKit',inputs=inputs,results=rows),indent=2)+'\n');print('PASS release 63 groups incl 26 key mappings; 14 compiled bad variants rejected at O0/O2')
