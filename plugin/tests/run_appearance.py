#!/usr/bin/env python3
from pathlib import Path
import hashlib,json,os,platform,resource,subprocess,sys,tempfile
root=Path(__file__).resolve().parents[1];src=root/'Sources/LocalSystemKeyboardUnifierAppearanceCore.c';fixture=root/'tests/appearance_native.c';header=src.with_suffix('.h');out=Path(sys.argv[1]);out.mkdir(parents=True,exist_ok=True)
resource.setrlimit(resource.RLIMIT_CORE,(0,0));cc=os.environ.get('CC','cc');text=src.read_text()
mutants={
 'stale_owner':('if(!s->owned||current!=s->last){s->owned=false;s->last=0;}','if(!s->owned)s->last=0;'),
 'scope_leak':('if(!master||!scope)','if(!master&&!scope)'),
 'invert_mode':('return dark?','return !dark?'),
 'wrong_default':('#1C1C1E','#F2F2F7'),
 'alpha_lost':('values[i]=(a*16+b)/255.0;','values[i]=i==3?1.0:(a*16+b)/255.0;'),
 'capture_own_color':('if(!s->owned||current!=s->last)s->native=current;','s->native=current;'),
 'overwrite_other_plugin':('s->owned&&current==s->last&&current!=s->native','s->owned&&current!=s->native'),
 'no_restore':('return restore?LKU_STYLE_RESTORE:LKU_STYLE_NONE;','return restore?LKU_STYLE_NONE:LKU_STYLE_NONE;'),
 'claim_native_value':('if(current==wanted){','if(current==wanted && enabled!=true){'),
 'unbounded_pattern':('pw*ph>LKU_STYLE_PATTERN_PIXELS','pw*ph>1048576.0'),
 'ignore_text_offset':('(t.x-b.x)/b.width','t.x/b.width'),
 'bad_budget':('if(wanted>LKU_STYLE_CACHE_PIXELS-kept)return false;','if(wanted>SIZE_MAX-kept)return false;'),
 'ignore_echo_owner':('s&&s->owned&&s->last==incoming','s&&s->last==incoming'),
 'reject_other_key':('for(size_t i=0;i<s->count;i++)if(s->keys[i]==key)return false;','for(size_t i=0;i<s->count;i++)if(s->keys[i]||key)return false;'),
 'pop_wrong_key':('s->keys[s->count-1]!=key','(s->keys[s->count-1]!=key&&key==0)'),
 'ignore_actual_copy':('planned->last=actual;','planned->last=planned->last;'),
 'claim_failed_write':('if(matches){','if(matches||actual!=0){')}
rows=[]
with tempfile.TemporaryDirectory(prefix='lku-style-')as td:
 td=Path(td)
 for opt in ['-O0','-O2']:
  for tag in ['production',*mutants]:
   code=text
   if tag!='production':
    a,b=mutants[tag];assert text.count(a)==1,tag;code=text.replace(a,b,1)
   c=td/(tag+'.c');c.write_text(code);exe=td/'test'
   command=[cc,'-std=c11',opt,'-Wall','-Wextra','-Werror','-I'+str(header.parent),str(c),str(fixture),'-lm','-o',str(exe)]
   build=subprocess.run(command,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=60);(out/(tag+opt+'.compile.log')).write_bytes(build.stdout)
   assert build.returncode==0,(tag,build.stdout[-1200:])
   run=subprocess.run([str(exe)],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=15);(out/(tag+opt+'.log')).write_bytes(run.stdout)
   ok=(run.returncode==0 and b'PASS appearance core 46 groups;' in run.stdout) if tag=='production' else (run.returncode==-6 and b'assert' in run.stdout.lower())
   rows.append({'tag':tag,'optimization':opt,'compiled':True,'exit':run.returncode,'expected':ok});assert ok,(tag,opt,run.stdout[-1000:])
report={'scope':platform.system()+' production C appearance policy only; UIKit/actual color effect NOT_TESTED','compiler':cc,'inputs':{str(p.relative_to(root)):hashlib.sha256(p.read_bytes()).hexdigest()for p in [src,header,fixture]},'results':rows}
(out/'RESULT.json').write_text(json.dumps(report,indent=2)+'\n');print('PASS appearance46 groups O0/O2 and seventeen compiled behavior bad variants per optimization')
