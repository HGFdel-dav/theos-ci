#!/usr/bin/env python3
"""Linux portable/synthetic production-core tests; NEVER Apple validation.
Only transient host compiler outputs are created, removed on success/failure.
"""
import os
from pathlib import Path
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]
source = (ROOT / 'Sources/STBand.m').read_text()
header = (ROOT / 'Sources/STBand.h').read_text()
core = (ROOT / 'Sources/STBandCore.h').read_text()
checks = {
    'five-argument journal API': 'STBandPersist persist);' in header,
    'target scoped support': 'return STPolicyTargetSupported(NULL);' in source,
    'raw band still refused': '(void)pid;(void)band;return ENOTSUP;' in source,
    'NULL zero native payload': 'flags,NULL,0)' in source,
    'native zero only success': 'return rc==0?0:(rc<0?(errno?:EIO):EPROTO);' in source,
    '14/1 and 15/0 only': 'enable?14u:15u,enable?1u:0u' in core,
    'mandatory durable intent': 'r.intentSaved=true;' in core,
    'write allowed gate': 'STPolicyWriteAllowed(NULL)?0:EPERM' in source,
    'root always checked': 'if(geteuid()!=0)return EPERM;' in source,
    'master only apply': 'if(enable&&(!STPolicyTuningEnabled()' in source,
    'real selection rechecked': 'STBandProtectedIdentifiers() containsObject:bundle' in source,
    'parent identity reused': 'STMProcessIdentity(STBandBirth(a),STBandBirth(b))' in source,
    'exec bundle boot identity': all(f'[a[@"{key}"] isEqual:b[@"{key}"]]' in source for key in ('executable', 'bundleIdentifier', 'boot')),
    'extension path excluded': 'return STBPClassify(path.UTF8String)==STBPMain;' in source and "if(!b||!b[1]||strchr(b+1,'/'))return STBPShape;" in (ROOT/'Sources/STBandPathCore.h').read_text(),
    'extension plist excluded': '!info[@"NSExtension"]' in source,
    'main executable verified': 'CFBundleExecutable' in source,
    'shared ownership declared': '@"ownershipNotExclusive":@YES' in source,
    'no null records': 'NSNull' not in source,
    'no task or VM calls': all(s not in source for s in ('task_for_pid(', 'mach_vm_region(', 'vm_region_recurse(')),
    'old list add remove kept': all(s in source for s in ('STPathsUpdateObject(ST_PROTECT_LEAF', 'STBandAddProtected(', 'STBandRemoveProtected(', 'STBandQuery(')),
    'pending release never replayed': 'STBPendingDisable||v.phase==STBUncertainDisable||v.phase==STBDisableFailed' in core,
    'bounded process list': 'calloc(STB_MAX_PIDS,sizeof(*pids))' in source,
    'bounded reason-only discovery receipt': all(x in source for x in ('@"discovery"','@"skipCounts"','STBandDiscoverySkip','STBandExtensionPath(path)','matchedMainCandidates')) and 'STLocalAppSkipReason' in source,
    'extension never counted as protected parent': 'STBandExtensionPath' in source and '扩展不等于主App已受保护' in (ROOT/'Sources/STRuntime.m').read_text(),
    'native ESRCH not confirmed exit': 'int error=STBReceiptError(run);' in source,
    'clear request rechecked': 'if(!enable&&!STPolicyRuntimeRestoreOnly()&&!STBClearStillRequested(STPolicyTuningEnabled(),[STBandProtectedIdentifiers() containsObject:bundle]))return ECANCELED;' in source,
    'restore-only refuses enables': 'if(enable&&STPolicyRuntimeRestoreOnly())return EPERM;' in source,
}
for name, ok in checks.items():
    if not ok:
        raise AssertionError(name)
print(f'Source contracts: {len(checks)} passed (static only)', flush=True)
cc = shutil.which('cc')
if not cc:
    raise SystemExit('Host cc required; no Apple compiler is used')
# iSH exposes memfd_create to Python but returns ENOSYS; use only disposable
# host-build temporaries, never write compiler products into the source tree.
import tempfile
with tempfile.TemporaryDirectory(prefix='stband-portable-') as scratch:
    for optimize in ('-O0', '-O2'):
        exe = str(Path(scratch) / ('test' + optimize))
        subprocess.run([cc, '-pipe', '-std=c11', '-Wall', '-Wextra', '-Werror', optimize,
                        str(ROOT / 'Tools/test_band_core.c'), '-o', exe], check=True)
        print(optimize, flush=True)
        subprocess.run([exe], check=True)
    for optimize in ('-O0','-O2'):
        exe=str(Path(scratch)/('repair'+optimize))
        subprocess.run([cc,'-std=c11','-Wall','-Wextra','-Werror',optimize,'-I'+str(ROOT/'Sources'),str(ROOT/'Tools/test_local_repair_core.c'),'-o',exe],check=True)
        subprocess.run([exe],check=True)
print('PASS: Linux portable/synthetic only. Foundation adapter, Apple ABI, entitlement and device behavior NOT tested.')
