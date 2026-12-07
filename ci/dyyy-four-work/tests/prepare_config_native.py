#!/usr/bin/env python3
"""Prepare exact reloadConfiguration bodies, no compiler calls."""
import pathlib,sys,json,hashlib
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parent));from test_speed_local import function
R=pathlib.Path(__file__).resolve().parents[1];O=R/'evidence/config-native-prepared';O.mkdir(exist_ok=False);rows=[]
for phase in ['before','candidate']:
 p=R/phase/'debs/DYYY/DYYYFloatSpeedButton.m';t=p.read_text()
 helpers='\n\n'.join(function(t,s) for s in ['static BOOL DYYYSpeedButtonStickToEdgeEnabled(', 'static BOOL DYYYAutoHideSpeedButtonEnabled(', 'static NSTimeInterval DYYYAutoHideSpeedButtonInterval('])
 body=function(t,'+ (void)reloadConfiguration')
 adapted=body.replace('[NSValue valueWithCGRect:', '[NSValue valueWithRect:')
 assert adapted.replace('[NSValue valueWithRect:', '[NSValue valueWithCGRect:')==body
 fixture=(R/'tests/config_native.m.in').read_text();assert fixture.count('/* HELPERS */')==fixture.count('/* RELOAD */')==1
 fixture=fixture.replace('/* HELPERS */',helpers).replace('/* RELOAD */',adapted)
 fixture=('#define STABLE_LOADS '+('0' if phase=='candidate' else '1')+'\n#define STABLE_FADES '+('0' if phase=='candidate' else '1')+'\n#define SIZE_LOADS '+('1' if phase=='candidate' else '2')+'\n')+fixture
 out=O/(phase+'.m');out.write_text(fixture)
 rows.append({'phase':phase,'source_sha256':hashlib.sha256(p.read_bytes()).hexdigest(),'method_sha256':hashlib.sha256(body.encode()).hexdigest(),'fixture_sha256':hashlib.sha256(out.read_bytes()).hexdigest(),'adaptation':'NSValue CGRect bridge to macOS NSRect plus CGRect type macros','native_executed':False})
(O/'MANIFEST.json').write_text(json.dumps({'status':'PREPARED_NOT_COMPILED_NOT_RUN','cases':'first/repeated/unrelated notifications; position/lock/stick/auto-hide/duration/geometry/size/re-enable; restore existing edge state','boundary':'only reload method and three settings helpers; stub position/fade count calls, not UIKit or real timer','rows':rows},indent=2)+'\n')
print('PREPARED configuration production-method before/candidate; native=0')
