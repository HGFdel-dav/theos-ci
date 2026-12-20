#!/usr/bin/env python3
"""Real DYYY title helpers, Apple Foundation/ARC or explicitly labelled GNU host."""
import argparse, hashlib, json, os, re, shutil, subprocess, sys, traceback
from pathlib import Path
sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
SOURCE_PIN = '0e5877bfdf079d6a930e6b229dcb7eb0a11e67010174310c49a845e76071a384'
TOK = re.compile(r'//[^\n]*|/\*[\s\S]*?\*/|"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\'|[{}]')
SIGNATURES = ('static NSString *DYYYTabTitleKey(', 'static void DYYYApplyTabTitle(')
MUTATIONS = {
    'cascade': ('else if (!applied || ![current isEqualToString:applied])', 'else if (YES)'),
    'same-write': ('if (![current isEqualToString:target]) label.text = target;', 'label.text = target;'),
    'no-clear': ('NSString *target = [value isKindOfClass:NSString.class] && [value length] ? value : native;', 'NSString *target = [value isKindOfClass:NSString.class] && [value length] ? value : current;'),
    'no-identity': ('if (identity) native = identity;', 'if (NO) native = identity;'),
}
def sha(data):
    return hashlib.sha256(data).hexdigest()
def body(text, signature):
    starts = [m.start() for m in re.finditer(re.escape(signature), text)]
    starts = [n for n in starts if text.find('{', n) >= 0 and (text.find(';', n) < 0 or text.find('{', n) < text.find(';', n))]
    if len(starts) != 1:
        raise ValueError((signature, len(starts)))
    n = starts[0]; opening = text.index('{', n); level = 0
    for token in TOK.finditer(text, opening):
        if token[0] == '{': level += 1
        elif token[0] == '}':
            level -= 1
            if not level: return text[n:token.end()]
    raise ValueError('unterminated ' + signature)
def hook(text, name, signature):
    start = text.index('%hook ' + name + '\n')
    end = text.index('\n%end', start)
    return body(text[start:end], signature)
def code(text):
    return re.sub(r'//[^\n]*|/\*[\s\S]*?\*/|"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\'', ' ', text)
def write_json(path, value):
    path.write_text(json.dumps(value, indent=2, ensure_ascii=False) + '\n')
def paths(source, output):
    if not source.is_absolute() or not output.is_absolute():
        raise ValueError('--source and --output must be absolute')
    source, output = source.resolve(), output.resolve()
    if output == source or source in output.parents:
        raise ValueError('evidence must be outside --source')
    if output.exists(): raise ValueError('--output must be a new directory')
    product = source / 'debs/DYYY/DYYY.xm'
    if not product.is_file(): raise ValueError('--source must be repository root with debs/DYYY/DYYY.xm')
    return source, output, product

def native_available():
    return sys.platform == 'darwin' and bool(shutil.which('xcrun'))

def logged(cmd, log, timeout):
    """Never PIPE child logs into parent memory; retain bounded report tails."""
    with log.open('wb') as stream:
        try:
            proc = subprocess.run(cmd, stdin=subprocess.DEVNULL, stdout=stream,
                                  stderr=subprocess.STDOUT, timeout=timeout,
                                  cwd=str(log.parent), env={**os.environ, 'PYTHONDONTWRITEBYTECODE': '1'})
            rc = proc.returncode
        except subprocess.TimeoutExpired:
            stream.write(b'\nHOST_TIMEOUT\n'); rc = 124
    with log.open('rb') as stream:
        size = stream.seek(0, 2); stream.seek(max(0, size - 65536))
        tail = stream.read(65536).decode(errors='replace')
    return rc, tail, size

