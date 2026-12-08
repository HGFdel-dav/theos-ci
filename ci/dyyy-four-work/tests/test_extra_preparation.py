#!/usr/bin/env python3
"""Validate all generated native inputs and negative lineage; never runs Objective-C."""
import hashlib,json,os,pathlib,subprocess,sys,unittest,importlib.util,tempfile
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parent));import run_four_native as native
R=pathlib.Path(__file__).resolve().parents[1]
class ExtraPreparation(unittest.TestCase):
 def test_all_six_suites_prepared_and_hash_bound(self):
  rows=native.collect(R);self.assertEqual({r['suite'] for r in rows},set(native.PATTERNS));self.assertEqual(len(rows),8)
 def test_no_unfilled_template_marker(self):
  for folder in native.FOLDERS:
   m=json.loads((R/'evidence'/folder/'MANIFEST.json').read_text());rows=m.get('fixtures',m.get('rows'))
   for row in rows:
    p=R/'evidence'/folder/row.get('fixture',row['phase']+'.m');t=p.read_text()
    for marker in ['/* PRODUCTION_LIVE */','/* PRODUCTION_OBSERVER */','/* RELOAD */','/* PRODUCTION_EXCERPTS */','/* PRODUCTION_UTILS */','/* PRODUCTION_COMMENT_TAIL */','/* PRODUCTION_HEADER */','/* PRODUCTION_EXTENSION */','/* PRODUCTION_COORDINATOR */','/* PRODUCTION_ENSURE */']:
     self.assertNotIn(marker,t)
 def test_native_mutants_are_changed_product_source_not_compiler_errors(self):
  folder=R/'evidence/native-mutants-prepared';rows=json.loads((folder/'MANIFEST.json').read_text())['rows'];self.assertEqual(len(rows),15)
  self.assertEqual({r['label'] for r in rows},{'LIVE_LATE_IDENTITY','LIVE_DISABLED_FORCE_LOAD','LIVE_DETACHED_REINSTALL','OBSERVER_STRONG_OWNER','OBSERVER_NO_INVALIDATION','CONFIG_MISSING_POSITION','SPEED_REPARSES','COMMENT_REPEATS_EFFECT','COMMENT_NO_REDISCOVERY','COORD_REENTRY_LOST','COORD_RESELECTS_RESOLVED','CACHE_IGNORES_TEXT','CACHE_RETAINS_MUTABLE_KEY','DEFAULTS_BURST_UNCOALESCED','DEFAULTS_PENDING_STUCK'})
  self.assertEqual(len({r['label'] for r in rows}),len(rows))
  for row in rows:
   good=R/'candidate/debs/DYYY'/row['original_source'];bad=folder/row['mutated_source'];fixture=folder/row['fixture']
   self.assertEqual(native.sha(good),row['original_source_sha256']);self.assertEqual(native.sha(bad),row['mutated_source_sha256']);self.assertNotEqual(good.read_bytes(),bad.read_bytes());self.assertEqual(native.sha(fixture),row['sha256']);self.assertEqual(native.sha(R/row['good_fixture']),row['good_sha256']);self.assertEqual((row['expect_compile'],row['expect_run']),(0,-6 if row['suite']=='speed' else 1))
  expected={'LIVE_LATE_IDENTITY':'second.isValid&&gUpdates==before&&objc_getAssociatedObject(root,kDYYYLiveDurationTimerKey)==second','LIVE_DISABLED_FORCE_LOAD':'!DYYYLiveDurationRootForController(controller)&&gLoads==0','LIVE_DETACHED_REINSTALL':'gUpdates==before&&!objc_getAssociatedObject(root,kDYYYLiveDurationViewKey)&&!objc_getAssociatedObject(root,kDYYYLiveDurationRoomKey)&&![DYYYLiveDurationTrackedRoots() containsObject:root]','OBSERVER_STRONG_OWNER':'!weakOwner&&!weakObservation','OBSERVER_NO_INVALIDATION':'b==2&&c==2','CONFIG_MISSING_POSITION':'gLoads==1&&gFades==1','SPEED_REPARSES':'gOptionReads==EXPECTED_OPTION_READS','COMMENT_REPEATS_EFFECT':'gEffectWrites==ew&&gAlphaWrites==aw&&Blur(surface)==blur','COMMENT_NO_REDISCOVERY':'gMultiQueries==1&&gSingleQueries==1','COORD_REENTRY_LOST':'coordinator.refreshScheduled','COORD_RESELECTS_RESOLVED':'gSelections==1&&gAttached==a&&gRestores==1&&gReloads==1&&gTitles==1','CACHE_IGNORES_TEXT':'getSpeedOptions().count==7','CACHE_RETAINS_MUTABLE_KEY':'DYYYCachedParsedSpeedOptionsFromString(mutableText).count==4','DEFAULTS_BURST_UNCOALESCED':'gDispatchEnqueues==enqueues+1&&coordinator.defaultsRefreshScheduled','DEFAULTS_PENDING_STUCK':'!coordinator.defaultsRefreshScheduled&&!coordinator.refreshScheduled&&gReloads==notificationReloads+1'}
  for row in rows:
   if row['label'] in expected:self.assertEqual(row['expect_assertion'],expected[row['label']])
 def test_comment_coordinator_exact_methods_and_instrumentation(self):
  from test_speed_local import function
  folder=R/'evidence/comment-coordinator-prepared';rows=json.loads((folder/'MANIFEST.json').read_text())['fixtures']
  for row in rows:
   fixture=(folder/row['fixture']).read_text()
   for entry in row['excerpts']:
    source=(R/'candidate/debs/DYYY'/entry['source']).read_text();sig=entry['signature']
    if sig=='AWECommentContainerViewController viewDidLayoutSubviews material tail':
     hook=source.split('%hook AWECommentContainerViewController\n')[1].split('\n%end')[0];method=function(hook,'- (void)viewDidLayoutSubviews');raw=method[method.index('    if (!DYYYGetBool(@"DYYYEnableCommentBlur"))'):];generated='- (void)applyInputMaterial {\n'+raw
    else:
     raw=function(source,sig);generated=raw
     counter={'currentInteractionController entry counter only':'gSelections','gSingleQueries entry counter only':'gSingleQueries','gMultiQueries entry counter only':'gMultiQueries'}.get(entry['instrumentation'])
     if counter:i=raw.index('{');generated=raw[:i+1]+'\n    '+counter+'++;'+raw[i+1:]
    self.assertEqual(hashlib.sha256(raw.encode()).hexdigest(),entry['raw_sha256']);self.assertEqual(hashlib.sha256(generated.encode()).hexdigest(),entry['generated_sha256']);self.assertEqual(fixture.count(generated),1)
 def test_unchanged_clear_and_regex_actual_carriers(self):
  for name in ['DYYYFloatClearButton.h','DYYYFloatClearButton.xm','DYYYCommentBlurCoordinator.m','DYYYCommentPlaybackCoordinator.m','DYYYCommentPlaybackHooks.xm']:
   self.assertEqual((R/'candidate/debs/DYYY'/name).read_bytes(),(R/'before/debs/DYYY'/name).read_bytes())
 def _archive_driver(self):
  root=pathlib.Path(os.environ['DYYY_ARCHIVE_TEST_ROOT']).resolve();driver=root/'ci/dyyy-cpu-work/run_ci.py'
  spec=importlib.util.spec_from_file_location('legacy_archive_fixture_driver',driver);module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module);return module
 def _clean_git_env(self):
  return {k:v for k,v in os.environ.items() if not k.startswith('GIT_')}
 def test_legacy_archive_streams_exact_83_baseline_files(self):
  from unittest.mock import patch
  module=self._archive_driver();root=pathlib.Path(os.environ['DYYY_ARCHIVE_TEST_ROOT']).resolve();manifest=json.loads((root/'ci/dyyy-cpu-work/baseline-delivered.json').read_text())
  expected={pathlib.PurePosixPath(n).name:(row['sha256'],int(row['mode'][-3:],8)) for n,row in manifest['files'].items() if n.startswith('debs/DYYY/')};self.assertEqual(len(expected),83)
  source=pathlib.Path(os.environ['DYYY_ARCHIVE_GIT_ROOT']).resolve();env=self._clean_git_env()
  def get(*args):return subprocess.check_output(['git','-c','protocol.allow=never',*args],cwd=source,env=env,stderr=subprocess.PIPE,timeout=60)
  commit=get('cat-file','commit',module.BASE);self.assertEqual(hashlib.sha1(b'commit '+str(len(commit)).encode()+b'\0'+commit).hexdigest(),module.BASE)
  root_tree=next(line.split()[1].decode() for line in commit.splitlines() if line.startswith(b'tree '))
  def entries(tree):
   rows=[]
   for line in get('ls-tree','-z',tree).split(b'\0'):
    if line:
     meta,name=line.split(b'\t',1);mode,kind,oid=meta.split();rows.append((mode.decode(),kind.decode(),oid.decode(),name.decode()))
   return rows
  debs=next(r for r in entries(root_tree) if r[3]=='debs' and r[1]=='tree');dyyy=next(r for r in entries(debs[2]) if r[3]=='DYYY' and r[1]=='tree');files=entries(dyyy[2]);self.assertEqual(len(files),83)
  for mode,kind,oid,name in files:
   row=manifest['files']['debs/DYYY/'+name];self.assertEqual((mode,kind,oid),(row['mode'],'blob',row['git_blob']))
  wanted=[module.BASE,root_tree,debs[2],dyyy[2]]+[r[2] for r in files];self.assertEqual(len(wanted),87)
  with tempfile.TemporaryDirectory(prefix='dyyy-archive-git-fixture-') as td:
   td=pathlib.Path(td);fixture=td/'repo';empty=td/'empty.gitconfig';empty.write_text('');env.update(GIT_CONFIG_NOSYSTEM='1',GIT_CONFIG_GLOBAL=str(empty),GIT_TERMINAL_PROMPT='0',GIT_NO_LAZY_FETCH='1')
   subprocess.run(['git','init','-q',str(fixture)],env=env,check=True,timeout=30)
   # Explicit object IDs, no --revs: only commit+3trees+83blobs, never entire repository packs/history.
   pack=td/'baseline.pack'
   with pack.open('wb') as out:subprocess.run(['git','pack-objects','--stdout'],cwd=source,env=env,input=('\n'.join(wanted)+'\n').encode(),stdout=out,stderr=subprocess.PIPE,check=True,timeout=60)
   with pack.open('rb') as inp:subprocess.run(['git','unpack-objects','-q'],cwd=fixture,env=env,stdin=inp,stdout=subprocess.DEVNULL,stderr=subprocess.PIPE,check=True,timeout=60)
   self.assertFalse((fixture/'.git/objects/info/alternates').exists())
   self.assertEqual(len([p for p in (fixture/'.git/objects').glob('[0-9a-f][0-9a-f]/*') if p.is_file()]),len(set(wanted)))
   subprocess.run(['git','update-ref','HEAD',module.BASE],cwd=fixture,env=env,check=True,stderr=subprocess.PIPE,timeout=30)
   for label,outer in [('clean',env),('hostile',dict(env,GIT_DIR=str(td/'wrong.git'),GIT_WORK_TREE=str(td/'wrong-worktree'),GIT_ALTERNATE_OBJECT_DIRECTORIES=str(td/'wrong-objects')))]:
    with self.subTest(environment=label),patch.dict(os.environ,outer,clear=True):
     # Bind archive to its own explicit fixture, after removing any inherited overrides.
     with patch.object(module,'ROOT',fixture),patch.dict(os.environ,self._clean_git_env(),clear=True):module.archive(module.BASE,td/label)
     actual={x.name:(hashlib.sha256(x.read_bytes()).hexdigest(),x.stat().st_mode&511) for x in (td/label).iterdir() if x.is_file()};self.assertEqual(actual,expected)
 def test_legacy_archive_refuses_when_git_context_is_absent(self):
  module=self._archive_driver();env=self._clean_git_env()
  with tempfile.TemporaryDirectory(prefix='dyyy-no-git-context-') as td:
   root=pathlib.Path(td)/'not-a-repo';root.mkdir();dest=pathlib.Path(td)/'must-not-exist'
   from unittest.mock import patch
   with patch.object(module,'ROOT',root),patch.dict(os.environ,env,clear=True):
    with self.assertRaises(subprocess.CalledProcessError) as caught:module.archive(module.BASE,dest)
   self.assertEqual(caught.exception.returncode,128);self.assertFalse(dest.exists())
if __name__=='__main__':unittest.main(verbosity=2)
