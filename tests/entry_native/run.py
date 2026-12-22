#!/usr/bin/env python3
"""Standalone macOS CI-only unit test. Never compiles an iOS target."""
from pathlib import Path
import hashlib, json, platform, subprocess, sys, tempfile

HERE=Path(__file__).resolve().parent
P=HERE.parents[1]
files=[HERE/'main.m',HERE/'include/Preferences/PSListController.h',
       HERE/'include/Preferences/PSSpecifier.h',P/'source/SXBEntryController.h',
       P/'source/SXBEntryController.m']
receipt={'inputs':{str(f.relative_to(P)):hashlib.sha256(f.read_bytes()).hexdigest() for f in files},
         'platform':platform.system(),'mocked':['NSBundle','PSListController','PSSpecifier','author'],
         'UIKit':'NOT_TESTED','ios_package':False,'scenarios_run':0,'status':'NOT_RUN'}
if sys.platform!='darwin':
    receipt['reason']='macOS Foundation and Apple ARC runtime required'
    print(json.dumps(receipt,indent=2));sys.exit(3)
with tempfile.TemporaryDirectory(prefix='sxb-entry-host-') as tmp:
    target=Path(tmp)/'entry-test'
    cmd=['xcrun','--sdk','macosx','clang','-fobjc-arc','-Wall','-Werror',
         '-I'+str(HERE/'include'),str(HERE/'main.m'),'-framework','Foundation','-o',str(target)]
    subprocess.run(cmd,check=True,timeout=90)
    run=subprocess.run([str(target)],check=True,timeout=30,text=True,stdout=subprocess.PIPE)
    if run.stdout.strip()!='SXB_ENTRY_NATIVE_PASS scenarios=15 simulated=NSBundle,Preferences,author UIKit=NOT_TESTED':
        raise RuntimeError('missing verified completion marker')
    receipt.update(status='HOST_ARC_ONLY_PASS',scenarios_run=15)
    print(json.dumps(receipt,indent=2))
