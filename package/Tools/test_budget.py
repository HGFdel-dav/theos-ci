#!/usr/bin/env python3
"""Exact production budget flow tests; --native requires approved Apple CI."""
from pathlib import Path
import argparse, ast, hashlib, json, os, platform, plistlib, re, resource, shutil, signal, subprocess, tempfile
ROOT=Path(__file__).resolve().parents[1]
CASES=['status','dry','no_confirm','freeze_off','budget_available','non100','missing_required','read_denied','bad_width','read_window_changed','bad_target','nonroot','nested','cancel_before','cancel_prewrite','precondition_changed','write_denied','write_refused','write_unknown','missing_after','zero_budget','twice','interval_jump','multiplier_changed','cancel_after','success','ordinary','cli','cli_write_denied','cli_write_unknown','cli_zero_budget','cli_cancel_after']
STRICT=['-fobjc-arc','-fblocks','-Wall','-Werror=nullability-completeness','-Werror=nullability','-Werror=nonnull']
def need(ok,why):
    if not ok:raise AssertionError(why)
def extract():
    probe=(ROOT/'Sources/STProbe.m').read_text()
    flow=probe.split('// BEGIN ST_BUDGET_FLOW_C\n',1)[1].split('// END ST_BUDGET_FLOW_C',1)[0]
    policy=(ROOT/'Sources/STPolicy.m').read_text().split('#pragma mark - one-shot budget claim\n',1)[1]
    main=(ROOT/'Sources/main.m').read_text()
    cli='static int STRunBudget('+main.split('static int STRunBudget(',1)[1].split('\nint main(',1)[0]
    return probe,flow,policy,main,cli

def source_checks():
    probe,flow,policy,main,cli=extract()
    old_writer=probe.split('int STWriteKnob(',1)[1].split('#pragma mark - explicit manual budget action',1)[0]
    tests=[
        ('ordinary writer remains 32-bit','size != sizeof(int32_t)' in old_writer and 'int32_t payload = (int32_t)value;' in old_writer),
        ('ordinary writer retains scoped permission','STPolicyWriteAllowed(error)' in old_writer and 'BOOL STPolicyRuntimeMutationAvailable(void){return STPolicyTargetSupported(NULL);}' in (ROOT/'Sources/STPolicy.m').read_text()),
        ('one separate fixed write',probe.count('sysctlbyname("kern.memorystatus_freeze_budget_multiplier",NULL,NULL,')==1 and 'uint64_t multiplier=100;' in probe),
        ('claim uses atomic compare exchange','atomic_compare_exchange_strong' in policy and 'gBudgetAttemptClaimed' in policy),
        ('explicit confirmation target and root','if(!confirmed)' in policy and 'STPolicyTargetSupported(reason)' in policy and 'geteuid()!=0' in policy),
        ('same-value is effectful','result.error=ops->write100(context);' in flow and 'before==after' not in flow),
        ('only one write invocation',flow.count('ops->write100(context)')==1),
        ('final recheck and cancellation before write',flow.index('ops->read(context,&result.finalCheck)')<flow.index('if(ops->canceled(context)){result.state="canceled_before_submission";',flow.index('result.finalCheck.interval'))<flow.index('result.writeAttempts=1;')),
        ('readback always after submit',flow.index('result.error=ops->write100(context)')<flow.index('result.readbackError=ops->read(context,&result.after)')<flow.index('if(result.error) {')),
        ('no kernel fallback',all(s not in flow+probe.split('#pragma mark - explicit manual budget action',1)[1] for s in ['kwrite','STKernelWrite','STCoreTransaction','STPaths'])),
        ('CLI option isolated','if(budgetConfirmed&&![command isEqual:@"budget"])return EX_USAGE;' in main),
        ('old watch no budget', 'STBudget' not in main.split('static int STRunWatch(',1)[1].split('static void STReportLogTail',1)[0]),
        ('all budget read entries remain nonwrite','YES},' not in probe.split('} kBudgetReads[] = {',1)[1].split('\n};',1)[0].replace(',4,YES},',',4,REQUIRED},').replace(',8,YES},',',8,REQUIRED},')),
        ('CLI shows effect before call',cli.index('cannot be rolled back')<cli.index('STBudgetCommand(')),
        ('after-submit cancellation surfaced','canceledAfterSubmission' in cli and 'return EX_TEMPFAIL' in cli),
        ('native test wired','python3 Tools/test_budget.py --native' in (ROOT/'Tools/check_native.sh').read_text()),
    ]
    # Every budget spec has writable NO, independently of required-read flag.
    rows=probe.split('} kBudgetReads[] = {',1)[1].split('\n};',1)[0]
    need(len(re.findall(r'STReadAuto,0,0,NO}',rows))==11,'11 read-only budget specs')
    ent=plistlib.loads((ROOT/'Packaging/Tool.entitlements').read_bytes())
    tests.append(('CLI experiment entitlement declared',ent.get('com.apple.private.write-kr-experiment-factors') is True))
    for label,value in tests:need(value,label)
    return {'contracts':len(tests)+1,'native_cases_prepared':len(CASES),'device_runtime_proven':False}

def run(cmd,logs,expected=0):
    p=subprocess.run(list(map(str,cmd)),stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True,timeout=90)
    logs.append({'command':list(map(str,cmd)),'exit':p.returncode,'stdout':p.stdout,'stderr':p.stderr})
    if expected==0:need(p.returncode==0,repr(logs[-1]))
    else:need(p.returncode==1 and p.stderr.startswith('BUDGET_FLOW_FAIL '),'mutant must fail the test assertion, not compile/crash')
    return p

