#!/usr/bin/env python3
"""Materialize a pinned Git repo's recursive GitLinks without parallel shallow updates."""
from __future__ import annotations
import subprocess,sys
from pathlib import Path
from urllib.parse import urljoin

MAX_DEPTH=12

def run(*args:str,cwd:Path|None=None)->str:
    return subprocess.check_output(args,cwd=str(cwd) if cwd else None,text=True,stderr=subprocess.STDOUT).strip()

def config_values(repo:Path):
    gm=repo/'.gitmodules'
    if not gm.is_file():return []
    try:out=run('git','config','-f','.gitmodules','--get-regexp',r'^submodule\..*\.path$',cwd=repo)
    except subprocess.CalledProcessError:return []
    items=[]
    for line in out.splitlines():
        key,relative=line.split(None,1);name=key[len('submodule.'):-len('.path')]
        gitlink=run('git','ls-tree','HEAD','--',relative,cwd=repo).splitlines()
        if len(gitlink)!=1:raise RuntimeError(f'Expected exactly one GitLink for {relative}: {gitlink!r}')
        mode,kind,sha,actual=gitlink[0].split(None,3)
        if mode!='160000' or kind!='commit' or actual!=relative:raise RuntimeError(f'Not a pinned GitLink: {gitlink[0]}')
        items.append((name,relative,sha))
    return items

def materialize(repo:Path,expected:str,depth:int=0,seen:set|None=None)->None:
    if depth>MAX_DEPTH:raise RuntimeError('Submodule nesting limit exceeded')
    repo=repo.resolve();seen=set() if seen is None else seen
    head=run('git','rev-parse','HEAD',cwd=repo)
    if head!=expected:raise RuntimeError(f'{repo} HEAD {head} != expected GitLink {expected}')
    for name,relative,sha in config_values(repo):
        destination=(repo/relative).resolve()
        try:destination.relative_to(repo)
        except ValueError as exc:raise RuntimeError(f'Submodule path escapes repository: {relative}') from exc
        identity=(str(destination),sha)
        if identity in seen:continue
        seen.add(identity)
        # Git's own init resolves relative URLs according to its documented
        # submodule rules; never hand-roll a potentially different URL.
        run('git','submodule','init','--',relative,cwd=repo)
        url=run('git','config','--get',f'submodule.{name}.url',cwd=repo)
        if not url.startswith('https://'):raise RuntimeError(f'Refusing non-HTTPS submodule URL: {relative} -> {url}')
        if destination.exists() and not (destination/'.git').exists():
            if destination.is_dir() and not any(destination.iterdir()):destination.rmdir()
            else:raise RuntimeError(f'Unexpected nonempty uninitialized submodule path: {relative}')
        if not destination.exists():
            destination.parent.mkdir(parents=True,exist_ok=True)
            run('git','clone','--no-checkout',url,str(destination))
        actual_url=run('git','remote','get-url','origin',cwd=destination)
        if actual_url.rstrip('/')!=url.rstrip('/'):raise RuntimeError(f'Wrong submodule origin: {relative} -> {actual_url}')
        run('git','fetch','--no-tags','origin',sha,cwd=destination)
        run('git','checkout','--detach',sha,cwd=destination)
        actual=run('git','rev-parse','HEAD',cwd=destination)
        if actual!=sha:raise RuntimeError(f'Submodule {relative} HEAD {actual} != pinned {sha}')
        print(f'checked pinned submodule {relative} {sha}',flush=True)
        materialize(destination,sha,depth+1,seen)

def main()->None:
    if len(sys.argv)!=3:raise SystemExit('usage: checkout_pinned_submodules.py /absolute/repo/path expected-commit-sha')
    root=Path(sys.argv[1]).resolve();expected=sys.argv[2]
    if len(expected)!=40 or any(c not in '0123456789abcdefABCDEF' for c in expected):raise SystemExit('expected a full immutable 40-hex commit SHA')
    if not (root/'.git').exists():raise SystemExit('repository must already be cloned: '+str(root))
    materialize(root,expected)
    print('PASS all recursive submodules match their parent GitLinks.',flush=True)

if __name__=='__main__':main()
