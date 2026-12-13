#!/usr/bin/env python3
"""41.1.24 first, separate 23 and 22 layout checks, then full history (41.1.21)."""
import argparse,hashlib,json,os,platform,re,shutil,subprocess,sys,tempfile
from pathlib import Path
sys.dont_write_bytecode=True
from collections import Counter
from inputs import ROOT, META, PARENT, PRIOR22, HISTORY, VERSION, git, require, validate, original, row
HERE=Path(__file__).resolve().parent
LEGACY=ROOT/'ci/dyyy-rotation-diagnostic'
sys.path.insert(0,str(LEGACY))
from check_scope import baseline_blobs

def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def load(p):return json.loads(p.read_bytes())

def restore(dest,commit):
    """Separate detached fixtures; never call the 189-input runner recursively."""
    files=original(ROOT,commit)['files'];manifest=git(ROOT,['cat-file','blob',commit+':'+META])
    for name,data in baseline_blobs(ROOT,files):
        p=dest/name;p.parent.mkdir(parents=True,exist_ok=True)
        p.write_bytes(data);p.chmod(files[name]['mode'])
        require(row(dest,name)==files[name],'parent mismatch '+name)
    (dest/META).write_bytes(manifest)
    db=dest/'.git';(db/'objects/info').mkdir(parents=True);(db/'refs').mkdir()
    (db/'HEAD').write_text(commit+'\n');(db/'config').write_text('[core]\n\tbare=false\n')
    stores=[];seen=set()
    def add(path):
        path=path.resolve()
        if path in seen:return
        seen.add(path);alt=path/'info/alternates'
        if alt.is_file():
            for part in alt.read_text().splitlines():
                if part:add(path/part)
        stores.append(str(path))
    add(ROOT/git(ROOT,['rev-parse','--git-path','objects']).decode().strip())
    (db/'objects/info/alternates').write_text(''.join(s+'\n' for s in stores))
    require(git(dest,['rev-parse','HEAD']).decode().strip()==commit,'incorrect fixture head')

def layout_count(path,mode):
    ok=load(path/'RESULT.json');m=re.fullmatch(r'checks=(\d+) failures=0\n',ok['output'])
    require(m and ok['mode']==mode and ok['compile_exit']==ok['run_exit']==0,'incomplete layout checks')
    return int(m[1])

def check_cases(path):
    # Compare the old CHECK expressions and labels, not just a padded run total.
    cases='ci/dyyy-rotation-fix/ui/cases.m'
    def checks(text):return Counter(re.findall(r'\bCHECK\([^;]+?\);',text))
    old=checks(git(ROOT,['cat-file','blob',PARENT+':'+cases]).decode())
    current=checks((ROOT/cases).read_text())
    require(old and not (old-current),'old layout checks removed or changed')
    require(not (current-checks((path/'replay.m').read_text())),'layout checks missing from replay')

def check_mutant(path,mode,reason):
    bad=load(path/'RESULT.json')
    require(bad['mode']==mode and bad['compile_exit']==0 and bad['run_exit']==1 and
            any((line.startswith(reason) if reason.startswith('FAIL ') else line.startswith('FAIL ') and reason in line) for line in bad['output'].splitlines()),
            'mutant not rejected by expected behavior: '+path.name)

def audit_prior(path,source_only):
    top=load(path/'RESULT.json');record=top
    require(top['source_only']==source_only and not top['local_candidate'] and top['legacy_full_executed'] and top['products_unchanged'],'invalid parent mode')
    require(top['state']==('SOURCE_HOST_AND_EXACT_PRIOR_SOURCE_PASS_NATIVE_PENDING' if source_only else 'APPLE_DIAGNOSTIC_AND_EXACT_PRIOR_FULL_PASS'),'wrong parent terminal state')
    if not source_only:require(top['apple_foundation_executed'],'native parent required')
    result=[]
    for count,sub in [(9,'prior-complete'),(6,'prior-full-regressions'),(21,None)]:
        stages=record['stages'];require(len(stages)==count and len({a['label'] for a in stages})==count,'wrong parent stage count')
        for a in stages:
            require(a['exit']==0 and sha(path/(a['label']+'.log'))==a['sha256'],'parent stage failed or changed: '+a['label'])
        result.append({'state':record['state'],'verified_logs':count})
        if sub:path/=sub;record=record['prior_result']
    return result

