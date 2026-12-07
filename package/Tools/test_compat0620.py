#!/usr/bin/env python3
"""Production header behavior + exact wiring checks, never iOS or device execution."""
from pathlib import Path
import hashlib,json,subprocess,tempfile
S=Path(__file__).resolve().parents[1]
def main():
 safety=(S/'Sources/STSafetyCore.h').read_text();path=(S/'Sources/STBandPathCore.h').read_text()
 band=(S/'Sources/STBand.m').read_text();kernel=(S/'Sources/STKernel.m').read_text();loc=(S/'Sources/STLocate.m').read_text()
 start=band.index('static BOOL STBandMainPath(');end=band.index('static NSDictionary *STBandInfo(',start);entry=band[start:end]
 assert 'return STBPClassify(path.UTF8String)==STBPMain;' in entry
 assert all(x not in entry for x in ('stringByStandardizingPath','rootfs(', 'jbroot(', 'realpath','NSUUID'))
 assert '[a[@"executable"] isEqual:b[@"executable"]]' in band
 assert '[path isEqual:again]' in band and '!info[@"NSExtension"]' in band and 'CFBundleExecutable' in band
 assert 'STBPReason(STBPClassify(path.UTF8String))' in band and 'if(used++>=16)break;' in band
 assert 'STCoreConstantsDecode(words,11,&decoded)' in kernel and 'values.virtualSize=decoded.virtSize;' in kernel
 assert 'STSIObserve(true,constants.staticBase,constants.kernelBase,constants.slide,&ops,observation)' in loc
 assert '(void)address;(void)value;return NO;' in kernel
 changes=[
  ('restore-required-size','safety','if (c.virtSize&&(', 'if (true&&(', 'optional-zero-not-invented',None),
  ('accept-bad-size','safety','if (c.virtSize&&(', 'if (false&&(', 'invalid-nonzero-size-rejected',None),
  ('ignore-base-relation','safety','if (c.staticBase>UINT64_MAX-c.slide || c.base!=c.staticBase+c.slide)','if (false)','base-relation-rejected',None),
  ('ignore-uuid','path','if(!STBPUUIDValid(tail,(size_t)(a-tail)))','if(false)','bad-path-rejected','uuid'),
  ('ignore-unsafe-component','path',"if(i<n&&(c<32||c==127||c=='\\\\'))return STBPUnsafeText;","if(false)",'bad-path-rejected','unsafe'),
  ('accept-nested-path','path','if(!b||!b[1]||strchr(b+1,\'/\'))','if(!b||!b[1])','bad-path-rejected','shape'),
  ('accept-unsupported-prefix','path','"/var/containers/Bundle/Application/"','"/Applications/"','bad-path-rejected','prefix'),
 ]
 rows=[]
 with tempfile.TemporaryDirectory(prefix='st-compat0620-') as tmp:
  d=Path(tmp)
  for name,opt,mutation,label,target in [('good-O0','-O0',None,None,None),('good-O2','-O2',None,None,None)]+[(n,'-O2',(f,a,b),tag,target) for n,f,a,b,tag,target in changes]:
   a=safety;b=path
   if mutation:
    which,old,new=mutation;t=a if which=='safety' else b;assert t.count(old)==1,(name,'anchor')
    if which=='safety':a=t.replace(old,new)
    else:b=t.replace(old,new)
   (d/'STSafetyCore.h').write_text(a);(d/'STBandPathCore.h').write_text(b)
   exe=d/name;cmd=['cc','-std=c11','-Wall','-Wextra','-Werror',opt,'-I'+str(d),str(S/'Tools/test_compat0620.c'),'-o',str(exe)]
   print('COMPAT_STAGE '+name,flush=True)
   r=subprocess.run(cmd,capture_output=True,text=True,timeout=120);assert r.returncode==0,(name,'compile',r.stderr)
   r=subprocess.run([str(exe),target] if target else [str(exe)],capture_output=True,text=True,timeout=30)
   assert r.returncode==(73 if mutation else 0),(name,'exit',r.returncode,r.stdout,r.stderr)
   if label:
    expected=('COMPAT_FAIL targeted-path-rejected\n') if target else ('COMPAT_FAIL '+label+'\n')
    assert r.stderr==expected and not r.stdout,(name,'exact-label',r.stdout,r.stderr)
   rows.append(dict(name=name,exit=r.returncode,stdout=r.stdout,stderr=r.stderr,target=target))
 print(json.dumps(dict(mode='REAL_PRODUCTION_HEADERS_FAKE_DEPENDENCY_DATA',results=rows,mutants_rejected=len(changes),source_sha256={n:hashlib.sha256((S/n).read_bytes()).hexdigest() for n in ('Sources/STSafetyCore.h','Sources/STBandPathCore.h','Sources/STBand.m')},Apple=0,device=0),indent=2))
