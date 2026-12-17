#!/usr/bin/env python3
"""Local ARC syntax + source-contract checks for DYYY playback diagnostics.

No product source is copied, generated, or modified. This driver does not link
or emit object code. It compiles the actual implementation with fake Apple API
declarations using clang -fsyntax-only, then syntax-checks a C++ consumer.
"""
from __future__ import annotations
import argparse, hashlib, json, os, pathlib, re, shlex, subprocess, sys, time

HERE = pathlib.Path(__file__).resolve().parent
SOURCE = None
CHECKS = None
FILES = ['DYYYPlaybackLayoutDiagnostic.h', 'DYYYPlaybackLayoutDiagnostic.m', 'DYYYPlaybackLayoutDiagnosticCore.h']
API_RE = re.compile(r'\b(DYYYPlaybackDiag[A-Za-z0-9_]+)\s*\(')

class CheckFailure(Exception): pass

def sha(data: bytes) -> str: return hashlib.sha256(data).hexdigest()
def source_hashes():
    rows = {name: sha((SOURCE / name).read_bytes()) for name in FILES}
    canonical = json.dumps(rows, sort_keys=True, separators=(',', ':')).encode()
    return rows, sha(canonical)

def code_only(text: str) -> str:
    # Keep line positions while blanking comments and string/character literals.
    rx = re.compile(r'/\*[\s\S]*?\*/|//[^\n]*|"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\'')
    return rx.sub(lambda m: ''.join('\n' if c == '\n' else ' ' for c in m.group()), text)

def function_body(text: str, name: str) -> str:
    clean = code_only(text)
    matches = list(re.finditer(r'\b' + re.escape(name) + r'\s*\(', clean))
    defs=[]
    for m in matches:
        # Skip calls/prototypes: a definition's parameter close is followed by a body.
        p=m.end(); depth=1
        while p < len(clean) and depth:
            if clean[p]=='(': depth+=1
            elif clean[p]==')': depth-=1
            p+=1
        if depth: continue
        while p < len(clean) and clean[p].isspace(): p+=1
        if p >= len(clean) or clean[p] != '{': continue
        start=p; depth=0
        for q in range(p,len(clean)):
            if clean[q]=='{': depth+=1
            elif clean[q]=='}':
                depth-=1
                if depth==0: defs.append(text[start:q+1]); break
    if len(defs)!=1: raise CheckFailure(f'{name}: expected one body, found {len(defs)}')
    return defs[0]

def require(condition, message):
    if not condition: raise CheckFailure(message)

