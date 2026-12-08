#!/usr/bin/env python3
"""Prepare bad production-source variants and exact excerpt fixtures. Native=0."""
import pathlib,json,hashlib,sys
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parent));from test_speed_local import function
R=pathlib.Path(__file__).resolve().parents[1]
def sha(b):return hashlib.sha256(b).hexdigest()
def main():
 out=R/'evidence/native-mutants-prepared';out.mkdir(parents=True,exist_ok=False);rows=[]
 mutations=[
 ('LIVE_LATE_IDENTITY','live','DYYY.xm','objc_getAssociatedObject(root, kDYYYLiveDurationTimerKey) != timer','NO'),
 ('LIVE_DISABLED_FORCE_LOAD','live','DYYY.xm','return controller.viewIfLoaded;\n    }\n    return controller.view;','return controller.view;\n    }\n    return controller.view;'),
 ('LIVE_DETACHED_REINSTALL','live','DYYY.xm','if (!root.window) {\n          DYYYLiveDurationRemoveFromView(root);\n          return;\n      }\n      [DYYYLiveDurationTrackedRoots() addObject:root];','[DYYYLiveDurationTrackedRoots() addObject:root];'),
 ('OBSERVER_STRONG_OWNER','observer','DYYYSettings.xm','__weak AWESettingItemModel *_owner;','AWESettingItemModel *_owner;'),
 ('OBSERVER_NO_INVALIDATION','observer','DYYYSettings.xm',None,'- (void)invalidate {}'),
 ('CONFIG_MISSING_POSITION','config','DYYYFloatSpeedButton.m','@"x": [[defaults objectForKey:@"DYYYSpeedButtonCenterXPercent"] copy] ?: NSNull.null,','@"x": NSNull.null,'),
 ('SPEED_REPARSES','speed','DYYYFloatSpeedButton.m',None,None),
 ('COMMENT_REPEATS_EFFECT','comment','DYYYUtils.m','if (![existingBlurView.effect isEqual:blurEffect])','if (YES)'),
 ('COMMENT_NO_REDISCOVERY','comment','DYYY.xm','if (inputMaterialWasApplied && middleContainerClass)','if (NO)'),
 ('COORD_REENTRY_LOST','coordinator','DYYYFloatingButtonCoordinator.m','// A nested lifecycle event must not lose the newly registered page fact.\n        [self setNeedsRefresh];','// dropped follow-up'),
 ('COORD_RESELECTS_RESOLVED','coordinator','DYYYFloatingButtonCoordinator.m','UIViewController *current = resolved ? controller : [self currentInteractionController];','UIViewController *current = [self currentInteractionController];'),
 ('CACHE_IGNORES_TEXT','speed','DYYYFloatSpeedButton.m','cachedOptions && [cachedConfig isEqualToString:speedConfig]','cachedOptions'),
 ('CACHE_RETAINS_MUTABLE_KEY','speed','DYYYFloatSpeedButton.m','cachedConfig = [speedConfig copy];','cachedConfig = speedConfig;'),
 ('DEFAULTS_BURST_UNCOALESCED','coordinator','DYYYFloatingButtonCoordinator.m','if (self.defaultsRefreshScheduled) return;','/* missing coalescing guard */'),
 ('DEFAULTS_PENDING_STUCK','coordinator','DYYYFloatingButtonCoordinator.m','self.defaultsRefreshScheduled = NO;','/* missing reset */')]

 for label,suite,name,a,b in mutations:
  source=R/'candidate/debs/DYYY'/name;raw=source.read_text()
  if label=='OBSERVER_NO_INVALIDATION':a=function(raw,'- (void)invalidate')
  if label=='SPEED_REPARSES':
   a=function(raw,'float getCurrentSpeed()');b=a.replace('NSArray *speeds = getSpeedOptions();','(void)getSpeedOptions();\n    NSArray *speeds = getSpeedOptions();',1);assert a!=b
  assert raw.count(a)==1,label;bad=raw.replace(a,b,1);badsource=out/(label+'.source');badsource.write_text(bad)
  folder='comment-coordinator-prepared' if suite in ('comment','coordinator') else ('lifecycle-native-prepared' if suite in ('live','observer') else ('config-native-prepared' if suite=='config' else 'speed-native-prepared'))
  m=json.loads((R/'evidence'/folder/'MANIFEST.json').read_text());items=m.get('fixtures',m.get('rows'));goodrow=next(r for r in items if r['phase']=='candidate' and (r.get('suite',suite)==suite));good=R/'evidence'/folder/goodrow.get('fixture','candidate.m');fixture=good.read_text()
  if suite in ('live','observer'):
   e=goodrow['excerpts'][0];start=e['start'];end=e['end'];oldbody=raw[raw.index(start):raw.index(end)];body=bad[bad.index(start):bad.index(end)]
  elif suite=='config':
   oldbody=function(raw,'+ (void)reloadConfiguration').replace('[NSValue valueWithCGRect:','[NSValue valueWithRect:');body=function(bad,'+ (void)reloadConfiguration').replace('[NSValue valueWithCGRect:','[NSValue valueWithRect:')
  else:oldbody=a;body=b
  assert fixture.count(oldbody)==1,label;fixture=fixture.replace(oldbody,body,1);p=out/(label+'.m');p.write_text(fixture)
  rows.append({'label':label,'suite':suite,'phase':'candidate','fixture':p.name,'sha256':sha(p.read_bytes()),'original_source':name,'original_source_sha256':sha(source.read_bytes()),'mutated_source':badsource.name,'mutated_source_sha256':sha(badsource.read_bytes()),'good_fixture':str(good.relative_to(R)),'good_sha256':sha(good.read_bytes()),'expect_compile':0,'expect_run':-6 if suite=='speed' else 1,'expect_marker':'FAIL line' if suite=='speed' else 'BEHAVIOR_FAILED','expect_assertion':{'LIVE_LATE_IDENTITY':'second.isValid&&gUpdates==before&&objc_getAssociatedObject(root,kDYYYLiveDurationTimerKey)==second','LIVE_DISABLED_FORCE_LOAD':'!DYYYLiveDurationRootForController(controller)&&gLoads==0','LIVE_DETACHED_REINSTALL':'gUpdates==before&&!objc_getAssociatedObject(root,kDYYYLiveDurationViewKey)&&!objc_getAssociatedObject(root,kDYYYLiveDurationRoomKey)&&![DYYYLiveDurationTrackedRoots() containsObject:root]','OBSERVER_STRONG_OWNER':'!weakOwner&&!weakObservation','OBSERVER_NO_INVALIDATION':'b==2&&c==2','CONFIG_MISSING_POSITION':'gLoads==1&&gFades==1','SPEED_REPARSES':'gOptionReads==EXPECTED_OPTION_READS','COMMENT_REPEATS_EFFECT':'gEffectWrites==ew&&gAlphaWrites==aw&&Blur(surface)==blur','COMMENT_NO_REDISCOVERY':'gMultiQueries==1&&gSingleQueries==1','COORD_REENTRY_LOST':'coordinator.refreshScheduled','COORD_RESELECTS_RESOLVED':'gSelections==1&&gAttached==a&&gRestores==1&&gReloads==1&&gTitles==1','CACHE_IGNORES_TEXT':'getSpeedOptions().count==7','CACHE_RETAINS_MUTABLE_KEY':'DYYYCachedParsedSpeedOptionsFromString(mutableText).count==4','DEFAULTS_BURST_UNCOALESCED':'gDispatchEnqueues==enqueues+1&&coordinator.defaultsRefreshScheduled','DEFAULTS_PENDING_STUCK':'!coordinator.defaultsRefreshScheduled&&!coordinator.refreshScheduled&&gReloads==notificationReloads+1'}.get(label),'native_executed':False})
 (out/'MANIFEST.json').write_text(json.dumps({'state':'PREPARED_NATIVE_MUTANTS_NOT_RUN','rows':rows},indent=2)+'\n');print('PREPARED_NATIVE_MUTANTS',len(rows),'executed=0')
if __name__=='__main__':main()
