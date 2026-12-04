#!/usr/bin/env python3
"""Empty-candidate regression. Foundation runs only on an approved Apple CI host."""
from pathlib import Path
import argparse, hashlib, json, os, platform, re, shutil, subprocess, tempfile
ROOT=Path(__file__).resolve().parents[1]
CASES=['nil','empty','valid_roots','children','rejected','missing_alias','broken_alias']
EMPTY_FAILURES=['empty','missing_alias','broken_alias']
STRICT=['-fobjc-arc','-fblocks','-Wall','-Werror=nullability-completeness','-Werror=nullability','-Werror=nonnull']
GUARD='    if (!path.length) return 0;\n'
CONVERSION='    return STPathsCHiddenRootLength(path.fileSystemRepresentation);'

def need(ok,label):
    if not ok: raise AssertionError(label)

def path_contracts(text):
    start=text.index('static size_t STPathsUserRootLength(')
    end=text.index('\nstatic NSArray<NSString *> *STPathsBases(',start)
    funcs=text[start:end]
    test=funcs.index('#ifdef ST_PATHS_TESTING')
    release=funcs.split('#else\n',1)[1].split('#endif',1)[0]
    checks=[
        ('root-length accepts missing candidate','STPathsUserRootLength(NSString * _Nullable path)' in funcs),
        ('root-check accepts missing candidate','STPathsUserRoot(NSString * _Nullable path)' in funcs),
        ('empty guard before test/release branch',GUARD in funcs and funcs.index(GUARD)<test),
        ('real conversion unchanged',release.strip()==CONVERSION.strip()),
        ('exact-root length rule retained','return n && n == path.length;' in funcs),
        ('no broad exception suppression','@try' not in funcs and '@catch' not in funcs),
    ]
    for label,ok in checks: need(ok,label)
    return len(checks)

def source_checks():
    paths=(ROOT/'Sources/STPaths.h').read_text()
    count=path_contracts(paths)
    fixture=(ROOT/'Tools/test_paths_input_native.m').read_text()
    integration=(ROOT/'Tools/test_paths_native.m').read_text()
    native=(ROOT/'Tools/check_native.sh').read_text()
    local=(ROOT/'Tools/test_local.py').read_text()
    listed=re.search(r'NSArray \*modes=@\[(.*?)\];',fixture)
    checks=[
        ('all real-branch cases wired',listed is not None and re.findall(r'@"([a-z_]+)"',listed.group(1))==CASES),
        ('full production implementation included','#define ST_PATHS_IMPLEMENTATION 1' in fixture and '#import "STPaths.h"' in fixture),
        ('test substitution forbidden',re.search(r'^\s*#\s*define\s+ST_PATHS_TESTING\b',fixture,re.M) is None and '#ifdef ST_PATHS_TESTING\n#error' in fixture),
        ('no root-discovery side effects','stpRoot==nil&&stpDirectory==nil&&stpOnce==0' in fixture and 'STPathsResolveOnce(' not in fixture),
        ('exact observed fallback exercised','STPathsUserRoot(alias ?: @"")' in fixture and 'STPathsCanonical(aliasPath)' in fixture),
        ('raw Foundation reference is isolated','[@"" fileSystemRepresentation]' in fixture and 'NATIVE_PATHS_INPUT_REFERENCE %s' in fixture),
        ('exception stage is captured','conversionStage="root-length"' in fixture and 'conversionStage="root-check"' in fixture and 'caseName,conversionStage,exception.name.UTF8String' in fixture),
        ('native strict entry connected','python3 Tools/test_paths_input.py --native' in native),
        ('portable entry connects source contracts',"ROOT/'Tools/test_paths_input.py'" in local),
        ('temporary adjacent cases retained',all('@"'+x+'"' in integration and x in native for x in ['no_root_missing_image','save_broken_alias','cancel'])),
        ('normal root save and cancel asserted','assert(called&&!changed&&!error);' in integration and 'second-settings-readback' in (ROOT/'Tools/test_paths_recheck_native.m').read_text()),
    ]
    for label,ok in checks:need(ok,label)
    need(paths.count(GUARD)==1 and paths.count(CONVERSION)==1,'unique product mutation anchors')
    variants={
        'remove-empty-guard':paths.replace(GUARD,'',1),
        'guard-only-under-test-macro':paths.replace(GUARD+'#ifdef ST_PATHS_TESTING\n','#ifdef ST_PATHS_TESTING\n'+GUARD,1),
        'reject-every-nonempty-root':paths.replace(CONVERSION,'    return 0;',1),
        'misdeclare-nonnull-input':paths.replace('STPathsUserRootLength(NSString * _Nullable path)','STPathsUserRootLength(NSString *path)',1),
    }
    rejected=[]
    for name,value in variants.items():
        need(value!=paths,'variant must differ')
        try:path_contracts(value)
        except (AssertionError,ValueError):rejected.append(name)
        else:raise AssertionError('source variant escaped: '+name)
    return dict(source_contracts=count+len(checks),source_mutants_rejected=rejected,release_branch_cases_prepared=len(CASES),release_branch_runs_prepared=len(CASES)*2,adjacent_cases_added=3,compiled_mutants_prepared=2,compiled_mutant_rejections_prepared=4,Apple_executed=False,device_tested=False)

