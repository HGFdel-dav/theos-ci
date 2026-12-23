#!/usr/bin/env python3
"""Exact local/CI gate for the isolated CleanStatus 0.3.16 input tree."""
from __future__ import annotations
import argparse, hashlib, json, os, plistlib, subprocess, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
FORBIDDEN = {'.git', '.theos', 'packages', 'out', 'checks', '__pycache__'}
MANIFEST_DEFAULT = ROOT / 'docs/BUILD-INPUTS-0316.json'

def sha(path: Path) -> str:
    h=hashlib.sha256()
    with path.open('rb') as f:
        for chunk in iter(lambda:f.read(1024*1024),b''):h.update(chunk)
    return h.hexdigest()

def command(*args: str) -> str:
    return subprocess.check_output(args,text=True,stderr=subprocess.STDOUT).strip()

def main() -> None:
    ap=argparse.ArgumentParser()
    ap.add_argument('--manifest',type=Path,default=MANIFEST_DEFAULT)
    ap.add_argument('--local-candidate',action='store_true',help='allow local dirty tree; still check all file hashes and version fields')
    a=ap.parse_args(); m=json.loads(a.manifest.read_text())
    assert m['schema']==1 and m['package']=='com.local.cleanstatus' and m['version']=='0.3.16'
    assert m['manifest_path']=='docs/BUILD-INPUTS-0316.json'
    assert m['candidate_branch']=='cleanstatus-0.3.16-wallpaper-nonblocking-20261223'
    assert m['parent_commit']=='6a3fb354c6d6f42759bac5c87b851477cf9e7078'
    assert m['sdk']=='iPhoneOS15.5.sdk' and m['scheme']=='roothide' and m['architecture']=='iphoneos-arm64e'
    files=m['project_files']; manifest_rel=m['manifest_path']; assert manifest_rel=='docs/BUILD-INPUTS-0316.json'
    assert set(files).isdisjoint(FORBIDDEN)
    actual={}
    for p in sorted(ROOT.rglob('*')):
        if not p.is_file():continue
        rel=p.relative_to(ROOT).as_posix();parts=set(p.relative_to(ROOT).parts)
        if parts & FORBIDDEN or p.suffix.lower() in {'.pyc','.deb','.zip','.p12','.key','.mobileprovision'}:continue
        if p.is_symlink():raise AssertionError('symlink not allowed: '+rel)
        if rel==manifest_rel:continue
        actual[rel]=sha(p)
    if actual!=files:
        miss=sorted(set(files)-set(actual));extra=sorted(set(actual)-set(files));changed=sorted(k for k in set(actual)&set(files) if actual[k]!=files[k])
        raise AssertionError(f'input file mismatch missing={miss[:8]} extra={extra[:8]} changed={changed[:8]}')
    canonical=''.join(f'{k}  {files[k]}\n' for k in sorted(files)).encode()
    tree=hashlib.sha256(canonical).hexdigest();assert tree==m['project_tree_sha256'],(tree,m['project_tree_sha256'])
    control=(ROOT/'control').read_text();assert 'Version: 0.3.16' in control
    pinfo=plistlib.loads((ROOT/'LocalCleanStatusPrefs/Resources/Info.plist').read_bytes())
    dinfo=plistlib.loads((ROOT/'LocalCleanStatusDataSwitch/Resources/Info.plist').read_bytes())
    assert pinfo['CFBundleShortVersionString']==pinfo['CFBundleVersion']=='0.3.16'
    assert dinfo['CFBundleShortVersionString']==dinfo['CFBundleVersion']=='0.3.16'
    if not a.local_candidate:
        repo=Path(command('git','-C',str(ROOT),'rev-parse','--show-toplevel'))
        expected_workflow=repo/m['workflow_path']
        assert expected_workflow.is_file() and sha(expected_workflow)==m['workflow_sha256'],'workflow input SHA mismatch'
        branch=os.environ.get('GITHUB_REF_NAME','')
        assert branch==m['candidate_branch'],f'wrong build branch: {branch!r}'
        head=command('git','-C',str(repo),'rev-parse','HEAD')
        parent=command('git','-C',str(repo),'rev-parse','HEAD^')
        event_sha=os.environ.get('GITHUB_SHA','')
        assert parent==m['parent_commit'],f'wrong source parent: {parent}'
        assert not event_sha or head==event_sha,f'event commit mismatch: {head} != {event_sha}'
        if command('git','-C',str(repo),'status','--porcelain'):
            raise AssertionError('CI source tree must be clean before build')
    print('PASS exact CleanStatus 0.3.16 inputs:',len(files),'files; tree',tree,'; branch',m['candidate_branch'],'; parent',m['parent_commit'],'; SDK',m['sdk'],'; scheme',m['scheme'])

if __name__=='__main__':main()
