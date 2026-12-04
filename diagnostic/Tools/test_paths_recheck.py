#!/usr/bin/env python3
"""Late-input guard checks. --native is Apple CI only; no local iOS compile."""
from pathlib import Path
import argparse, hashlib, json, os, platform, re, resource, shutil, signal, subprocess, tempfile
ROOT = Path(__file__).resolve().parents[1]
CASES = ['late_domain_current', 'late_domain_old', 'late_json_current', 'late_json_old',
         'late_new_root', 'late_rootless', 'late_protect_json', 'late_backup_json',
         'late_bad_json', 'late_bad_current', 'migrate_then_legacy', 'retry_after_remove',
         'consecutive', 'nochange', 'cancel', 'read_with_legacy']
NEGATIVE_CASES = ['late_domain_current', 'late_json_old', 'migrate_then_legacy']
STRICT = ['-fobjc-arc', '-fblocks', '-Wall', '-Werror=nullability-completeness',
          '-Werror=nullability', '-Werror=nonnull']

def need(ok, label):
    if not ok:
        raise AssertionError(label)

def source_guard(paths, transaction):
    """Source contracts only, NOT Objective-C execution or concurrency proof."""
    preflight = paths.split('static BOOL STPathsMigrateLocked(', 1)[1].split('\nBOOL STPathsMigrate(', 1)[0]
    update = paths.split('\nBOOL STPathsUpdateObject(', 1)[1].split('\nNS_ASSUME_NONNULL_END', 1)[0]
    reads = paths.split('\nNSData * _Nullable STPathsReadData(', 1)[1].split('\nstatic BOOL STPathsWriteAt(', 1)[0]
    contracts = [
        ('no reusable migration permission cache', 'stpMigrated' not in paths + transaction),
        ('pending record checked before legacy discovery', preflight.index('存在未完成迁移证据') < preflight.index('STPathsLegacyDirectories(error)')),
        ('unsealed archive checked before legacy discovery', preflight.index('存在尚未封存的迁移收据') < preflight.index('STPathsLegacyDirectories(error)')),
        ('legacy input rejected after discovery', preflight.index('STPathsLegacyDirectories(error)') < preflight.index('if(!source->current)') < preflight.rindex('return YES;')),
        ('each update runs preflight before transform', update.index('STPathsBeginWrite') < update.index('STPathsMigrateLocked(dir,') < update.index('transform(current)')),
        ('ordinary reads do not discover or migrate', all(x not in reads for x in ['STPathsLegacyDirectories', 'STPathsMigrate', 'STPathsCollect'])),
        ('root remains once resolved', 'dispatch_once(&stpOnce' in paths),
        ('maintenance product gate stays closed', 'return NO; // New multi-file adapter' in transaction),
    ]
    for label, ok in contracts:
        need(ok, label)
    return len(contracts)

def restore_bad_cache(paths):
    """Reintroduce the exact old permission policy, in temporary headers only."""
    swaps = [
        ('static NSString *stpMigrationWarning;', 'static NSString *stpMigrationWarning;\nstatic BOOL stpMigrated;'),
        ('    stpMigrationWarning = nil;', '    if (stpMigrated) return YES;\n    stpMigrationWarning = nil;'),
        ('    BOOL committed=NO;BOOL ok=STPathsMigrateLocked(dir,&committed,error);',
         '    BOOL committed=NO;BOOL ok=STPathsMigrateLocked(dir,&committed,error);\n    if(ok&&!stpMigrationWarning)stpMigrated=YES;'),
        ('    STPathsEndWrite(dir, lock);\n    if(committed)',
         '    if (ok && !stpMigrationWarning) stpMigrated = YES;\n    STPathsEndWrite(dir, lock);\n    if(committed)'),
    ]
    for old, new in swaps:
        need(paths.count(old) == 1, 'bad-cache injection must have one exact anchor')
        paths = paths.replace(old, new, 1)
    return paths

