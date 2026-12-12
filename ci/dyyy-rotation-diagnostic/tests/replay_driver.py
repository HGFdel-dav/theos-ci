#!/usr/bin/env python3
"""GNU libobjc replay of exact trace source; projection only, no UIKit/JSON claim."""
from pathlib import Path
import argparse,datetime,hashlib,json,os,re,resource,subprocess,sys
HERE=Path(__file__).resolve().parent
ROOT=HERE.parents[2]
Q=ROOT.parent
TOK=re.compile(r'//[^\n]*|/\*[\s\S]*?\*/|@?"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\'')
def sha(b):return hashlib.sha256(b).hexdigest()
def imports(s):return re.sub(r'^\s*#\s*import[^\n]*\n','',s,flags=re.M)
def project(s):
    s=imports(s);weak=len(re.findall(r'\b__weak\b',s));s=re.sub(r'\b__weak\b','__unsafe_unretained',s)
    # Exact legacy subscript assignment lowering. No expression/body rewrites.
    rules=[];edits=[]
    pat=re.compile(r'\b([A-Za-z_]\w*)\[(@"(?:\\.|[^"\\])*")\]\s*=\s*(?!=)')
    for m in pat.finditer(s):
        start=m.end();i=start;depth=0
        while i<len(s):
            tok=TOK.match(s,i)
            if tok:i=tok.end();continue
            c=s[i]
            if c in '([{':depth+=1
            elif c in ')]}':depth-=1
            if c==';' and not depth:break
            i+=1
        if i==len(s):raise ValueError('unterminated subscript assignment')
        rhs=s[start:i].strip();new=f'[{m[1]} setObject:({rhs}) forKeyedSubscript:{m[2]}]'
        rules.append({'original':s[m.start():i], 'projected':new})
        edits.append((m.start(),i,new))
    for a,b,v in reversed(edits):s=s[:a]+v+s[b:]
    return s,{'weak_to_unsafe_unretained_count':weak,'subscript_assignments':rules,'imports_removed':True}
def method(s,name):
    m=re.search(r'- \(void\)'+name+r':\([^)]*\)\w+\s*\{',s);assert m,name
    i=m.end();depth=1
    while depth:
        tok=TOK.match(s,i)
        if tok:i=tok.end();continue
        if s[i]=='{':depth+=1
        if s[i]=='}':depth-=1
        i+=1
    return s[m.start():i]
def limits():
    resource.setrlimit(resource.RLIMIT_AS,(512*1024*1024,512*1024*1024))
    resource.setrlimit(resource.RLIMIT_CPU,(45,45))
    resource.setrlimit(resource.RLIMIT_FSIZE,(16*1024*1024,16*1024*1024))
def launch(cmd,timeout):
    try:
        r=subprocess.run(cmd,capture_output=True,text=True,timeout=timeout,preexec_fn=limits)
        return {'exit':r.returncode,'stdout':r.stdout,'stderr':r.stderr}
    except subprocess.TimeoutExpired as e:return {'exit':124,'stdout':str(e.stdout or ''),'stderr':'timeout'}
