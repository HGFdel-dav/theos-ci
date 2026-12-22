#!/usr/bin/env python3
"""Apple-native storage/policy plus exact iOS target syntax; NEVER runs iOS code."""
from pathlib import Path
import argparse,hashlib,importlib.util,json,os,platform,re,shutil,subprocess,sys
if sys.flags.optimize: raise SystemExit('optimized Python refused')
HERE=Path(__file__).resolve().parent
PARENT=HERE.parent
sys.path.insert(0,str(PARENT))
import identity
spec=importlib.util.spec_from_file_location('dyyy45_diagnostic_context',PARENT/'joint/diagnostics/run.py')
diagnostic_context=importlib.util.module_from_spec(spec);spec.loader.exec_module(diagnostic_context)
STATUS='APPLE43_CARRIER_STORAGE_POLICY_AND_TARGET_SYNTAX_PASS_NOT_UIKIT_RUNTIME'
CFLAGS=['-std=c11','-O2','-Wall','-Wextra','-Werror','-pedantic','-D_DARWIN_C_SOURCE=1']
def need(ok,msg):
 if not ok: raise ValueError(msg)
def sha(path):
 h=hashlib.sha256()
 with path.open('rb') as f:
  for b in iter(lambda:f.read(65536),b''):h.update(b)
 return h.hexdigest()
def context():
 need(platform.system()=='Darwin' and platform.machine()=='x86_64','Darwin Intel native runner required; no host fallback')
 ctx=diagnostic_context.context()
 mac=Path(subprocess.check_output(['/usr/bin/xcrun','--sdk','macosx','--show-sdk-path'],text=True,timeout=30).strip()).resolve(strict=True)
 need((mac/'usr/include/stdlib.h').is_file(),'macOS SDK missing standard C header')
 sudo=Path('/usr/bin/sudo');need(sudo.is_file(),'controlled root fixture test requires sudo')
 q=subprocess.run([str(sudo),'-n','/usr/bin/true'],capture_output=True,timeout=10)
 need(q.returncode==0,'noninteractive root fixture test unavailable')
 ctx.update(mac_sdk=str(mac),machine=platform.machine(),system=platform.system(),python=sys.version,euid=os.geteuid())
 return ctx
def parse_store(text,cases,skips,build):
 pattern=re.escape(build)+r': cases=(\d+) checks=(\d+) failures=(\d+) skips=(\d+) expected-orphans=(\d+)'
 rows=re.findall('^'+pattern+'$',text,re.M)
 need(len(rows)==1,'one exact store summary required')
 c,k,f,s,o=map(int,rows[0]);need(c==cases and f==0 and s==skips,'native store coverage/failure/skip mismatch')
 need(k>=800 if cases==64 else k>=1080,'store assertion floor')
 need(o==(0 if cases==64 else 10),'orphan fault coverage mismatch')
 return dict(cases=c,checks=k,failures=f,skips=s,expected_orphans=o)
def parse_unittest(text,expected):
 rows=re.findall(r'^Ran (\d+) tests in [^\n]+$',text,re.M)
 need(rows==[str(expected)] and re.search(r'^OK$',text,re.M) and not re.search(r'^(?:FAILED|OK \(|skipped=)',text,re.M),'exact unittest summary required without skips')
 return {'tests':expected,'failures':0,'skips':0}