def source_checks():
    paths = (ROOT / 'Sources/STPaths.h').read_text()
    transaction = (ROOT / 'Sources/STMigrationTransaction.inc').read_text()
    contracts = source_guard(paths, transaction)
    fixture = (ROOT / 'Tools/test_paths_recheck_native.m').read_text()
    declared = re.search(r'NSArray \*modes=@\[(.*?)\];', fixture).group(1)
    need(re.findall(r'@"([a-z_]+)"', declared) == CASES, 'native case list is exact and ordered')
    need('transform-reached-after-late-input' in fixture and 'file-bytes-unchanged' in fixture,
         'late refusal must precede callback and preserve source bytes')
    need('ST_PATHS_TESTING 1' in fixture and 'root-remains-original' in fixture,
         'temporary roots and stable current root required')
    need('python3 Tools/test_paths_recheck.py --native' in (ROOT / 'Tools/check_native.sh').read_text(),
         'native fixture connected to existing strict entry')
    rejected = []
    variants = {
        'restore-old-success-cache': restore_bad_cache(paths),
        'skip-every-save-preflight': paths.replace('ok=STPathsMigrateLocked(dir,&migrated,error)', 'ok=YES', 1),
    }
    for label, text in variants.items():
        need(text != paths, 'mutant differs')
        try:
            source_guard(text, transaction)
        except (AssertionError, ValueError):
            rejected.append(label)
        else:
            raise AssertionError('source-negative escaped: ' + label)
    return {'source_contracts': contracts + 4, 'source_negative_variants_rejected': rejected,
            'new_native_cases_prepared': len(CASES), 'native_executed': False,
            'not_proven': ['Apple compile/run', 'device state', 'cfprefsd eviction', 'writers frozen']}

def native_checks():
    if platform.system() != 'Darwin' or os.environ.get('GITHUB_ACTIONS') != 'true':
        print('PATHS_RECHECK_NATIVE_NOT_RUN: approved Apple GitHub runner required; local/iSH refused.')
        return 2
    source_checks()
    logs = []
    with tempfile.TemporaryDirectory(prefix='swaptune-recheck-native-') as folder:
        work = Path(folder)
        env = dict(os.environ, ST_PATHS_RECHECK_TEMP_PARENT=str(work))
        resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
        def run(args):
            print('NATIVE_RECHECK_COMMAND ' + json.dumps(list(map(str, args))), flush=True)
            result = subprocess.run(list(map(str, args)), stdout=subprocess.PIPE,
                                    stderr=subprocess.PIPE, text=True, timeout=90, env=env, cwd=work)
            logs.append({'command': list(map(str, args)), 'exit': result.returncode,
                         'stdout': result.stdout, 'stderr': result.stderr})
            print(result.stdout, end='', flush=True)
            print(result.stderr, end='', flush=True)
            return result
        good = work / 'good'
        result = run(['xcrun', '--sdk', 'macosx', 'clang', *STRICT, '-I' + str(ROOT / 'Sources'),
                      ROOT / 'Tools/test_paths_recheck_native.m', '-framework', 'Foundation', '-o', good])
        need(result.returncode == 0, 'new native positive fixture must compile')
        for mode in CASES:
            result = run([good, mode])
            need(result.returncode == 0, 'native positive failed: ' + mode)
            need(len(re.findall(r'^NATIVE_PATHS_RECHECK_PASS ' + mode + r' \d+ checks; TEMPORARY_ROOTS_NOT_DEVICE$', result.stdout, re.M)) == 1,
                 'missing or duplicate actual native case: ' + mode)
        bad_sources = work / 'bad-sources'
        shutil.copytree(ROOT / 'Sources', bad_sources)
        header = bad_sources / 'STPaths.h'
        header.write_text(restore_bad_cache(header.read_text()))
        bad = work / 'bad'
        result = run(['xcrun', '--sdk', 'macosx', 'clang', *STRICT, '-I' + str(bad_sources),
                      ROOT / 'Tools/test_paths_recheck_native.m', '-framework', 'Foundation', '-o', bad])
        need(result.returncode == 0, 'bad policy must compile before runtime rejection')
        result = run([bad, 'consecutive'])
        need(result.returncode == 0 and 'NATIVE_PATHS_RECHECK_PASS consecutive ' in result.stdout,
             'bad policy control must still save normally')
        for mode in NEGATIVE_CASES:
            result = run([bad, mode])
            need(result.returncode == -signal.SIGABRT, 'bad policy must abort in assertion: ' + mode)
            need('PATHS_RECHECK_FAIL ' + mode + ' transform-reached-after-late-input' in result.stderr,
                 'bad policy must fail at late-input callback guard, not an unrelated error')
            print('NATIVE_PATHS_RECHECK_BAD_POLICY_REJECTED ' + mode, flush=True)
    print('NATIVE_PATHS_RECHECK_COMPLETE 16_positive 3_bad_policy_rejected; NOT_CFPREFSD_OR_DEVICE_PROOF')
    return 0

if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--native', action='store_true')
    parser.add_argument('--source-only', action='store_true')
    args = parser.parse_args()
    if args.native:
        raise SystemExit(native_checks())
    print(json.dumps(source_checks(), indent=2))
