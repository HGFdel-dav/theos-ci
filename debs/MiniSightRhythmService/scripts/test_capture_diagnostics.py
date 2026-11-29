#!/usr/bin/env python3
"""Actual capture diagnostics/request policy: no constructor, audio, device or socket."""
from pathlib import Path
import argparse,shutil,subprocess,tempfile
p=argparse.ArgumentParser();p.add_argument('--service',type=Path,default=Path(__file__).resolve().parents[1]);a=p.parse_args();s=a.service.resolve()
cc=shutil.which('clang++') or shutil.which('c++');assert cc,'host C++ compiler required for capture diagnostic gate'
with tempfile.TemporaryDirectory(prefix='capture-diag-gate-') as d:
 exe=Path(d)/'diag'
 r=subprocess.run([cc,'-std=c++17','-O1','-Wall','-Wextra','-Werror','-I'+str(s),str(s/'tests/DiagnosticsTests.cpp'),'-o',str(exe)],capture_output=True,text=True,timeout=90)
 assert r.returncode==0,r.stdout+r.stderr
 r=subprocess.run([str(exe)],capture_output=True,text=True,timeout=15)
 assert r.returncode==0,r.stdout+r.stderr
 print(r.stdout)