def static_audit():
    h=(SOURCE/FILES[0]).read_text(); m=(SOURCE/FILES[1]).read_text(); core=(SOURCE/FILES[2]).read_text()
    hc=code_only(h); mc=code_only(m)
    declarations=set(API_RE.findall(hc))
    require(declarations, 'no public DYYYPlaybackDiag API declarations detected')
    defs={name:len(re.findall(r'(?m)^\s*(?:void|CGFloat|BOOL|NSString\s*\*)\s*'+re.escape(name)+r'\s*\(',mc)) for name in declarations}
    bad={k:v for k,v in defs.items() if v!=1}
    require(not bad, f'public declarations must have exactly one implementation: {bad}')
    impl_names=set(API_RE.findall(mc))
    require(impl_names <= declarations, f'implementation refers to undeclared API names: {sorted(impl_names-declarations)}')
    product=[]
    for p in SOURCE.iterdir():
        if p.is_file() and p.suffix in ('.m','.mm','.xm','.h'):
            try: text=code_only(p.read_text(errors='replace'))
            except OSError: continue
            for name in API_RE.findall(text):
                if name not in declarations:
                    raise CheckFailure(f'{p.name}: call/declaration mismatch: {name}')
            product.append(p.name)
    # Lifecycle assertions are source-contract checks, not runtime simulation.
    begin=function_body(m,'DYYYPlaybackDiagBegin')
    finish=function_body(m,'DYYYPlaybackDiagFinish')
    cancel=function_body(m,'D30Cancel')
    handoff=function_body(m,'D30Handoff')
    output=function_body(m,'D30Output')
    reserve=function_body(core,'D30Reserve')
    release=function_body(core,'D30Release')
    compact=lambda value: re.sub(r'\s+','',code_only(value))
    b=compact(begin); f=compact(finish); c=compact(cancel); h=compact(handoff); o=compact(output); r=compact(reserve); d=compact(release)
    require('s->previous=gD30Current' in b and 'gD30Current=s->previous' in b and b.find('gD30Current=s->previous')<b.find('if(![NSThreadisMainThread]'), 'Begin must preserve enclosing scope even when inactive or rate-limited')
    require('gD30Current=s' in b and 's->active=1' in b, 'Begin must publish only an active reserved scope')
    require(f.find('gD30Current=s->previous') < f.find('if(!s->active)'), 'Finish must restore enclosing scope even for inactive scopes')
    require('if(!s->active)return' in c and 'D30Release(&gD30Budget)' in c and 's->active=0' in c, 'cancel must be idempotent and release one pending reservation')
    require('if(!D30Enabled()){D30Cancel(s);return;}' in f, 'Finish must cancel rather than enqueue when disabled')
    require('if(!D30EnabledFresh())return' in h and 'if(!handed)D30Release(&gD30Budget)' in h, 'queued handoff must freshly recheck disabled and release pending when dropped')
    require('D30Release(&gD30Budget)' in o, 'output terminal path must release pending')
    require('if(old>=D30_PENDING_MAX)' in r and '__atomic_fetch_sub(&b->pending,1' in r, 'rejected pending reservation must undo its increment')
    require('__atomic_fetch_sub(&b->pending,1' in d, 'release must decrement pending')
    require('s->record.windowChanged=(view.window!=window)' in f and '&&!s->record.windowChanged)D30Scan' in f, 'return after window change must be recorded and skip stale-window scan')
    require('@catch(__unusedNSException*e)' in b and 'D30Cancel(s)' in b and '@finally{gD30Reading=NO;}' in b, 'Begin exception path must cancel and clear reading guard')
    require('@catch(__unusedNSException*e){}' in f and 'if(s->active&&!handed)D30Cancel(s)' in f and 'gD30Reading=NO' in f, 'Finish exception path must clear guard and release unhanded scope')
    require('D30Recordcopy=s->record' in f, 'handoff must use a value-only record copy')
    require('D30Fingerprint(' not in mc and 'fingerprint' not in mc.lower().replace('/* no fingerprint cache:', ''), 'implementation must not gate reopened samples on an un-emitted fingerprint cache')
    require('gD30TestEnqueue' in mc and 'gD30TestUtility' in mc and 'gD30TestSink' in mc, 'test hooks expected for controlled pending/queue/source contracts')
    return {'public_api_count':len(declarations),'public_api_names':sorted(declarations),'product_call_files_scanned':sorted(set(product)),'static_contracts':['API declaration/definition/call-name correspondence','nested/inactive Begin-Finish restoration','idempotent cancel and pending release','disabled-before-handoff and queued-off release','exception cleanup','window-change return scan guard','no fingerprint-cache dependency'],'runtime_simulation':False}

