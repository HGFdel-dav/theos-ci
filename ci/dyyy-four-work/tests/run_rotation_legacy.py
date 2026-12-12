#!/usr/bin/env python3
"""Run unchanged legacy assertions on an exact, verified 41.1.19 inverse."""
import argparse, hashlib, json, os, pathlib, shutil, subprocess, sys, tempfile
sys.dont_write_bytecode = True
from rotation_projection import BASE, project_products
C = pathlib.Path(__file__).resolve().parents[1]
ROOT = C.parents[1]
HISTORY = '1af76b69347d0dab7162f290ae74eb6325c2dfe2'
SCRIPTS = ('test_hardening_source.py', 'test_hotpath_source.py', 'run_hotpath_mutations.py',
           'tests/test_four_source.py', 'tests/run_four_mutations.py')
def git(*args):
    return subprocess.check_output(['git', '-C', str(ROOT), *args], stderr=subprocess.PIPE, timeout=40)
def baseline_products(dest):
    dest.mkdir(parents=True)
    for name in sorted(p.name for p in (ROOT/'debs/DYYY').iterdir()):
        rel = 'debs/DYYY/' + name
        data = git('show', HISTORY + ':' + rel)
        p = dest/name; p.write_bytes(data)
        mode = git('ls-tree', HISTORY, '--', rel).split()[0]
        p.chmod(int(mode[-3:],8))
def main():
    a = argparse.ArgumentParser(); a.add_argument('--suite', choices=('hardening','hotpath','four','all'), default='all')
    a.add_argument('--output', required=True); args = a.parse_args()
    out = pathlib.Path(args.output).resolve(); out.mkdir(parents=True,exist_ok=False)
    result = {'state':'INCOMPLETE','stages':[],'old_assertions_unchanged':{},'boundary':'Static source contracts only; no UIKit execution.'}
    try:
        for name in SCRIPTS:
            raw = (C/name).read_bytes()
            assert raw == git('show', BASE+':ci/dyyy-four-work/'+name), 'legacy assertion changed: '+name
            result['old_assertions_unchanged'][name] = hashlib.sha256(raw).hexdigest()
        with tempfile.TemporaryDirectory(prefix='dyyy-rotation-legacy-') as t:
            r = pathlib.Path(t)/'source'; r.mkdir()
            result['projection'] = project_products(ROOT/'debs/DYYY', r/'debs/DYYY')
            dst = r/'ci/dyyy-four-work'
            shutil.copytree(C,dst,ignore=shutil.ignore_patterns('__pycache__'))
            # Only Git reads inside the temporary fixture; no refs/objects are created.
            gitdir = git('rev-parse','--absolute-git-dir').decode().strip()
            (r/'.git').write_text('gitdir: '+gitdir+'\n')
            env = dict(os.environ,PYTHONDONTWRITEBYTECODE='1',GIT_TERMINAL_PROMPT='0',GIT_NO_LAZY_FETCH='1')
            for key in ('DYYY_HOTPATH_SOURCE','DYYY_FOUR_SOURCE','DYYY_FOUR_BASE'):
                env.pop(key,None)
            def run(label, script, extra=()):
                log = out/(label+'.log')
                with log.open('wb') as f:
                    p = subprocess.run([sys.executable,'-S',str(dst/script),*extra],stdout=f,stderr=subprocess.STDOUT,env=env,timeout=180)
                data=log.read_bytes(); row={'label':label,'exit':p.returncode,'sha256':hashlib.sha256(data).hexdigest()}
                result['stages'].append(row); (out/'RESULT.json').write_text(json.dumps(result,indent=2)+'\n')
                print(label, 'exit='+str(p.returncode), flush=True)
                assert p.returncode==0, data[-3000:].decode(errors='replace')
            if args.suite in ('hardening','all'): run('hardening', 'test_hardening_source.py')
            if args.suite in ('hotpath','all'):
                run('hotpath', 'test_hotpath_source.py')
                run('hotpath-mutants', 'run_hotpath_mutations.py', [str(out/'hotpath-mutants')])
            if args.suite in ('four','all'):
                shutil.copytree(r/'debs',dst/'candidate/debs')
                baseline_products(dst/'before/debs/DYYY')
                run('four', 'tests/test_four_source.py')
                run('four-mutants', 'tests/run_four_mutations.py', [str(out/'four-mutants')])
        result['state']='EXACT_PROJECTION_LEGACY_SOURCE_PASS'
    finally:
        (out/'RESULT.json').write_text(json.dumps(result,indent=2)+'\n')
    return 0
if __name__=='__main__': raise SystemExit(main())