def prepare(source, out, product, mode, mutant):
    raw = product.read_bytes(); digest = sha(raw)
    if digest != SOURCE_PIN: raise ValueError('DYYY.xm source pin mismatch')
    helpers = [body(raw.decode(), signature) for signature in SIGNATURES]
    original = '\n'.join(helpers); effective = original
    if mutant:
        old, new = MUTATIONS[mutant]
        if effective.count(old) != 1: raise ValueError('mutation anchor count != 1')
        effective = effective.replace(old, new, 1)
    host = HERE / ('host-native.h' if mode == 'native' else 'host.h')
    cases = (HERE / 'cases.m').read_text()
    if mode == 'native':
        if cases.count('int main(void){') != 1: raise ValueError('native main anchor')
        cases = cases.replace('int main(void){', 'static int RunTitleCases(void){', 1)
        cases += '\nint main(void){ @autoreleasepool { return RunTitleCases(); } }\n'
    text = host.read_text() + '\n' + effective + '\n' + cases
    # Baseline must contain byte-for-byte actual functions (no rewritten algorithm).
    if not mutant:
        for helper in helpers:
            if helper not in text: raise ValueError('actual helper lost during adaptation')
    (out / 'replay.m').write_text(text)
    manifest = {'source': str(source), 'source_sha256': digest, 'source_pin': SOURCE_PIN,
                'helper_sha256': sha(original.encode()), 'generated_sha256': sha(text.encode()),
                'extracted_helpers': [{'signature': s, 'sha256': sha(h.encode())} for s,h in zip(SIGNATURES, helpers)],
                'mode': mode, 'mutant': mutant, 'helpers_exact': True,
                'test_sha256': {p.name: sha(p.read_bytes()) for p in (HERE/'run.py', host, HERE/'cases.m')}}
    write_json(out/'INPUTS.json', manifest)
    return manifest

def single(args):
    source, out, product = paths(args.source, args.output)
    out.mkdir(parents=True, exist_ok=False)
    mode = 'native' if args.require_native or args.mode == 'native' else 'gnu'
    if mode == 'native' and not args.prepare_only and not native_available():
        r = {'status': 'BLOCKED_NATIVE_APPLE_REQUIRED', 'native_executed': False,
             'compile_exit': None, 'run_exit': None, 'exit': 3,
             'detail': 'Darwin with xcrun and Apple Foundation/ARC required; GNU is not Apple evidence.'}
        write_json(out/'RESULT.json', r); print(json.dumps(r)); return 3
    try:
        manifest = prepare(source, out, product, mode, args.mutant)
        r = {**manifest, 'native_executed': False, 'compile_exit': None, 'run_exit': None,
             'boundary': 'Actual source helpers; Foundation/ARC/NSString and associated objects are real in native mode, UIView/UILabel/defaults are deterministic doubles, not UIKit or device proof.'}
        if args.prepare_only:
            if args.require_native: raise ValueError('--prepare-only cannot satisfy --require-native')
            r.update(status='PREPARED_NOTRUN', exit=0, source_unchanged=sha(product.read_bytes())==manifest['source_sha256'])
            write_json(out/'RESULT.json', r); print(json.dumps(r)); return 0
        if mode == 'native':
            cmd = ['xcrun', '--sdk', 'macosx', 'clang', '-x', 'objective-c', '-fobjc-arc', '-fblocks',
                   '-fobjc-exceptions', '-fexceptions', '-framework', 'Foundation', '-Werror',
                   str(out/'replay.m'), '-o', str(out/'replay')]
        else:
            rc, inc, _ = logged(['gcc','-print-file-name=include'], out/'gcc-include.log', 60)
            if rc != 0: raise RuntimeError('GNU include lookup failed')
            cmd = ['clang','-x','objective-c','-fobjc-runtime=gcc','-fconstant-string-class=NXConstantString',
                   '-Werror','-Wno-objc-property-no-attribute','-Wno-objc-root-class','-I'+inc.strip(),
                   str(out/'replay.m'),'-lobjc','-o',str(out/'replay')]
        r['command'] = cmd
        r['compile_exit'], compile_tail, compile_bytes = logged(cmd, out/'compile.log', 480)
        r.update(compile_log_bytes=compile_bytes, compile_tail=compile_tail)
        if r['compile_exit'] == 0:
            r['run_exit'], output, run_bytes = logged([str(out/'replay')], out/'run.log', 90)
            r.update(output=output, run_log_bytes=run_bytes, native_executed=mode=='native')
        else:
            r['output'] = ''
        match = re.search(r'^RESOURCE_TITLES_PASS checks=(\d+) failures=(\d+)\s*$', r['output'], re.M)
        r.update(checks=int(match[1]) if match else None, failures=int(match[2]) if match else None,
                 source_unchanged=sha(product.read_bytes())==manifest['source_sha256'])
        r['source_before_after_exact'] = r['source_unchanged']
        r['runtime_rejected'] = bool(args.mutant and r['compile_exit']==0 and r['run_exit']==1
                                      and match and r['checks']==25 and r['failures']>0 and 'FAIL ' in r['output'])
        accepted = r['runtime_rejected'] if args.mutant else (r['compile_exit']==0 and r['run_exit']==0
                    and r['checks']==25 and r['failures']==0 and 'FAIL ' not in r['output'])
        accepted = bool(accepted and r['source_unchanged'] and (mode!='native' or r['native_executed']))
        r.update(status=('APPLE_RESOURCE33_MUTANT_REJECTED' if args.mutant else 'APPLE_RESOURCE33_PASS')
                        if accepted and mode=='native' else ('GNU_RESOURCE33_MUTANT_REJECTED_NONAPPLE' if args.mutant
                        else 'GNU_RESOURCE34_PASS_NONAPPLE') if accepted else 'FAIL',
                 exit=(1 if args.mutant else 0) if accepted else 2)
        write_json(out/'RESULT.json', r); print(json.dumps(r)); return r['exit']
    except Exception as error:
        r = {'status':'FAIL','exit':2,'native_executed':False,'error':str(error)}
        write_json(out/'RESULT.json', r); (out/'exception.log').write_text(traceback.format_exc())
        print(json.dumps(r)); return 2

