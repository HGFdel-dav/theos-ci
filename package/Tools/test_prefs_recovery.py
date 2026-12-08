#!/usr/bin/env python3
"""Real extracted recovery display, Apple CI only; default prepares sources only."""
from pathlib import Path
import argparse,hashlib,json,os,platform,re,tempfile
import native_context
from test_diagnostics import execute
S=Path(__file__).resolve().parents[1]
FIXTURE=S/'Tools/test_prefs_recovery_native.m'
START='static NSString *STPrefsRecoveryText(NSDictionary *status) {'
END='// This entire snapshot (including filesystem observations) is built off-main.'
MARKER='#include "PrefsRecovery.inc"'
BOOL_MARKER='#include "StrictBoolean.inc"'
SPECS=[('STPaths.h','BOOL STPathsStrictBoolean(id _Nullable value) {','static BOOL STPathsCapacity(')]
COUNT_MISMATCH='''if([recovery[@"remainingKnobs"] unsignedIntegerValue]!=[journal[@"knobs"] count]||
           [recovery[@"remainingMainProtection"] unsignedIntegerValue]!=main||[recovery[@"remainingKeyboardProtection"] unsignedIntegerValue]!=keyboard||
           [recovery[@"remainingCapacity"] boolValue]!=(journal[@"capacity"]!=nil))'''
EMPTY_MISMATCH='''else if([recovery[@"remainingKnobs"] unsignedIntegerValue]||[recovery[@"remainingMainProtection"] unsignedIntegerValue]||
              [recovery[@"remainingKeyboardProtection"] unsignedIntegerValue]||[recovery[@"remainingCapacity"] boolValue])'''
MUTANTS=[
 ('skip-count','if([journal count])','if(NO && [journal count])','mixed','mixed-counts'),
 ('accept-bool-count','||STPathsStrictBoolean(number)||','||NO||','integers','bad-integer'),
 ('accept-capacity-number','if(!STPathsStrictBoolean(recovery[@"remainingCapacity"]))','if(NO)','boolean','bad-boolean'),
 ('unknown-origin','else return @"存在未知保护记录；不能称已恢复。";','else continue;','origin','unknown-origin'),
 ('count-mismatch',COUNT_MISMATCH,'if(NO)','mismatch','mismatched-counts'),
 ('empty-mismatch',EMPTY_MISMATCH,'else if(NO)','empty','empty-mismatch')]
def require(ok,why):
    if not ok:raise AssertionError(why)
def sha(data):return hashlib.sha256(data).hexdigest()
def recovery(root=None):
    # Default unchanged; shared fixtures must bind to their explicit source root.
    text=((S if root is None else Path(root))/'Sources/Prefs/STPrefs.m').read_text()
    require(text.count(START)==1 and text.count(END)==1,'exact recovery boundary')
    a=text.index(START);b=text.index(END,a);body=text[a:b]
    require(native_context._scope(text[:a])==native_context._scope(text[:b])==0,'original recovery context changed')
    require(not native_context._CONTEXT.search(body),'unreviewed recovery nullability scope')
    require(not re.search(r'^\s*#\s*(?:include|import)',body,re.M),'unreviewed recovery dependency')
    return body,text[:a].count('\n')+1

def render(mutation=None):
    body,line=recovery()
    if mutation is not None:
        old,new=mutation;require(old!=new and body.count(old)==1,'exact recovery mutation');body=body.replace(old,new,1)
    main,files=native_context.render(S,FIXTURE,BOOL_MARKER,SPECS)
    require(files[main].count(MARKER)==1,'recovery marker')
    following=FIXTURE.read_text().split(MARKER)[0].count('\n')+2
    files[main]=files[main].replace(MARKER,'#line '+str(line)+' "Sources/Prefs/STPrefs.m"\n'+body+'#line '+str(following)+' "Tools/'+FIXTURE.name+'"',1)
    return main,files

def inputs():
    names=['Sources/Prefs/STPrefs.m','Sources/STPaths.h','Tools/test_prefs_recovery_native.m','Tools/test_prefs_recovery.py','Tools/native_context.py','Tools/test_diagnostics.py']
    return {n:sha((S/n).read_bytes()) for n in names}

