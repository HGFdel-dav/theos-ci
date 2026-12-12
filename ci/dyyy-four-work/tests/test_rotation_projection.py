#!/usr/bin/env python3
"""Exact release scope, unchanged legacy assertions and actual Logos entry contracts."""
from pathlib import Path
import copy,hashlib,json,re,subprocess,sys,unittest
from rotation_projection import BASE,NAMES,registry,inverse
from run_rotation_host import method
ROOT=Path(__file__).resolve().parents[3];P=ROOT/'debs/DYYY';C=ROOT/'ci/dyyy-four-work'
def git(*args):return subprocess.check_output(['git','-C',str(ROOT),*args],stderr=subprocess.PIPE,timeout=60)
def digest(b):return hashlib.sha256(b).hexdigest()
def hooks(text,name):return text.split('%hook '+name+'\n')[1:]
class ScopeTests(unittest.TestCase):
 def test_exact_seven_files_roundtrip(self):
  m=registry();seen=set()
  for p in P.iterdir():
   before=git('show',BASE+':debs/DYYY/'+p.name);now=p.read_bytes()
   if p.name in NAMES:
    self.assertEqual(inverse(now,m['files'][p.name],p.name),before);self.assertEqual(p.stat().st_mode&511,m['files'][p.name]['mode']);seen.add(p.name)
   else:self.assertEqual(now,before,p.name)
  self.assertEqual(seen,NAMES);self.assertEqual(len(list(P.iterdir())),83)
 def test_every_registered_hunk_mutation_refused(self):
  for n,row in registry()['files'].items():
   b=(P/n).read_bytes()
   for h in row['hunks']:
    x=bytearray(b);x[h['candidate_offset']]^=1
    with self.subTest(name=n,offset=h['candidate_offset']),self.assertRaises(AssertionError):inverse(bytes(x),row,n)
 def test_bad_registry_offsets_refused(self):
  n='DYYY.xm';row=copy.deepcopy(registry()['files'][n]);row['hunks'][0]['candidate_offset']+=1
  with self.assertRaises(AssertionError):inverse((P/n).read_bytes(),row,n)
 def test_bad_baseline_hash_refused(self):
  n='DYYYFullscreenCoordinator.m';row=copy.deepcopy(registry()['files'][n]);row['before_sha256']='0'*64
  with self.assertRaises(AssertionError):inverse((P/n).read_bytes(),row,n)
 def test_legacy_assertions_bytes_preserved(self):
  for n in ['test_hardening_source.py','test_hotpath_source.py','run_hotpath_mutations.py','tests/test_four_source.py','tests/run_four_mutations.py','test_inputs.py']:
   self.assertEqual((C/n).read_bytes(),git('show',BASE+':ci/dyyy-four-work/'+n),n)
 def test_actual_feed_hook_keeps_orig_and_calls_guard(self):
  text=(P/'DYYY.xm').read_text();block=hooks(text,'AWEFeedTableView');self.assertEqual(len(block),1)
  body=method(block[0].split('%end',1)[0],'- (void)layoutSubviews')
  self.assertEqual(body,'- (void)layoutSubviews {\n    %orig;\n    [DYYYFullscreenCoordinator layoutFeedTable:self bottomBarHeight:gCurrentTabBarHeight];\n}')
 def test_actual_interaction_preserves_speed_before_yield(self):
  text=(P/'DYYY.xm').read_text();block=next(b.split('%end',1)[0] for b in hooks(text,'AWEPlayInteractionViewController') if '- (void)viewDidLayoutSubviews' in b.split('%end',1)[0]);b=method(block,'- (void)viewDidLayoutSubviews')
  guard='if ([DYYYFullscreenCoordinator shouldYieldNativeGeometryForView:self.viewIfLoaded controller:self]) return;'
  self.assertLess(b.index('%orig;'),b.index('DYYYEnsureFloatSpeedButton(self);'));self.assertLess(b.index('DYYYEnsureFloatSpeedButton(self);'),b.index(guard));self.assertLess(b.index(guard),b.index('layoutNativeInteraction:self'))
 def test_actual_frame_hook_only_yields_existing_play_suppression(self):
  text=(P/'DYYY.xm').read_text();pos=text.index('- (void)setBounds:(CGRect)bounds {');block=text[text.rfind('%hook UIView\n',0,pos):text.index('%end',pos)]
  body=method(block,'- (void)setFrame:(CGRect)frame {');base=git('show',BASE+':debs/DYYY/DYYY.xm').decode();pos=base.index('- (void)setBounds:(CGRect)bounds {');old=method(base[base.rfind('%hook UIView\n',0,pos):base.index('%end',pos)],'- (void)setFrame:(CGRect)frame {')
  new='if (isPlayVC && ![DYYYFullscreenCoordinator shouldYieldNativeGeometryForView:self controller:vc]) return;'
  self.assertEqual(body.count(new),1);self.assertEqual(body.replace(new,'if (isPlayVC) return;',1),old)
 def test_version_and_identifiers(self):
  self.assertIn('#define DYYY_NAME @"DYYY"',(P/'DYYYConstants.h').read_text());self.assertIn('#define DYYY_VERSION @"41.1.20"',(P/'DYYYConstants.h').read_text());self.assertIn('Version: 41.1.20\n',(P/'control').read_text());self.assertIn('Package: com.huami.dyyy\n',(P/'control').read_text())
 def test_dispatch_cannot_skip_new_suite(self):
  text=(C/'run_ci.py').read_text();a="if (C/'tests/rotation_projection.json').is_file():";self.assertIn(a,text);self.assertIn("str(C/'tests/run_rotation_ci.py'),*sys.argv[1:]",text)
if __name__=='__main__':unittest.main(verbosity=2)