def run_compile(cmd, log):
    p=subprocess.run(cmd,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
    log.write_text(p.stdout)
    return {'command':cmd,'exit_code':p.returncode,'log':log.name,'output':p.stdout[-12000:]}

def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--source',required=True)
    ap.add_argument('--output',required=True)
    ap.add_argument('--print-input-shas',action='store_true',help='print current h/m/core and composite SHA; compile nothing')
    ap.add_argument('--expected-bundle-sha256',help='required final-source SHA supplied by caller; binds h, m and Core header')
    ap.add_argument('--expected-h-sha256');ap.add_argument('--expected-m-sha256');ap.add_argument('--expected-core-sha256')
    ap.add_argument('--clang',default=os.environ.get('CLANG','clang'))
    ap.add_argument('--clangxx',default=os.environ.get('CLANGXX','clang++'))
    a=ap.parse_args()
    global SOURCE,CHECKS
    SOURCE=pathlib.Path(a.source).resolve(); CHECKS=pathlib.Path(a.output).resolve()
    try:
        rows,bundle=source_hashes()
        current={'files':rows,'bundle_sha256':bundle}
        if a.print_input_shas:
            print(json.dumps(current,indent=2));return 0
        triple=[a.expected_h_sha256,a.expected_m_sha256,a.expected_core_sha256]
        pair=[a.expected_h_sha256,a.expected_m_sha256]
        modes=int(bool(a.expected_bundle_sha256))+int(all(pair))+int(all(triple))
        require(modes==1 and (not a.expected_core_sha256 or all(pair)), 'supply one of --expected-bundle-sha256, --expected-h-sha256 plus --expected-m-sha256, or those two plus --expected-core-sha256')
        if a.expected_bundle_sha256:
            matched=a.expected_bundle_sha256.lower()==bundle
        else:
            matched=all(x.lower()==rows[k] for x,k in zip(pair,FILES[:2]))
            if a.expected_core_sha256: matched=matched and a.expected_core_sha256.lower()==rows[FILES[2]]
        stamp=time.strftime('%Y%m%dT%H%M%SZ',time.gmtime())+f'-{time.time_ns()%1000000000:09d}'
        out=CHECKS/('run-'+stamp+'-'+bundle[:12]);out.mkdir(parents=True,exist_ok=False)
        record={'status':'SOURCE_SHA_MISMATCH' if not matched else 'RUNNING','input':current,'expected':{'bundle_sha256':a.expected_bundle_sha256,'h_sha256':a.expected_h_sha256,'m_sha256':a.expected_m_sha256,'core_sha256':a.expected_core_sha256},'boundary':'Host syntax only: fake UIKit/Foundation declarations; no Apple frameworks, runtime behavior, iOS machine code, device, package, or install.'}
        (out/'INPUTS.json').write_text(json.dumps(record,indent=2)+'\n')
        if not matched:
            (out/'RESULT.json').write_text(json.dumps({'status':'NOT_RUN','reason':'input source SHA did not match caller-provided final SHA','output':str(out)},indent=2)+'\n')
            raise CheckFailure(f'SHA mismatch; no compiler invoked. current bundle SHA={bundle}; evidence={out}')
        audit=static_audit();(out/'static-audit.json').write_text(json.dumps(audit,indent=2)+'\n')
        fake=HERE/'fake'; hdir=SOURCE
        # GNUstep 2 is incompatible with Mach-O. Let the Darwin driver pick
        # its native runtime; Linux still needs the original ARC-capable one.
        if sys.platform == 'darwin':
            runtime = []
        elif sys.platform == 'linux':
            runtime = ['-fobjc-runtime=gnustep-2.0']
        else:
            reason = 'unsupported syntax host: ' + sys.platform
            (out/'RESULT.json').write_text(json.dumps({'status':'NOT_RUN','reason':reason,'output':str(out)},indent=2)+'\n')
            raise CheckFailure(reason)
        common=['-fsyntax-only',*runtime,'-fobjc-arc','-fblocks','-Werror=return-type','-Werror=implicit-function-declaration','-Wno-objc-root-class','-DDYYY_PLAYBACK_DIAG_TEST=1','-include',str(fake/'UIKit'/'UIKit.h'),'-I'+str(fake),'-I'+str(hdir)]
        impl=[a.clang,'-x','objective-c',*common,str(SOURCE/FILES[1])]
        api_objc=[a.clang,'-x','objective-c',*common,str(HERE/'api_smoke.m')]
        api_cpp=[a.clangxx,'-x','objective-c++',*common,str(HERE/'api_smoke.mm')]
        results=[]
        results.append(run_compile(impl,out/'objc-implementation-syntax.log'))
        results.append(run_compile(api_objc,out/'objc-api-syntax.log'))
        results.append(run_compile(api_cpp,out/'objcxx-api-syntax.log'))
        ok=all(x['exit_code']==0 for x in results)
        result={'status':'PASS_HOST_SYNTAX_AND_STATIC' if ok else 'FAIL','static_audit':audit,'compiles':results,'output':str(out),'machine_code_emitted':False,'runtime_tests_executed':False}
        (out/'RESULT.json').write_text(json.dumps(result,indent=2)+'\n')
        print(json.dumps(result,indent=2))
        return 0 if ok else 1
    except (CheckFailure, OSError, subprocess.SubprocessError) as e:
        print(f'FAIL: {e}',file=sys.stderr);return 2
if __name__=='__main__': raise SystemExit(main())
