#!/usr/bin/env python3
"""Six real-source native mutants. Preparation is not native execution."""
import argparse, hashlib, json, os, pathlib, platform, shutil, subprocess, sys, tempfile
sys.dont_write_bytecode=True
HERE=pathlib.Path(__file__).resolve().parent; ROOT=HERE.parents[1]
CASES=(
 ('idle_work','self.window != nil && self.isElementsHidden && self.dyyyMaintenanceApplicationActive','self.window != nil && self.dyyyMaintenanceApplicationActive','ORDINARY_IDLE_NO_TIMER'),
 ('background_work','self.window != nil && self.isElementsHidden && self.dyyyMaintenanceApplicationActive','self.window != nil && self.isElementsHidden','APPLICATION_INACTIVE_ACTIVE_RESTORE'),
 ('pure_hidden_stops','return self.window != nil && self.isElementsHidden && self.dyyyMaintenanceApplicationActive;','return self.window != nil && self.isElementsHidden && self.dyyyMaintenanceApplicationActive && !self.hidden;','ACTIVE_0_2_DEFAULT_FACTORY_SELF_HIDDEN'),
 ('replace_valid','    if (self.checkTimer.isValid) return;\n','','REPEAT_START_AND_UPDATE_REUSE_VALID'),
 ('old_callback_touches_new','if (!strongSelf || strongSelf.checkTimer != timer)','if (!strongSelf)','STALE_TIMER_INVALIDATES_ONLY_ITSELF'),
 ('callback_misses_liveness','if (![strongSelf dyyyShouldRunPeriodicCheck])','if (NO)','CALLBACK_GUARDS_ALL_SEVEN_FALSE_STATES'),
)
def sha(p): return hashlib.sha256(p.read_bytes()).hexdigest()
def main():
    p=argparse.ArgumentParser(); mode=p.add_mutually_exclusive_group(required=True); mode.add_argument('--prepare-only',action='store_true'); mode.add_argument('--require-native',action='store_true'); p.add_argument('--output',required=True); args=p.parse_args()
    out=pathlib.Path(args.output).resolve(); out.mkdir(parents=True,exist_ok=False)
    if args.require_native and (platform.system()!='Darwin' or not shutil.which('xcrun')):
        print('NATIVE_UNAVAILABLE: no native mutants run',file=sys.stderr); return 2
    rows=[]; env=dict(os.environ,PYTHONDONTWRITEBYTECODE='1')
    original=(ROOT/'source/DYYYFloatClearButton.xm').read_text()
    initial={n:sha(ROOT/'source'/n) for n in ('DYYYFloatClearButton.xm','DYYYFloatClearButton.h','DYYYFloatingButtonCoordinator.m')}
    for name,old,new,label in CASES:
        assert original.count(old)==1,(name,'nonunique mutation')
        row={'name':name,'expected_failure_label':label,'native_run':False}
        with tempfile.TemporaryDirectory(prefix='dyyy-timer-mutant-') as temp:
            w=pathlib.Path(temp); source=w/'source'; source.mkdir(); dest=w/'tests/native'; dest.mkdir(parents=True)
            for n in initial: shutil.copyfile(ROOT/'source'/n,source/n)
            for n in ('prepare_native.py','driver.py','harness.m.in'): shutil.copyfile(HERE/n,dest/n)
            def run(variant,prepare):
                cmd=[sys.executable,'-S',str(dest/'driver.py'),'--prepare-only' if prepare else '--require-native']
                if not prepare: cmd+=['--case',label]
                r=subprocess.run(cmd,capture_output=True,env=env,timeout=190)
                (out/(name+'-'+variant+'.log')).write_bytes(r.stdout+r.stderr)
                if not prepare:
                    report=json.loads((dest/'generated/NATIVE-RESULT.json').read_text())
                    shutil.copyfile(dest/'generated/NATIVE-RESULT.json',out/(name+'-'+variant+'.json'))
                    return r,report
                return r,None
            good,report=run('good',args.prepare_only)
            assert good.returncode==0,(name,'good did not pass')
            if not args.prepare_only:
                assert report['status']=='PASS' and report['native_executed'] and report['labels_passed']==[label] and report['native_exit']==0,(name,'invalid good')
            (source/'DYYYFloatClearButton.xm').write_text(original.replace(old,new))
            bad,badreport=run('bad',args.prepare_only)
            if args.prepare_only:
                assert bad.returncode==0,(name,'bad extraction failed; not behavior')
            else:
                assert bad.returncode==1 and badreport['compile_exit']==0 and badreport['native_executed'] and badreport['native_exit']==1 and badreport['status']=='BEHAVIOR_FAILED' and badreport['labels_failed']==[label] and badreport['native_passed']==0 and badreport['assertions']>0,(name,'bad failed wrong phase',badreport)
                row['native_run']=True; row['good_exit']=0; row['bad_exit']=1
            row['bad_source_sha256']=sha(source/'DYYYFloatClearButton.xm'); rows.append(row)
        print('PREPARED_NATIVE_MUTANT_ONLY' if args.prepare_only else 'PASS_REAL_NATIVE_SOURCE_MUTANT',name,flush=True)
    assert initial=={n:sha(ROOT/'source'/n) for n in initial},'product source changed'
    (out/'RESULT.json').write_text(json.dumps({'status':'PREPARED_NATIVE0' if args.prepare_only else 'PASS_NATIVE_REAL_MUTANTS','native_executed':not args.prepare_only,'native_bad_passes':0 if args.prepare_only else len(rows),'source_sha256':initial,'cases':rows},indent=2)+'\n')
    return 0
if __name__=='__main__': sys.exit(main())