def source_check():
    body,line=recovery();require('journal.count' not in body and body.count('if([journal count])')==1,'safe recovery count message')
    guard='if(![journal isKindOfClass:NSDictionary.class])'
    require(body.count(guard)==1 and body.index(guard)<body.index('if([journal count])'),'dictionary guard before count')
    require('关闭不等于全部恢复' in body and '未知不重放' in body,'unknown/shrink boundary')
    main,files=render();require(files[main].count(body)==1,'real function copied unchanged')
    fixture=FIXTURE.read_text();require(START not in fixture and 'BOOL STPathsStrictBoolean(' not in fixture and 'NSNumber *disabledBool = @NO;' not in fixture,'no fake production implementations')
    require(re.findall(r'\{"([a-z]+)",[a-z]+\}',fixture)==['absent','empty','mixed','integers','boolean','shape','origin','mismatch'],'eight fixture groups')
    for name,old,new,case,label in MUTANTS:
        _,bad=render((old,new));require(sum(files[n]!=bad[n] for n in files)==1,('single mutation',name))
        require('"'+label+'"' in fixture and '{"'+case+'",' in fixture,('negative oracle',name))
    _,bad=render(('if([journal count])','if(journal.count)'))
    require('if(journal.count)' in bad[main],'original compile failure prepared')
    require('python3 Tools/test_prefs_recovery.py --native' in (S/'Tools/check_native.sh').read_text(),'native entry connected')
    require("'test_prefs_recovery.py'" in (S/'Tools/test_local.py').read_text(),'portable entry connected')
    return dict(mode='source-preparation-only',groups=8,runtime_mutants=len(MUTANTS),old_type_error_compile_negative_prepared=True,extracted_sha256=sha(body.encode()),source_line=line,inputs=inputs(),Apple=0,device=0)

def materialize(folder,mutation=None):
    main,files=render(mutation);folder.mkdir()
    for n,text in files.items():(folder/n).write_text(text)
    return folder/main

def compile_command(folder,primary,opt):
    return ['xcrun','--sdk','macosx','clang','-fobjc-arc','-fblocks','-Wall','-Werror=implicit-function-declaration','-Werror=incompatible-pointer-types','-Werror=nullability-completeness','-Werror=nullability','-Werror=nonnull',opt,'-I'+str(folder),str(primary),'-framework','Foundation','-framework','CoreFoundation','-o',str(folder/'fixture')]

def run_native():
    report=source_check();rows=[]
    variants=[('good-O0','-O0',None,None,None),('good-O2','-O2',None,None,None)]+[(n,'-O2',(a,b),c,l) for n,a,b,c,l in MUTANTS]
    with tempfile.TemporaryDirectory(prefix='st-prefs-recovery-') as tmp:
        for name,opt,mutation,case,label in variants:
            folder=Path(tmp)/name;primary=materialize(folder,mutation)
            print('PREFS_RECOVERY_BUILD '+name,flush=True)
            built=execute(compile_command(folder,primary,opt),120)
            require(built['returncode']==0,('build-failure-not-negative-success',name,built))
            ran=execute([str(folder/'fixture')]+([case] if case else []),30)
            if label:
                require(ran['returncode']==73 and ran['stdout']=='' and ran['stderr']=='PREFS_RECOVERY_FAIL '+label+'\n',('wrong-negative',name,ran))
            else:
                require(ran['returncode']==0 and not ran['stderr'] and re.fullmatch(r'PREFS_RECOVERY_PASS 8 groups \d+ checks REAL_EXTRACTED_FOUNDATION_NOT_UI_OR_DEVICE\n',ran['stdout']) is not None,('good-runtime',name,ran))
            rows.append(dict(name=name,compile=built,run=ran));print('PREFS_RECOVERY_RESULT '+json.dumps(rows[-1],ensure_ascii=False),flush=True)
        folder=Path(tmp)/'old-dot-syntax';primary=materialize(folder,('if([journal count])','if(journal.count)'))
        built=execute(compile_command(folder,primary,'-O0'),120)
        require(built['returncode']!=0 and "property 'count' not found on object of type" in built['stderr'] and not (folder/'fixture').exists(),('old-type-error-not-reproduced',built))
        rows.append(dict(name='old-dot-syntax',compile=built,run=None))
        print('PREFS_RECOVERY_OLD_TYPE_ERROR_REJECTED',flush=True)
    require(inputs()==report['inputs'],'inputs changed during native check')
    return dict(mode='real-extracted-Foundation-not-UIKit',rows=rows,inputs=report['inputs'],Apple=1,device=0)

def main(argv=None):
    parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('--native',action='store_true');args=parser.parse_args(argv)
    if args.native and (platform.system()!='Darwin' or os.environ.get('GITHUB_ACTIONS')!='true'):
        print('PREFS_RECOVERY_NATIVE_NOT_RUN: approved Apple CI required; Apple=0 device=0');return 2
    report=run_native() if args.native else source_check()
    print(json.dumps(report,ensure_ascii=False,indent=2));return 0
if __name__=='__main__':raise SystemExit(main())
