#!/usr/bin/env python3
"""Actual modified-source negative checks, never executes Objective-C."""
import pathlib,sys,subprocess,os,json,tempfile,shutil
R=pathlib.Path(__file__).resolve().parents[1];O=pathlib.Path(sys.argv[1]);O.mkdir(exist_ok=False)
M=[
 ('RESTORE_TWO_COMMENT_SCANS','DYYY.xm','[DYYYUtils findAllSubviewsOfClasses:inputClasses inContainer:self.view]','@[]'),
 ('NO_COMMENT_MUTATION_FALLBACK','DYYY.xm','if (inputMaterialWasApplied && middleContainerClass)','if (NO)'),
 ('BLUR_ALWAYS_SETS_EFFECT','DYYYUtils.m','if (![existingBlurView.effect isEqual:blurEffect])','if (YES)'),
 ('LIVE_NO_ACTIVITY_GATE','DYYY.xm','if (!root || !root.window || !DYYYGetBool(@"DYYYShowLiveDuration") || !DYYYLiveDurationApplicationIsActive())','if (!root || !root.window || !DYYYGetBool(@"DYYYShowLiveDuration"))'),
 ('LIVE_LATE_TIMER_UNGUARDED','DYYY.xm','objc_getAssociatedObject(root, kDYYYLiveDurationTimerKey) != timer','NO'),
 ('LIVE_DISABLED_FORCE_LOAD','DYYY.xm','return controller.viewIfLoaded;\n    }\n    return controller.view;','return controller.view;\n    }\n    return controller.view;'),
 ('LIVE_LAYOUT_DUPLICATE','DYYY.xm','DYYYLiveDurationInstallOnView(DYYYLiveDurationRootForController(self), self);\n}\n\n- (void)didEnterRoom:', 'DYYYLiveDurationInstallOnView(DYYYLiveDurationRootForController(self), self);\n    DYYYLiveDurationUpdateView(self.view);\n}\n\n- (void)didEnterRoom:'),
 ('LIVE_DETACHED_REINSTALL','DYYY.xm','if (!root.window) {\n          DYYYLiveDurationRemoveFromView(root);\n          return;\n      }\n      [DYYYLiveDurationTrackedRoots() addObject:root];','[DYYYLiveDurationTrackedRoots() addObject:root];'),
 ('OBSERVER_NO_IDENTITY','DYYYSettings.xm','objc_getAssociatedObject(owner, &kDYYYRemoteConfigObserverKey) != self','NO'),
 ('OBSERVER_STRONG_OWNER','DYYYSettings.xm','__weak AWESettingItemModel *_owner;','AWESettingItemModel *_owner;'),
 ('OBSERVER_MISSING_INVALIDATION','DYYYSettings.xm','_active = NO;\n        _refreshState = nil;\n        token = _token;','/* invalidation lost */\n        token = _token;'),
]
def run(label,S):
 env=dict(os.environ,PYTHONDONTWRITEBYTECODE='1',DYYY_FOUR_SOURCE=str(S));log=O/(label+'.log')
 with log.open('wb') as f:p=subprocess.run([sys.executable,'-S',str(R/'tests/test_four_source.py')],env=env,stdout=f,stderr=subprocess.STDOUT,timeout=90)
 data=log.read_bytes();return p.returncode,data
rows=[]
for label,name,a,b in M:
 with tempfile.TemporaryDirectory(prefix='dyyy-four-neg-') as d:
  S=pathlib.Path(d)/'source';shutil.copytree(R/'candidate/debs/DYYY',S);good,data=run(label+'-good',S);assert good==0,(label,good,data[-1000:])
  p=S/name;t=p.read_text();assert t.count(a)==1,(label,t.count(a));p.write_text(t.replace(a,b,1));bad,data=run(label+'-bad',S)
  assert bad==1 and b'FAIL:' in data and b'ERROR:' not in data,(label,bad,data[-2000:])
  rows.append({'label':label,'good':good,'bad':bad,'kind':'actual-source static guard; no native behavior'})
(O/'RESULT.json').write_text(json.dumps(rows,indent=2)+'\n');print('FOUR_SOURCE_MUTANTS',len(rows),'good0bad1 exactFAIL native0')
