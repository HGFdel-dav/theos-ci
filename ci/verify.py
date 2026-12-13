#!/usr/bin/env python3
import hashlib,json,os,pathlib,re,subprocess
r=pathlib.Path.cwd();o=r/'ci-out';o.mkdir(exist_ok=True)
head=subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip()
assert head==os.environ['GITHUB_SHA']
assert subprocess.check_output(['git','status','--porcelain','--untracked-files=no'],text=True)==''
tracked=subprocess.check_output(['git','ls-files'],text=True).splitlines()
assert tracked==(r/'PUBLIC-FILES.txt').read_text().splitlines()
assert [p for p in tracked if p.startswith('.github/workflows/')]==['.github/workflows/keyboard-compile.yml']
assert not any(re.search(r'(^|/)(debs|packages|\.theos|tests/syntax)(/|$)|\.(deb|dylib|ipa|p12|mobileprovision)$',p) for p in tracked)
manifest=(r/'SOURCE-INPUTS.sha256').read_text();covered=[]
for row in manifest.splitlines():
 digest,name=row.split('  ',1);covered.append(name)
 assert (r/name).is_file() and not (r/name).is_symlink(),name
 assert hashlib.sha256((r/name).read_bytes()).hexdigest()==digest,name
assert sorted(covered)==sorted(set(tracked)-{'SOURCE-INPUTS.sha256','PUBLIC-FILES.txt'})
source=r/'plugin';gates=set()
for p in source.rglob('*'):
 if p.suffix not in ('.h','.m','.mm','.xm','.c'):continue
 text=p.read_text()
 gates.update(re.findall(r'\bLOCAL_[A-Z0-9_]*RUNTIME_VALIDATED\b',text))
 for m in re.finditer(r'^\s*#\s*define\s+(LOCAL_[A-Z0-9_]*RUNTIME_VALIDATED)\s+([^\n]+)',text,re.M):
  assert m.group(2).strip()=='0',(str(p),m.group(0))
assert 'LOCAL_SYSTEMKEYBOARDUNIFIER_RUNTIME_VALIDATED' in gates
make=(source/'Makefile').read_text()
forbidden=[str(p.relative_to(source)) for p in source.rglob('*') if p.is_symlink()]
assert not forbidden,('source symlinks forbidden',forbidden)
units=[p.relative_to(source).as_posix() for d in ['Sources','Hooks'] for p in (source/d).rglob('*') if p.suffix in ('.c','.m','.mm','.xm')]
missing=[p for p in units if p not in make]
(o/'COMPILE-COVERAGE.json').write_text(json.dumps({'units':units,'missing_from_makefile':missing},indent=2)+'\n')
assert not missing,('Parent must integrate/remove uncompiled production units before sealing',missing)
assert 'SUBPROJECTS += LocalSystemKeyboardUnifierPrefs' in make
build=(source/'LocalSystemKeyboardUnifierBuild.mk').read_text()
for marker in ['CI_SYNTAX_ONLY','CI_ONLY_PACKAGING_STAGING_INSTALL_FORBIDDEN','LOCAL_CANDIDATE_NOT_RELEASE_READY']:
 assert marker in build,marker
h=o/'runtime-off.h';h.write_text(''.join('#ifdef '+g+'\n#undef '+g+'\n#endif\n#define '+g+' 0\n' for g in sorted(gates)))
(o/'SOURCE.json').write_text(json.dumps({'commit':head,'plugin_tree':subprocess.check_output(['git','rev-parse','HEAD:plugin'],text=True).strip(),'manifest_sha256':hashlib.sha256(manifest.encode()).hexdigest(),'runtime_gates':dict.fromkeys(sorted(gates),0),'installable':False},indent=2)+'\n')
subprocess.run(['python3',str(r/'ci/check_next.py'),str(o/'next-structure')],check=True)
print('PASS sealed commit/tree/source manifest, single workflow, runtime macros zero; compile-only')
