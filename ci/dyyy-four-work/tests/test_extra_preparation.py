#!/usr/bin/env python3
"""Validate all generated native inputs and negative lineage; never runs Objective-C."""
import pathlib,json,hashlib,sys,unittest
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
if __name__=='__main__':unittest.main(verbosity=2)
