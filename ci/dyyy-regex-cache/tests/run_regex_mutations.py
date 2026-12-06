#!/usr/bin/env python3
"""Real bad source copies must fail an assertion, not crash or import-error."""
import hashlib, json, os, pathlib, shutil, subprocess, sys, tempfile
D=pathlib.Path(__file__).resolve().parents[1]; S=D/'source'; T=D/'tests/test_regex_source.py'
E=D/'evidence/mutations'; E.mkdir(exist_ok=True)

def fingerprint():
    h=hashlib.sha256()
    for p in sorted(S.iterdir()):
        h.update(p.name.encode()+b'\0'+str(p.stat().st_mode&0o777).encode()+b'\0'+hashlib.sha256(p.read_bytes()).digest())
    return h.hexdigest()

variants=[
('remove_hit','DYYYUtils.m','    if (expression) {\n        return expression;\n    }\n','', 'test_success_hit_short_circuits_before_compiler'),
('zero_limit','DYYYUtils.m','cache.countLimit = 3;','cache.countLimit = 0;', 'test_cache_is_threadsafe_bounded_and_dispatch_once_initialized'),
('wrong_options','DYYYUtils.m','options:0 error:error','options:NSRegularExpressionCaseInsensitive error:error','test_compile_options_error_and_failure_no_cache'),
('drop_error','DYYYUtils.m','options:0 error:error','options:0 error:nil','test_compile_options_error_and_failure_no_cache'),
('cache_failure','DYYYUtils.m','    if (expression) {\n        [cache setObject:expression forKey:pattern];\n    }\n','    [cache setObject:expression forKey:pattern];\n','test_compile_options_error_and_failure_no_cache'),
('open_fourth_pattern','DYYYUtils.m','        default:\n            return nil;','        default:\n            pattern = @"untrusted";\n            break;','test_fixed_patterns_are_exact_baseline_patterns'),
('wrong_caller','DYYY.xm','fixedRegularExpressionForPurpose:DYYYRegularExpressionCommentTimestampWithSuffix error:&error','fixedRegularExpressionForPurpose:DYYYRegularExpressionHashtag error:&error','test_xm_only_three_calls_replaced_and_gates_unchanged'),
('change_adjacent_speed','DYYYFloatSpeedButton.m',None,'\n// unrelated product change\n','test_only_five_product_files_changed'),
('blind_preload_hook','DYYY.xm',None,'\n%hook AWEFeedPreloadManager\n- (NSUInteger)preloadCount { return 2; }\n%end\n','test_xm_only_three_calls_replaced_and_gates_unchanged'),
]
start=fingerprint(); results=[]
for name,file,old,new,target in variants:
    out=E/name; out.mkdir(exist_ok=True)
    env=os.environ.copy(); env['DYYY_REGEX_SOURCE']=str(S)
    args=[sys.executable,'-S',str(T),'SourceContract.'+target]
    good=subprocess.run(args,env=env,stdout=subprocess.PIPE,stderr=subprocess.PIPE,timeout=30)
    (out/'good.log').write_bytes(good.stdout+good.stderr)
    assert good.returncode==0,(name,'good',good.returncode)
    tmp=pathlib.Path(tempfile.mkdtemp(prefix='regex-mutant-',dir=D/'evidence'))
    try:
        shutil.copytree(S,tmp/'source'); path=tmp/'source'/file; text=path.read_text()
        if old is None: text+=new
        else:
            assert text.count(old)==1,(name,'ambiguous mutation')
            text=text.replace(old,new)
        path.write_text(text); shutil.copy2(path,out/file)
        env['DYYY_REGEX_SOURCE']=str(tmp/'source')
        bad=subprocess.run(args,env=env,stdout=subprocess.PIPE,stderr=subprocess.PIPE,timeout=30)
        log=bad.stdout+bad.stderr; (out/'bad.log').write_bytes(log)
        assert bad.returncode==1 and b'FAIL:' in log and b'ERROR:' not in log,(name,bad.returncode,log[-1500:])
        results.append({'name':name,'changed_file':file,'target':target,'good_exit':good.returncode,'bad_exit':bad.returncode,'failure_kind':'assertion_failure_not_error','mutant_sha256':hashlib.sha256(path.read_bytes()).hexdigest()})
        print('PASS_MUTATION',name,'good=0 bad=1 ASSERTION_FAILURE',flush=True)
    finally:
        clean=subprocess.run(['rm','-rf',str(tmp)],stdout=subprocess.PIPE,stderr=subprocess.PIPE)
        assert clean.returncode==0 and not tmp.exists(),'temporary mutant cleanup failed'
assert fingerprint()==start,'product source changed during tests'
(E/'RESULT.json').write_text(json.dumps({'source_fingerprint_before_and_after':start,'cases':results},indent=2)+'\n')
print('ALL_NINE_REAL_BAD_COPIES_REJECTED_SOURCE_UNCHANGED',flush=True)