def check_result(report,source_commit,base_dir=None):
 need(report.get('status')==STATUS and report.get('source_commit')==source_commit,'carrier gate result/source binding')
 need(report.get('native_storage_executed') is True and report.get('ios_target_syntax_only') is True and report.get('uikit_runtime_executed') is False,'carrier gate boundary')
 need(report.get('source_before_after_exact') is True,'source changed during carrier gate')
 rows=report.get('rows',[])
 names={'store-production-build','store-fault-build','store-production-user','store-fault-user','store-production-owner','store-fault-owner','policy-build','policy-run','protocol','disk-protocol','policy-mutants','trace-arm64-diag','trace-arm64-release','trace-arm64e-diag','trace-arm64e-release','store-arm64','store-arm64e'}
 need(len(rows)==len(names) and {x.get('name') for x in rows}==names,'carrier gate exact executed matrix')
 need(all(x.get('rc')==0 and x.get('pass') is True and re.fullmatch(r'[0-9a-f]{64}',x.get('log_sha256','')) for x in rows),'carrier gate incomplete/failing row')
 ctx=report.get('context',{})
 need(ctx.get('system')=='Darwin' and ctx.get('machine')=='x86_64' and ctx.get('compiler_version','').startswith('Apple clang version '),'carrier gate native context')
 need(ctx.get('sdk_settings',{}).get('Version')=='15.5' and ctx.get('sdk_settings',{}).get('CanonicalName')=='iphoneos15.5','carrier gate SDK context')
 before=report.get('source_before',{});need(before.get('commit')==source_commit and before==report.get('source_after',{}),'carrier gate identity receipts')
 store={'store-production-user':(64,'user'),'store-fault-user':(117,'user'),'store-production-owner':(64,'owner'),'store-fault-owner':(117,'owner')}
 for name,(cases,role) in store.items():
  row=next(x for x in rows if x['name']==name);data=row.get('summary',{})
  need(data.get('cases')==cases and data.get('failures')==0,'store summary missing/wrong '+name)
  skips=2 if role=='user' and ctx.get('euid')!=0 else 0
  need(data.get('skips')==skips and data.get('expected_orphans')==(10 if cases==117 else 0),'store skip/orphan mismatch '+name)
  need(data.get('checks',0)>=(1080 if cases==117 else 800),'store assertion floor '+name)
 for name,tests in [('protocol',28),('disk-protocol',5)]:
  need(next(x for x in rows if x['name']==name).get('summary')=={'tests':tests,'failures':0,'skips':0},'protocol matrix incomplete '+name)
 need(next(x for x in rows if x['name']=='policy-run').get('summary')=={'assertions':53},'production policy incomplete')
 mutant=next(x for x in rows if x['name']=='policy-mutants').get('summary',{})
 need(mutant.get('status')=='PASS' and len(mutant.get('rows',[]))==6 and all(x.get('compile_rc')==0 and x.get('runtime_rc')==1 and x.get('runtime_rejected') is True for x in mutant['rows']),'mutation matrix incomplete')
 if base_dir is None:return True # protocol-only schema test; build path supplies real disk directory
 for row in rows:
  name=row['name'];log=Path(base_dir)/row['log']
  need(log.is_file() and not log.is_symlink() and sha(log)==row['log_sha256'],'missing/changed native gate log '+name)
  text=log.read_text(errors='replace')
  if name in store:
   cases,role=store[name];skips=2 if role=='user' and ctx.get('euid')!=0 else 0;build='production-no-wrappers' if cases==64 else 'fault-enabled-real-core'
   parsed=parse_store(text,cases,skips,build);need(parsed==row.get('summary'),'store disk/JSON summary mismatch '+name)
   need(parsed['checks'] >= (1080 if cases==117 else 800),'store assertion floor '+name)
  elif name=='policy-run':need(re.findall(r'^POLICY_ASSERTIONS_PASS (\d+) ',text,re.M)==['53'] and row.get('summary')=={'assertions':53},'policy result mismatch')
  elif name in ('protocol','disk-protocol'):
   expected=28 if name=='protocol' else 5;need(parse_unittest(text,expected)==row.get('summary'),'protocol result mismatch '+name)
  elif name.startswith('store-') and name.endswith('-build'):
   need(row.get('command',[None])[0]==ctx.get('compiler') and 'error:' not in text.lower(),'store compile receipt mismatch '+name)
  elif name=='policy-build':need(row.get('command',[None])[0]==ctx.get('compiler') and 'error:' not in text.lower(),'policy compile receipt mismatch')
  elif name=='policy-mutants':
   data=row.get('summary',{});need(data.get('status')=='PASS' and len(data.get('rows',[]))==6 and all(x.get('compile_rc')==0 and x.get('runtime_rc')==1 and x.get('runtime_rejected') is True for x in data['rows']),'mutant receipt incomplete')
   payload=json.loads(Path(base_dir,'scratch','checks','mutants','RESULT.json').read_text());need(payload==data,'mutant disk/JSON summary mismatch')
 for fname,count in [('disk-inner-compiler.json',1),('mutants-inner-compiler.json',6)]:
  inner=json.loads(Path(base_dir,fname).read_text())
  need(inner.get('status')=='REAL_HOST_COMPILER_PINNED_TEST_SCRIPT_UNCHANGED' and inner.get('compiler')==ctx.get('compiler') and inner.get('mac_sdk')==ctx.get('mac_sdk') and inner.get('expected_compiler_calls')==count and len(inner.get('commands',[]))==count and inner.get('before_sha256')==inner.get('after_sha256'),'inner compiler evidence incomplete '+fname)
  for command in inner['commands']:
   need(command[0]==ctx.get('compiler') and '-D_DARWIN_C_SOURCE=1' in command and command[command.index('-isysroot')+1]==ctx.get('mac_sdk'),'inner compiler/SDK/feature macro mismatch '+fname)
 need(report.get('root_fixture_cleanup') is True and not (Path(base_dir)/'scratch/root-fixtures').exists(),'root-owned temp fixtures not removed')
 return True