def check_reference(result):
    need(result.returncode==0 and not result.stderr,'raw Foundation reference must succeed without unrelated errors')
    match=re.fullmatch(r'NATIVE_PATHS_INPUT_REFERENCE ([A-Za-z_][A-Za-z0-9_]*)\n',result.stdout)
    need(match is not None,'exact raw Foundation reference marker required')
    return match.group(1)

def check_receipt(result,mode,kind='pass',reference_exception=None):
    """Reject a marker from the wrong case, partial output, crash or false success."""
    code,out,err=result.returncode,result.stdout,result.stderr
    if kind=='pass':
        pattern=r'^NATIVE_PATHS_INPUT_PASS '+re.escape(mode)+r' [1-9][0-9]* checks; RELEASE_CONVERSION_NOT_DEVICE$'
        need(code==0 and len(re.findall(pattern,out,re.M))==1,'positive exit and exact case marker')
        need(out.count('NATIVE_PATHS_INPUT_PASS ')==1 and 'PATHS_INPUT_FAIL ' not in err and 'PATHS_INPUT_EXCEPTION ' not in err,'positive output cannot conceal failure')
    elif kind=='empty-exception':
        need(code==86 and not out,'old guard mutant must exit in exception catch without success output')
        stage={'empty':'root-length','missing_alias':'root-check','broken_alias':'root-check'}.get(mode)
        need(stage is not None and bool(reference_exception),'known conversion stage and actual Foundation reference required')
        expected=f'PATHS_INPUT_EXCEPTION {mode} {stage} {reference_exception}\n'
        need(err==expected,'old guard failure must match the exact conversion stage and raw Foundation exception')
    elif kind=='valid-root-refused':
        need(code==87 and not out and err=='PATHS_INPUT_FAIL valid_roots valid-root-length\n','reject-all mutant must fail valid root assertion')
    else:raise AssertionError('unknown receipt kind')

def receipt_selftest():
    from types import SimpleNamespace as Result
    result=lambda code,out='',err='':Result(returncode=code,stdout=out,stderr=err)
    # Synthetic names are only for testing the Python judge. Native mode derives
    # the reference from an actual raw Foundation call in that same binary.
    ref='NSInvalidArgumentException'
    good='NATIVE_PATHS_INPUT_PASS empty 5 checks; RELEASE_CONVERSION_NOT_DEVICE\n'
    reference='NATIVE_PATHS_INPUT_REFERENCE '+ref+'\n'
    need(check_reference(result(0,reference))==ref,'reference parser control')
    check_receipt(result(0,good),'empty')
    check_receipt(result(86,err='PATHS_INPUT_EXCEPTION empty root-length '+ref+'\n'),'empty','empty-exception',ref)
    check_receipt(result(87,err='PATHS_INPUT_FAIL valid_roots valid-root-length\n'),'valid_roots','valid-root-refused')
    bad=[
        (result(0),'empty','pass'),(result(1,good),'empty','pass'),
        (result(0,good*2),'empty','pass'),(result(0,good),'nil','pass'),
        (result(0,good.replace('5 checks','0 checks')),'empty','pass'),
        (result(0,good,'PATHS_INPUT_EXCEPTION empty root-length X\n'),'empty','pass'),
        (result(0,good),'empty','empty-exception',ref),
        (result(-6,err='PATHS_INPUT_EXCEPTION empty root-length '+ref+'\n'),'empty','empty-exception',ref),
        (result(86,err='unrelated compiler error\n'),'empty','empty-exception',ref),
        (result(86,err='PATHS_INPUT_EXCEPTION nil root-length '+ref+'\n'),'empty','empty-exception',ref),
        (result(86,err='PATHS_INPUT_EXCEPTION empty root-length NSRangeException\n'),'empty','empty-exception',ref),
        (result(86,err='PATHS_INPUT_EXCEPTION empty root-length UnrelatedFailure\n'),'empty','empty-exception',ref),
        (result(86,err='PATHS_INPUT_EXCEPTION empty setup '+ref+'\n'),'empty','empty-exception',ref),
        (result(86,err='PATHS_INPUT_EXCEPTION missing_alias root-length '+ref+'\n'),'missing_alias','empty-exception',ref),
        (result(86,err='PATHS_INPUT_EXCEPTION empty root-length '+ref+'\n'),'empty','empty-exception'),
        (result(86,err='PATHS_INPUT_EXCEPTION empty '+ref+'\n'),'empty','empty-exception',ref),
        (result(87,err='PATHS_INPUT_FAIL valid_roots something-else\n'),'valid_roots','valid-root-refused'),
    ]
    for row in bad:
        try:check_receipt(*row)
        except AssertionError:pass
        else:raise AssertionError('invalid synthetic receipt accepted')
    bad_references=[result(1,reference),result(0,reference*2),result(0,reference,'unrelated-error')]
    for row in bad_references:
        try:check_reference(row)
        except AssertionError:pass
        else:raise AssertionError('invalid Foundation reference accepted')
    return dict(receipt_controls=4,invalid_receipts_rejected=len(bad),invalid_references_rejected=len(bad_references),scope='Python runner validation only; no Foundation execution')

