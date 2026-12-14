#!/usr/bin/env python3
"""Production C and its fixtures only. No iOS code generation or fake UIKit."""
from pathlib import Path
import hashlib,json,os,platform,resource,subprocess,sys,tempfile
root=Path(__file__).resolve().parents[1];out=Path(sys.argv[1]);out.mkdir(parents=True,exist_ok=True)
resource.setrlimit(resource.RLIMIT_CORE,(0,0))
cc=os.environ.get('CC','cc');src=root/'Sources';rows=[]
units={n:src/('LocalSystemKeyboardUnifier'+n+'.c')for n in ['Gesture','Plane','Rime']}
mutants={
 'forward_jitter':('Gesture','local_systemkeyboardunifier_waitForHold(t,now,now_ms))return LKU_DEFER;','local_systemkeyboardunifier_waitForHold(t,now,now_ms))return LKU_FORWARD;','move'),
 'unbounded_wait':('Gesture','now_ms-t->start_ms>LKU_MOVE_GRACE_MS','now_ms-t->start_ms>100000','move'),
 'no_custom_route':('Gesture','return LKU_DEFER;\n }\n local_systemkeyboardunifier_giveToNative(t);','return LKU_FORWARD;\n }\n local_systemkeyboardunifier_giveToNative(t);','move'),
 'hold_owns_stale':('Gesture','!local_systemkeyboardunifier_sameContext(t->context,now))return false;','!now.session_epoch)return false;','move'),
 'double_native_hold':('Gesture','return nativeCallback;','return nativeCallback||t->owner==1;','move'),
 'partial_plane':('Plane','p->mask!=LKU_LETTERS_MASK','p->mask==0','plane'),
 'ignore_replaced_key':('Plane','if(sameObject&&old.x==r.x','if((sameObject||!sameObject)&&old.x==r.x','plane'),
 'wrong_hints':('Plane','local_systemkeyboardunifier_actionForKey(s,k,LKU_UP)==LKU_SYMBOL','s->symbols_enabled','plane'),
 'weight_as_reading':('Rime','if(weightOnly)w=second;','if(false)w=second;','rime'),
 'accept_truncated':('Rime','if(n||!data||!stats->rows)','if(!data||!stats->rows)','rime'),
 'ignore_cancel':('Rime','if(!sink(context,&row))return LKU_RIME_CANCEL;','if(!sink(context,&row)){}','rime')}
inputs={p.relative_to(root).as_posix():hashlib.sha256(p.read_bytes()).hexdigest()for p in [*units.values(),*[src/('LocalSystemKeyboardUnifier'+n+'.h')for n in units],*[root/'tests'/(n+'_native.c')for n in ['move','plane','rime']]]}
def call(argv,log,limit):
 r=subprocess.run(argv,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=limit)
 (out/log).write_bytes(r.stdout);return r
with tempfile.TemporaryDirectory(prefix='lku-next-')as td:
 td=Path(td)
 def run(fixture,opt,tag='production',mutation=None):
  paths=[units['Rime']]if fixture=='rime'else[units['Gesture']]+([units['Plane']]if fixture=='plane'else[])
  if mutation:
   unit,a,b,_=mutants[mutation];p=units[unit];text=p.read_text();assert text.count(a)==1,mutation
   p2=td/(mutation+'.c');p2.write_text(text.replace(a,b,1));paths=[p2 if v==p else v for v in paths]
  argv=[cc,'-std=c11',opt,'-Wall','-Wextra','-Werror','-I'+str(src),*map(str,paths),str(root/'tests'/(fixture+'_native.c')),'-lm','-o',str(td/'test')]
  r=call(argv,tag+opt+'.compile.log',60);assert r.returncode==0,(tag,r.stdout[-1200:])
  r=call([str(td/'test')],tag+opt+'.log',15)
  ok=(r.returncode==0)if not mutation else(r.returncode!=0)
  rows.append({'fixture':fixture,'tag':tag,'optimization':opt,'compiled':True,'exit':r.returncode,'expected':ok})
  assert ok,(fixture,tag,opt,r.stdout[-1200:])
 for opt in ['-O0','-O2']:
  for fixture in ['move','plane','rime']:run(fixture,opt,fixture)
  for name,(_,a,b,fixture)in mutants.items():run(fixture,opt,name,name)
report={'scope':platform.system()+' host production C only; not UIKit/iOS','compiler':cc,'inputs':inputs,'rows':rows}
(out/'RESULT.json').write_text(json.dumps(report,indent=2)+'\n')
print('PASS move24/plane12/rime14 groups O0/O2; eleven compiled bad variants rejected at each optimization')