def execute(source,out,ctx):
 before=identity.verify(source);need(before['status']=='EXACT_41_1_45_SOURCE_PIN_PASS','source identity status')
 report=dict(status='INCOMPLETE',source_commit=before['commit'],source_before=before,context=ctx,rows=[],
             native_storage_executed=False,ios_target_syntax_only=True,uikit_runtime_executed=False,source_before_after_exact=False)
 def save(): (out/'RESULT.json').write_text(json.dumps(report,sort_keys=True,indent=2)+'\n')
 save();scratch=out/'scratch';scratch.mkdir();mirror=scratch/'source'
 (mirror/'debs').mkdir(parents=True);(mirror/'ci').mkdir()
 shutil.copytree(source/'debs/DYYY',mirror/'debs/DYYY')
 shutil.copytree(source/'ci/dyyy-carrier-retention',mirror/'ci/dyyy-carrier-retention')
 product=source/'debs/DYYY';tests=mirror/'ci/dyyy-carrier-retention'
 # Mirroring changes no fixture assertions/semantics; logs and all compiler output
 # go outside the immutable Git checkout and all Python invocations use -B.
 def run(name,cmd,timeout=180):
  log=out/(name+'.log')
  with log.open('wb') as f:
   try:q=subprocess.run([str(x) for x in cmd],stdout=f,stderr=subprocess.STDOUT,timeout=timeout,env={**os.environ,'PYTHONDONTWRITEBYTECODE':'1'}) ; rc=q.returncode
   except subprocess.TimeoutExpired:rc=124
  row={'name':name,'command':[str(x) for x in cmd],'rc':rc,'pass':rc==0,'log':log.name,'log_sha256':sha(log)};report['rows'].append(row);save()
  need(rc==0,name+' failed or NOTRUN (inspect '+log.name+')')
  return row,log.read_text(errors='replace')
 cc=ctx['compiler'];host=[cc,*CFLAGS,'-isysroot',ctx['mac_sdk'],'-I'+str(product)]
 rootfix=scratch/'root-fixtures';rootfix.mkdir()
 try:
  for suffix,define,cases,build in [('production',[],64,'production-no-wrappers'),('fault',['-DDYYY_CE_STORE_TESTING'],117,'fault-enabled-real-core')]:
   binary=scratch/('store-'+suffix)
   run('store-'+suffix+'-build',host+define+[product/'DYYYCarrierEvidenceStore.c',tests/'store/store_tests.c','-o',binary])
   for role,expected_skips in [('user',0 if ctx['euid']==0 else 2),('owner',0)]:
    fixture=(scratch if role=='user' else rootfix)/('fixtures-'+suffix+'-'+role);fixture.mkdir()
    cmd=([str(binary),str(fixture)] if role=='user' else ['/usr/bin/sudo','-n','--',str(binary),str(fixture)])
    row,text=run('store-'+suffix+'-'+role,cmd)
    row['summary']=parse_store(text,cases,expected_skips,build);save()
  policy=scratch/'policy'
  run('policy-build',host+[tests/'policy_tests.c','-o',policy])
  row,text=run('policy-run',[policy]);need(re.findall(r'^POLICY_ASSERTIONS_PASS (\d+) ',text,re.M)==['53'],'exact production policy assertions')
  row['summary']={'assertions':53};save()
  row,text=run('protocol',[sys.executable,'-B',tests/'test_protocol.py']);row['summary']=parse_unittest(text,28);save()
  row,text=run('disk-protocol',[sys.executable,'-B',HERE/'host_python.py','--tests',tests,'--kind','disk','--compiler',cc,'--sdk',ctx['mac_sdk'],'--receipt',out/'disk-inner-compiler.json']);row['summary']=parse_unittest(text,5);save()
  row,text=run('policy-mutants',[sys.executable,'-B',HERE/'host_python.py','--tests',tests,'--kind','mutants','--compiler',cc,'--sdk',ctx['mac_sdk'],'--receipt',out/'mutants-inner-compiler.json'])
  m=json.loads((mirror.parent/'checks/mutants/RESULT.json').read_text());need(m['status']=='PASS' and len(m['rows'])==6 and all(r.get('compile_rc')==0 and r.get('runtime_rc')==1 and r.get('runtime_rejected') is True for r in m['rows']),'native policy mutation matrix incomplete')
  row['summary']=m;save()
  report['native_storage_executed']=True;save()
  for arch in ('arm64','arm64e'):
   for enabled in (True,False):
    name='trace-'+arch+('-diag' if enabled else '-release')
    cache=scratch/('modules-'+name)
    cmd=diagnostic_context.command(ctx,product,product/'DYYYPreviewPathTrace.m',cache,arch)
    if not enabled:cmd=[x for x in cmd if x!='-DDYYY_LIVE_PREVIEW_DIAGNOSTICS=1']
    run(name,cmd)
   run('store-'+arch,[cc,'-fsyntax-only','-x','c','-std=c11','-D_DARWIN_C_SOURCE=1','-Wall','-Wextra','-Werror','-pedantic','-target',arch+'-apple-ios14.0','-isysroot',ctx['sdk'],'-I'+str(product),product/'DYYYCarrierEvidenceStore.c'])
  after=identity.verify(source);need(after==before,'immutable source changed during carrier gate')
  report['source_after']=after;report['source_before_after_exact']=True
  report['status']=STATUS;save()
 finally:
  # Restricted solely to the unique root-owned fixture folder created above;
  # never operate on the source checkout, user home, or an arbitrary input path.
  need(rootfix.parent==scratch and rootfix.name=='root-fixtures' and not rootfix.is_symlink(),'root cleanup path')
  q=subprocess.run(['/usr/bin/sudo','-n','/bin/rm','-rf','--',str(rootfix)],capture_output=True,timeout=30)
  need(q.returncode==0 and not rootfix.exists(),'root fixture cleanup failed')
  report['root_fixture_cleanup']=True;save()
 check_result(report,before['commit'],out);save()
 return report

