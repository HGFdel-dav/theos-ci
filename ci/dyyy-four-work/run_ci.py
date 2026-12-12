#!/usr/bin/env python3
"""Four scoped gates plus unchanged legacy baseline regressions; native required by default."""
import argparse,hashlib,io,json,os,pathlib,shutil,subprocess,sys,tempfile,platform,ast
sys.dont_write_bytecode=True
ROOT=pathlib.Path(__file__).resolve().parents[2];C=ROOT/'ci/dyyy-four-work';PARENT='1af76b69347d0dab7162f290ae74eb6325c2dfe2'
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def inventory(root):return {str(p.relative_to(root)):(sha(p),p.stat().st_mode&511) for p in sorted(root.rglob('*')) if p.is_file()}
def require(ok,msg):
 if not ok:raise ValueError(msg)
def baseline(dest):
 m=json.loads((C/'baseline-delivered.json').read_text());require(m['commit']==PARENT,'baseline commit differs');files=m['files'];require(len(files)==112,'baseline112 required')
 entries={}
 for line in subprocess.check_output(['git','ls-tree','-rz',PARENT],cwd=ROOT,timeout=40).split(b'\0'):
  if line:
   attrs,name=line.split(b'\t',1);entries[name.decode()]=tuple(x.decode() for x in attrs.split())
 names=sorted(files);oids=[]
 for name in names:
  row=files[name];mode,kind,oid=entries[name];require(kind=='blob' and mode==row['mode'] and oid==row['git_blob'],'baseline Git identity differs '+name);oids.append(oid)
 raw=subprocess.check_output(['git','cat-file','--batch'],cwd=ROOT,input=('\n'.join(oids)+'\n').encode(),timeout=60);s=io.BytesIO(raw)
 for name,oid in zip(names,oids):
  header=s.readline().split();require(len(header)==3 and header[0].decode()==oid and header[1]==b'blob','baseline header differs');data=s.read(int(header[2]));require(s.read(1)==b'\n','baseline truncated');r=files[name]
  require(len(data)==r['bytes'] and hashlib.sha256(data).hexdigest()==r['sha256'],'baseline bytes differ '+name);p=dest/name;p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(data);os.chmod(p,int(r['mode'][-3:],8))
 require(not s.read(),'extra baseline bytes')