def scope():
    xm='debs/DYYY/DYYY.xm';before=git(ROOT,['cat-file','blob',PARENT+':'+xm]).decode();after=(ROOT/xm).read_bytes().decode()
    hook=r'(?m)^%hook [^\n]+'
    require(re.findall(hook,before)==re.findall(hook,after),'hook set changed')
    def methods(body):
        code=re.sub(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\])*"', ' ',body,flags=re.S)
        require(not re.search(r'%(?:hook\w*|new|end|subclass)\b',code),'unexpected hook directive')
        parts=re.split(r'(?m)(?:^|(?<=\}))[ \t]*([+-]\s*\([^)]*\)[^{;]+\{)',code)
        return parts[1::2],[len(re.findall(r'%orig\b',part)) for part in parts[::2]]
    for cls in ('AWEElementStackView','IESLiveStackView','AWEFeedTableView','AWELiveFeedStatusLabel'):
        def group(s):
            marker='%hook '+cls+'\n'
            require(s.count(marker)==1,'missing or duplicate hook: '+cls)
            start=s.index(marker)+len(marker);end=s.index('%end',start)
            return start,end,s[start:end]
        _,_,a=group(before);start,end,b=group(after)
        require(methods(a)==methods(b),'hook signatures or native forwarding changed: '+cls)
        after=after[:start]+a+after[end:]
    require(after==before,'unapproved hook or global path changes')
    return len(re.findall(hook,before))