def main(argv=None):
 ap=argparse.ArgumentParser();ap.add_argument('--source',type=Path);ap.add_argument('--output',type=Path)
 ap.add_argument('--check-result',type=Path);ap.add_argument('--source-commit')
 a=ap.parse_args(argv)
 if a.check_result:
  need(a.source_commit is not None,'result commit required');report=json.loads(a.check_result.read_text());check_result(report,a.source_commit,a.check_result.parent)
  print('APPLE43_CARRIER_RECEIPT_BOUND');return 0
 need(a.source is not None and a.output is not None,'source/output required')
 source=a.source.resolve(strict=True);out=a.output.resolve();need(not out.exists(),'fresh output required');out.mkdir(parents=True)
 try:ctx=context()
 except (ValueError,RuntimeError,FileNotFoundError) as e:
  (out/'RESULT.json').write_text(json.dumps({'status':'NOTRUN','native_storage_executed':False,'uikit_runtime_executed':False,'reason':str(e)},indent=2)+'\n')
  print('APPLE43_CARRIER_NATIVE_NOTRUN',str(e));return 3
 try:report=execute(source,out,ctx)
 except BaseException as e:
  path=out/'RESULT.json';r=json.loads(path.read_text()) if path.exists() else {}
  r.update(status='FAILED_OR_INTERRUPTED',reason=type(e).__name__+': '+str(e));path.write_text(json.dumps(r,indent=2)+'\n');raise
 print(report['status']);return 0
if __name__=='__main__':raise SystemExit(main())
