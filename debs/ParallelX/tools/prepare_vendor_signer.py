#!/usr/bin/env python3
"""Build the reviewed signing utility on the GitHub macOS host, never in iSH."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import urllib.request

COMMIT = '18255c55405ab1702d8677bf42018eadc76e0b87'
FILES = {
 'ldid.cpp':'78a5f4d08f8affa6bbbf7b26947ba26023bca91347ee78c4f70d46cf7b67563d',
 'ldid.hpp':'28c800c656970e7e91d407646e114f315f087ecabc9b700ba5fcfea5241d3fd3',
 'machine.h':'eddfa635d095b3b966ee4e7baadd8807bda80a338a5d4ffe685514e0ae83e22a',
 'Makefile':'6341c8b7b4307e9a81d7e5ce2f91c4f9025f9d96309972a4a0ba7748b365c9b6',
 'COPYING':'57c8ff33c9c0cfc3ef00e650a1cc910d7ee479a8bc509f6c9209a7c2a11399d6'}

def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()

def ci_only():
    if sys.platform != 'darwin' or os.environ.get('GITHUB_ACTIONS') != 'true':
        raise ValueError('vendor signing requires GitHub macOS CI; local execution refused')

def verify_tool(tool):
    root = tool.parent
    if tool.is_symlink() or not tool.is_file() or root.is_symlink():
        raise ValueError('invalid signer path')
    stamp = json.loads((root/'PROVENANCE.json').read_text())
    if stamp.get('source_commit') != COMMIT or stamp.get('source_sha256') != FILES:
        raise ValueError('unreviewed signing tool source')
    if any(sha(root/name) != digest for name,digest in FILES.items()):
        raise ValueError('signing tool source changed')
    if sha(tool) != stamp.get('binary_sha256'):
        raise ValueError('signing tool binary changed')
    return stamp

def main():
    ci_only()
    ap=argparse.ArgumentParser();ap.add_argument('--out',type=Path,required=True);a=ap.parse_args()
    a.out.mkdir(parents=True,exist_ok=False)
    for name,digest in FILES.items():
        url=f'https://raw.githubusercontent.com/ProcursusTeam/ldid/{COMMIT}/{name}'
        with urllib.request.urlopen(url,timeout=30) as response:
            raw=response.read(500001)
        if len(raw)>500000 or hashlib.sha256(raw).hexdigest()!=digest:
            raise ValueError('fixed signing source mismatch: '+name)
        (a.out/name).write_bytes(raw)
    # The existing brew ldid install already brings these libraries. This tool
    # is independent: it does NOT replace Theos' ldid, PATH or system settings.
    libs={}
    for name in ('openssl@3','libplist'):
        libs[name]=subprocess.check_output(['brew','--prefix',name],text=True,timeout=30).strip()
        if not Path(libs[name]).is_dir(): raise ValueError('missing signing dependency '+name)
    args=['make','-j1','CC=clang','CXX=clang++','VERSION=2.1.5-procursus8',
          'LIBCRYPTO_INCLUDES=-I'+libs['openssl@3']+'/include',
          'LIBCRYPTO_LIBS=-L'+libs['openssl@3']+'/lib -lcrypto',
          'LIBPLIST_INCLUDES=-I'+libs['libplist']+'/include',
          'LIBPLIST_LIBS=-L'+libs['libplist']+'/lib -lplist-2.0']
    subprocess.run(args,cwd=a.out,check=True,timeout=180)
    stamp={'source_commit':COMMIT,'source_sha256':FILES,'binary_sha256':sha(a.out/'ldid'),
           'build_command':args,'dependencies':subprocess.check_output(
               ['brew','list','--versions','openssl@3','libplist'],text=True,timeout=30).strip()}
    (a.out/'PROVENANCE.json').write_text(json.dumps(stamp,indent=2)+'\n')
    verify_tool(a.out/'ldid')
    print('PINNED_VENDOR_SIGNER_READY',stamp['binary_sha256'])

if __name__=='__main__':
    main()