def portable():
    summary=source_checks();_,flow,_,_,_=extract();logs=[]
    pre='#include <stdbool.h>\n#include <stdint.h>\n#include <errno.h>\n#include <stddef.h>\n'
    fixture=(ROOT/'Tools/test_budget_flow.c').read_text()
    bad=[('confirmation','if(!confirmed){','if(false&&!confirmed){'),
         ('available-budget','if(value.remaining!=0)','if(false&&value.remaining!=0)'),
         ('same-value-skipped','result.error=ops->write100(context);','result.error=0;'),
         ('replay','result.error=ops->write100(context);','result.error=ops->write100(context); result.error=ops->write100(context);'),
         ('lost-readback','if(result.readbackError){','if(false&&result.readbackError){'),
         ('swallowed-write-error','if(result.error) {','if(false&&result.error) {')]
    with tempfile.TemporaryDirectory(prefix='swaptune-budget-C-') as root:
        folder=Path(root);src=folder/'flow.c';src.write_text(pre+flow+fixture)
        for opt in ['-O0','-O2']:
            binary=folder/('good'+opt)
            run(['cc','-std=c11','-Wall','-Wextra','-Werror',opt,src,'-o',binary],logs)
            p=run([binary],logs);print(p.stdout,end='')
        for name,old,new in bad:
            need(flow.count(old)==1,'unique mutant '+name)
            src.write_text(pre+flow.replace(old,new,1)+fixture);binary=folder/name
            run(['cc','-std=c11','-Wall','-Wextra','-Werror','-O2',src,'-o',binary],logs)
            run([binary],logs,expected=1)
    summary.update(production_flow_sha256=hashlib.sha256(flow.encode()).hexdigest(),portable_compiled_mutants_rejected=len(bad),logs=logs,Apple_executed=False)
    return summary

def native():
    if platform.system()!='Darwin' or os.environ.get('GITHUB_ACTIONS')!='true':
        print('BUDGET_NATIVE_NOT_RUN: approved Apple runner required; local/iSH refused.');return 2
    source_checks();probe,flow,policy,main,cli=extract();logs=[]
    resource.setrlimit(resource.RLIMIT_CORE,(0,0))
    with tempfile.TemporaryDirectory(prefix='swaptune-budget-native-') as temp:
        folder=Path(temp)
        (folder/'BudgetPolicy.inc').write_text(policy)
        (folder/'BudgetCLI.inc').write_text(cli)
        binary=folder/'native'
        cmd=['xcrun','--sdk','macosx','clang',*STRICT,'-I'+str(ROOT/'Sources'),'-I'+str(folder),ROOT/'Tools/test_budget_native.m','-framework','Foundation','-o',binary]
        print('BUDGET_NATIVE_BUILD '+json.dumps(list(map(str,cmd))),flush=True)
        run(cmd,logs)
        for mode in CASES:
            p=run([binary,mode],logs)
            print(p.stdout,end='',flush=True);print(p.stderr,end='',flush=True)
            need(len(re.findall(r'^BUDGET_NATIVE_PASS '+mode+r'; REAL_PROBE_AND_CLAIM_FAKE_SYSCTLS_NOT_DEVICE$',p.stdout,re.M))==1,'actual case missing or duplicated '+mode)
        negative=[('completion', '@"commandCompleted":@(readOK||observed)', '@"commandCompleted":@YES', 'write_denied', 'completion-flag'),
                  ('observed', '@"budgetObservedAfter":@(observed)', '@"budgetObservedAfter":@YES', 'status', 'observed-budget-flag')]
        for label,old,new,mode,marker in negative:
            need(probe.count(old)==1,'unique report mutant '+label)
            mutant=folder/label;mutant.mkdir();(mutant/'STProbe.m').write_text(probe.replace(old,new,1))
            bad=mutant/'bad'
            command=['xcrun','--sdk','macosx','clang',*STRICT,'-I'+str(mutant),'-I'+str(ROOT/'Sources'),'-I'+str(folder),ROOT/'Tools/test_budget_native.m','-framework','Foundation','-o',bad]
            print('BUDGET_NATIVE_BAD_REPORT_BUILD '+json.dumps(list(map(str,command))),flush=True)
            run(command,logs)
            p=subprocess.run([str(bad),mode],stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True,timeout=90,cwd=folder)
            need(p.returncode==-signal.SIGABRT and ('BUDGET_NATIVE_FAIL '+mode+' '+marker) in p.stderr,'false-success report must fail at its exact assertion')
            print('BUDGET_NATIVE_BAD_REPORT_REJECTED '+label,flush=True)
    print('BUDGET_NATIVE_COMPLETE '+str(len(CASES))+' cases 2_bad_reports_rejected; ACTUAL_PROBE_POLICY_CLAIM_CLI_WITH_TEST_TARGET_SYSCALLS; NOT_DEVICE_PERMISSION_PROOF')
    return 0

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    group=parser.add_mutually_exclusive_group();group.add_argument('--native',action='store_true');group.add_argument('--source-only',action='store_true')
    parser.add_argument('--output');args=parser.parse_args()
    if args.native:raise SystemExit(native())
    result=source_checks() if args.source_only else portable()
    if args.output:Path(args.output).write_text(json.dumps(result,indent=2)+'\n')
    print(json.dumps({k:v for k,v in result.items() if k!='logs'},indent=2))
