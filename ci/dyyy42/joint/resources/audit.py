import argparse,sys,re,json,collections
from pathlib import Path
sys.dont_write_bytecode = True
sys.path.insert(0,str(Path(__file__).resolve().parent))
from run import body,hook,code,sha,paths,write_json,SOURCE_PIN
def verify(t):
 for name in ('AWEPlayInteractionProgressContainerView','AWEPlayInteractionElementView','AFDFastSpeedView'):
  if name=='AWEPlayInteractionElementView':continue
  b=hook(t,name,'- (void)layoutSubviews')
  assert 'for (UIView *' in b and 'self.subviews' in b and 'objc_setAssociatedObject' not in b
 for token in ('kDYProgressBgKey','kDYLabelCacheKey','kDYFastSpeedBgKey','kDYTabTextLabelCacheKey','kDYTabFeedLabelCacheKey','kDYDoubleColumnCacheKey'):
  assert token not in t,token
 for name in ('AWENormalModeTabBarTextView','AWENormalModeTabBarFeedView'):
  b=hook(t,name,'- (void)layoutSubviews')
  assert 'dispatch_async' not in b and 'setNeedsLayout' not in b and '[self layoutSubviews]' not in b
  assert 'DYYYApplyTabTitle' in b and 'self.subviews' in b and 'isMainThread' in b
 b=body(t,'static void DYYYApplyTabTitle(')
 assert 'depth < 8' in b and 'parent.accessibilityLabel' in b
 assert 'if (![current isEqualToString:target]) label.text = target;' in b
 img=body(t,'static UIImage *DYYYLoadCustomImage(')
 assert 'imageCache.countLimit = 16' in img and '@synchronized (missingUntil)' in img
 assert 'if ([missingUntil[fileName] doubleValue] > now) return nil;' in img
 assert 'missingUntil[fileName] = @(now + 2.0);' in img
 whitelist=re.search(r'knownNames = \[NSSet setWithArray:@\[(.*?)\]\];',img).group(1)
 assert len(re.findall('@"[^"]+"',whitelist))==7
 assert '[knownNames containsObject:fileName]' in img
 assert '[missingUntil removeObjectForKey:fileName]' in img
 # Full UIView layout method only checks live owners after exact black candidate filter.
 b=hook(t,'UIView','- (void)layoutSubviews')
 assert b.index('subview.hidden || !subview.backgroundColor')<b.index('isInLivePlayerHierarchy:self')
 assert 'if (!checkedHierarchy)' in b and 'checkedHierarchy = YES;' in b
 return True
ap=argparse.ArgumentParser(description='Real resource source contracts, 10 structural mutants; NOT native runtime evidence.')
ap.add_argument('--source',type=Path,required=True);ap.add_argument('--output',type=Path,required=True)
ap.add_argument('--require-native',action='store_true',help='Accepted for shared protocol; audit alone never supplies native evidence')
args=ap.parse_args()
repo,out,product=paths(args.source,args.output);out.mkdir(parents=True,exist_ok=False)
s=product.read_text()
r={'source_sha256':sha(product.read_bytes()),'native_executed':False,'boundary':'Real source contracts and rejected structural mutations only. Image cache disk hit/timing and true lifetime benefit not exercised in this audit.'}
try:
 assert r['source_sha256']==SOURCE_PIN,'source pin mismatch'
 assert verify(s)
 muts=[('kDYProgressBgKey',''),('if (![current isEqualToString:target]) label.text = target;','label.text = target;'),('depth < 8','depth < 1000000'),('imageCache.countLimit = 16','imageCache.countLimit = 0'),('@synchronized (missingUntil)','if (YES)'),('if ([missingUntil[fileName] doubleValue] > now) return nil;',''),('missingUntil[fileName] = @(now + 2.0);','missingUntil[fileName] = @(now + 86400.0);'),('[missingUntil removeObjectForKey:fileName]','[missingUntil removeAllObjects]'),('if (!checkedHierarchy)','if (YES)'),('checkedHierarchy = YES;','checkedHierarchy = NO;')]
 killed=0
 for old,new in muts:
  bad=s+'\nstatic char kDYProgressBgKey;\n' if old=='kDYProgressBgKey' else s.replace(old,new,1)
  assert bad!=s
  try:verify(bad)
  except (AssertionError,AttributeError,ValueError):killed+=1
  else:raise ValueError('accepted mutation '+old)
 assert killed==10 and len(muts)==10
 exact=sha(product.read_bytes())==r['source_sha256'];assert exact
 r.update(status='PASS',exit=0,structural_mutants_rejected=killed,structural_mutants_total=len(muts),source_unchanged=exact,source_before_after_exact=exact,known_icon_names=7,negative_ttl_seconds=2,positive_count_limit=16)
except BaseException as e:
 r.update(status='FAILED',exit=2,error=repr(e));write_json(out/'AUDIT.json',r);write_json(out/'RESULT.json',r);raise
write_json(out/'AUDIT.json',r);write_json(out/'RESULT.json',r);print(json.dumps(r,indent=2))