def main():
 # Registered rotation release: verify actual new methods, then run the exact prior full gate.
 if (C/'tests/rotation_projection.json').is_file():
  return subprocess.call([sys.executable,'-S',str(C/'tests/run_rotation_ci.py'),*sys.argv[1:]])
 p=argparse.ArgumentParser();p.add_argument('--source-only',action='store_true');p.add_argument('--output',required=True);a=p.parse_args()
 if not a.source_only and (platform.system()!='Darwin' or not shutil.which('xcrun')):print('REQUIRED_NATIVE_UNAVAILABLE executed=0',file=sys.stderr);return 2
 out=pathlib.Path(a.output).resolve();out.mkdir(parents=True,exist_ok=False);stages=[];actual=inventory(ROOT/'debs/DYYY');env=dict(os.environ,PYTHONDONTWRITEBYTECODE='1',GIT_TERMINAL_PROMPT='0',GIT_NO_LAZY_FETCH='1');env.pop('DYYY_FOUR_SOURCE',None)
 def run(label,cmd,childenv=None,limit=240):
  log=out/(label+'.log')
  with log.open('wb') as f:r=subprocess.run(cmd,stdout=f,stderr=subprocess.STDOUT,env=childenv or env,timeout=limit)
  stages.append({'label':label,'command':cmd,'exit':r.returncode,'sha256':sha(log)});(out/'STAGES.json').write_text(json.dumps(stages,indent=2)+'\n');print('STAGE',label,'exit',r.returncode,flush=True)
  require(r.returncode==0,label+' failed; no retry')
 run('exact-inputs-real-git',[sys.executable,'-S',str(C/'test_inputs.py')])
 run('single-symbol-source-scope',[sys.executable,'-S',str(C/'test_hardening_source.py')])
 run('hotpath-source-scope',[sys.executable,'-S',str(C/'test_hotpath_source.py')])
 run('hotpath-source-bad-8',[sys.executable,'-S',str(C/'run_hotpath_mutations.py'),str(out/'hotpath-mutants')])
 with tempfile.TemporaryDirectory(prefix='dyyy-four-complete-') as t:
  w=pathlib.Path(t);baseline(w/'before');shutil.copytree(ROOT/'debs',w/'candidate/debs');shutil.copytree(C/'tests',w/'tests',ignore=shutil.ignore_patterns('__pycache__'));(w/'evidence').mkdir();(w/'ci/dyyy-cpu-work').mkdir(parents=True);shutil.copyfile(ROOT/'ci/dyyy-cpu-work/run_ci.py',w/'ci/dyyy-cpu-work/run_ci.py');shutil.copyfile(ROOT/'ci/dyyy-cpu-work/baseline-delivered.json',w/'ci/dyyy-cpu-work/baseline-delivered.json')
  scope=json.loads((C/'SCOPE.json').read_text());b=inventory(w/'before/debs/DYYY');changed={n for n in actual if actual[n]!=b[n]};require(set(actual)==set(b) and changed==set(scope['changed']),'product path or scope differs')
  for n,row in scope['changed'].items():require(actual[n]==(row['candidate_sha256'],row['mode']) and b[n]==(row['before_sha256'],row['mode']),'approved scope identity differs '+n)
  for label,script in [('speed-source','test_speed_local.py'),('four-source','test_four_source.py')]:run(label,[sys.executable,'-S',str(w/'tests'/script)])
  run('speed-source-bad-8',[sys.executable,'-S',str(w/'tests/run_speed_mutations.py'),str(out/'speed-mutants')])
  run('four-source-bad-11',[sys.executable,'-S',str(w/'tests/run_four_mutations.py'),str(out/'four-mutants')])
  for script in ['prepare_speed_native.py','prepare_config_native.py','prepare_lifecycle_native.py','prepare_comment_coordinator.py','prepare_native_mutations.py']:run(script,[sys.executable,'-S',str(w/'tests'/script)])
  for script in ['test_native_preparation.py','test_lifecycle_preparation.py','test_four_native_driver.py','test_extra_preparation.py']:
   child=dict(env,DYYY_ARCHIVE_GIT_ROOT=str(ROOT),DYYY_ARCHIVE_TEST_ROOT=str(w)) if script=='test_extra_preparation.py' else None
   run(script,[sys.executable,'-S',str(w/'tests'/script)],childenv=child)
  cmd=[sys.executable,'-S',str(w/'tests/run_four_native.py'),'--output',str(out/'four-native')]
  if a.source_only:cmd+=['--prepare-only']
  run('four-native-prepared-only' if a.source_only else 'four-required-native',cmd,limit=1000)
  cmd=[sys.executable,'-S',str(w/'tests/run_native_mutations.py'),'--output',str(out/'native-mutants'),'--positive-result',str(out/'four-native/RESULT.json')]
  if a.source_only:cmd+=['--prepare-only']
  run('native-mutants-prepared-only' if a.source_only else 'native-real-mutants',cmd,limit=1000)
  legacy=w/'legacy';shutil.copytree(w/'before',legacy)
  gitdir=subprocess.check_output(['git','rev-parse','--absolute-git-dir'],cwd=ROOT,env=env,timeout=30).decode().strip()
  # The legacy gate must see its own original committed HEAD, not this new candidate.
  initenv={k:v for k,v in env.items() if not k.startswith('GIT_')}
  context=w/'legacy-git';context.mkdir();subprocess.run(['git','init','-q',str(context)],env=initenv,check=True,timeout=30)
  alternates=os.pathsep.join(x for x in [str(pathlib.Path(gitdir)/'objects'),env.get('GIT_ALTERNATE_OBJECT_DIRECTORIES','')] if x)
  genv=dict(env,GIT_DIR=str(context/'.git'),GIT_WORK_TREE=str(legacy),GIT_ALTERNATE_OBJECT_DIRECTORIES=alternates)
  subprocess.run(['git','update-ref','HEAD',PARENT],env=genv,check=True,timeout=30)
  run('legacy-exact-input-fixtures-before-adaptation',[sys.executable,'-S',str(legacy/'ci/dyyy-cpu-work/test_inputs.py')],childenv=genv,limit=180)
  legacy_driver=legacy/'ci/dyyy-cpu-work/run_ci.py';reference=subprocess.check_output(['git','show',PARENT+':ci/dyyy-cpu-work/run_ci.py'],cwd=ROOT,env=env,timeout=40);require(hashlib.sha256(reference).hexdigest()=='1d3cde613082e40fc0b4cdd996c29ac97f87aba94f49478aedb1dad276e44769','legacy runner parent identity differs');require(legacy_driver.read_bytes()==reference,'legacy runner is not exact committed parent')
  current_driver=(ROOT/'ci/dyyy-cpu-work/run_ci.py').read_bytes()
  def outside_archive(data):
   text=data.decode();lines=text.splitlines(keepends=True);node=next(x for x in ast.parse(text).body if isinstance(x,ast.FunctionDef) and x.name=='archive');return ''.join(lines[:node.lineno-1]+['def archive(commit,dest):\n    pass\n']+lines[node.end_lineno:])
  require(outside_archive(reference)==outside_archive(current_driver),'legacy adapter changed checks outside archive I/O')
  text=current_driver.decode();exact_line="    run('exact-input-real-fixtures-9',[sys.executable,'-S',str(C/'test_inputs.py')],limit=180)\n";require(text.count(exact_line)==1,'legacy exact-input stage location differs')
  adapted=text.replace(exact_line,"    print('EXACT_INPUT_FIXTURE_GATE_ALREADY_PASSED_ON_UNMODIFIED_PARENT',flush=True)\n");legacy_driver.write_text(adapted)
  exact_gate=next(x for x in stages if x['label']=='legacy-exact-input-fixtures-before-adaptation')
  (out/'LEGACY-ARCHIVE-ADAPTATION.json').write_text(json.dumps({'parent_driver_sha256':hashlib.sha256(reference).hexdigest(),'candidate_archive_driver_sha256':hashlib.sha256(current_driver).hexdigest(),'temporary_adapter_sha256':hashlib.sha256(adapted.encode()).hexdigest(),'ast_proved_candidate_diff_limited_to_archive_function':True,'legacy_exact_input_gate_ran_unmodified_before_adapter':exact_gate,'temporary_copy_skips_only_duplicate_gate_already_passed':True,'legacy_product_and_test_files_unchanged':True,'purpose':'file-backed streaming avoids iSH communicate MemoryError; exact blob/count/mode/hash checks retained'},indent=2)+'\n')
  cmd=[sys.executable,'-S',str(legacy_driver),'--output',str(out/'legacy')]
  if a.source_only:cmd+=['--source-only']
  run('legacy-baseline-full-archive-io-adapted',cmd,childenv=genv,limit=900)
  shutil.copytree(w/'evidence',out/'prepared-fixtures');require(inventory(ROOT/'debs/DYYY')==actual,'product changed during checks')
 (out/'RESULT.json').write_text(json.dumps({'state':'SOURCE_CHECKED_NATIVE_PENDING' if a.source_only else 'SOURCE_AND_REQUIRED_MACOS_EXCERPTS_PASS','stages':stages,'product_files':83,'changed_product_files':len(changed),'native_executed':not a.source_only,'legacy_boundary':'Exact parent baseline and test sources; only old archive transport changed to file-backed I/O, with AST proof that no code outside archive changed. Not whole UIKit product or CPU proof.'},indent=2)+'\n');return 0
if __name__=='__main__':
 try:raise SystemExit(main())
 except (OSError,ValueError,subprocess.SubprocessError) as e:print('FOUR_COMPLETE_GATES_FAILED: '+str(e),file=sys.stderr);raise SystemExit(1)