def main():
    ap=argparse.ArgumentParser();ap.add_argument('--output',required=True,type=Path);ap.add_argument('--local-candidate',action='store_true');ap.add_argument('--source-only',action='store_true');args=ap.parse_args()
    out=args.output.resolve();require(ROOT!=out and ROOT not in out.parents,'choose an evidence directory outside the source tree')
    out.mkdir(parents=True,exist_ok=False)
    result={'state':'INCOMPLETE','version':VERSION,'parent':PARENT,'source_only':args.source_only,'local_candidate':args.local_candidate,'ios_compiled':False,'device_used':False,'stages':[]}
    def save():(out/'RESULT.json').write_text(json.dumps(result,indent=2)+'\n')
    env={k:v for k,v in os.environ.items() if not k.startswith('GIT_') and k!='DYYY_FOUR_SOURCE'}
    env.update(PYTHONDONTWRITEBYTECODE='1',GIT_NO_LAZY_FETCH='1',GIT_TERMINAL_PROMPT='0')
    def run(label,script,*argv,want=0,cwd=ROOT,timeout=600):
        cmd=[sys.executable,'-B','-S',str(script),*map(str,argv)];log=out/(label+'.log')
        with log.open('wb') as f:
            proc=subprocess.run(cmd,cwd=cwd,stdout=f,stderr=subprocess.STDOUT,env=env,timeout=timeout)
        result['stages'].append(dict(label=label,command=cmd,exit=proc.returncode,expected=want,sha256=sha(log)))
        save();print(label,proc.returncode,'expected',want,flush=True);require(proc.returncode==want,'unexpected result: '+label)
    try:
        result['inputs']=validate(local_candidate=args.local_candidate);result['manifest']=sha(ROOT/META);result['hook_count']=scope();save()
        native=platform.system()=='Darwin' and bool(shutil.which('xcrun'))
        require(args.source_only or native,'full gate requires Apple host')
        mode='native' if native else 'gnu-host'
        ui=HERE/'ui/run.py'
        run('layout',ui,'--mode',mode,'--output',out/'layout')
        count=layout_count(out/'layout',mode);require(count>=206,'incomplete layout checks: expected 196 + at least 10')
        check_cases(out/'layout')
        result['layout_assertions']=count;result['layout_mode']=mode
        for name,reason in [('feed-snapshot','changed snapshot rejects queued write'),('identity-transition','identity transition still yields'),('live-media-map','wrong media/hierarchy'),('home-resume','home auto resume'),('feed-edge','FAIL feed edge')]:
            run(name,ui,'--mode',mode,'--mutant',name,'--output',out/name,want=1)
            check_mutant(out/name,mode,reason)
        run('store-home',HERE/'store/run.py','--output',out/'store-home')
        home=load(out/'store-home/RESULT.json');result['home']=home['summary']
        require(result['home']['passed']==32 and not home['failures'],'missing sandbox cases')
        run('store-boundaries',LEGACY/'tests/run_store_tests.py','--report',out/'STORE.md')
        require('RESULT actual_cases=54 mutants_killed=4/4 failures=0' in (out/'STORE.md').read_text(),'incomplete store checks')
        run('diagnostic',HERE/'diagnostic/run.py','--output',out/'diagnostic',timeout=950)
        diag=load(out/'diagnostic/INPUTS.json');require(diag['all_runs_passed'] and len(diag['runs'])==2,'incomplete diagnostics')
        trace=load(out/'diagnostic'/('native-replay' if native else 'replay')/'RESULT.json')
        require(trace['ok'] and len(trace['cases'])==17,'wrong trace count');result['trace_cases']=len(trace['cases'])
        if native:require(trace['apple_foundation_executed'],'Apple trace not executed')
        if not native:require(len(trace['mutants'])==2 and all(x['behavior_rejected'] for x in trace['mutants']),'trace mutants missing')
        for commit,version,base,checker,expected,label,key in (
            (PARENT,'41.1.23',PRIOR22,'ci/dyyy-rotation-fix/inputs.py',196,'direct-parent','direct_parent'),
            (PRIOR22,'41.1.22',HISTORY,'ci/dyyy-four-work/check_inputs.py',163,'prior-22','prior_22'),
        ):
            with tempfile.TemporaryDirectory(prefix='dyyy-exact-'+version.replace('.','')+'-') as td:
                fixture=Path(td)/'source';restore(fixture,commit)
                run(label+'-inputs',checker,cwd=fixture)
                parent=load(out/(label+'-inputs.log'))
                require(parent['status']=='EXACT_COMMITTED_INPUTS_PASS' and parent['files']==189 and parent['source']==88 and parent['version']==version and parent['parent']==base,'wrong inputs: '+version)
                layout=label+'-layout'
                run(layout,'ci/dyyy-rotation-fix/ui/run.py','--mode',mode,'--output',out/layout,cwd=fixture)
                prior_count=layout_count(out/layout,mode)
                require(prior_count==expected and count-prior_count>=10,'missing baseline or new layout assertions: '+version)
                result[key]=dict(commit=commit,inputs=parent,layout_assertions=prior_count)
        result['added_layout_assertions']=count-result['direct_parent']['layout_assertions']
        with tempfile.TemporaryDirectory(prefix='dyyy-exact-41121-') as td:
            fixture=Path(td)/'source';restore(fixture,HISTORY)
            run('parent-inputs','ci/dyyy-four-work/check_inputs.py',cwd=fixture)
            history=load(out/'parent-inputs.log')
            require(history['status']=='EXACT_COMMITTED_INPUTS_PASS' and history['files']==180 and history['source']==88 and history['version']=='41.1.21','wrong full history inputs')
            result['full_history']=dict(commit=HISTORY,inputs=history)
            legacy_out=out/'original-180'
            run('parent-regressions','ci/dyyy-four-work/run_ci.py','--output',legacy_out,*(['--source-only'] if args.source_only else []),cwd=fixture,timeout=4200)
            result['prior']=audit_prior(legacy_out,args.source_only)
        require(result['inputs']==validate(local_candidate=args.local_candidate) and sha(ROOT/META)==result['manifest'],'candidate changed during checks')
        result['state']='LOCAL_HOST_AND_PRIOR_SOURCE_PASS_NATIVE_PENDING' if args.source_only else 'APPLE_HOST_AND_PRIOR_PASS'
    except BaseException as e:
        result.update(state='FAILED_OR_INTERRUPTED',reason=repr(e));raise
    finally:save()
    print(result['state'],flush=True)
if __name__=='__main__':main()
