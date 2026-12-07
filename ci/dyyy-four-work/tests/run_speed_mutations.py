#!/usr/bin/env python3
import pathlib,subprocess,os,json,shutil,tempfile,sys
R=pathlib.Path(__file__).resolve().parents[1];T=R/'tests/test_speed_local.py';O=pathlib.Path(sys.argv[1]) if len(sys.argv)>1 else R/'evidence/speed-mutations-1';O.mkdir(exist_ok=False)
M=[
 ('REPARSE_CURRENT_INDEX','DYYYFloatSpeedButton.m','NSInteger index = DYYYCurrentSpeedIndexForOptions(speeds);','NSInteger index = getCurrentSpeedIndex();'),
 ('DROP_LOCK_SIGNATURE','DYYYFloatSpeedButton.m','@"locked": @([defaults boolForKey:@"DYYYSpeedButtonLocked"]),',''),
 ('RESET_UNCONDITIONALLY','DYYYFloatSpeedButton.m','if (![snapshot isEqualToDictionary:speedButton.dyyyConfigurationSnapshot]) {','if (YES) {'),
 ('REGISTRATION_QUEUES_AGAIN','DYYYFloatingButtonCoordinator.m','// Ensure\'s synchronous refresh consumes this registration. Do not also queue it.','[self setNeedsRefresh];'),
 ('ENSURE_RESELECTS','DYYY.xm','refreshWithCurrentInteractionController:currentController','refresh'),
 ('MATCH_REPARSES_LIST','DYYYFloatSpeedButton.m','[[NSUserDefaults standardUserDefaults] setInteger:index forKey:@"DYYYCurrentSpeedIndex"];\n            return YES;','setCurrentSpeedIndex(index);\n            return YES;'),
 ('DROP_GEOMETRY_SIGNATURE','DYYYFloatSpeedButton.m','[NSValue valueWithCGRect:speedButton.superview ? speedButton.superview.bounds : CGRectZero]','NSNull.null'),
 ('DROP_REENTRY_FOLLOWUP','DYYYFloatingButtonCoordinator.m','// A nested lifecycle event must not lose the newly registered page fact.\n        [self setNeedsRefresh];','// dropped nested event'),
]
def run(label,S):
 env=dict(os.environ,PYTHONDONTWRITEBYTECODE='1',DYYY_FOUR_SOURCE=str(S));p=subprocess.run([sys.executable,'-S',str(T)],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,env=env,timeout=90)
 (O/(label+'.log')).write_bytes(p.stdout);return p.returncode,p.stdout
rows=[]
for label,name,a,b in M:
 with tempfile.TemporaryDirectory(prefix='dyyy-four-mut-') as d:
  S=pathlib.Path(d)/'source';shutil.copytree(R/'candidate/debs/DYYY',S)
  good,data=run(label+'-good',S);assert good==0,(label,good)
  p=S/name;t=p.read_text();assert t.count(a)==1,(label,t.count(a));p.write_text(t.replace(a,b,1))
  bad,data=run(label+'-bad',S);assert bad==1 and b'FAIL:' in data and b'ERROR:' not in data,(label,bad,data[-1000:])
  rows.append({'label':label,'good':good,'bad':bad,'accurate_unittest_failure':True,'scope':'actual mutated source gate, not native behavior'})
(O/'RESULT.json').write_text(json.dumps(rows,indent=2)+'\n');print('SOURCE_MUTANTS',len(rows),'good=0 bad=1 exact FAIL; native=0')
