#!/usr/bin/env python3
"""Real production portable headers on host C only; not Apple/device validation."""
from pathlib import Path
import hashlib,json,shutil,subprocess,tempfile
from st_check_trace import CheckTrace
S=Path(__file__).resolve().parents[1]
CC=shutil.which('cc')
if not CC:raise SystemExit('host cc required')
variants=[
 ('identity','STBandCore.h','!v.keyboardIdentity||v.mainApp','v.mainApp','identity-required'),
 ('application','STBandCore.h','if(!v.application)STB_DECIDE','if(false)STB_DECIDE','application-required'),
 ('capacity','STBandCore.h','if(!v.capacity)STB_DECIDE','if(false)STB_DECIDE','shared-capacity'),
 ('recheck','STBandCore.h','r.error=q->check(q->context,enable);if(r.error)return r;','r.error=0;if(r.error)return r;','ordered-enable'),
 ('path','STKeyboardPathCore.h','if(!STBPUUIDValid(tail,(size_t)(a-tail)))return STKPUUID;','if(false)return STKPUUID;','invalid-path'),
]
report={'kind':'HOST_C_PRODUCTION_CORE_ONLY','Apple_builds':0,'device_calls':0,'results':[]}
with tempfile.TemporaryDirectory(prefix='stkeyboard-portable-') as tmp, CheckTrace('keyboard') as trace:
 d=Path(tmp);headers=d/'headers';shutil.copytree(S/'Sources',headers)
 def build(name,opt):
  out=d/name
  trace.run('keyboard.compile',[CC,'-std=c11','-Wall','-Wextra','-Werror',opt,'-I'+str(headers),str(S/'Tools/test_keyboard_core.c'),'-o',str(out)],check=True,timeout=90)
  return trace.run('keyboard.run',[str(out)],timeout=20)
 for i,opt in enumerate(['-O0','-O2']):
  with trace.case(i):
   r=build('good'+opt,opt)
   if r.returncode!=0 or not r.stdout.startswith('KEYBOARD_CORE_PASS '):raise AssertionError((opt,r.returncode,r.stdout,r.stderr))
   report['results'].append({'case':opt,'exit':r.returncode,'stdout':r.stdout})
 for i,(name,file,old,new,label) in enumerate(variants,2):
  with trace.case(i):
   p=headers/file;original=p.read_text()
   if original.count(old)!=1:raise AssertionError(('anchor',name,original.count(old)))
   p.write_text(original.replace(old,new))
   try:r=build(name,'-O0')
   finally:p.write_text(original)
   if r.returncode!=1 or r.stderr.strip()!='KEYBOARD_CORE_FAIL '+label:raise AssertionError((name,r.returncode,r.stdout,r.stderr))
   report['results'].append({'case':name,'exit':r.returncode,'expected_failure':label})
report['source_sha256']={str(p.relative_to(S)):hashlib.sha256(p.read_bytes()).hexdigest() for p in [S/'Sources/STBandCore.h',S/'Sources/STKeyboardPathCore.h',S/'Sources/STBandPathCore.h',S/'Tools/test_keyboard_core.c']}
print(json.dumps(report,indent=2))
