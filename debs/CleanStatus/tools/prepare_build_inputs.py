#!/usr/bin/env python3
"""Generate the immutable 0.3.16 project-input binding from the prepared repo."""
from __future__ import annotations
import hashlib,json,subprocess
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
REPO=ROOT.parents[1]
MANIFEST=ROOT/'docs/BUILD-INPUTS-0316.json'
BRANCH='cleanstatus-0.3.16-wallpaper-nonblocking-20261223'
PARENT='62102d5b342913aeb6a86ba3196bfd2de52f675f'
WORKFLOW='.github/workflows/build-cleanstatus-0316.yml'

def run(*cmd):return subprocess.check_output(cmd,text=True).strip()
def sha(path):
 h=hashlib.sha256()
 with path.open('rb') as f:
  for b in iter(lambda:f.read(1024*1024),b''):h.update(b)
 return h.hexdigest()
def main():
 assert run('git','-C',str(REPO),'branch','--show-current')==BRANCH
 head=run('git','-C',str(REPO),'rev-parse','HEAD')
 assert head==PARENT or run('git','-C',str(REPO),'rev-parse','HEAD^')==PARENT
 assert ROOT.parent.name=='debs'
 project={}
 forbidden={'.git','.theos','packages','out','checks','__pycache__'}
 for p in sorted(ROOT.rglob('*')):
  if not p.is_file():continue
  rel=p.relative_to(ROOT).as_posix()
  if rel==MANIFEST.relative_to(ROOT).as_posix():continue
  if set(p.relative_to(ROOT).parts)&forbidden:continue
  if p.is_symlink():raise AssertionError('symlink in input: '+rel)
  if p.suffix.lower() in {'.deb','.zip','.pyc','.p12','.key','.mobileprovision'}:raise AssertionError('excluded artifact: '+rel)
  project[rel]=sha(p)
 tree=hashlib.sha256(''.join(f'{k}  {project[k]}\n' for k in sorted(project)).encode()).hexdigest()
 w=REPO/WORKFLOW; assert w.is_file()
 data={'schema':1,'manifest_path':'docs/BUILD-INPUTS-0316.json','package':'com.local.cleanstatus','version':'0.3.16','candidate_branch':BRANCH,'parent_commit':PARENT,'sdk':'iPhoneOS15.5.sdk','scheme':'roothide','architecture':'iphoneos-arm64e','workflow_path':WORKFLOW,'workflow_sha256':sha(w),'project_tree_sha256':tree,'project_files':project}
 MANIFEST.parent.mkdir(parents=True,exist_ok=True); MANIFEST.write_text(json.dumps(data,indent=2,ensure_ascii=False)+'\n')
 print('Prepared',len(project),'project files; project tree',tree,'; workflow',data['workflow_sha256'])
if __name__=='__main__':main()