def adapter_specs():
 return [('STKernel.m','BOOL STKernelConstantsReadDetailed(', 'BOOL STKernelReadBufferDetailed('),
         ('STBand.m','static BOOL STBandMainPath(', 'static NSDictionary *STBandInfo('),
         ('STBand.m','static BOOL STBandMainInfo(', 'static NSDictionary *STBandKeyboardIdentity(')]

def prepare_adapters():
 from native_context import extract,render
 fixture=S/'Tools/test_compat0620_native.m';code,manifest=extract(S,adapter_specs())
 assert 'STCoreConstantsDecode(words,11,&decoded)' in code and 'STBPClassify(path.UTF8String)' in code
 mutations=[('reported-size',( 'values.virtualSize=decoded.virtSize;','values.virtualSize=1;'),'zero-size-adapter'),
            ('null-guard',('if(!bytes||[path lengthOfBytesUsingEncoding:NSUTF8StringEncoding]!=strlen(bytes))','if(!bytes)'),'embedded-null-adapter'),
            ('extension-info',('&&!info[@"NSExtension"];',';'),'extension-info-refused')]
 for n,m,label in mutations:
  render(S,fixture,'#include "CompatAdapters.inc"',adapter_specs(),m)
  assert '"'+label+'"' in fixture.read_text()
 render(S,fixture,'#include "CompatAdapters.inc"',adapter_specs())
 return fixture,mutations,manifest

def native():
 import os,platform,resource
 if platform.system()!='Darwin' or os.environ.get('GITHUB_ACTIONS')!='true':
  print('COMPAT_NATIVE_NOT_RUN: approved Darwin GitHub runner required');return 2
 from native_context import materialize
 fixture,mutations,_=prepare_adapters();resource.setrlimit(resource.RLIMIT_CORE,(0,0))
 with tempfile.TemporaryDirectory(prefix='st-compat-native-') as tmp:
  d=Path(tmp)
  for name,change,label in [('good',None,None)]+mutations:
   primary=materialize(S,fixture,'#include "CompatAdapters.inc"',adapter_specs(),d/name,change);exe=d/(name+'-exe')
   cmd=['xcrun','--sdk','macosx','clang','-fobjc-arc','-fblocks','-Wall','-Werror=implicit-function-declaration','-Werror=incompatible-pointer-types','-I'+str(S/'Sources'),'-I'+str(d/name),str(primary),'-framework','Foundation','-o',str(exe)]
   print('COMPAT_NATIVE_BUILD '+name,flush=True);subprocess.run(cmd,check=True,timeout=120)
   r=subprocess.run([str(exe)],capture_output=True,text=True,timeout=30)
   assert r.returncode==(-6 if label else 0),(name,r.returncode,r.stdout,r.stderr)
   if label:assert r.stderr=='COMPAT_NATIVE_FAIL '+label+'\n' and not r.stdout,(name,r.stderr)
   else:assert r.stdout=='COMPAT_NATIVE_PASS 14 checks; REAL_ADAPTERS_FAKE_DATA_NOT_DEVICE\n' and not r.stderr
   print('COMPAT_NATIVE_RESULT '+json.dumps(dict(name=name,returncode=r.returncode,stdout=r.stdout,stderr=r.stderr)),flush=True)
 print('COMPAT_NATIVE_COMPLETE GOOD_AND_3_LABELED_SIGABRT_NOT_DEVICE');return 0

if __name__=='__main__':
 import argparse,sys
 p=argparse.ArgumentParser();p.add_argument('--native',action='store_true');args=p.parse_args()
 if args.native:sys.exit(native())
 fixture,variants,manifest=prepare_adapters()
 print(json.dumps(dict(prepared_adapter_ranges=manifest,Apple_executed=False,negative_adapters_prepared=len(variants)),indent=2))
 main()
