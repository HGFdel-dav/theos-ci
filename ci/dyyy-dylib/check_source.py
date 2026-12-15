#!/usr/bin/env python3
"""Reuse the approved committed-input gate on the separately pinned source checkout."""
from pathlib import Path
import argparse,hashlib,json,subprocess,sys
COMMIT='1ef2180b13ab4e57c0a5b2e4fd59eb1181f494a3'
VERSION='41.1.28'
def check(root):
 root=Path(root).resolve()
 def git(*args):return subprocess.check_output(['git','-C',str(root),*args],stderr=subprocess.PIPE,timeout=60)
 if git('rev-parse','HEAD').decode().strip()!=COMMIT:raise ValueError('wrong pinned source commit')
 rel='ci/dyyy-four-work/check_inputs.py';gate=root/rel
 if gate.is_symlink() or gate.read_bytes()!=git('show',COMMIT+':'+rel):raise ValueError('source input verifier changed')
 r=subprocess.run([sys.executable,'-S',str(gate)],cwd=root,capture_output=True,timeout=120)
 if r.returncode:raise ValueError('approved input gate failed: '+r.stderr.decode(errors='replace')[-500:])
 result=json.loads(r.stdout)
 if result['status']!='EXACT_COMMITTED_INPUTS_PASS' or result['version']!=VERSION or result['files']!=204 or result['source']!=90:raise ValueError('unexpected source gate result')
 plist=root/'debs/DYYY/DYYY.plist'
 if plist.is_symlink() or plist.read_bytes()!=git('show',COMMIT+':debs/DYYY/DYYY.plist'):raise ValueError('injection filter changed')
 return {'status':'PINNED_DYYY_SOURCE_PASS','commit':COMMIT,'version':VERSION,'exact_inputs':result,'plist_sha256':hashlib.sha256(plist.read_bytes()).hexdigest()}
if __name__=='__main__':
 p=argparse.ArgumentParser();p.add_argument('--source',required=True);a=p.parse_args()
 try:print(json.dumps(check(a.source),indent=2))
 except (OSError,ValueError,subprocess.SubprocessError) as e:print('DYYY_SOURCE_REFUSED: '+str(e),file=sys.stderr);raise SystemExit(1)
