#!/usr/bin/env python3
"""Run sanitized copies against fake launchctl/swaptune ONLY; no device code."""
from pathlib import Path
import json,os,subprocess,sys,tempfile
import st_package as p
from st_check_trace import CheckTrace
LABEL=p.LABEL
STUB='''#!@PYTHON@
import json,os,sys
from pathlib import Path
root=Path(os.environ['ST_FIXTURE']);cfg=json.loads((root/'config.json').read_text())
s=json.loads((root/'state.json').read_text());args=sys.argv[1:];tool=Path(sys.argv[0]).name
with (root/'calls.jsonl').open('a') as f:f.write(json.dumps([tool,*args])+'\\n')
rc=0
if tool=='swaptune':
 assert args in [['service','resume','--confirm-service-change'],['service','restore','--confirm-service-change']]
 rc=75 if cfg.get(args[1]+'_fail') else 0
else:
 assert tool=='launchctl'
 op=args[0]
 if op=='print':
  assert len(args)==2
  key=args[1]
  if key=='system':rc=5 if cfg.get('domain_fail') else 0
  elif key=='system/@LABEL@':rc=5 if cfg.get('query_fail') else 112 if cfg.get('missing_system_domain') else 0 if s['system'] else 113
  elif key=='user/501/@LABEL@':rc=5 if cfg.get('legacy_query_fail') else 0 if s['legacy'] else 112
  else:raise AssertionError(args)
 elif op=='bootout':
  assert args[1] in ['system/@LABEL@','user/501/@LABEL@']
  rc=5 if cfg.get('bootout_fail') else 0
  if not rc and not cfg.get('linger'):s['legacy' if args[1].startswith('user/') else 'system']=False
 elif op=='enable':
  assert args==['enable','system/@LABEL@'];rc=5 if cfg.get('enable_fail') else 0
 elif op=='bootstrap':
  assert args==['bootstrap','system','/Library/LaunchDaemons/@LABEL@.plist']
  rc=5 if cfg.get('bootstrap_fail') else 0
  if not rc and not cfg.get('no_registration'):s['system']=True
 else:raise AssertionError(args)
(root/'state.json').write_text(json.dumps(s));sys.exit(rc)
'''
def exercise(root,project=p.PROJECT):
 with CheckTrace('service',Path(root)/'calls.jsonl') as trace:
  return _exercise(root,project,trace)
def _exercise(root,project,trace):
 root=Path(root);root.mkdir(exist_ok=False);bin=root/'bin';bin.mkdir()
 stub=STUB.replace('@PYTHON@',sys.executable).replace('@LABEL@',LABEL)
 for cmd in ['launchctl','swaptune']:
  (bin/cmd).write_text(stub);(bin/cmd).chmod(0o755)
 scripts={}
 for phase in ['postinst','prerm']:
  raw=p.render((project/'Packaging'/(phase+'.in')).read_bytes());p.maintainer(raw,phase)
  text=raw.decode();anchor='PATH=/usr/bin:/bin:/usr/sbin:/sbin'
  assert text.count(anchor)==1
  # ONLY this fixed PATH differs. Real service/tool paths are never executable here.
  safe=text.replace(anchor,'PATH='+str(bin),1)
  scripts[phase]=root/phase;scripts[phase].write_text(safe)
  trace.run('service.syntax',['/bin/sh','-n',str(scripts[phase])],check=True,timeout=5)
 cases=[]
 for phase,stages in [('postinst',['configure','abort-upgrade','abort-remove','abort-deconfigure']),('prerm',['remove','upgrade','deconfigure','failed-upgrade'])]:
  for stage in stages:cases.append((phase,stage,{},True))
  for stage in ['ignored','']:cases.append((phase,stage,{},True))
 for cfg in ['domain_fail','query_fail','missing_system_domain','legacy_query_fail','bootout_fail','linger']:
  for phase,stage in [('postinst','configure'),('prerm','remove')]:cases.append((phase,stage,{cfg:True,'running':True},False))
 for cfg in ['resume_fail','enable_fail','bootstrap_fail','no_registration']:cases.append(('postinst','configure',{cfg:True},False))
 cases.extend([('postinst','configure',{'running':True,'legacy':True},True),('prerm','remove',{'running':True,'legacy':True},True),('prerm','remove',{'restore_fail':True},False),('prerm','upgrade',{'restore_fail':True},True)])
 results=[]
 for i,(phase,stage,cfg,ok) in enumerate(cases):
  with trace.case(i):
   (root/'config.json').write_text(json.dumps(cfg));(root/'state.json').write_text(json.dumps({'system':cfg.get('running',False),'legacy':cfg.get('legacy',False)}));(root/'calls.jsonl').unlink(missing_ok=True)
   r=trace.run('service.run',['/bin/sh',str(scripts[phase]),stage],env={'ST_FIXTURE':str(root),'PATH':str(bin)},timeout=15)
   calls=[json.loads(x) for x in (root/'calls.jsonl').read_text().splitlines()] if (root/'calls.jsonl').exists() else []
   assert (r.returncode==0)==ok,(i,phase,stage,cfg,r.returncode,r.stderr)
   actions=[x[1] for x in calls if x[0]=='launchctl'];service=[x[2] for x in calls if x[0]=='swaptune']
   if stage in ['ignored','']:assert calls==[]
   if phase=='prerm':
    assert 'bootstrap' not in actions and 'enable' not in actions
    if stage in ['upgrade','failed-upgrade']:assert service==[]
    if ok and stage in ['remove','deconfigure']:assert service==['restore']
   if phase=='postinst' and ok and stage not in ['ignored','']:
    assert service==['resume'] and actions.count('bootstrap')==1
    assert calls[-1]==['launchctl','print','system/'+LABEL]
   if any(cfg.get(x) for x in ['domain_fail','query_fail','missing_system_domain','legacy_query_fail','bootout_fail','linger']):assert service==[] and 'bootstrap' not in actions
   if cfg.get('resume_fail'):assert 'bootstrap' not in actions and 'enable' not in actions
   if cfg.get('enable_fail'):assert 'bootstrap' not in actions
   if cfg.get('restore_fail') and phase=='prerm' and stage=='remove':assert 'removal refused' in r.stderr
   results.append({'phase':phase,'stage':stage,'case':cfg,'exit':r.returncode,'calls':calls})
 return {'mode':'SANITIZED_SCRIPT_FAKE_COMMANDS_ONLY','cases':len(results),'device_actions':0,'results':results}
if __name__=='__main__':
 with tempfile.TemporaryDirectory(prefix='swaptune-service-scripts-') as d:print(json.dumps(exercise(Path(d)/'fixture'),indent=2))