def native_checks(output=None):
    if platform.system()!='Darwin' or os.environ.get('GITHUB_ACTIONS')!='true':
        print('PATHS_INPUT_NATIVE_NOT_RUN: approved Apple GitHub runner required; local/iSH refused.')
        return 2
    summary=source_checks();summary.update(receipt_selftest());logs=[];summary['status']='NATIVE_RUNNING'
    try:
        with tempfile.TemporaryDirectory(prefix='swaptune-input-native-') as folder:
            work=Path(folder);env=dict(os.environ,ST_PATHS_INPUT_TEMP_PARENT=str(work))
            def run(args):
                command=list(map(str,args));print('NATIVE_INPUT_COMMAND '+json.dumps(command),flush=True)
                try:r=subprocess.run(command,cwd=work,env=env,capture_output=True,text=True,timeout=90)
                except subprocess.TimeoutExpired as e:
                    row=dict(command=command,exit=None,timed_out=True,stdout=str(e.stdout or ''),stderr=str(e.stderr or ''));logs.append(row);print(json.dumps(row),flush=True);raise
                logs.append(dict(command=command,exit=r.returncode,stdout=r.stdout,stderr=r.stderr))
                print(r.stdout,end='',flush=True);print(r.stderr,end='',flush=True)
                print('NATIVE_INPUT_EXIT '+str(r.returncode),flush=True);return r
            def compile(sources,binary,opt):
                r=run(['xcrun','--sdk','macosx','clang',*STRICT,opt,'-I'+str(sources),ROOT/'Tools/test_paths_input_native.m','-framework','Foundation','-o',binary])
                need(r.returncode==0,'release-branch fixture must compile before executing cases')
            reference_name=None
            for opt in ['-O0','-O2']:
                good=work/('good'+opt);compile(ROOT/'Sources',good,opt)
                actual_reference=check_reference(run([good,'foundation_reference']))
                need(reference_name is None or reference_name==actual_reference,'same Foundation reference in both optimization modes')
                reference_name=actual_reference
                for mode in CASES:check_receipt(run([good,mode]),mode)
            text=(ROOT/'Sources/STPaths.h').read_text()
            for kind,modified in [('old-empty',text.replace(GUARD,'',1)),('reject-all',text.replace(CONVERSION,'    return 0;',1))]:
                sources=work/kind;shutil.copytree(ROOT/'Sources',sources);(sources/'STPaths.h').write_text(modified)
                bad=work/(kind+'-binary');compile(sources,bad,'-O2')
                if kind=='old-empty':
                    check_receipt(run([bad,'valid_roots']),'valid_roots')
                    for mode in EMPTY_FAILURES:
                        check_receipt(run([bad,mode]),mode,'empty-exception',reference_name)
                        print('NATIVE_PATHS_INPUT_BAD_GUARD_REJECTED '+mode,flush=True)
                else:
                    check_receipt(run([bad,'empty']),'empty')
                    check_receipt(run([bad,'valid_roots']),'valid_roots','valid-root-refused')
                    print('NATIVE_PATHS_INPUT_BAD_REJECT_ALL_REJECTED valid_roots',flush=True)
        summary.update(status='NATIVE_INPUT_PASS',Apple_executed=True,positive_runs=14,compiled_mutants_rejected=2,mutation_rejections=4,mutant_controls=2)
        print('NATIVE_PATHS_INPUT_COMPLETE 14_release_runs 4_mutant_rejections 2_controls; NOT_DEVICE_PROOF',flush=True)
        return 0
    except Exception as error:
        summary.update(status='NATIVE_INPUT_FAILED',error_type=type(error).__name__,error=str(error));raise
    finally:
        summary['logs']=logs
        if output:Path(output).write_text(json.dumps(summary,indent=2)+'\n')

if __name__=='__main__':
    parser=argparse.ArgumentParser();parser.add_argument('--native',action='store_true');parser.add_argument('--output');args=parser.parse_args()
    if args.native:raise SystemExit(native_checks(args.output))
    result=source_checks();result.update(receipt_selftest());print(json.dumps(result,indent=2))
