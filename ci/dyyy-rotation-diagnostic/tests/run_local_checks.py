#!/usr/bin/env python3
"""Host-only syntax / actual C policy tests. Never build an iOS target."""
from pathlib import Path
import argparse,hashlib,json,os,platform,shutil,subprocess,sys,tempfile
HERE=Path(__file__).resolve().parent;ROOT=HERE.parents[2];SRC=ROOT/'debs/DYYY'
H=lambda b:hashlib.sha256(b).hexdigest()
def main():
 p=argparse.ArgumentParser();p.add_argument('--output',required=True);a=p.parse_args();out=Path(a.output);out.mkdir(parents=True,exist_ok=False);rows=[]
 def run(label,cmd,limit=40):
  r=subprocess.run(cmd,capture_output=True,text=True,timeout=limit);(out/(label+'.log')).write_text(r.stdout+r.stderr)
  rows.append({'label':label,'exit':r.returncode,'command':cmd,'log_sha256':H((r.stdout+r.stderr).encode())});assert r.returncode==0,(label,r.stderr[-3000:])
 result={'state':'INCOMPLETE','rows':rows,'ios_compiled':False,'uikit_executed':False}
 try:
  with tempfile.TemporaryDirectory(prefix='dyyy-trace-host-') as d:
   d=Path(d);(d/'UIKit').mkdir();(d/'QuartzCore').mkdir();(d/'objc').mkdir()
   (d/'UIKit/UIKit.h').write_bytes((HERE/'syntax_UIKit.h').read_bytes());(d/'QuartzCore/QuartzCore.h').write_text('#import <UIKit/UIKit.h>\n');(d/'objc/runtime.h').write_text('#import <UIKit/UIKit.h>\n')
   if platform.system()=='Darwin':
    # Apple clang selects the native macOS runtime; GNUstep v2 is ELF-only here.
    compiler=['xcrun','clang'];runtime=[]
   else:
    compiler=['clang'];runtime=['-fobjc-runtime=gnustep-2.0']
   cmd=compiler+['-x','objective-c']+runtime+['-fobjc-arc','-fblocks','-fobjc-exceptions','-fsyntax-only','-Werror','-Wno-objc-root-class','-Wno-nullability-completeness','-Wno-incompatible-pointer-types','-I'+str(d),'-I'+str(SRC),str(SRC/'DYYYRotationTrace.m')]
   run('actual-objc-arc-host-syntax',cmd)
   for opt in ['-O0','-O2']:
    exe=d/('policy'+opt[1:]);run('policy-build'+opt,['cc','-std=c11','-Wall','-Wextra','-Werror',opt,'-I'+str(SRC),str(HERE/'test_trace_policy.c'),'-lm','-o',str(exe)])
    run('policy-run'+opt,[str(exe)])
   # Compile actual policy mutants. These must compile, then fail behavior assertions.
   original=(SRC/'DYYYRotationTracePolicy.h').read_text();bad=[('no-reset','s->geometry=0;s->control=0;',''),('stale-end','if (s && s->epoch==epoch)','if (s && epoch)'),('no-expiry','&& now-s->started<=DYYY_TRACE_EPOCH_SECONDS',''),('lost-completion-reset','s->completion_seen=false;','')]
   for label,before,after in bad:
    assert original.count(before)==1,label;m=d/label;m.mkdir();(m/'DYYYRotationTracePolicy.h').write_text(original.replace(before,after,1));exe=m/'policy'
    run('mutant-build-'+label,['cc','-std=c11','-O0','-I'+str(m),str(HERE/'test_trace_policy.c'),'-lm','-o',str(exe)])
    r=subprocess.run([str(exe)],capture_output=True,text=True,timeout=15);assert r.returncode!=0 and 'Assertion' in r.stderr,(label,r.returncode,r.stderr)
    (out/('mutant-run-'+label+'.log')).write_text(r.stdout+r.stderr);rows.append({'label':'mutant-run-'+label,'exit':r.returncode,'rejected_by_behavior':True})
  result['state']='HOST_SYNTAX_POLICY_AND_REAL_MUTANTS_PASS'
 except BaseException as e:result.update(state='FAILED_OR_INTERRUPTED',error=repr(e));raise
 finally:
  result['inputs']={str(p.relative_to(ROOT)):H(p.read_bytes()) for p in [SRC/'DYYYRotationTrace.m',SRC/'DYYYRotationTrace.h',SRC/'DYYYRotationTracePolicy.h',SRC/'DYYYRotationTraceStore.h',HERE/'test_trace_policy.c',HERE/'syntax_UIKit.h']}
  (out/'RESULT.json').write_text(json.dumps(result,indent=2)+'\n')
 print(result['state'])
if __name__=='__main__':main()
