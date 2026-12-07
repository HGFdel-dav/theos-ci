#!/usr/bin/env python3
"""Validate all generated native inputs and negative lineage; never runs Objective-C."""
import pathlib,json,hashlib,sys,unittest,importlib.util,tempfile,importlib.util,tempfile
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
  expected={'LIVE_LATE_IDENTITY':'second.isValid&&gUpdates==before&&objc_getAssociatedObject(root,kDYYYLiveDurationTimerKey)==second','LIVE_DISABLED_FORCE_LOAD':'!DYYYLiveDurationRootForController(controller)&&gLoads==0','LIVE_DETACHED_REINSTALL':'gUpdates==before&&!objc_getAssociatedObject(root,kDYYYLiveDurationViewKey)&&!objc_getAssociatedObject(root,kDYYYLiveDurationRoomKey)&&![DYYYLiveDurationTrackedRoots() containsObject:root]','OBSERVER_STRONG_OWNER':'!weakOwner&&!weakObservation','OBSERVER_NO_INVALIDATION':'b==2&&c==2','CONFIG_MISSING_POSITION':'gLoads==1&&gFades==1','SPEED_REPARSES':'gOptionReads==EXPECTED_OPTION_READS','COMMENT_REPEATS_EFFECT':'gEffectWrites==ew&&gAlphaWrites==aw&&Blur(surface)==blur','COMMENT_NO_REDISCOVERY':'gMultiQueries==1&&gSingleQueries==1','COORD_REENTRY_LOST':'coordinator.refreshScheduled','COORD_RESELECTS_RESOLVED':'gSelections==1&&gAttached==a&&gRestores==1&&gReloads==1&&gTitles==1','CACHE_IGNORES_TEXT':'getSpeedOptions().count==7','CACHE_RETAINS_MUTABLE_KEY':'DYYYCachedParsedSpeedOptionsFromString(mutableText).count==4','DEFAULTS_BURST_UNCOALESCED':'gDispatchEnqueues==enqueues+1&&coordinator.defaultsRefreshScheduled','DEFAULTS_PENDING_STUCK':'gReloads==notificationReloads+1&&!coordinator.defaultsRefreshScheduled'}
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
  for name in ['DYYYFloatClearButton.h','DYYYFloatClearButton.xm','DYYYCommentBlurCoordinator.m','DYYYCommentPlaybackCoordinator.m','DYYYCommentPlaybackHooks.xm','DYYYFullscreenCoordinator.m']:
   self.assertEqual((R/'candidate/debs/DYYY'/name).read_bytes(),(R/'before/debs/DYYY'/name).read_bytes())
 def test_legacy_archive_streams_exact_83_baseline_files(self):
  driver=R/'ci/dyyy-cpu-work/run_ci.py';spec=importlib.util.spec_from_file_location('legacy_archive_driver',driver);module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module)
  manifest=json.loads((R/'ci/dyyy-cpu-work/baseline-delivered.json').read_text())
  expected={pathlib.PurePosixPath(n).name:(row['sha256'],int(row['mode'][-3:],8)) for n,row in manifest['files'].items() if n.startswith('debs/DYYY/')}
  self.assertEqual(len(expected),83)
  with tempfile.TemporaryDirectory(prefix='dyyy-archive-stream-test-') as t:
   dest=pathlib.Path(t)/'DYYY';module.archive(module.BASE,dest)
   actual={p.name:(hashlib.sha256(p.read_bytes()).hexdigest(),p.stat().st_mode&511) for p in dest.iterdir() if p.is_file()}
   self.assertEqual(actual,expected)
 def test_legacy_archive_streams_exact_83_baseline_files(self):
  driver=R/'ci/dyyy-cpu-work/run_ci.py';spec=importlib.util.spec_from_file_location('legacy_archive_driver',driver);module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module)
  manifest=json.loads((R/'ci/dyyy-cpu-work/baseline-delivered.json').read_text())
  expected={pathlib.PurePosixPath(n).name:(row['sha256'],int(row['mode'][-3:],8)) for n,row in manifest['files'].items() if n.startswith('debs/DYYY/')}
  self.assertEqual(len(expected),83)
  with tempfile.TemporaryDirectory(prefix='dyyy-archive-stream-test-') as t:
   dest=pathlib.Path(t)/'DYYY';module.archive(module.BASE,dest)
   actual={p.name:(hashlib.sha256(p.read_bytes()).hexdigest(),p.stat().st_mode&511) for p in dest.iterdir() if p.is_file()}
   self.assertEqual(actual,expected)
if __name__=='__main__':unittest.main(verbosity=2)