def suite(args):
    source, out, product = paths(args.source, args.output)
    if args.require_native and not native_available():
        return single(args)
    out.mkdir(parents=True, exist_ok=False)
    before = sha(product.read_bytes()); results=[]
    for name in ['baseline'] + list(MUTATIONS):
        cmd = [sys.executable,'-B','-S',str(HERE/'run.py'),'--source',str(source),
               '--output',str(out/name),'--mode',args.mode]
        if args.require_native: cmd += ['--require-native']
        if name != 'baseline': cmd += ['--mutant',name]
        rc, tail, size = logged(cmd, out/(name+'.driver.log'), 720)
        path = out/name/'RESULT.json'
        r = json.loads(path.read_text()) if path.exists() else {'status':'ERROR'}
        results.append({'name':name,'child_exit':rc,**r})
        expected = 0 if name=='baseline' else 1
        if rc != expected or (name!='baseline' and not r.get('runtime_rejected')) or not r.get('source_before_after_exact'):
            break
    native = args.require_native or args.mode=='native'
    exact = before == sha(product.read_bytes())
    rejected = sum(r.get('runtime_rejected',False) for r in results)
    ok = bool(len(results)==5 and results[0].get('checks')==25 and rejected==4 and exact
              and (not native or all(r.get('native_executed') for r in results)))
    summary={'status': ('APPLE_RESOURCE33_SUITE_PASS' if native else 'GNU_RESOURCE33_SUITE_PASS_NONAPPLE') if ok else 'FAIL',
             'exit':0 if ok else 2,'native_executed':bool(ok and native),'checks':results[0].get('checks') if results else None,
             'mutants':4,'runtime_rejected':rejected,'source_before_after_exact':exact,'results':results}
    write_json(out/'RESULT.json',summary); print(json.dumps({k:v for k,v in summary.items() if k!='results'}))
    return summary['exit']

def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--source',type=Path,required=True); ap.add_argument('--output',type=Path,required=True)
    ap.add_argument('--require-native',action='store_true'); ap.add_argument('--mode',choices=('native','gnu'),default='native')
    ap.add_argument('--mutant',choices=tuple(MUTATIONS)); ap.add_argument('--suite',action='store_true')
    ap.add_argument('--prepare-only',action='store_true')
    args=ap.parse_args()
    if args.require_native and args.mode=='gnu': ap.error('--require-native forbids GNU mode')
    if args.prepare_only and (args.require_native or args.suite): ap.error('preparation is NOTRUN, never native suite success')
    if args.suite and args.mutant: ap.error('--suite and --mutant are mutually exclusive')
    try: return suite(args) if args.suite else single(args)
    except Exception as error:
        print('ERROR: '+str(error),file=sys.stderr); return 2
if __name__=='__main__': sys.exit(main())