def main():
    p=argparse.ArgumentParser();p.add_argument('--source',default=str(ROOT/'debs/DYYY'));p.add_argument('--output');p.add_argument('--mutants',action='store_true');a=p.parse_args()
    src=Path(a.source);out=Path(a.output) if a.output else Q/'replay-results'/datetime.datetime.now().strftime('%Y%m%dT%H%M%S')
    out.mkdir(parents=True,exist_ok=False)
    if not sys.platform.startswith('linux'):
        result={'ok':False,'unsupported_platform':sys.platform,'reason':'This runner supports Linux GNU libobjc only. Darwin Apple Foundation replay is not implemented or validated; no GNU gcc flags will be executed.'}
        (out/'RESULT.json').write_text(json.dumps(result,indent=2)+'\n');print(json.dumps(result,indent=2));return 2
    names=['DYYYRotationTrace.m','DYYYRotationTrace.h','DYYYRotationTracePolicy.h','DYYYRotationTraceStore.h','DYYY.xm','DYYYConstants.h']
    data={n:(src/n).read_bytes() for n in names}
    for n,b in data.items():(out/(n+'.input')).write_bytes(b)
    trace,rules=project(data['DYYYRotationTrace.m'].decode())
    hooks=data['DYYY.xm'].decode().split('%hook TTPlayerView2\n',1)[1].split('%end',1)[0]
    wrappers=[];hook_rules=[]
    for name,typ,var in [('setFrame','CGRect','frame'),('setBounds','CGRect','bounds'),('setCenter','CGPoint','center')]:
        original=method(hooks,name);projected=original
        projected=projected.replace(f'- (void){name}:({typ}){var}',f'static void Hook_{name}(UIView *view,{typ} {var})',1)
        projected=re.sub(r'\bself\b','view',projected)
        replacement=f'OrigPoint(view,{var})' if typ=='CGPoint' else f'OrigRect(view,@"{var}",{var})'
        projected=projected.replace(f'%orig({var})',replacement)
        wrappers.append(projected);hook_rules.append({'sha256':sha(original.encode()),'original':original,'projected':projected})
    support=(HERE/'replay_support.h').read_text().replace('/* REAL_STORE_HEADER */',data['DYYYRotationTraceStore.h'].decode())
    version=re.search(r'^#define\s+DYYY_VERSION\s+(.+)$',data['DYYYConstants.h'].decode(),re.M)
    assert version,'DYYY_VERSION missing'
    generated=support+'\n#define DYYY_VERSION '+version[1]+'\n'+imports(data['DYYYRotationTrace.h'].decode())+'\n'+data['DYYYRotationTracePolicy.h'].decode()+'\n'+trace+'\n'+'\n'.join(wrappers)+'\n'+(HERE/'replay_cases.m').read_text()
    (out/'replay-host.m').write_text(generated)
    clean=TOK.sub('',data['DYYYRotationTrace.m'].decode())
    sidefx=re.findall(r'(?:\bset(?:Frame|Bounds|Center|Transform)\s*:|\b(?:setNeedsLayout|layoutIfNeeded)\b|\.(?:frame|bounds|center|transform)\s*=(?!=))',clean)
    boundary='Linux GNU libobjc + test-only fake UIKit/Foundation; object-handle serialization (not JSON); bounded sink replaces real Store.c. No iOS, weak zeroing, ARC/PAC, scheduling or display validation.'
    meta={'source_sha256':{n:sha(b) for n,b in data.items()},'test_sha256':{n:sha((HERE/n).read_bytes()) for n in ['replay_driver.py','replay_support.h','replay_cases.m']},'generated_sha256':sha(generated.encode()),'projection':rules,'hook_projection':hook_rules,'boundary':boundary}
    (out/'INPUTS.json').write_text(json.dumps(meta,indent=2,ensure_ascii=False)+'\n')
    inc=subprocess.check_output(['gcc','-print-file-name=include'],text=True).strip()
    cmd=['clang','-x','objective-c','-std=gnu11','-O0','-g','-fobjc-runtime=gcc','-fconstant-string-class=NXConstantString','-fobjc-exceptions','-fexceptions','-Wno-incompatible-pointer-types','-Wno-nullability-completeness','-I'+inc,str(out/'replay-host.m'),'-lobjc','-lm','-o',str(out/'replay-host')]
    result={'boundary':boundary,'source_sha256':meta['source_sha256'],'command':cmd,'static_no_layout_setter':not sidefx,'static_matches':sidefx,'cases':[]}
    compile_result=launch(cmd,60);result['compile_exit']=compile_result['exit'];(out/'compile.log').write_text(compile_result['stdout']+compile_result['stderr'])
    if not compile_result['exit']:
        for name in re.findall(r'CASE\("([^"]+)"', (HERE/'replay_cases.m').read_text()):
            run=launch([str(out/'replay-host'),name],10);(out/(name+'.log')).write_text(run['stdout']+run['stderr']);result['cases'].append({'name':name,**run})
    result['source_unchanged_during_run']=all((src/n).read_bytes()==b for n,b in data.items())
    result['passed']=sum(c['exit']==0 for c in result['cases']);result['failed']=sum(c['exit']!=0 for c in result['cases'])
    result['ok']=result['compile_exit']==0 and result['failed']==0 and bool(result['cases']) and not sidefx and result['source_unchanged_during_run']
    result['mutants']=[]
    if a.mutants and not result['compile_exit']:
        mutations=[('no_geometry_reset','s->geometry=0;','/* mutant: geometry reset removed */','geometry_48_and_reset'),('skip_after_pop','gTraceScopes[--gTraceScopeDepth]=(DYYYTraceScope){0};','/* mutant: after pop removed */','nested_stack_four')]
        for name,old,new,case in mutations:
            assert generated.count(old)==1,(name,generated.count(old))
            mutated=generated.replace(old,new,1);mp=out/(name+'.m');mp.write_text(mutated)
            mc=cmd.copy();mc[mc.index(str(out/'replay-host.m'))]=str(mp);mc[-1]=str(out/name)
            cr=launch(mc,60);(out/(name+'.compile.log')).write_text(cr['stdout']+cr['stderr'])
            mr={'name':name,'rule':{'old':old,'new':new},'generated_sha256':sha(mutated.encode()),'compile_exit':cr['exit'],'case':case,'behavior_rejected':False}
            if not cr['exit']:
                rr=launch([str(out/name),case],10);(out/(name+'.run.log')).write_text(rr['stdout']+rr['stderr']);mr.update(run_exit=rr['exit'],stdout=rr['stdout'],stderr=rr['stderr'],behavior_rejected=rr['exit']==1 and 'FAIL ' in rr['stderr'])
            result['mutants'].append(mr)
        result['ok']=result['ok'] and all(m['behavior_rejected'] for m in result['mutants'])
    (out/'RESULT.json').write_text(json.dumps(result,indent=2,ensure_ascii=False)+'\n')
    print(json.dumps({'output':str(out),**result},ensure_ascii=False,indent=2));return 0 if result['ok'] else 1
if __name__=='__main__':sys.exit(main())
